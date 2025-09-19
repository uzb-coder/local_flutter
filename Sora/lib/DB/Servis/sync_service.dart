import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../Global/Api_global.dart';
import 'db_helper.dart';

class SyncService {
  /// Umumiy sync orchestrator: create -> items -> cancel -> close -> pay
  static Future<void> syncAll(String token) async {
    debugPrint('🔄 Avto-sync boshlandi...');

    final unsyncedOrders = await DBHelper.getUnsyncedOrders();
    final unsyncedItems = await DBHelper.getUnsyncedItems();
    final unsyncedCancels = await DBHelper.getUnsyncedCancelLogs();
    final unsyncedClosed = await DBHelper.getUnsyncedClosedOrders();
    final unsyncedPaid = await DBHelper.getUnsyncedPaidOrders();

    if (unsyncedOrders.isEmpty &&
        unsyncedItems.isEmpty &&
        unsyncedCancels.isEmpty &&
        unsyncedClosed.isEmpty &&
        unsyncedPaid.isEmpty) {
      debugPrint('ℹ️ Sinxronlashtirish uchun ma\'lumot yo\'q');
      return;
    }

   // await _syncNewOrders(token);
    await _syncUnsyncedItems(token);
    await _syncCancelQueue(token);
    await _syncClosedOrders(token);
    await _syncPaidOrders(token);
    debugPrint('🔄 Avto-sync tugadi');
  }

  // -------- 1) CREATE --------
  static Future<void> _syncNewOrders(String token) async {
    try {
      final orders = await DBHelper.getUnsyncedOrders();
      debugPrint('📦 02  Sinxronlashtirilmagan zakazlar soni: ${orders.length}');
      for (final o in orders) {
        final serverId = (o['server_id'] ?? '').toString();
        if (serverId.isNotEmpty && serverId != 'null') continue;

        final localId = o['id'].toString();
        final items = await DBHelper.getOrderItems(localId);

        final userId = o['user_id']?.toString();
        if (userId == null || userId.isEmpty) {
          debugPrint('❌ 02  [SYNC CREATE] $localId: user_id topilmadi, o‘tkazib yuborildi');
          continue;
        }

        final payload = {
          "table_id": o['table_id'],
          "user_id": userId,
          "waiterName": o['waiter_name'] ?? 'Noma\'lum',
          "items": items.map((it) => {
            "food_id": it['food_id'],
            "quantity": it['quantity'],
            "price": it['price'],
          }).toList(),
          "totalPrice": o['total_price'],
          "first_name": o['waiter_name'] ?? 'Noma\'lum',
        };

        try {
          debugPrint('📤 02  [SYNC CREATE] $localId payload: ${jsonEncode(payload)}');
          final resp = await retryRequest(() => http.post(
            Uri.parse('${ApiConfig.baseUrl}/orders/create'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          ));

          debugPrint('📥 02  [SYNC CREATE RESPONSE] $localId -> Status: ${resp.statusCode}, Body: ${resp.body}');

          if (resp.statusCode == 200 || resp.statusCode == 201) {
            final data = jsonDecode(resp.body);
            final serverIdFromBody = data['_id'] ?? data['order']?['_id'] ?? data['data']?['_id'] ?? data['id'];

            if (serverIdFromBody != null && serverIdFromBody.toString().isNotEmpty) {
              await DBHelper.updateOrderServerId(localId, serverIdFromBody.toString());
              await DBHelper.markOrderItemsAsSynced(localId);
              await DBHelper.markOrderAsSynced(localId);
              debugPrint('✅ 02  [SYNC CREATE] local=$localId -> server=$serverIdFromBody');
            } else {
              debugPrint('❓ [SYNC CREATE] $localId: javobda _id topilmadi: ${resp.body}');
            }
          } else {
            debugPrint('❌ [SYNC CREATE] $localId -> ${resp.statusCode}: ${resp.body}');
          }
        } catch (itemError) {
          debugPrint('❌ [SYNC CREATE ITEM ERROR] $localId: $itemError');
        }
        await Future.delayed(const Duration(seconds: 1));
      }
    } catch (e, st) {
      debugPrint('❌ _syncNewOrders xato: $e\n$st');
    }
  }

  // -------- 1.1) ADD ITEMS --------
  static Future<void> _syncUnsyncedItems(String token) async {
    try {
      final uns = await DBHelper.getUnsyncedOrders();
      for (final o in uns) {
        final localId = o['id'].toString();
        final serverId = (o['server_id'] ?? '').toString();
        if (serverId.isEmpty || serverId == 'null') continue;

        final items = await DBHelper.getOrderItems(localId);
        final unsyncedItems = items.where((it) => (it['is_synced'] ?? 0) == 0).toList();
        if (unsyncedItems.isEmpty) continue;

        final payload = {
          "items": unsyncedItems.map((it) => {
            "food_id": it['food_id'],
            "quantity": it['quantity'],
            "price": it['price'],
          }).toList(),
        };

        try {
          debugPrint('📤 [SYNC ADD-ITEMS] $localId payload: ${jsonEncode(payload)}');
          final resp = await retryRequest(() => http.post(
            Uri.parse('${ApiConfig.baseUrl}/orders/$serverId/add-items'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          ));

          debugPrint('📥 [SYNC ADD-ITEMS RESPONSE] $localId -> Status: ${resp.statusCode}, Body: ${resp.body}');

          if (resp.statusCode == 200 || resp.statusCode == 201) {
            await DBHelper.markOrderItemsAsSynced(localId);
            debugPrint('✅ [SYNC ADD-ITEMS] local=$localId -> server=$serverId (${unsyncedItems.length} ta)');
          } else {
            debugPrint('❌ [SYNC ADD-ITEMS] $localId -> ${resp.statusCode}: ${resp.body}');
          }
        } catch (itemError) {
          debugPrint('❌ [SYNC ADD-ITEMS ITEM ERROR] $localId: $itemError');
        }
      }
    } catch (e, st) {
      debugPrint('❌ _syncUnsyncedItems xato: $e\n$st');
    }
  }

  // -------- 1.2) CANCEL QUEUE --------
  static Future<void> _syncCancelQueue(String token) async {
    try {
      final logs = await DBHelper.getUnsyncedCancelLogs();
      for (final r in logs) {
        final id = r['id'] as int;
        final orderServerId = (r['order_server_id'] ?? '').toString();
        if (orderServerId.isEmpty || orderServerId == 'null') {
          debugPrint('⏭️ [SYNC CANCEL] skip queue#$id: server_id yo‘q');
          continue;
        }

        final payload = {
          "food_id": r['food_id'],
          "cancel_quantity": r['cancel_quantity'],
          "reason": r['reason'] ?? '',
          "notes": r['notes'] ?? '',
        };

        try {
          debugPrint('📤 [SYNC CANCEL] queue#$id payload: ${jsonEncode(payload)}');
          final resp = await retryRequest(() => http.post(
            Uri.parse('${ApiConfig.baseUrl}/orders/$orderServerId/cancel-item'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          ));

          debugPrint('📥 [SYNC CANCEL RESPONSE] queue#$id -> Status: ${resp.statusCode}, Body: ${resp.body}');

          if (resp.statusCode == 200) {
            await DBHelper.markCancelLogSynced(id);
            debugPrint('✅ [SYNC CANCEL] queue#$id -> server=$orderServerId');
          } else {
            debugPrint('❌ [SYNC CANCEL] queue#$id -> ${resp.statusCode}: ${resp.body}');
          }
        } catch (itemError) {
          debugPrint('❌ [SYNC CANCEL ITEM ERROR] queue#$id: $itemError');
        }
      }
    } catch (e, st) {
      debugPrint('❌ _syncCancelQueue xato: $e\n$st');
    }
  }

  // -------- 2) CLOSE --------
  static Future<void> _syncClosedOrders(String token) async {
    try {
      final rows = await DBHelper.getUnsyncedClosedOrders();
      for (final r in rows) {
        final localId = r['id'].toString();
        var serverId = (r['server_id'] ?? '').toString();
        if (serverId.isEmpty || serverId == 'null') {
          debugPrint('⚠️ [SYNC CLOSE] $localId: server_id yo‘q, avval create sync qilamiz');
          await _syncNewOrders(token);
          final updatedOrder = await DBHelper.getOrderById(localId);
          serverId = (updatedOrder?['server_id'] ?? '').toString();
          if (serverId.isEmpty || serverId == 'null') {
            debugPrint('⏭️ [SYNC CLOSE] skip $localId: server_id hali ham yo‘q');
            continue;
          }
        }
        try {
          debugPrint('📤 [SYNC CLOSE] $localId -> server=$serverId');
          final resp = await retryRequest(() => http.put(
            Uri.parse('${ApiConfig.baseUrl}/orders/close/$serverId'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          ));

          debugPrint('📥 [SYNC CLOSE RESPONSE] $localId -> Status: ${resp.statusCode}, Body: ${resp.body}');

          if (resp.statusCode == 200) {
            await DBHelper.markOrderCloseSynced(localId);
            debugPrint('✅ [SYNC CLOSE] local=$localId -> server=$serverId');
          } else {
            debugPrint('❌ [SYNC CLOSE] $localId -> ${resp.statusCode}: ${resp.body}');
          }
        } catch (itemError) {
          debugPrint('❌ [SYNC CLOSE ITEM ERROR] $localId: $itemError');
        }
      }
    } catch (e, st) {
      debugPrint('❌ _syncClosedOrders xato: $e\n$st');
    }
  }

  static Future<void> _syncPaidOrders(String token) async {
    try {
      final rows = List<Map<String, dynamic>>.from(
        await DBHelper.getUnsyncedPaidOrders(),
      );      debugPrint('📦 Sinxronlashtirilmagan to‘langan zakazlar soni: ${rows.length}');

      final invalidRows = rows.where((r) => r['id'] == null || r['server_id'] == null || r['server_id'] == '').toList();
      if (invalidRows.isNotEmpty) {
        debugPrint('⚠️ [SYNC PAY] ${invalidRows.length} ta invalid to‘lov topildi:');
        for (final inv in invalidRows) {
          debugPrint('❌ Invalid row: $inv');
        }
        rows.removeWhere((r) => r['id'] == null || r['server_id'] == null || r['server_id'] == '');
      }

      for (final r in rows) {
        final localId = r['id'].toString();
        var serverId = (r['server_id'] ?? '').toString();

        if (serverId.isEmpty || serverId == 'null') {
          debugPrint('⚠️ [SYNC PAY] $localId: server_id yo‘q, to‘liq sync qilamiz');
          await _syncNewOrders(token);
          await _syncUnsyncedItems(token);
          await _syncCancelQueue(token);
          await _syncClosedOrders(token);

          final updatedOrder = await DBHelper.getOrderById(localId);
          serverId = (updatedOrder?['server_id'] ?? '').toString();
          if (serverId.isEmpty || serverId == 'null') {
            debugPrint('⏭️ [SYNC PAY] skip $localId: server_id hali ham yo‘q');
            continue;
          }
        }

        if (r['payment_amount'] == null || r['payment_amount'] <= 0) {
          debugPrint('❌ [SYNC PAY] $localId: Invalid payment_amount: ${r['payment_amount']}');
          continue;
        }

        final body = {
          "paymentMethod": r['payment_method'],
          "paymentAmount": double.parse(r['payment_amount'].toStringAsFixed(2)),
          "changeAmount": double.parse((r['change_amount'] ?? 0).toStringAsFixed(2)),
          "notes": r['notes'] ?? '',
        };

        if (r['payment_method'] == 'mixed' && r['mixed_payment'] != null) {
          try {
            final mixedPayment = jsonDecode(r['mixed_payment']);
            if (mixedPayment['cashAmount'] == null || mixedPayment['cardAmount'] == null) {
              debugPrint('❌ [SYNC PAY] $localId: Invalid mixed_payment: $mixedPayment');
              continue;
            }
            body['mixedPayment'] = {
              'cashAmount': double.parse((mixedPayment['cashAmount'] ?? 0).toStringAsFixed(2)),
              'cardAmount': double.parse((mixedPayment['cardAmount'] ?? 0).toStringAsFixed(2)),
              'totalAmount': double.parse((mixedPayment['totalAmount'] ?? r['payment_amount']).toStringAsFixed(2)),
              'changeAmount': double.parse((mixedPayment['changeAmount'] ?? 0).toStringAsFixed(2)),
            };
          } catch (e) {
            debugPrint('❌ [SYNC PAY] $localId: mixed_payment parse xatosi: $e');
            continue;
          }
        }

        try {
          debugPrint('📤 [SYNC PAY] $localId payload: ${jsonEncode(body)}');
          final resp = await retryRequest(() => http.post(
            Uri.parse('${ApiConfig.baseUrl}/kassir/payment/$serverId'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          ));

          debugPrint('📥 [SYNC PAY RESPONSE] $localId -> Status: ${resp.statusCode}, Body: ${resp.body}');

          if (resp.statusCode == 200 || resp.statusCode == 201) {
            await DBHelper.markOrderPaymentSynced(localId);
            debugPrint('✅ [SYNC PAY] local=$localId -> server=$serverId');
          } else {
            debugPrint('❌ [SYNC PAY] $localId -> ${resp.statusCode}: ${resp.body}');
            debugPrint('Headers: ${resp.headers}');
          }
        } catch (itemError) {
          debugPrint('❌ [SYNC PAY ITEM ERROR] $localId: $itemError');
        }

        await Future.delayed(const Duration(milliseconds: 500));
      }
    } catch (e, st) {
      debugPrint('❌ _syncPaidOrders xato: $e\n$st');
    }
  }

  // Retry mexanizmi
  static Future<http.Response> retryRequest(Future<http.Response> Function() request, {int retries = 5, Duration delay = const Duration(seconds: 3)}) async {
    for (var i = 0; i < retries; i++) {
      try {
        final response = await request();
        debugPrint('📡 Retry $i: Status code ${response.statusCode}');
        if (response.statusCode == 200 || response.statusCode == 201) {
          return response;
        }
      } catch (e) {
        debugPrint('⚠️ Retry $i xato: $e');
      }
      await Future.delayed(delay);
    }
    throw Exception('Maksimal qayta urinishlar soni yetdi');
  }
}
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/Global/Api_global.dart';
import 'package:win32/win32.dart';
import '../../DB/Servis/db_helper.dart';
import '../../Gloabal_token.dart';
import 'Jami_zakaz.dart';

class OrderModel {
  final String id;
  final String orderNumber;
  final String tableNumber;
  final String waiterName;
  final int itemsCount;
  final double subtotal;
  final double serviceAmount; // _loadClosedOrders da hisoblanadi
  final double finalTotal;    // _loadClosedOrders da hisoblanadi
  final String status;
  final bool receiptPrinted;
  final DateTime createdAt;
  final DateTime? completedAt;
  final List<OrderItem> items;
  final int percentage;       // faqat DB dagi foiz (_loadClosedOrders da beriladi)

  OrderModel({
    required this.id,
    required this.orderNumber,
    required this.tableNumber,
    required this.waiterName,
    required this.itemsCount,
    required this.subtotal,
    required this.serviceAmount,
    required this.finalTotal,
    required this.status,
    required this.receiptPrinted,
    required this.createdAt,
    this.completedAt,
    required this.items,
    required this.percentage,
  });

  // ❌ Serverdan kelgan foiz E'TIBORGA OLINMAYDI
  factory OrderModel.fromJson(Map<String, dynamic> json) {
    final subtotal = (json['subtotal'] ?? 0).toDouble();

    return OrderModel(
      id: json['_id'] ?? json['id'] ?? '',
      orderNumber: json['orderNumber']?.toString() ?? json['id']?.substring(18, 24) ?? 'N/A',
      tableNumber: json['tableNumber']?.toString() ?? 'N/A',
      waiterName: json['waiterName']?.toString() ?? 'N/A',
      itemsCount: (json['itemsCount'] ?? 0).toInt(),
      subtotal: subtotal,
      serviceAmount: 0,           // keyin _loadClosedOrders hisoblaydi
      finalTotal: subtotal,       // keyin _loadClosedOrders hisoblaydi
      status: json['status']?.toString() ?? 'N/A',
      receiptPrinted: json['receiptPrinted'] ?? false,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'].toString())
          : null,
      items: json['items'] != null
          ? (json['items'] as List).map((item) => OrderItem.fromJson(item)).toList()
          : [],
      percentage: 0,              // faqat DB dan olinadi
    );
  }

  // ❌ Local mapdagi percent ham E'TIBORGA OLINMAYDI (faqat subtotal olinadi)
  factory OrderModel.fromLocalMap(Map<String, dynamic> map) {
    final subtotal = (map['total_price'] ?? 0).toDouble();

    // Stol nomi uchun ko‘rinishni afzal ko‘rish
    final tableDisplay = (map['table_name']?.toString() ?? '').trim().isNotEmpty
        ? map['table_name'].toString()
        : ((map['display_name']?.toString() ?? '').trim().isNotEmpty
        ? map['display_name'].toString()
        : ((map['name']?.toString() ?? '').trim().isNotEmpty
        ? map['name'].toString()
        : ((map['number']?.toString() ?? '').trim().isNotEmpty
        ? map['number'].toString()
        : (map['table_id']?.toString() ?? 'N/A'))));

    return OrderModel(
      id: map['id']?.toString() ?? '',
      orderNumber: map['formatted_order_number']?.toString() ??
          map['id']?.substring(18, 24) ?? 'N/A',
      tableNumber: tableDisplay,
      waiterName: map['waiter_name']?.toString() ?? 'N/A',
      itemsCount: map['items']?.length ?? 0,
      subtotal: subtotal,
      serviceAmount: 0,        // keyin _loadClosedOrders hisoblaydi
      finalTotal: subtotal,    // keyin _loadClosedOrders hisoblaydi
      status: map['status']?.toString() ?? 'closed',
      receiptPrinted: map['receiptPrinted'] ?? false,
      createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '') ?? DateTime.now(),
      completedAt: map['closed_at'] != null
          ? DateTime.tryParse(map['closed_at'].toString())
          : null,
      items: (map['items'] as List? ?? []).map((item) => OrderItem.fromJson(item)).toList(),
      percentage: 0,           // faqat DB dan olinadi
    );
  }

  Map<String, dynamic> toJson() => {
    '_id': id,
    'orderNumber': orderNumber,
    'tableNumber': tableNumber,
    'waiterName': waiterName,
    'itemsCount': itemsCount,
    'subtotal': subtotal,
    'serviceAmount': serviceAmount,
    'finalTotal': finalTotal,
    'status': status,
    'receiptPrinted': receiptPrinted,
    'createdAt': createdAt.toIso8601String(),
    'completedAt': completedAt?.toIso8601String(),
    'items': items.map((item) => item.toJson()).toList(),
  };

  // Qo‘laylik uchun
  OrderModel copyWith({
    String? id,
    String? orderNumber,
    String? tableNumber,
    String? waiterName,
    int? itemsCount,
    double? subtotal,
    double? serviceAmount,
    double? finalTotal,
    String? status,
    bool? receiptPrinted,
    DateTime? createdAt,
    DateTime? completedAt,
    List<OrderItem>? items,
    int? percentage,
  }) {
    return OrderModel(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      tableNumber: tableNumber ?? this.tableNumber,
      waiterName: waiterName ?? this.waiterName,
      itemsCount: itemsCount ?? this.itemsCount,
      subtotal: subtotal ?? this.subtotal,
      serviceAmount: serviceAmount ?? this.serviceAmount,
      finalTotal: finalTotal ?? this.finalTotal,
      status: status ?? this.status,
      receiptPrinted: receiptPrinted ?? this.receiptPrinted,
      createdAt: createdAt ?? this.createdAt,
      completedAt: completedAt ?? this.completedAt,
      items: items ?? this.items,
      percentage: percentage ?? this.percentage,
    );
  }
}

class OrderItem {
  final String name;
  final int quantity;
  final double price;
  final double total;

  OrderItem({
    required this.name,
    required this.quantity,
    required this.price,
    required this.total,
  });

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    final qty = (json['quantity'] ?? 1).toInt();
    final itemPrice = (json['price'] ?? 0).toDouble();
    final totalValue = (json['total'] ?? (itemPrice * qty)).toDouble();
    return OrderItem(
      name: json['name']?.toString() ?? '',
      quantity: qty,
      price: itemPrice,
      total: totalValue,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'quantity': quantity,
    'price': price,
    'total': total,
  };
}

class AuthResponse {
  final bool success;
  final String token;
  final String message;

  AuthResponse({
    required this.success,
    required this.token,
    required this.message,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      success: json['success'] ?? false,
      token: json['token'] ?? '',
      message: json['message'] ?? '',
    );
  }
}

class ApiResponse<T> {
  final bool success;
  final T? data;
  final String message;

  ApiResponse({required this.success, this.data, required this.message});
}

class AuthServices {
  static const String baseUrl = "${ApiConfig.baseUrl}";
  static const String userCode = "2004";
  static const String password = "2004";

  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
    debugPrint("✅ Token saqlandi: ${token.substring(0, 20)}...");
  }

  static Future<String?> getTokens() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  static Future<ApiResponse<String>> loginAndPrintToken() async {
    final Uri loginUrl = Uri.parse('$baseUrl/auth/login');

    try {
      debugPrint("🔐 Login so'rovi: $loginUrl");
      final response = await http.post(
        loginUrl,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'user_code': userCode, 'password': password}),
      );

      debugPrint("📡 Login javob kodi: ${response.statusCode}");
      debugPrint("📄 Login javob: ${response.body}");

      if (response.statusCode == 200) {
        final AuthResponse authResponse = AuthResponse.fromJson(jsonDecode(response.body));
        await saveToken(authResponse.token);
        return ApiResponse(success: true, data: authResponse.token, message: 'Login muvaffaqiyatli');
      } else {
        return ApiResponse(success: false, message: 'Login xatolik: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint("❌ Login xatolik: $e");
      return ApiResponse(success: false, message: 'Login xatolik: $e');
    }
  }
}

class UsbPrinterService {
  Future<List<String>> getConnectedPrinters() async {
    try {
      final flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;
      final pcbNeeded = calloc<DWORD>();
      final pcReturned = calloc<DWORD>();

      EnumPrinters(flags, nullptr, 2, nullptr, 0, pcbNeeded, pcReturned);

      final cbBuf = pcbNeeded.value;
      if (cbBuf == 0) {
        debugPrint("❌ Printerlar topilmadi");
        calloc.free(pcbNeeded);
        calloc.free(pcReturned);
        return [];
      }

      final pPrinterEnum = calloc<BYTE>(cbBuf);

      final result = EnumPrinters(flags, nullptr, 2, pPrinterEnum, cbBuf, pcbNeeded, pcReturned);

      List<String> printerNames = [];
      if (result != 0) {
        final printerInfo = pPrinterEnum.cast<PRINTER_INFO_2>();
        final count = pcReturned.value;
        debugPrint("🖨️ ${count} ta printer topildi");

        for (var i = 0; i < count; i++) {
          final printerName = printerInfo.elementAt(i).ref.pPrinterName.toDartString();
          final portName = printerInfo.elementAt(i).ref.pPortName.toDartString();

          debugPrint("🖨️ Printer: $printerName, Port: $portName");

          if (portName.toUpperCase().contains('USB') ||
              portName.toUpperCase().contains('COM') ||
              portName.toUpperCase().contains('LPT') ||
              printerName.toLowerCase().contains('thermal') ||
              printerName.toLowerCase().contains('pos') ||
              printerName.toLowerCase().contains('receipt')) {
            printerNames.add(printerName);
            debugPrint("✅ Printer qo'shildi: $printerName");
          }
        }
      }

      calloc.free(pcbNeeded);
      calloc.free(pcReturned);
      calloc.free(pPrinterEnum);

      debugPrint("🖨️ Umumiy mos printerlar: ${printerNames.length}");
      return printerNames;
    } catch (e) {
      debugPrint("❌ Printerlarni olishda xatolik: $e");
      return [];
    }
  }

  Future<ApiResponse<bool>> printOrderReceipt(OrderModel order) async {
    debugPrint("🖨️ Chek chop etish boshlandi: ${order.orderNumber}");

    try {
      final printers = await getConnectedPrinters();
      if (printers.isEmpty) {
        debugPrint("❌ Hech qanday printer topilmadi");

        final defaultPrinters = ['POS-58', 'POS-80', 'Generic / Text Only', 'Thermal Printer'];
        for (String printerName in defaultPrinters) {
          try {
            final result = await _printToSpecificPrinter(order, printerName);
            if (result.success) {
              return result;
            }
          } catch (e) {
            debugPrint("❌ $printerName bilan chop etishda xatolik: $e");
            continue;
          }
        }

        return ApiResponse(success: false, message: 'Hech qanday printer topilmadi yoki ishlamayapti');
      }

      for (String printerName in printers) {
        try {
          final result = await _printToSpecificPrinter(order, printerName);
          if (result.success) {
            return result;
          }
        } catch (e) {
          debugPrint("❌ $printerName bilan chop etishda xatolik: $e");
          continue;
        }
      }

      return ApiResponse(success: false, message: 'Barcha printerlar bilan urinish muvaffaqiyatsiz tugadi');
    } catch (e) {
      debugPrint("❌ Umumiy xatolik: $e");
      return ApiResponse(success: false, message: 'Chop etishda xatolik: $e');
    }
  }

  Future<ApiResponse<bool>> _printToSpecificPrinter(OrderModel order, String printerName) async {
    final hPrinter = calloc<HANDLE>();
    final docInfo = calloc<DOC_INFO_1>();

    docInfo.ref.pDocName = TEXT('Restaurant Order Receipt');
    docInfo.ref.pOutputFile = nullptr;
    docInfo.ref.pDatatype = TEXT('RAW');

    try {
      debugPrint("🖨️ Printer ochilayotgan: $printerName");
      final openResult = OpenPrinter(TEXT(printerName), hPrinter, nullptr);
      if (openResult == 0) {
        final error = GetLastError();
        debugPrint("❌ Printerni ochishda xatolik: $error");
        return ApiResponse(success: false, message: 'Printerni ochishda xatolik: $printerName');
      }

      debugPrint("📄 Print job boshlanayotgan...");
      final jobId = StartDocPrinter(hPrinter.value, 1, docInfo.cast());
      if (jobId == 0) {
        final error = GetLastError();
        debugPrint("❌ Print job xatolik: $error");
        ClosePrinter(hPrinter.value);
        return ApiResponse(success: false, message: 'Print Job xatolik');
      }

      final pageResult = StartPagePrinter(hPrinter.value);
      if (pageResult == 0) {
        final error = GetLastError();
        debugPrint("❌ Sahifa boshlanishida xatolik: $error");
      }

      final escPosData = await _buildReceiptData(order);
      debugPrint("📋 Chek ma'lumotlari tayyor: ${escPosData.length} bayt");

      final bytesPointer = calloc<Uint8>(escPosData.length);
      final bytesList = bytesPointer.asTypedList(escPosData.length);
      bytesList.setAll(0, escPosData);

      final bytesWritten = calloc<DWORD>();
      final success = WritePrinter(hPrinter.value, bytesPointer, escPosData.length, bytesWritten);

      debugPrint("📝 Yozildi: ${bytesWritten.value} / ${escPosData.length} bayt");

      EndPagePrinter(hPrinter.value);
      EndDocPrinter(hPrinter.value);
      ClosePrinter(hPrinter.value);

      calloc.free(bytesPointer);
      calloc.free(bytesWritten);
      calloc.free(hPrinter);
      calloc.free(docInfo);

      if (success == 0) {
        final error = GetLastError();
        debugPrint('❌ WritePrinter xatolik: $error');
        return ApiResponse(success: false, message: 'Ma\'lumot yuborishda xatolik');
      } else {
        debugPrint('✅ Chek muvaffaqiyatli chop etildi: $printerName');
        return ApiResponse(success: true, data: true, message: 'Chek muvaffaqiyatli chop etildi');
      }
    } catch (e) {
      debugPrint('❌ Chop etishda xatolik: $e');
      try {
        ClosePrinter(hPrinter.value);
        calloc.free(hPrinter);
        calloc.free(docInfo);
      } catch (_) {}
      return ApiResponse(success: false, message: 'Chop etishda xatolik: $e');
    }
  }

  Future<List<int>> loadLogoBytes() async {
    try {
      ByteData byteData = await rootBundle.load('assets/rasm/sara.png');
      final bytes = byteData.buffer.asUint8List();
      final image = img.decodeImage(bytes)!;

      final resized = img.copyResize(image, width: 512);
      final width = resized.width;
      final height = resized.height;
      final alignedWidth = ((width + 7) ~/ 8) * 8;

      List<int> escPosLogo = [];
      escPosLogo.addAll([0x1D, 0x76, 0x30, 0x00]);
      escPosLogo.addAll([(alignedWidth ~/ 8) & 0xFF, ((alignedWidth ~/ 8) >> 8) & 0xFF, height & 0xFF, (height >> 8) & 0xFF]);

      for (int y = 0; y < height; y++) {
        for (int x = 0; x < alignedWidth; x += 8) {
          int byte = 0;
          for (int bit = 0; bit < 8; bit++) {
            int pixelX = x + bit;
            if (pixelX < width) {
              int pixel = resized.getPixel(pixelX, y);
              int luminance = img.getLuminance(pixel);
              if (luminance < 128) {
                byte |= (1 << (7 - bit));
              }
            }
          }
          escPosLogo.add(byte);
        }
      }

      debugPrint("🖼️ Logo yuklandi: ${width}x${height}");
      return escPosLogo;
    } catch (e) {
      debugPrint('❌ Logo yuklashda xato: $e');
      return [];
    }
  }

  Future<List<int>> _buildReceiptData(OrderModel order) async {
    final logoBytes = await loadLogoBytes();

    List<int> centeredLogo = [];
    if (logoBytes.isNotEmpty) {
      centeredLogo.addAll([0x1B, 0x61, 0x01]);
      centeredLogo.addAll(logoBytes);
      centeredLogo.addAll([0x1B, 0x61, 0x00]);
    }

    final now = DateTime.now();
    final printDateTime = DateFormat('dd.MM.yyyy HH:mm').format(now);

    return <int>[
      0x1B, 0x40,
      ...centeredLogo,
      ...centerText("Namangan shahri, Namangan tumani"),
      ...centerText("Tel: +998 99 003 09 80"),
      ...centerText("----------------------------------"),
      0x1B, 0x21, 0x20,
      0x1B, 0x45, 0x01,
      ...centerText("BUYURTMA CHEKI"),
      0x1B, 0x45, 0x00,
      0x1B, 0x21, 0x00,
      0x0A,
      ...centerText(printDateTime),
      ...centerText("----------------------------------"),
      0x1B, 0x45, 0x01,
      ...leftAlignText("       Buyurtma: ${order.orderNumber}"),
      ...leftAlignText("       Stol: ${order.tableNumber}"),
      ...leftAlignText("       Ofitsiant: ${order.waiterName}"),
      0x1B, 0x45, 0x00,
      ...centerText("----------------------------------"),
      0x1B, 0x21, 0x10,
      0x1B, 0x45, 0x01,
      ...centerText("MAHSULOTLAR"),
      0x1B, 0x45, 0x00,
      0x1B, 0x21, 0x00,
      ...centerText("----------------------------------"),
      ...buildItemsList(order.items),
      ...centerText("----------------------------------"),
      0x1B, 0x21, 0x00,
      ...centerText("Mahsulotlar: ${formatNumber(order.subtotal)} so'm"),
      ...centerText("Xizmat haqi (${order.percentage}%): ${formatNumber(order.serviceAmount)} so'm"),
      0x0A,
      0x0A,
      0x1B, 0x21, 0x20,
      0x1B, 0x45, 0x01,
      ...centerText("JAMI: ${formatNumber(order.finalTotal)} so'm"),
      0x1B, 0x45, 0x00,
      0x1B, 0x21, 0x00,
      ...centerText("----------------------------------"),
      0x1B, 0x21, 0x20,
      0x1B, 0x45, 0x01,
      ...centerText("TASHRIFINGIZ UCHUN"),
      ...centerText("RAHMAT!"),
      0x1B, 0x45, 0x00,
      0x1B, 0x21, 0x00,
      0x0A,
      0x0A,
      0x1B, 0x64, 0x06,
      0x1D, 0x56, 0x00,
    ];
  }

  List<int> buildItemsList(List<OrderItem> items) {
    List<int> result = [];
    int itemNum = 1;

    for (var item in items) {
      final namePart = '$itemNum. ${item.name}';
      final qtyTotal = '${item.quantity}x  ${formatNumber(item.total)}';

      const int lineLength = 32;
      String line = namePart;

      int spaceCount = lineLength - utf8.encode(namePart).length - utf8.encode(qtyTotal).length;
      if (spaceCount < 1) spaceCount = 1;

      line += ' ' * spaceCount + qtyTotal;

      result.addAll(centerText(line));
      result.add(0x0A);
      itemNum++;
    }
    return result;
  }

  List<int> centerText(String text) {
    List<int> result = [];
    final lines = text.split('\n');
    for (final line in lines) {
      if (line.isNotEmpty) {
        result.addAll([0x1B, 0x61, 0x01]);
        result.addAll(utf8.encode(line));
        result.add(0x0A);
        result.addAll([0x1B, 0x61, 0x00]);
      }
    }
    return result;
  }

  List<int> leftAlignText(String text) {
    List<int> result = [];
    result.addAll([0x1B, 0x61, 0x00]);
    result.addAll(utf8.encode(text));
    result.add(0x0A);
    return result;
  }

  String formatNumber(dynamic number) {
    final numStr = number.toString().split('.');
    return numStr[0].replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]} ');
  }
}

class OrderTablePage extends StatefulWidget {
  final String waiterName;
  final String token;
  const OrderTablePage({required this.waiterName, required this.token, super.key});

  @override
  State<OrderTablePage> createState() => _OrderTablePageState();
}

class _OrderTablePageState extends State<OrderTablePage> {
  final String baseUrl = ApiConfig.baseUrl;
  String? _token;
  static const String _cacheKey = 'orders_cache';
  static const String _cacheTimestampKey = 'orders_timestamp';
  static const int _cacheDurationMinutes = 2;

  Future<void> _initializeToken() async {
    try {
      _token = KassirTokenManager().getKassirToken();
      if (_token != null && _token!.isNotEmpty) {
        debugPrint("🔑 Token KassirTokenManager dan olindi: ${_token!.substring(
            0, 20)}...");
        return;
      }

      _token = await AuthServices.getTokens();
      debugPrint(
          "🔑 Mavjud token SharedPreferences dan: ${_token?.substring(0, 20) ??
              'Yo\'q'}...");

      if (_token == null || _token!.isEmpty) {
        debugPrint("🔄 Yangi token olinyapti...");
        final result = await AuthServices.loginAndPrintToken();
        if (result.success) {
          _token = result.data;
          debugPrint("✅ Yangi token olindi");
        } else {
          throw Exception(result.message);
        }
      }
    } catch (e) {
      debugPrint("❌ Token olishda xatolik: $e");
      throw Exception('Token olishda xatolik: $e');
    }
  }

  Future<ApiResponse<List<OrderModel>>> getClosedPayments({
    DateTime? startDate,
    DateTime? endDate,
    String? waiterName,
    bool forceRefresh = false,
  }) async {
    debugPrint("📥 Yopilgan buyurtmalar so'ralyapti...");

    await _initializeToken();
    if (_token == null || _token!.isEmpty) {
      return ApiResponse(success: false, message: 'Token topilmadi');
    }

    List<Map<String, dynamic>> localClosed = [];
    try {
      localClosed = await DBHelper.getClosedOrders();
      debugPrint("📦 Localdan yopilgan zakazlar soni: ${localClosed.length}");
    } catch (e) {
      debugPrint("❌ Local DB dan yopilgan zakazlarni olishda xatolik: $e");
    }

    List<OrderModel> localOrders = localClosed.map((map) =>
        OrderModel.fromLocalMap(map)).toList();

    if (!forceRefresh) {
      final cachedOrders = await _getFromCache();
      if (cachedOrders != null) {
        localOrders.addAll(
            cachedOrders.where((order) => !localOrders.any((local) => local
                .id == order.id)));
        List<OrderModel> filteredOrders = _applyFilters(
            localOrders, startDate, endDate, waiterName);
        return ApiResponse(success: true,
            data: filteredOrders,
            message: 'Ma\'lumotlar keshdan va localdan yuklandi (${filteredOrders
                .length} ta)');
      }
    }

    final url = Uri.parse('$baseUrl/orders/closed-payments');
    try {
      final response = await http.get(url, headers: {
        'Authorization': 'Bearer $_token',
        'Content-Type': 'application/json'
      });

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['closed_orders'] != null) {
          List<OrderModel> serverOrders = (data['closed_orders'] as List).map((
              order) => OrderModel.fromJson(order)).toList();
          Set<String> localIds = localOrders.map((o) => o.id).toSet();
          serverOrders =
              serverOrders.where((o) => !localIds.contains(o.id)).toList();
          localOrders.addAll(serverOrders);
          await _saveToCache(localOrders);
          debugPrint("✅ Serverdan qo'shimcha yopilgan zakazlar: ${serverOrders
              .length}");
          List<OrderModel> filteredOrders = _applyFilters(
              localOrders, startDate, endDate, waiterName);
          return ApiResponse(success: true,
              data: filteredOrders,
              message: 'Ma\'lumotlar serverdan va localdan yuklandi (${filteredOrders
                  .length} ta)');
        } else {
          List<OrderModel> filteredOrders = _applyFilters(
              localOrders, startDate, endDate, waiterName);
          return ApiResponse(success: true,
              data: filteredOrders,
              message: 'Serverdan ma\'lumot topilmadi, localdan yuklandi (${filteredOrders
                  .length} ta)');
        }
      } else if (response.statusCode == 401) {
        debugPrint("🔄 Token muddati tugagan, yangi token olinayotgan...");
        KassirTokenManager().clearKassirToken();
        final loginResult = await AuthServices.loginAndPrintToken();
        if (loginResult.success) {
          _token = loginResult.data;
          return await getClosedPayments(startDate: startDate,
              endDate: endDate,
              waiterName: waiterName,
              forceRefresh: true);
        } else {
          return ApiResponse(success: false, message: 'Avtorizatsiya xatoligi');
        }
      } else {
        List<OrderModel> filteredOrders = _applyFilters(
            localOrders, startDate, endDate, waiterName);
        return ApiResponse(success: true,
            data: filteredOrders,
            message: 'Server xatosi: ${response
                .statusCode}, localdan yuklandi (${filteredOrders.length} ta)');
      }
    } catch (e) {
      debugPrint("❌ Serverdan yopilgan zakazlarni olishda xatolik: $e");
      List<OrderModel> filteredOrders = _applyFilters(
          localOrders, startDate, endDate, waiterName);
      return ApiResponse(success: true,
          data: filteredOrders,
          message: 'API xatoligi: $e, localdan yuklandi (${filteredOrders
              .length} ta)');
    }
  }

  Future<ApiResponse<bool>> updateReceiptPrinted(String orderId) async {
    await _initializeToken();
    if (_token == null || _token!.isEmpty) {
      debugPrint('❌ Token topilmadi');
      return ApiResponse(success: false, message: 'Token topilmadi');
    }

    if (orderId.isEmpty) {
      debugPrint('⚠️ ID bo\'sh, server update o\'tkazib yuborildi');
      await _clearCache();
      return ApiResponse(
          success: true, data: true, message: 'Local yangilandi');
    }

    final url = Uri.parse('$baseUrl/orders/$orderId');
    debugPrint('📝 Chek holati yangilanayotgan: $orderId');

    try {
      final response = await http.patch(url, headers: {
        'Authorization': 'Bearer $_token',
        'Content-Type': 'application/json'
      }, body: jsonEncode({'receiptPrinted': true}));
      if (response.statusCode == 200) {
        await _clearCache();
        debugPrint('✅ Chek holati yangilandi');
        return ApiResponse(
            success: true, data: true, message: 'Chek holati yangilandi');
      } else {
        return ApiResponse(success: false,
            message: 'Chek holatini yangilashda xatolik: ${response
                .statusCode}');
      }
    } catch (e) {
      return ApiResponse(success: false, message: 'API xatoligi: $e');
    }
  }

  Future<void> _saveToCache(List<OrderModel> orders) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ordersJson = orders.map((order) => jsonEncode(order.toJson()))
          .toList();
      await prefs.setString(_cacheKey, jsonEncode(ordersJson));
      await prefs.setString(
          _cacheTimestampKey, DateTime.now().toIso8601String());
      debugPrint("💾 ${orders.length} ta buyurtma keshga saqlandi");
    } catch (e) {
      debugPrint("❌ Keshga saqlashda xatolik: $e");
    }
  }

  Future<List<OrderModel>?> _getFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedData = prefs.getString(_cacheKey);
      final timestamp = prefs.getString(_cacheTimestampKey);

      if (cachedData != null && timestamp != null) {
        final cacheTime = DateTime.tryParse(timestamp);
        if (cacheTime != null && DateTime
            .now()
            .difference(cacheTime)
            .inMinutes < _cacheDurationMinutes) {
          final ordersJson = jsonDecode(cachedData) as List;
          final orders = ordersJson.map((json) =>
              OrderModel.fromJson(jsonDecode(json))).toList();
          debugPrint("📦 Keshdan ${orders.length} ta buyurtma yuklandi");
          return orders;
        }
      }
      return null;
    } catch (e) {
      debugPrint("❌ Keshdan o'qishda xatolik: $e");
      return null;
    }
  }

  Future<void> _clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
      await prefs.remove(_cacheTimestampKey);
      debugPrint("🗑️ Kesh tozalandi");
    } catch (e) {
      debugPrint("❌ Keshni tozalashda xatolik: $e");
    }
  }

  List<OrderModel> _applyFilters(List<OrderModel> orders, DateTime? startDate,
      DateTime? endDate, String? waiterName) {
    List<OrderModel> filteredOrders = orders;

    if (waiterName != null && waiterName.isNotEmpty &&
        waiterName != 'Barcha ofitsiantlar') {
      filteredOrders = filteredOrders.where((order) =>
          order.waiterName.toLowerCase().contains(waiterName.toLowerCase()))
          .toList();
    }

    if (startDate != null && endDate != null) {
      final start = DateTime(startDate.year, startDate.month, startDate.day);
      final end = DateTime(
          endDate.year, endDate.month, endDate.day, 23, 59, 59);

      filteredOrders = filteredOrders.where((order) {
        return (order.createdAt.isAfter(
            start.subtract(const Duration(seconds: 1))) &&
            order.createdAt.isBefore(end.add(const Duration(seconds: 1)))) ||
            (order.completedAt != null &&
                order.completedAt!.isAfter(
                    start.subtract(const Duration(seconds: 1))) &&
                order.completedAt!.isBefore(
                    end.add(const Duration(seconds: 1))));
      }).toList();
    }

    return filteredOrders;
  }

  final UsbPrinterService printerService = UsbPrinterService();

  DateTime? startDate;
  DateTime? endDate;
  List<OrderModel> closedOrders = [];
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    startDate = DateTime(today.year, today.month, today.day);
    endDate = today;
    _loadClosedOrders();
  }

  Future<void> _loadClosedOrders({bool forceRefresh = false}) async {
    setState(() => isLoading = true);

    try {
      final closedResult = await getClosedPayments(
        startDate: startDate,
        endDate: endDate,
        waiterName: widget.waiterName,
        forceRefresh: forceRefresh,
      );

      // 🔹 Xizmat foizini faqat LOCAL DB dan olamiz
      double rawFee = 0;
      try {
        rawFee = await DBHelper.getServiceFee(); // masalan 10.0
      } catch (e) {
        debugPrint("⚠️ getServiceFee xato: $e");
      }
      final int servicePercent = rawFee.isNaN ? 0 : rawFee.round();

      final List<OrderModel> updatedClosed = [];
      if (closedResult.success && closedResult.data != null) {
        for (final order in closedResult.data!) {
          final printed = await _isOrderPrinted(order.id);

          final double subtotal = order.subtotal;
          final double serviceAmount = (servicePercent <= 0)
              ? 0.0
              : double.parse((subtotal * servicePercent / 100).toStringAsFixed(2));
          final double finalTotal = double.parse((subtotal + serviceAmount).toStringAsFixed(2));

          updatedClosed.add(
            order.copyWith(
              serviceAmount: serviceAmount,
              finalTotal: finalTotal,
              receiptPrinted: printed || order.receiptPrinted,
              percentage: servicePercent, // chekda ko‘rinishi uchun
            ),
          );
        }
      }

      setState(() {
        isLoading = false;
        closedOrders = updatedClosed;
      });
    } catch (e) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('❌ Xatolik: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      initialDateRange: startDate != null && endDate != null ? DateTimeRange(
          start: startDate!, end: endDate!) : null,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(
              primary: Color(0xFF0d5720), onPrimary: Colors.white)),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        startDate = picked.start;
        endDate = picked.end;
      });
      _loadClosedOrders(forceRefresh: true);
    }
  }

  void _clearDateFilter() {
    final today = DateTime.now();
    setState(() {
      startDate = DateTime(today.year, today.month, today.day);
      endDate = today;
    });
    _loadClosedOrders(forceRefresh: true);
  }

  Future<void> _savePrintedOrder(String orderId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> printedOrders = prefs.getStringList("printed_orders") ?? [];
    if (!printedOrders.contains(orderId)) {
      printedOrders.add(orderId);
      await prefs.setStringList("printed_orders", printedOrders);
    }
  }

  Future<bool> _isOrderPrinted(String orderId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> printedOrders = prefs.getStringList("printed_orders") ?? [];
    return printedOrders.contains(orderId);
  }

  Future<void> _printOrder(OrderModel order, int index) async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) =>
            AlertDialog(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Color(0xFF0d5720)),
                  const SizedBox(height: 20),
                  const Text('🖨️ Chek chop etilmoqda...'),
                ],
              ),
            ),
      );

      final printResult = await printerService.printOrderReceipt(order);
      Navigator.of(context).pop();

      if (printResult.success) {
        await _savePrintedOrder(order.id);
        await updateReceiptPrinted(order.id);

        setState(() {
          closedOrders[index] = OrderModel(
            id: order.id,
            orderNumber: order.orderNumber,
            tableNumber: order.tableNumber,
            waiterName: order.waiterName,
            itemsCount: order.itemsCount,
            subtotal: order.subtotal,
            serviceAmount: order.serviceAmount,
            finalTotal: order.finalTotal,
            status: order.status,
            receiptPrinted: true,
            createdAt: order.createdAt,
            completedAt: order.completedAt,
            items: order.items,
            percentage: order.percentage,
          );
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Chek muvaffaqiyatli chop etildi! Buyurtma: ${order
                .orderNumber}'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Chek chiqarishda xatolik: ${printResult.message}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('❌ Kutilmagan xatolik: $e'),
            backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery
        .of(context)
        .size
        .width;
    final isSmallScreen = screenWidth < 800;

    final totalService = closedOrders.fold<double>(
        0, (sum, order) => sum + order.serviceAmount);
    final totalAmount = closedOrders.fold<double>(
        0, (sum, order) => sum + order.finalTotal);
    final printedCount = closedOrders
        .where((order) => order.receiptPrinted)
        .length;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: const Color(0xFF0d5720),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(
              Icons.reply_all_outlined, color: Colors.white, size: 30),
          tooltip: 'Qaytish',
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Affisant : ${widget.waiterName}',
              style: const TextStyle(fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              'Xizmat haqi: ${printerService.formatNumber(totalService)} so\'m',
              style: TextStyle(fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontSize: isSmallScreen ? 16 : 20),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => _loadClosedOrders(forceRefresh: true),
            icon: const Icon(Icons.refresh, color: Colors.white),
            tooltip: 'Yangilash',
          ),
          IconButton(
            onPressed: _selectDateRange,
            icon: const Icon(Icons.date_range, color: Colors.white),
            tooltip: 'Sana tanlash',
          ),
          IconButton(
            padding: const EdgeInsets.only(right: 20, left: 20),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (context) =>
                  OrderTablePage1(waiterName: widget.waiterName, token: widget
                      .token)));
            },
            icon: const Icon(Icons.save, color: Colors.white, size: 40),
            tooltip: 'Hamma buyurtmalar',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(color: Colors.grey.withOpacity(0.2),
                    spreadRadius: 2,
                    blurRadius: 6,
                    offset: const Offset(0, 2)),
              ],
            ),
            child: Column(
              children: [
                if (startDate != null && endDate != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0d5720).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.date_range, size: 14,
                            color: Color(0xFF0d5720)),
                        const SizedBox(width: 6),
                        Text(
                          '${DateFormat('dd.MM.yy').format(
                              startDate!)} - ${DateFormat('dd.MM.yy').format(
                              endDate!)}',
                          style: const TextStyle(color: Color(0xFF0d5720),
                              fontWeight: FontWeight.bold,
                              fontSize: 12),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: _clearDateFilter,
                          child: const Icon(Icons.close, size: 14, color: Color(
                              0xFF0d5720)),
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: _buildStatCard(
                          'Buyurtmalar', '${closedOrders.length}',
                          Icons.receipt_long, Colors.blue),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatCard(
                          'Tugagan', '$printedCount', Icons.check_circle,
                          Colors.green),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatCard(
                          'Jami', '${printerService.formatNumber(totalAmount)}',
                          Icons.money, Colors.orange),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _buildContent(),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon,
      Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: color),
          ),
          Text(
            title,
            style: TextStyle(fontSize: 10, color: Colors.grey[600]),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (isLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: Color(0xFF0d5720)),
            SizedBox(height: 16),
            Text('Ma\'lumotlar yuklanmoqda...'),
          ],
        ),
      );
    }
    if (closedOrders.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.receipt_long, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('Yopilgan buyurtmalar topilmadi',
                style: TextStyle(fontSize: 18, color: Colors.grey)),
            SizedBox(height: 8),
            Text('Boshqa sana tanlashga harakat qiling',
                style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }
    return _buildOrdersTable();
  }

  Widget _buildOrdersTable() {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.grey.withOpacity(0.3),
              spreadRadius: 2,
              blurRadius: 8,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0d5720).withOpacity(0.1),
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12), topRight: Radius.circular(12)),
            ),
            child: Table(
              columnWidths: _getColumnWidths(),
              children: [
                TableRow(
                  children: [
                    _buildTableHeaderCell('№'),
                    _buildTableHeaderCell('Sana/Vaqt'),
                    _buildTableHeaderCell('Stol'),
                    _buildTableHeaderCell('Birligi'),
                    _buildTableHeaderCell('Jami'),
                    _buildTableHeaderCell('Xizmat'),
                    _buildTableHeaderCell('Yakuniy'),
                    _buildTableHeaderCell('Chop etish'),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Table(
                columnWidths: _getColumnWidths(),
                children: List<TableRow>.generate(
                  closedOrders.length,
                      (index) {
                    final order = closedOrders[index];
                    return TableRow(
                      decoration: BoxDecoration(
                        color: order.receiptPrinted
                            ? Colors.green.withOpacity(0.05)
                            : (index % 2 == 0
                            ? Colors.grey.withOpacity(0.02)
                            : Colors.white),
                        border: Border(bottom: BorderSide(
                            color: Colors.grey.withOpacity(0.2), width: 0.5)),
                      ),
                      children: [
                        _buildTableDataCell(_buildOrderNumberCell(order
                            .orderNumber)),
                        _buildTableDataCell(_buildDateCell(order.createdAt)),
                        _buildTableDataCell(_buildTableCell(order.tableNumber)),
                        _buildTableDataCell(_buildItemsCell(order.itemsCount
                            .toString())),
                        _buildTableDataCell(_buildAmountCell(order.subtotal)),
                        _buildTableDataCell(_buildServiceCell(order
                            .serviceAmount)),
                        _buildTableDataCell(_buildFinalCell(order.finalTotal)),
                        _buildTableDataCell(_buildPrintButton(order, index)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<int, TableColumnWidth> _getColumnWidths() {
    return {
      0: const FlexColumnWidth(0.8),
      1: const FlexColumnWidth(1.4),
      2: const FlexColumnWidth(0.8),
      3: const FlexColumnWidth(0.7),
      4: const FlexColumnWidth(1.2),
      5: const FlexColumnWidth(1.1),
      6: const FlexColumnWidth(1.3),
      7: const FlexColumnWidth(1.6),
    };
  }

  Widget _buildTableHeaderCell(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.bold,
            color: Color(0xFF0d5720),
            fontSize: 13),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildTableDataCell(Widget child) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      alignment: Alignment.center,
      constraints: const BoxConstraints(minHeight: 50),
      child: child,
    );
  }

  Widget _buildOrderNumberCell(String orderNumber) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0d5720).withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        orderNumber,
        style: const TextStyle(fontWeight: FontWeight.bold,
            color: Color(0xFF0d5720),
            fontSize: 11),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildDateCell(DateTime date) {
    return Container(
      width: 60,
      height: 40,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(color: Colors.grey.withOpacity(0.3),
              blurRadius: 3,
              offset: const Offset(1, 1)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            DateFormat('dd.MM.yy').format(date),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10),
          ),
          const SizedBox(height: 2),
          Text(
            DateFormat('HH:mm').format(date),
            style: TextStyle(color: Colors.grey, fontSize: 9),
          ),
        ],
      ),
    );
  }

  Widget _buildTableCell(String tableNumber) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.blue.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tableNumber,
        style: TextStyle(
            fontWeight: FontWeight.bold, color: Colors.blue, fontSize: 11),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildItemsCell(String count) {
    return Text(
      count,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildAmountCell(double amount) {
    return Text(
      '${printerService.formatNumber(amount)}',
      style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 10),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildServiceCell(double amount) {
    debugPrint('Service amount: $amount'); // Log qo'shish
    return Text(
      '${printerService.formatNumber(amount)} so\'m',
      style: TextStyle(color: Colors.orange, fontWeight: FontWeight.w500, fontSize: 10),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildFinalCell(double amount) {
    return Text(
      '${printerService.formatNumber(amount)}',
      style: const TextStyle(
          fontWeight: FontWeight.bold, color: Color(0xFF0d5720), fontSize: 10),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildPrintButton(OrderModel order, int index) {
    return Container(
      alignment: Alignment.center,
      child: SizedBox(
        width: 80,
        height: 32,
        child: ElevatedButton(
          onPressed: order.receiptPrinted ? null : () =>
              _printOrder(order, index),
          style: ElevatedButton.styleFrom(
            backgroundColor: order.receiptPrinted ? Colors.grey : const Color(
                0xFF0d5720),
            foregroundColor: order.receiptPrinted ? Colors.grey : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6)),
            elevation: order.receiptPrinted ? 0 : 2,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(order.receiptPrinted ? Icons.check_circle : Icons.print,
                  size: 12),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  order.receiptPrinted ? 'Tugagan' : 'Chop et',
                  style: const TextStyle(fontSize: 9),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
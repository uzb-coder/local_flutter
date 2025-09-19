import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../Kassir/Model/KassirModel.dart';
import '../../Offisant/Controller/usersCOntroller.dart';

class DBHelper {
  static Database? _database;

  static Future<Database> get database async => _db();

  static Future<void> _reseedIfEmpty(Database db, String table) async {
    final cnt =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM $table'),
        ) ??
        0;
    if (cnt == 0) {
      try {
        await db.execute('DELETE FROM sqlite_sequence WHERE name = ?', [table]);
      } catch (_) {}
    }
  }

  /// Biryo‘la barcha AUTOINCREMENT jadvallarini tekshirish
  static Future<void> reseedAutoincrementIfEmpty(Database db) async {
    await _reseedIfEmpty(db, 'order_items');
    await _reseedIfEmpty(db, 'order_cancel_queue');
    await _reseedIfEmpty(db, 'payments');
  }

  /// TEXT ko‘rinishdagi `orders.id` localda yaratilayotganda doim 1,2,3… bo‘lishi uchun
  static Future<String> _ensureLocalOrderId(Map<String, dynamic> order) async {
    final raw = (order['id'] ?? '').toString().trim();
    if (raw.isNotEmpty) return raw;
    final next = await getNextOrderNumber(); // 1, 2, 3, ...
    order['id'] = next;
    return next;
  }

  /// Istalgan jadval/ustun uchun navbatdagi butun id (kerak bo‘lsa ishlatasiz)
  static Future<int> getNextIntId(String table, String idColumn) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT IFNULL(MAX(CAST($idColumn AS INTEGER)), 0) + 1 AS next FROM $table',
    );
    return int.tryParse(r.first['next'].toString()) ?? 1;
  }

  // =========================
  //  📦 DB ochish/yaratish
  // =========================
  static Future<Database> _db() async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'app.db');

    _database = await openDatabase(
      path,
      version: 18, // ⬅️ versiya oshirildi (payments + reseed logikasi)
      onCreate: (db, version) async {
        // USERS
        await db.execute('''
      CREATE TABLE IF NOT EXISTS users(
        id TEXT PRIMARY KEY,
        first_name TEXT,
        last_name TEXT,
        role TEXT,
        user_code TEXT,
        password TEXT,
        is_active INTEGER,
        permissions TEXT,
        percent INTEGER
      )
      ''');

        // ORDERS
        await db.execute('''
      CREATE TABLE IF NOT EXISTS orders(
        id TEXT PRIMARY KEY,
        server_id TEXT,
        table_id TEXT,
        user_id TEXT,
        waiter_name TEXT,
        total_price REAL,
        service_amount REAL DEFAULT 0,   -- ✅ xizmat haqi
        final_total REAL DEFAULT 0,      -- ✅ yakuniy summa
        status TEXT,
        created_at TEXT,
        formatted_order_number TEXT,
        is_synced INTEGER DEFAULT 0,
        payment_method TEXT,
        payment_amount REAL DEFAULT 0,
        updated_at TEXT,
        is_synced_close INTEGER DEFAULT 0,
        is_synced_payment INTEGER DEFAULT 0,
        table_name TEXT,      
        closed_at TEXT
      )
      ''');

        // TABLES
        await db.execute('''
      CREATE TABLE IF NOT EXISTS tables(
        id TEXT PRIMARY KEY,
        name TEXT,
        status TEXT,
        guest_count INTEGER,
        capacity INTEGER,
        is_active INTEGER,
        created_at TEXT,
        updated_at TEXT,
        number TEXT,
        v INTEGER,
        display_name TEXT
      )
      ''');

        // CATEGORIES
        await db.execute('''
      CREATE TABLE IF NOT EXISTS categories(
        id TEXT PRIMARY KEY,
        title TEXT,
        printer_id TEXT,
        printer_name TEXT,
        printer_ip TEXT,
        subcategories TEXT,
        createdAt TEXT,
        updatedAt TEXT,
        __v INTEGER
      )
      ''');

        // SUBCATEGORIES
        await db.execute('''
      CREATE TABLE IF NOT EXISTS subcategories(
        id TEXT PRIMARY KEY,
        title TEXT,
        category_id TEXT
      )
      ''');

        // FOODS
        await db.execute('''
      CREATE TABLE IF NOT EXISTS foods(
        _id TEXT PRIMARY KEY,
        name TEXT,
        price REAL,
        category_id TEXT,
        category_name TEXT,
        subcategory TEXT,
        subcategories TEXT,
        description TEXT,
        image TEXT,
        unit TEXT,
        department_id TEXT,
        warehouse TEXT,
        soni INTEGER,
        expiration TEXT,
        createdAt TEXT,
        updatedAt TEXT,
        __v INTEGER
      )
      ''');

        // ORDER_ITEMS
        await db.execute('''
      CREATE TABLE IF NOT EXISTS order_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT,
        food_id TEXT,
        name TEXT,
        quantity REAL,
        price REAL,
        category_name TEXT,
        is_synced INTEGER DEFAULT 0
      )
      ''');

        // CANCEL QUEUE
        await db.execute('''
      CREATE TABLE IF NOT EXISTS order_cancel_queue(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_local_id TEXT NOT NULL,
        order_server_id TEXT,
        food_id TEXT NOT NULL,
        cancel_quantity INTEGER NOT NULL,
        reason TEXT,
        notes TEXT,
        created_at TEXT,
        is_synced INTEGER DEFAULT 0
      )
      ''');

        // PAYMENTS (YANGI)
        await db.execute('''
      CREATE TABLE IF NOT EXISTS payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT,
        server_id TEXT,
        payment_method TEXT,
        payment_amount REAL,
        change_amount REAL,
        notes TEXT,
        mixed_payment TEXT,
        is_synced INTEGER DEFAULT 0,
        created_at TEXT
      )
      ''');
        await db.execute('''
  CREATE TABLE IF NOT EXISTS settings(
    key TEXT PRIMARY KEY,
    value TEXT
  )
''');

      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 12) {
          await db.execute('ALTER TABLE foods ADD COLUMN category_name TEXT');
          await db.execute('ALTER TABLE foods ADD COLUMN description TEXT');
          await db.execute('ALTER TABLE foods ADD COLUMN image TEXT');
        }
        if (oldVersion < 13) {
          await db.execute('ALTER TABLE orders ADD COLUMN payment_method TEXT');
          await db.execute(
            'ALTER TABLE orders ADD COLUMN payment_amount REAL DEFAULT 0',
          );
          await db.execute('ALTER TABLE orders ADD COLUMN updated_at TEXT');
        }
        if (oldVersion < 14) {
          await db.execute(
            'ALTER TABLE orders ADD COLUMN is_synced_close INTEGER DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE orders ADD COLUMN is_synced_payment INTEGER DEFAULT 0',
          );
          await db.execute('ALTER TABLE orders ADD COLUMN closed_at TEXT');
        }
        if (oldVersion < 16) {
          // Qo‘shimcha xavfsizlik uchun qayta tekshirish
          try {
            await db.execute(
              'ALTER TABLE orders ADD COLUMN is_synced_close INTEGER DEFAULT 0',
            );
          } catch (e) {
            debugPrint('⚠️ is_synced_close ustuni allaqachon mavjud: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE orders ADD COLUMN is_synced_payment INTEGER DEFAULT 0',
            );
          } catch (e) {
            debugPrint('⚠️ is_synced_payment ustuni allaqachon mavjud: $e');
          }
          try {
            await db.execute('ALTER TABLE orders ADD COLUMN closed_at TEXT');
          } catch (e) {
            debugPrint('⚠️ closed_at ustuni allaqachon mavjud: $e');
          }
        }
        if (oldVersion < 17) {
          try {
            await db.execute(
              'ALTER TABLE orders ADD COLUMN service_amount REAL DEFAULT 0',
            );
          } catch (e) {
            debugPrint('⚠️ service_amount ustuni allaqachon mavjud: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE orders ADD COLUMN final_total REAL DEFAULT 0',
            );
          } catch (e) {
            debugPrint('⚠️ final_total ustuni allaqachon mavjud: $e');
          }
        }
        if (oldVersion < 18) {
          // Eski bazalarda payments jadvalini yaratamiz
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS payments(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                order_id TEXT,
                server_id TEXT,
                payment_method TEXT,
                payment_amount REAL,
                change_amount REAL,
                notes TEXT,
                mixed_payment TEXT,
                is_synced INTEGER DEFAULT 0,
                created_at TEXT
              )
            ''');
          } catch (e) {
            debugPrint('⚠️ payments jadvali yaratishda ogohlantirish: $e');
          }
        }
        if (oldVersion < 19) {
          try {
            await db.execute("ALTER TABLE orders ADD COLUMN table_name TEXT");
          } catch (e) {
            debugPrint("⚠️ table_name allaqachon mavjud: $e");
          }
        }
      },
      onOpen: (db) async {
        // Sxema tekshiruv (ixtiyoriy)
        await db.rawQuery('PRAGMA table_info(orders);');
        // AUTOINCREMENT jadvallar bo‘sh bo‘lsa, id 1-dan ketishi uchun reseed
        await reseedAutoincrementIfEmpty(db);
      },
    );

    return _database!;
  }

  // 🔹 Xizmat haqi olish
  static Future<double> getServiceFee() async {
    final db = await database;
    final result = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['service_fee'],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return double.tryParse(result.first['value'].toString()) ?? 0.0;
    }
    return 0.0; // default
  }

  // 🔹 Xizmat haqini yangilash
  static Future<void> setServiceFee(double feePercent) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': 'service_fee', 'value': feePercent.toString()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
  // Ochiq zakazlarni olish
  static Future<List<Map<String, dynamic>>> getOpenOrders() async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where: "(status IS NULL) OR (status NOT IN ('closed','paid'))",
      orderBy: 'created_at DESC',
    );

    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final items = await db.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [order['id']],
      );
      result.add({...order, 'items': items});
    }
    debugPrint('📦 Ochiq zakazlar soni: ${result.length}');
    return result;
  }

  static Future<List<Map<String, dynamic>>> getClosedOrders() async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where: 'status = ?',
      whereArgs: ['closed'],
      orderBy: 'created_at DESC',
    );

    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final items = await db.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [order['id']],
      );

      // ✅ Stol nomini aniqlash
      String? tableName = (order['table_name']?.toString() ?? '').trim();

      if (tableName.isEmpty) {
        final tableId = order['table_id']?.toString();
        if (tableId != null && tableId.isNotEmpty) {
          final tblRows = await db.query(
            'tables',
            where: 'id = ?',
            whereArgs: [tableId],
            limit: 1,
          );
          if (tblRows.isNotEmpty) {
            final t = tblRows.first;
            tableName = (t['display_name']?.toString() ?? '').trim();
            if (tableName.isEmpty) {
              tableName = (t['name']?.toString() ?? '').trim();
            }
            if (tableName.isEmpty) {
              tableName = (t['number']?.toString() ?? '').trim();
            }
          }
        }
        // fallback agar hammasi bo‘sh bo‘lsa
        if (tableName == null || tableName.isEmpty) {
          tableName = order['table_id']?.toString() ?? 'N/A';
        }
      }

      result.add({
        ...order,
        'items': items,
        'table_name': tableName, // ✅ endi UI uchun stol nomi mavjud
      });
    }

    debugPrint('📦 Yopilgan zakazlar soni: ${result.length}');
    return result;
  }

  static Future<void> addItemToOrderLocal({
    required String orderId,
    required String foodId,
    required num quantity,
    required num price,
    required String name,
    required String categoryName,
  }) async {
    final db = await database;

    // Mavjud orderni tekshirish
    final orderRows = await db.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
    );

    if (orderRows.isEmpty) {
      print("❌ Order topilmadi: $orderId");
      return;
    }

    // Mavjud item borligini tekshirish (bir xil foodId bo‘yicha)
    final existingItem = await db.query(
      'order_items',
      where: 'order_id = ? AND food_id = ?',
      whereArgs: [orderId, foodId],
    );

    if (existingItem.isNotEmpty) {
      // Mavjud bo‘lsa, quantity ni oshiramiz
      final currentQuantity = (existingItem.first['quantity'] as num?) ?? 0;
      final newQuantity = currentQuantity + quantity;

      await db.update(
        'order_items',
        {'quantity': newQuantity, 'is_synced': 0},
        where: 'order_id = ? AND food_id = ?',
        whereArgs: [orderId, foodId],
      );
    } else {
      await db.insert('order_items', {
        'order_id': orderId,
        'food_id': foodId,
        'name': name,
        'quantity': quantity,
        'price': price,
        'category_name': categoryName,
        'is_synced': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      print("✅ Yangi item qo‘shildi: foodId=$foodId, qty=$quantity");
    }

    // Total narxni qayta hisoblash
    final items = await db.query(
      'order_items',
      where: 'order_id = ?',
      whereArgs: [orderId],
    );

    final num newTotal = items.fold<num>(
      0,
      (sum, item) => sum + ((item['quantity'] as num) * (item['price'] as num)),
    );

    // Orders jadvalida total_price ni yangilash
    await db.update(
      'orders',
      {
        'total_price': newTotal,
        'is_synced': 0, // Sync qilinmagan deb belgilash
      },
      where: 'id = ?',
      whereArgs: [orderId],
    );
  }

  // Subkategoriyalarni olish
  static Future<List<Map<String, dynamic>>> getSubcategories() async {
    final db = await database;
    return db.query('subcategories', orderBy: 'title ASC');
  }

  // Yopilgan, lekin serverga sinxronlashtirilmagan zakazlarni olish
  static Future<List<Map<String, dynamic>>> getUnsyncedClosedOrders() async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where:
          "status = 'closed' AND (is_synced_close = 0 OR is_synced_close IS NULL)",
      orderBy: 'datetime(closed_at) ASC',
    );
    debugPrint(
      '📦 Sinxronlashtirilmagan yopilgan zakazlar soni: ${orders.length}',
    );
    return orders;
  }

  static Future<List<Map<String, dynamic>>> getUnsyncedPaidOrders() async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where:
          "status = 'paid' AND (is_synced_payment = 0 OR is_synced_payment IS NULL)",
      orderBy: 'datetime(updated_at) ASC',
    );
    return orders;
  }

  // Yopish sinxronlashtirildi deb belgilash
  static Future<void> markOrderCloseSynced(String orderId) async {
    final db = await database;
    await db.update(
      'orders',
      {'is_synced_close': 1},
      where: 'id = ?',
      whereArgs: [orderId],
    );
    debugPrint('✅ Zakaz $orderId yopilishi sinxronlashtirildi');
  }

  // To‘lov sinxronlashtirildi deb belgilash
  static Future<void> markOrderPaymentSynced(String orderId) async {
    final db = await database;
    await db.update(
      'orders',
      {'is_synced_payment': 1},
      where: 'id = ?',
      whereArgs: [orderId],
    );
    debugPrint('✅ Zakaz $orderId to‘lovi sinxronlashtirildi');
  }

  // Zakazni localda yopish
  static Future<void> closeOrderLocal(String orderId) async {
    final db = await database;
    await db.update(
      'orders',
      {
        'status': 'closed',
        'closed_at': DateTime.now().toIso8601String(),
        'is_synced': 0,
        'is_synced_close': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [orderId],
    );
  }

  // To‘lovni localda yozish
  static Future<bool> markOrderPaidLocal({
    required String orderId,
    required String paymentMethod,
    required double paymentAmount,
  }) async {
    try {
      final db = await database;
      await db.update(
        'orders',
        {
          'status': 'paid',
          'payment_method': paymentMethod,
          'payment_amount': paymentAmount,
          'is_synced': 0,
          'is_synced_payment': 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );
      debugPrint(
        '💰 To‘lov localda yozildi: $orderId, $paymentMethod, $paymentAmount',
      );
      return true;
    } catch (e, st) {
      debugPrint('❌ markOrderPaidLocal xato: $e\n$st');
      return false;
    }
  }

  // To‘lovni localda qayta ishlash
  static Future<bool> processPaymentLocal(
    PendingOrder order,
    String paymentMethod,
    double paymentAmount,
  ) async {
    try {
      final db = await database;
      await db.update(
        'orders',
        {
          'status': 'paid',
          'payment_method': paymentMethod,
          'payment_amount': paymentAmount,
          'is_synced': 0,
          'is_synced_payment': 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [order.id],
      );
      debugPrint(
        '💰 To‘lov localda yozildi: ${order.id}, $paymentMethod, $paymentAmount',
      );
      return true;
    } catch (e, st) {
      debugPrint('❌ processPaymentLocal xato: $e\n$st');
      return false;
    }
  }

  // Zakazni server ID bilan yangilash
  static Future<void> updateOrderServerId(
    String localId,
    String serverId,
  ) async {
    final db = await database;
    final result = await db.update(
      'orders',
      {'server_id': serverId, 'is_synced': 1},
      where: 'id = ?',
      whereArgs: [localId],
    );
    if (result == 0) {
      debugPrint(
        '❌ Local DB: Order $localId uchun server_id yangilanmadi, order topilmadi',
      );
    } else {
      debugPrint(
        '🔄 Local DB: Order $localId uchun server_id yangilandi → $serverId',
      );
    }
  }

  // Zakazni qo‘shish (LOCAL ID majburan 1,2,3… bo‘ladi)
  static Future<void> insertOrder(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items,
  ) async {
    final db = await database;
    final batch = db.batch();

    // ✅ id bo‘lmasa 1-dan boshlab ketadigan navbatdagi id ni qo‘yamiz
    final localId = await _ensureLocalOrderId(order);

    final orderData = Map<String, dynamic>.from(order);
    orderData['id'] = localId;
    orderData['is_synced'] = order['is_synced'] ?? 0;
    orderData['status'] = order['status'] ?? 'pending';

    batch.insert(
      'orders',
      orderData,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    for (final item in items) {
      final itemData = Map<String, dynamic>.from(item);
      itemData['order_id'] =
          localId; // ✅ itemlar ham aynan shu localId ga yoziladi
      batch.insert(
        'order_items',
        itemData,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
    debugPrint(
      '✅ Local DB: Zakaz va ${items.length} ta mahsulot saqlandi (order_id: $localId)',
    );
  }

  // Keyingi order raqami (jadval bo‘sh bo‘lsa 1)
  static Future<String> getNextOrderNumber() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT IFNULL(MAX(CAST(id AS INTEGER)), 0) + 1 AS next_id FROM orders',
    );
    return result.first['next_id'].toString();
  }

  // Zakaz elementlarini qo‘shish
  static Future<void> insertOrderItems(
    String orderId,
    List<Map<String, dynamic>> items,
  ) async {
    final db = await database;
    for (final item in items) {
      await db.insert('order_items', {
        'order_id': orderId,
        'food_id': item['food_id'],
        'name': item['name'],
        'quantity': item['quantity'],
        'price': item['price'],
        'category_name': item['category_name'],
        'is_synced': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  // Zakaz elementlarini sinxronlashtirilgan deb belgilash
  static Future<void> markOrderItemsAsSynced(String orderId) async {
    final db = await database;
    await db.update(
      'order_items',
      {'is_synced': 1},
      where: 'order_id = ?',
      whereArgs: [orderId],
    );
  }

  // Sinxronlashtirilmagan zakazlarni olish
  static Future<List<Map<String, dynamic>>> getUnsyncedOrders() async {
    final db = await database;
    final res = await db.query(
      'orders',
      where: 'is_synced = 0 OR server_id IS NULL OR server_id = \'\'',
    );
    return res;
  }

  // Sinxronlashtirilmagan order_items ni olish
  static Future<List<Map<String, dynamic>>> getUnsyncedItems() async {
    final db = await database;
    final items = await db.query('order_items', where: 'is_synced = 0');
    debugPrint('📦 Sinxronlashtirilmagan order_items soni: ${items.length}');
    return items;
  }

  static Future<List<Map<String, dynamic>>> getOrdersByTable(
    String tableId,
  ) async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where: 'table_id = ? AND status = ?',
      whereArgs: [tableId, 'pending'],
      orderBy: 'created_at ASC',
    );

    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final items = await db.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [order['id']],
      );
      result.add({...order, 'items': items});
    }
    return result;
  }

  // Zakazni sinxronlashtirilgan deb belgilash
  static Future<void> markOrderAsSynced(String orderId) async {
    final db = await database;
    await db.update(
      'orders',
      {'is_synced': 1},
      where: 'id = ?',
      whereArgs: [orderId],
    );
    debugPrint('✅ Zakaz $orderId sinxronlashtirildi');
  }

  // =========================
  //  🪑 Stol holatlari
  // =========================

  static Future<Map<String, dynamic>> getTableStatus(
    String tableId,
    String currentUserId,
  ) async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where: 'table_id = ? AND status = ?',
      whereArgs: [tableId, 'pending'],
    );

    if (orders.isEmpty) {
      return {'isOccupied': false, 'isOwnTable': false, 'ownerId': null};
    }

    final ownerId = orders.first['user_id']?.toString() ?? '';
    return {
      'isOccupied': true,
      'isOwnTable': ownerId == currentUserId,
      'ownerId': ownerId,
    };
  }

  static Future<Map<String, Map<String, String>>> getPendingStateByTables(
    List<String> tableIds,
  ) async {
    final db = await database;
    final placeholders = List.filled(tableIds.length, '?').join(',');
    final rows = await db.rawQuery('''
    SELECT table_id, MIN(user_id) as user_id, COUNT(*) as cnt
    FROM orders
    WHERE status = 'pending' AND table_id IN ($placeholders)
    GROUP BY table_id
    ''', tableIds);
    final occupied = <String, String>{};
    final owners = <String, String>{};
    for (final r in rows) {
      final tid = r['table_id']?.toString() ?? '';
      final cnt = int.tryParse((r['cnt'] ?? '0').toString()) ?? 0;
      if (tid.isNotEmpty && cnt > 0) {
        occupied[tid] = 'true';
        owners[tid] = (r['user_id'] ?? '').toString();
      }
    }
    return {'occupied': occupied, 'owners': owners};
  }

  // Zakazni boshqa stolga ko‘chirish
  static Future<void> moveOrderLocal(String orderId, String newTableId) async {
    final db = await database;
    await db.update(
      'orders',
      {'table_id': newTableId, 'is_synced': 0},
      where: 'id = ?',
      whereArgs: [orderId],
    );
    debugPrint(
      '✅ Local DB: Zakaz $orderId yangi stolga ko‘chirildi ($newTableId)',
    );
  }

  static Future<void> cancelOrderItemLocal({
    required String orderId,
    required String foodId,
    required int cancelQuantity,
    String? reason,
    String? notes,
  }) async {
    final db = await database;
    try {
      await db.transaction((txn) async {
        debugPrint(
          '🛑 cancelOrderItemLocal START: orderId=$orderId, foodId=$foodId, qty=$cancelQuantity',
        );

        // Orderni olish
        final orders = await txn.query(
          'orders',
          where: 'id = ?',
          whereArgs: [orderId.toString()],
          limit: 1,
        );
        if (orders.isEmpty) {
          debugPrint('❌ Order topilmadi (id=$orderId)');
          throw Exception('Order topilmadi (id=$orderId)');
        }
        final orderRow = orders.first;

        // order_items dan itemni olish
        final items = await txn.query(
          'order_items',
          where: 'order_id = ? AND food_id = ?',
          whereArgs: [orderId.toString(), foodId.toString()],
        );

        if (items.isEmpty) {
          debugPrint('❌ Mahsulot topilmadi (orderId=$orderId, foodId=$foodId)');
          throw Exception('Mahsulot topilmadi (food_id=$foodId)');
        }

        final item = items.first;
        final currQty =
            (item['quantity'] is num)
                ? item['quantity'] as num
                : num.tryParse(item['quantity'].toString()) ?? 0;
        final newQty = currQty - cancelQuantity;

        debugPrint(
          '📦 Oldingi qty=$currQty, Bekor qilinmoqda=$cancelQuantity, Yangi qty=$newQty',
        );

        if (newQty <= 0) {
          await txn.delete(
            'order_items',
            where: 'order_id = ? AND food_id = ?',
            whereArgs: [orderId.toString(), foodId.toString()],
          );
          debugPrint('🗑 order_items dan o‘chirildi (foodId=$foodId)');
        } else {
          await txn.update(
            'order_items',
            {'quantity': newQty, 'is_synced': 0},
            where: 'order_id = ? AND food_id = ?',
            whereArgs: [orderId.toString(), foodId.toString()],
          );
          debugPrint('🔄 order_items yangilandi: foodId=$foodId → qty=$newQty');
        }

        // Total price qayta hisoblash
        final allItems = await txn.query(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId.toString()],
        );

        num total = 0;
        for (final x in allItems) {
          final q =
              (x['quantity'] is num)
                  ? x['quantity'] as num
                  : num.tryParse(x['quantity'].toString()) ?? 0;
          final p =
              (x['price'] is num)
                  ? x['price'] as num
                  : num.tryParse((x['price'] ?? '0').toString()) ?? 0;
          total += q * p;
        }

        await txn.update(
          'orders',
          {'total_price': total, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [orderId.toString()],
        );
        debugPrint(
          '💰 Order total_price yangilandi: $total (orderId=$orderId)',
        );

        // Queue ga yozib qo‘yish
        await txn.insert('order_cancel_queue', {
          'order_local_id': orderId,
          'order_server_id': orderRow['server_id'],
          'food_id': foodId.toString(),
          'cancel_quantity': cancelQuantity,
          'reason': reason ?? '',
          'notes': notes ?? '',
          'created_at': DateTime.now().toIso8601String(),
          'is_synced': 0,
        });
        debugPrint(
          '📥 Cancel queue ga qo‘shildi (foodId=$foodId, qty=$cancelQuantity)',
        );
      });
      debugPrint(
        '✅ cancelOrderItemLocal SUCCESS: orderId=$orderId, foodId=$foodId',
      );
    } catch (e, stack) {
      debugPrint('❌ cancelOrderItemLocal ERROR: $e\n🔍 Stack: $stack');
      rethrow;
    }
  }

  // Queue dagi sinxronlashtirilmagan yozuvlarni olish
  static Future<List<Map<String, dynamic>>> getUnsyncedCancelLogs() async {
    final db = await database;
    final logs = await db.query(
      'order_cancel_queue',
      where: 'is_synced = 0',
      orderBy: 'id ASC',
    );
    debugPrint(
      '📦 Sinxronlashtirilmagan bekor qilish yozuvlari soni: ${logs.length}',
    );
    return logs;
  }

  // Queue yozuvini sinxronlashtirilgan deb belgilash
  static Future<void> markCancelLogSynced(int id) async {
    final db = await database;
    await db.update(
      'order_cancel_queue',
      {'is_synced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    debugPrint('✅ Cancel log $id sinxronlashtirildi');
  }

  // =========================
  //  ⬇️ JSON dan upsert
  // =========================

  static Future<void> upsertOrderFromPendingJson(Map<String, dynamic> o) async {
    final db = await database;
    await db.insert('orders', {
      'id': (o['id'] ?? o['_id'])?.toString(),
      'server_id': (o['server_id'] ?? o['_id'])?.toString(),
      'table_id': o['table_id']?.toString(),
      'user_id': o['user_id']?.toString(),
      'waiter_name':
          o['waiterName']?.toString() ?? o['waiter_name']?.toString(),
      'total_price': (o['totalPrice'] ?? o['finalTotal'] ?? 0) * 1.0,
      'status': (o['status'] ?? 'pending').toString(),
      'created_at':
          o['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
      'formatted_order_number':
          o['formattedOrderNumber']?.toString() ??
          o['formatted_order_number']?.toString(),
      'is_synced': 0,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    final items = (o['items'] is List) ? (o['items'] as List) : const [];
    for (final it in items) {
      await insertOrUpdateOrderItem((o['id'] ?? o['_id']).toString(), {
        'food_id': it['food_id'] ?? it['_id'],
        'name': it['name'],
        'quantity': it['quantity'] ?? 0,
        'price': it['price'] ?? 0,
        'category_name': it['category_name'] ?? '',
      });
    }
  }

  static Future<void> insertOrUpdateOrderItem(
    String orderId,
    Map<String, dynamic> item,
  ) async {
    final db = await database;
    final orderKey = orderId.toString();
    final foodId = (item['food_id'] ?? item['id'] ?? '').toString();

    if (foodId.isEmpty) {
      debugPrint('⚠️ food_id bo‘sh: $item');
      return;
    }

    final qty =
        (item['quantity'] is num
            ? item['quantity']
            : num.tryParse(item['quantity']?.toString() ?? '0')) ??
        0;
    final price =
        (item['price'] is num
            ? item['price']
            : num.tryParse(item['price']?.toString() ?? '0')) ??
        0;

    try {
      await db.transaction((txn) async {
        final existing = await txn.query(
          'order_items',
          where: 'order_id = ? AND food_id = ?',
          whereArgs: [orderKey, foodId],
        );
        if (existing.isNotEmpty) {
          final newQty = ((existing.first['quantity'] as num?) ?? 0) + qty;
          await txn.update(
            'order_items',
            {
              'quantity': newQty,
              'price': price,
              'name': item['name'] ?? '',
              'category_name': item['category_name'] ?? '',
              'is_synced': 0,
            },
            where: 'order_id = ? AND food_id = ?',
            whereArgs: [orderKey, foodId],
          );
          debugPrint('🔄 Yangilandi: ${item['name']} x$newQty');
        } else {
          await txn.insert('order_items', {
            'order_id': orderKey,
            'food_id': foodId,
            'name': item['name'] ?? '',
            'quantity': qty,
            'price': price,
            'category_name': item['category_name'] ?? '',
            'is_synced': 0,
          });
          debugPrint('➕ Qo‘shildi: ${item['name']} x$qty');
        }

        final totalRows = await txn.rawQuery(
          'SELECT SUM(quantity * price) AS total FROM order_items WHERE order_id = ?',
          [orderKey],
        );
        final total = (totalRows.first['total'] as num?) ?? 0;

        await txn.update(
          'orders',
          {'total_price': total, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [orderKey],
        );
        debugPrint('💰 Order $orderKey: total=$total');
      });
    } catch (e, stack) {
      debugPrint('❌ Xatolik: $e\n🔍 Stack: $stack');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getPendingOrders() async {
    final db = await database;
    final orders = await db.query(
      'orders',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at DESC',
    );

    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final items = await db.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [order['id']],
      );

      // ✅ Stol nomini topish
      String? tableName = (order['table_name']?.toString() ?? '').trim();

      if (tableName.isEmpty) {
        final tableId = order['table_id']?.toString();
        if (tableId != null && tableId.isNotEmpty) {
          final tblRows = await db.query(
            'tables',
            where: 'id = ?',
            whereArgs: [tableId],
            limit: 1,
          );
          if (tblRows.isNotEmpty) {
            final t = tblRows.first;
            tableName = (t['display_name']?.toString() ?? '').trim();
            if (tableName.isEmpty)
              tableName = (t['name']?.toString() ?? '').trim();
            if (tableName.isEmpty)
              tableName = (t['number']?.toString() ?? '').trim();
          }
        }
        if (tableName == null || tableName.isEmpty) {
          tableName = order['table_id']?.toString() ?? 'N/A';
        }
      }

      result.add({
        ...order,
        'items': items,
        'table_name': tableName, // 🔑 local + server uchun umumiy maydon
      });
    }

    debugPrint('📦 Ochiq zakazlar soni: ${result.length}');
    return result;
  }

  static Future<Map<String, dynamic>?> getOrderById(String orderId) async {
    final db = await database;
    final rows = await db.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> clearUsers() async {
    final db = await database;
    await db.delete('users');
  }

  static Future<void> insertUsers(List<User> users) async {
    final db = await database;
    final batch = db.batch();
    for (var user in users) {
      batch.insert(
        'users',
        user.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<List<User>> getUsers() async {
    final db = await database;
    final maps = await db.query('users');
    return maps.map((e) => User.fromMap(e)).toList();
  }

  static Future<User?> getUserByCode(String userCode) async {
    final db = await database;
    final maps = await db.query(
      'users',
      where: 'user_code = ?',
      whereArgs: [userCode],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return User.fromMap(maps.first);
    }
    return null;
  }

  static Future<int> updateUserWithPin(String id, String pin) async {
    final db = await database;
    return await db.update(
      'users',
      {'password': pin},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // =========================
  //  🍔 Mahsulotlar / Kategoriyalar / Stollar
  // =========================

  static Future<void> upsertFoods(List<Map<String, dynamic>> foods) async {
    final db = await database;
    final batch = db.batch();

    for (final f in foods) {
      batch.insert('foods', {
        '_id': f['_id']?.toString(),
        'name': f['name']?.toString() ?? '',
        'price':
            (f['price'] is num)
                ? f['price']
                : double.tryParse(f['price']?.toString() ?? '0'),
        'category_id':
            f['category'] is Map
                ? f['category']['_id']?.toString()
                : f['category_id']?.toString(),
        'category_name':
            f['category'] is Map
                ? f['category']['title']?.toString()
                : f['category_name']?.toString(),
        'subcategory': f['subcategory']?.toString() ?? '',
        'description': f['description']?.toString() ?? '',
        'image': f['image']?.toString() ?? '',
        'unit': f['unit']?.toString() ?? '',
        'department_id':
            f['department_id'] is Map
                ? f['department_id']['_id']?.toString()
                : f['department_id']?.toString(),
        'warehouse': f['warehouse']?.toString() ?? '',
        'soni': f['soni'] ?? 0,
        'expiration': f['expiration']?.toString(),
        'createdAt': f['createdAt']?.toString(),
        'updatedAt': f['updatedAt']?.toString(),
        '__v': f['__v'] ?? 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await batch.commit(noResult: true);
  }

  static Future<void> upsertCategories(List<Map<String, dynamic>> rows) async {
    final db = await database;
    final batch = db.batch();

    for (final r in rows) {
      try {
        final String id = (r['_id']?.toString() ?? r['id']?.toString() ?? '');
        final String title = r['title']?.toString() ?? '';
        final printer = r['printer_id'];
        final String printerId =
        (printer is Map)
            ? (printer['_id']?.toString() ?? '')
            : (r['printer_id']?.toString() ?? '');
        final String printerName =
        (printer is Map)
            ? (printer['name']?.toString() ?? '')
            : (r['printer_name']?.toString() ?? '');
        final String printerIp =
        (printer is Map)
            ? (printer['ip']?.toString() ?? '')
            : (r['printer_ip']?.toString() ?? '');
        String subcategoriesJson =
        r['subcategories'] is String
            ? r['subcategories']
            : jsonEncode(r['subcategories'] ?? []);

        batch.insert('categories', {
          'id': id, // '_id' ni 'id' ga aylantiramiz
          'title': title,
          'printer_id': printerId,
          'printer_name': printerName,
          'printer_ip': printerIp,
          'subcategories': subcategoriesJson,
          'createdAt': r['createdAt']?.toString(),
          'updatedAt': r['updatedAt']?.toString(),
          '__v': r['__v'] ?? 0,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } catch (e) {
        debugPrint('❌ upsertCategories row error: $e | row: $r');
      }
    }

    await batch.commit(noResult: true);
    final check = await db.query('categories');
    debugPrint('✅ upsertCategories commit: ${check.length} ta kategoriya bazada bor');
  }

  static Future<void> upsertTables(List<Map<String, dynamic>> tables) async {
    final db = await database;
    final batch = db.batch();
    for (final t in tables) {
      batch.insert('tables', t, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  static Future<List<Map<String, dynamic>>> getTables() async {
    final db = await database;
    return db.query('tables', orderBy: 'number ASC');
  }

  static Future<void> clearTables() async {
    final db = await database;
    await db.delete('tables');
  }

  static Future<List<Map<String, dynamic>>> getFoods() async {
    final db = await database;
    return db.query('foods');
  }

  static Future<void> clearFoods() async {
    final db = await database;
    await db.delete('foods');
  }

  static Future<List<Map<String, dynamic>>> getOrderItems(
    String orderId,
  ) async {
    final db = await database;
    return await db.query(
      'order_items',
      where: 'order_id = ?',
      whereArgs: [orderId],
    );
  }

  static Future<List<Map<String, Object?>>> getCategories() async {
    final db = await database;
    return db.query('categories', orderBy: 'title ASC');
  }

  static Future<void> clearCategories() async {
    final db = await database;
    await db.delete('categories');
  }

  // =========================
  //  💳 To‘lovlar (payments)
  // =========================

  Future<void> savePayment(Map<String, dynamic> paymentData) async {
    final db = await database;
    await db.insert('payments', {
      'order_id': paymentData['order_id'],
      'server_id': paymentData['server_id'], // Agar mavjud bo‘lsa
      'payment_method': paymentData['payment_method'],
      'payment_amount': paymentData['payment_amount'],
      'change_amount': paymentData['change_amount'],
      'notes': paymentData['notes'],
      'mixed_payment':
          paymentData['mixed_payment'], // JSON sifatida saqlanadi (string bo‘lsa ham ok)
      'is_synced': paymentData['is_synced'] ?? 0,
      'created_at': paymentData['created_at'],
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    debugPrint(
      '📥 To‘lov mahalliy bazaga saqlandi: ${paymentData['order_id']}',
    );
  }
}

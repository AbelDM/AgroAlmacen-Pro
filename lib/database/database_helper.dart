import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/app_user.dart';
import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../services/image_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import 'seed_data.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();

  DatabaseHelper._internal();

  /// Constructor para pruebas unitarias con base de datos aislada en memoria.
  DatabaseHelper.forTest({required this.customDatabaseFactory, this.customPath});

  DatabaseFactory? customDatabaseFactory;
  String? customPath;
  Database? _db;

  static const String _dbName = 'agro_almacen_pro.db';
  static const int _dbVersion = 10;

  static String _nowTimeHm() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }

  Future<Database> _initDatabase() async {
    final factory = customDatabaseFactory ?? databaseFactory;
    final dbPath = customPath ?? p.join(await factory.getDatabasesPath(), _dbName);
    return factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _createSchema(db);
          await _seedInitialData(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _migrateV1ToV2(db);
          }
          if (oldVersion < 3) {
            await _migrateV2ToV3(db);
          }
          if (oldVersion < 4) {
            await _migrateV3ToV4(db);
          }
          if (oldVersion < 5) {
            await _migrateV4ToV5(db);
          }
          if (oldVersion < 6) {
            await _migrateV5ToV6(db);
          }
          if (oldVersion < 7) {
            await _migrateV6ToV7(db);
          }
          if (oldVersion < 8) {
            await _migrateV7ToV8(db);
          }
          if (oldVersion < 9) {
            await _migrateV8ToV9(db);
          }
          if (oldVersion < 10) {
            await _migrateV9ToV10(db);
          }
        },
      ),
    );
  }

  Future<void> _migrateV9ToV10(Database db) async {
    await _createNotesAndEditLogTables(db);
    final cols = await db.rawQuery('PRAGMA table_info(movement_edit_logs)');
    final names = cols.map((c) => c['name'] as String).toSet();
    if (!names.contains('action_type')) {
      await db.execute(
        "ALTER TABLE movement_edit_logs ADD COLUMN action_type TEXT NOT NULL DEFAULT 'editado'",
      );
    }
    if (!names.contains('seen_by_manager')) {
      await db.execute(
        'ALTER TABLE movement_edit_logs ADD COLUMN seen_by_manager INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  Future<void> _migrateV8ToV9(Database db) async {
    await _createNotesAndEditLogTables(db);
    final cols = await db.rawQuery('PRAGMA table_info(warehouse_notes)');
    final names = cols.map((c) => c['name'] as String).toSet();
    if (!names.contains('created_by_user_id')) {
      await db.execute(
        'ALTER TABLE warehouse_notes ADD COLUMN created_by_user_id INTEGER',
      );
    }
    if (!names.contains('is_completed')) {
      await db.execute(
        'ALTER TABLE warehouse_notes ADD COLUMN is_completed INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!names.contains('completed_at')) {
      await db.execute(
        'ALTER TABLE warehouse_notes ADD COLUMN completed_at TEXT',
      );
    }
    if (!names.contains('completed_by')) {
      await db.execute(
        'ALTER TABLE warehouse_notes ADD COLUMN completed_by TEXT',
      );
    }
  }

  Future<void> _createNotesAndEditLogTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS warehouse_notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT,
        content TEXT NOT NULL,
        created_by_user_id INTEGER,
        created_by_user TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT,
        is_completed INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT,
        completed_by TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS movement_edit_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        movement_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        action_type TEXT NOT NULL DEFAULT 'editado',
        edited_by_user TEXT NOT NULL,
        edited_at TEXT NOT NULL,
        changes_summary TEXT NOT NULL,
        seen_by_manager INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _migrateV7ToV8(Database db) async {
    final partnerCols = await db.rawQuery('PRAGMA table_info(partners)');
    final partnerNames = partnerCols.map((c) => c['name'] as String).toSet();
    if (!partnerNames.contains('default_location')) {
      await db.execute('ALTER TABLE partners ADD COLUMN default_location TEXT');
    }

    // Relacionar automáticamente las ingenieras existentes con su cultivo y fundo habitual
    await db.execute('''
      UPDATE partners
      SET default_crop = 'Cebolla', default_location = 'Fundo Posada'
      WHERE LOWER(name) LIKE '%mariela%'
        AND (default_location IS NULL OR TRIM(default_location) = '')
    ''');
    await db.execute('''
      UPDATE partners
      SET default_crop = 'Almácigo', default_location = 'Fundo Cayma'
      WHERE (LOWER(name) LIKE '%noni%' OR LOWER(name) LIKE '%nony%')
        AND (default_location IS NULL OR TRIM(default_location) = '')
    ''');

    await _createNotesAndEditLogTables(db);
  }

  Future<void> _migrateV6ToV7(Database db) async {
    final prodCols = await db.rawQuery('PRAGMA table_info(products)');
    final prodNames = prodCols.map((c) => c['name'] as String).toSet();
    if (!prodNames.contains('extra_photo_paths')) {
      await db.execute('ALTER TABLE products ADD COLUMN extra_photo_paths TEXT');
    }

    final movCols = await db.rawQuery('PRAGMA table_info(movements)');
    final movNames = movCols.map((c) => c['name'] as String).toSet();
    if (!movNames.contains('movement_time')) {
      await db.execute('ALTER TABLE movements ADD COLUMN movement_time TEXT');
    }
    if (!movNames.contains('updated_at')) {
      await db.execute('ALTER TABLE movements ADD COLUMN updated_at TEXT');
    }
    if (!movNames.contains('updated_by_user')) {
      await db.execute('ALTER TABLE movements ADD COLUMN updated_by_user TEXT');
    }
  }

  Future<void> _migrateV5ToV6(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(movements)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('company_signed')) {
      await db.execute(
        'ALTER TABLE movements ADD COLUMN company_signed INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!colNames.contains('company_signed_at')) {
      await db.execute('ALTER TABLE movements ADD COLUMN company_signed_at TEXT');
    }
    if (!colNames.contains('company_signed_by')) {
      await db.execute('ALTER TABLE movements ADD COLUMN company_signed_by TEXT');
    }
    if (!colNames.contains('delivered_to_boss')) {
      await db.execute(
        'ALTER TABLE movements ADD COLUMN delivered_to_boss INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!colNames.contains('delivered_to_boss_at')) {
      await db.execute('ALTER TABLE movements ADD COLUMN delivered_to_boss_at TEXT');
    }
    if (!colNames.contains('delivered_to_boss_by')) {
      await db.execute('ALTER TABLE movements ADD COLUMN delivered_to_boss_by TEXT');
    }
  }

  Future<void> _migrateV4ToV5(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(movements)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('invoice_photo_path')) {
      await db.execute('ALTER TABLE movements ADD COLUMN invoice_photo_path TEXT');
    }
  }

  Future<void> _migrateV2ToV3(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(products)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('initial_stock_set')) {
      await db.execute(
        'ALTER TABLE products ADD COLUMN initial_stock_set INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!colNames.contains('initial_stock_qty')) {
      await db.execute('ALTER TABLE products ADD COLUMN initial_stock_qty REAL');
    }
    if (!colNames.contains('initial_stock_at')) {
      await db.execute('ALTER TABLE products ADD COLUMN initial_stock_at TEXT');
    }
    if (!colNames.contains('initial_stock_by')) {
      await db.execute('ALTER TABLE products ADD COLUMN initial_stock_by TEXT');
    }
  }

  Future<void> _createSettingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  Future<void> _migrateV3ToV4(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(movements)');
    final colNames = cols.map((c) => c['name'] as String).toSet();

    if (!colNames.contains('document_photo_path')) {
      await db.execute('ALTER TABLE movements ADD COLUMN document_photo_path TEXT');
    }
    if (!colNames.contains('document_type')) {
      await db.execute('ALTER TABLE movements ADD COLUMN document_type TEXT');
    }
    if (!colNames.contains('dispatch_status')) {
      await db.execute(
        "ALTER TABLE movements ADD COLUMN dispatch_status TEXT NOT NULL DEFAULT 'despachado'",
      );
    }
    if (!colNames.contains('dispatched_at')) {
      await db.execute('ALTER TABLE movements ADD COLUMN dispatched_at TEXT');
    }
    if (!colNames.contains('dispatched_by')) {
      await db.execute('ALTER TABLE movements ADD COLUMN dispatched_by TEXT');
    }
    if (!colNames.contains('is_signed')) {
      await db.execute(
        'ALTER TABLE movements ADD COLUMN is_signed INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!colNames.contains('signed_at')) {
      await db.execute('ALTER TABLE movements ADD COLUMN signed_at TEXT');
    }
    if (!colNames.contains('signed_by')) {
      await db.execute('ALTER TABLE movements ADD COLUMN signed_by TEXT');
    }

    // Marcar salidas existentes con deudas activas como 'con_deuda'
    await db.execute('''
      UPDATE movements
      SET dispatch_status = 'con_deuda'
      WHERE movement_type = 'salida'
        AND debt_id IN (SELECT id FROM debts WHERE status != 'saldado')
    ''');

    await _createSettingsTable(db);
  }

  Future<void> _createUsersAndSessionTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        full_name TEXT NOT NULL,
        role TEXT NOT NULL,
        pin_hash TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_by TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_session (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        user_id INTEGER,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE SET NULL
      )
    ''');
  }

  Future<void> _migrateV1ToV2(Database db) async {
    await _createUsersAndSessionTables(db);
    // Agregar columna de auditoría a movements si no existe
    final cols = await db.rawQuery('PRAGMA table_info(movements)');
    final hasCreatedBy = cols.any((c) => c['name'] == 'created_by_user');
    if (!hasCreatedBy) {
      await db.execute('ALTER TABLE movements ADD COLUMN created_by_user TEXT');
    }

    final existingUsers = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM users'),
        ) ??
        0;
    if (existingUsers == 0) {
      final now = DateTime.now().toIso8601String();
      final batch = db.batch();
      for (final user in SeedData.initialUsers(now)) {
        batch.insert('users', user.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    }
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        presentation TEXT NOT NULL,
        unit_weight REAL NOT NULL,
        presentation_unit TEXT NOT NULL,
        base_unit TEXT NOT NULL,
        photo_path TEXT,
        extra_photo_paths TEXT,
        min_stock REAL NOT NULL DEFAULT 0,
        current_stock REAL NOT NULL DEFAULT 0,
        initial_stock_set INTEGER NOT NULL DEFAULT 0,
        initial_stock_qty REAL,
        initial_stock_at TEXT,
        initial_stock_by TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        movement_time TEXT,
        voucher_number TEXT NOT NULL,
        partner_name TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        entry_packages REAL,
        entry_base_qty REAL NOT NULL DEFAULT 0,
        exit_input_qty REAL,
        exit_input_unit TEXT,
        exit_base_qty REAL NOT NULL DEFAULT 0,
        requested_base_qty REAL,
        balance_after REAL NOT NULL DEFAULT 0,
        crop_name TEXT NOT NULL,
        origin_destination TEXT NOT NULL,
        notes TEXT,
        debt_id INTEGER,
        created_by_user TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT,
        updated_by_user TEXT,
        document_photo_path TEXT,
        invoice_photo_path TEXT,
        document_type TEXT,
        dispatch_status TEXT NOT NULL DEFAULT 'despachado',
        dispatched_at TEXT,
        dispatched_by TEXT,
        is_signed INTEGER NOT NULL DEFAULT 0,
        signed_at TEXT,
        signed_by TEXT,
        company_signed INTEGER NOT NULL DEFAULT 0,
        company_signed_at TEXT,
        company_signed_by TEXT,
        delivered_to_boss INTEGER NOT NULL DEFAULT 0,
        delivered_to_boss_at TEXT,
        delivered_to_boss_by TEXT,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE debts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        source_movement_id INTEGER,
        date TEXT NOT NULL,
        voucher_number TEXT NOT NULL,
        requester_name TEXT NOT NULL,
        crop_name TEXT NOT NULL,
        destination_name TEXT NOT NULL,
        original_qty REAL NOT NULL,
        remaining_qty REAL NOT NULL,
        base_unit TEXT NOT NULL,
        status TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT,
        FOREIGN KEY (source_movement_id) REFERENCES movements(id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE partners (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        role TEXT NOT NULL DEFAULT 'Solicitante',
        default_crop TEXT,
        default_location TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE crops (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE locations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE
      )
    ''');

    await _createUsersAndSessionTables(db);
    await _createSettingsTable(db);
    await _createNotesAndEditLogTables(db);

    await db.execute('CREATE INDEX idx_movements_product_date ON movements(product_id, date, id)');
    await db.execute('CREATE INDEX idx_movements_date ON movements(date)');
    await db.execute('CREATE INDEX idx_debts_product_status ON debts(product_id, status)');
    await db.execute('CREATE INDEX idx_edit_logs_movement ON movement_edit_logs(movement_id, edited_at)');
  }

  Future<void> _seedInitialData(Database db) async {
    final now = DateTime.now().toIso8601String();
    final batch = db.batch();

    for (final user in SeedData.initialUsers(now)) {
      batch.insert('users', user.toMap());
    }
    for (final product in SeedData.initialProducts(now)) {
      batch.insert('products', product.toMap());
    }
    for (final partner in SeedData.initialPartners) {
      batch.insert('partners', partner.toMap());
    }
    for (final crop in SeedData.initialCrops) {
      batch.insert('crops', crop.toMap());
    }
    for (final loc in SeedData.initialLocations) {
      batch.insert('locations', loc.toMap());
    }

    await batch.commit(noResult: true);
  }

  // ===========================================================================
  // PRODUCTOS
  // ===========================================================================

  Future<List<Product>> getProducts({
    String? searchQuery,
    String? category,
    bool onlyLowStock = false,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];

    if (category != null && category.isNotEmpty && category != 'Todos') {
      whereParts.add('p.category = ?');
      args.add(category);
    }
    if (onlyLowStock) {
      whereParts.add('p.min_stock > 0 AND p.current_stock <= p.min_stock');
    }

    final whereClause =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';

    final rows = await db.rawQuery('''
      SELECT p.*,
             COALESCE((
               SELECT SUM(d.remaining_qty)
               FROM debts d
               WHERE d.product_id = p.id AND d.status != 'saldado'
             ), 0) AS active_debt_qty
      FROM products p
      $whereClause
      ORDER BY p.category ASC, p.name COLLATE NOCASE ASC
    ''', args);

    final products = rows.map(Product.fromMap).toList();
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      return products
          .where((prod) =>
              Formatters.matchesQuery(prod.name, searchQuery) ||
              Formatters.matchesQuery(prod.category, searchQuery) ||
              Formatters.matchesQuery(prod.presentation, searchQuery))
          .toList();
    }
    return products;
  }

  Future<Product?> getProductById(int id) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT p.*,
             COALESCE((
               SELECT SUM(d.remaining_qty)
               FROM debts d
               WHERE d.product_id = p.id AND d.status != 'saldado'
             ), 0) AS active_debt_qty
      FROM products p
      WHERE p.id = ?
      LIMIT 1
    ''', [id]);
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  Future<int> insertProduct(Product product) async {
    final db = await database;
    return db.insert('products', product.toMap());
  }

  Future<int> updateProduct(Product product) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final updated = product.copyWith(updatedAt: now);
    return db.update(
      'products',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [product.id],
    );
  }

  Future<bool> canDeleteProduct(int productId) async {
    final db = await database;
    final movCount = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM movements WHERE product_id = ?',
          [productId],
        )) ??
        0;
    final debtCount = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM debts WHERE product_id = ?',
          [productId],
        )) ??
        0;
    return movCount == 0 && debtCount == 0;
  }

  Future<void> deleteProduct(int productId) async {
    final db = await database;
    await db.delete('products', where: 'id = ?', whereArgs: [productId]);
  }

  // ===========================================================================
  // MOVIMIENTOS (KARDEX) + STOCK INICIAL ÚNICO + LÓGICA DE DEUDAS
  // ===========================================================================

  /// Registra el STOCK INICIAL de un producto por ÚNICA VEZ indicando su peso o volumen total.
  /// Permitido únicamente para Jefe de Almacén y Super Admin.
  /// El sistema calcula automáticamente cuántos sacos/bidones completos y sobrantes quedan.
  Future<MovementResult> setInitialStock({
    required AppUser actor,
    required int productId,
    required double inputQuantity,
    required String inputUnit,
    required String date,
    String? notes,
  }) async {
    if (!actor.role.canSetInitialStock) {
      throw StateError(
        'Su rol (${actor.role.label}) no tiene permiso para registrar el stock inicial.',
      );
    }
    if (inputQuantity < 0) {
      throw ArgumentError('El peso/volumen inicial no puede ser negativo.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();

    return db.transaction((txn) async {
      final prodRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw StateError('Producto no encontrado.');
      }
      final product = Product.fromMap(prodRows.first);

      if (product.initialStockSet) {
        throw StateError(
          'El stock inicial de "${product.name}" ya fue registrado anteriormente. Solo puede ingresarse una única vez.',
        );
      }

      final baseQty = inputQuantity == 0
          ? 0.0
          : UnitConverter.toBaseUnit(
              inputQuantity: inputQuantity,
              inputUnit: inputUnit,
              productBaseUnit: product.baseUnit,
            );

      final breakdown = Formatters.packagesBreakdown(
        totalBaseQty: baseQty,
        unitWeightInBase: product.unitWeightInBase,
        presentation: product.presentation,
        baseUnit: product.baseUnit,
      );
      final autoNote =
          'Stock inicial por peso total (${Formatters.qtyWithUnit(baseQty, product.baseUnit)} = $breakdown)';
      final finalNotes = (notes != null && notes.trim().isNotEmpty)
          ? '${notes.trim()} | $autoNote'
          : autoNote;

      final actorLabel = '${actor.fullName} (${actor.role.label})';

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'date': date,
        'movement_time': _nowTimeHm(),
        'voucher_number': 'STOCK-INI',
        'partner_name': actor.fullName,
        'movement_type': 'stock_inicial',
        'entry_packages': null,
        'entry_base_qty': baseQty,
        'exit_input_qty': null,
        'exit_input_unit': null,
        'exit_base_qty': 0,
        'requested_base_qty': null,
        'balance_after': UnitConverter.roundQty(product.currentStock + baseQty),
        'crop_name': 'Inventario Inicial',
        'origin_destination': 'Almacén Central',
        'notes': finalNotes,
        'debt_id': null,
        'created_by_user': actorLabel,
        'created_at': now,
      });

      await txn.update(
        'products',
        {
          'initial_stock_set': 1,
          'initial_stock_qty': baseQty,
          'initial_stock_at': now,
          'initial_stock_by': actorLabel,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [productId],
      );

      await _recalculateProductKardex(txn, productId, now);
      final savedMov = await _getMovementByIdTxn(txn, movId);

      return MovementResult(movement: savedMov);
    });
  }

  /// Registra un INGRESO en unidades de presentación (sacos, bolsas, cajas, bidones).
  /// Convierte automáticamente a la unidad base (kg o L) y actualiza el saldo.
  /// Permite adjuntar foto de Guía de Remisión, foto de Factura o ambas.
  Future<MovementResult> recordEntry({
    required int productId,
    required String date,
    String? movementTime,
    required String voucherNumber,
    required String partnerName,
    required double packagesCount,
    required String cropName,
    required String originDestination,
    String? notes,
    String? createdByUser,
    String? documentPhotoPath,
    String? invoicePhotoPath,
    String? documentType,
    bool isSigned = false,
    bool companySigned = false,
    bool deliveredToBoss = false,
  }) async {
    if (packagesCount <= 0) {
      throw ArgumentError('La cantidad de ingreso debe ser mayor a cero.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();
    final resolvedTime =
        (movementTime == null || movementTime.trim().isEmpty)
            ? _nowTimeHm()
            : movementTime.trim();
    final cleanActor =
        createdByUser?.trim().isEmpty == true ? null : createdByUser?.trim();
    final cleanDocPhoto = documentPhotoPath?.trim().isEmpty == true
        ? null
        : documentPhotoPath?.trim();
    final cleanInvoicePhoto = invoicePhotoPath?.trim().isEmpty == true
        ? null
        : invoicePhotoPath?.trim();

    String resolvedDocType = documentType ?? 'guia_proveedor';
    if (cleanDocPhoto != null && cleanInvoicePhoto != null) {
      resolvedDocType = 'guia_y_factura';
    } else if (cleanDocPhoto == null && cleanInvoicePhoto != null) {
      resolvedDocType = 'factura_proveedor';
    }

    return db.transaction((txn) async {
      final prodRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw StateError('Producto no encontrado.');
      }
      final product = Product.fromMap(prodRows.first);
      final entryBaseQty = UnitConverter.packagesToBase(
        packageCount: packagesCount,
        unitWeightInBase: product.unitWeightInBase,
      );

      final provisionalBalance =
          UnitConverter.roundQty(product.currentStock + entryBaseQty);

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'date': date,
        'movement_time': resolvedTime,
        'voucher_number': voucherNumber.trim(),
        'partner_name': partnerName.trim(),
        'movement_type': 'ingreso',
        'entry_packages': UnitConverter.roundQty(packagesCount),
        'entry_base_qty': entryBaseQty,
        'exit_input_qty': null,
        'exit_input_unit': null,
        'exit_base_qty': 0,
        'requested_base_qty': null,
        'balance_after': provisionalBalance,
        'crop_name': cropName.trim(),
        'origin_destination': originDestination.trim(),
        'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
        'debt_id': null,
        'created_by_user': cleanActor,
        'created_at': now,
        'document_photo_path': cleanDocPhoto,
        'invoice_photo_path': cleanInvoicePhoto,
        'document_type': resolvedDocType,
        'dispatch_status': 'recibido',
        'dispatched_at': null,
        'dispatched_by': null,
        'is_signed': isSigned ? 1 : 0,
        'signed_at': isSigned ? now : null,
        'signed_by': isSigned ? cleanActor : null,
        'company_signed': companySigned ? 1 : 0,
        'company_signed_at': companySigned ? now : null,
        'company_signed_by': companySigned ? cleanActor : null,
        'delivered_to_boss': deliveredToBoss ? 1 : 0,
        'delivered_to_boss_at': deliveredToBoss ? now : null,
        'delivered_to_boss_by': deliveredToBoss ? cleanActor : null,
      });

      await _recalculateProductKardex(txn, productId, now);

      // Verificar si existen deudas activas para notificar al usuario
      final debtStats = await txn.rawQuery('''
        SELECT COUNT(*) AS cnt, COALESCE(SUM(remaining_qty), 0) AS total
        FROM debts
        WHERE product_id = ? AND status != 'saldado'
      ''', [productId]);

      final activeCount = (debtStats.first['cnt'] as num?)?.toInt() ?? 0;
      final activeTotal = (debtStats.first['total'] as num?)?.toDouble() ?? 0.0;

      final savedMov = await _getMovementByIdTxn(txn, movId);

      return MovementResult(
        movement: savedMov,
        activeProductDebtCount: activeCount,
        activeProductDebtTotal: UnitConverter.roundQty(activeTotal),
      );
    });
  }

  /// Registra una SALIDA en presentaciones enteras (sacos, bolsas, bidones, cajas)
  /// o en peso/volumen total (kg, g, L o mL).
  /// El Nro. de comprobante es opcional porque las salidas van a fundos internos.
  /// Si el stock disponible es menor a lo solicitado, despacha lo disponible
  /// (dejando saldo físico en 0) y registra automáticamente la Deuda / Pendiente
  /// por la diferencia faltante.
  Future<MovementResult> recordExit({
    required int productId,
    required String date,
    String? movementTime,
    String voucherNumber = '',
    required String partnerName,
    required double inputQuantity,
    required String inputUnit,
    required String cropName,
    required String originDestination,
    String? notes,
    String? createdByUser,
    bool allowPartialAndDebt = true,
    String? documentPhotoPath,
    String? documentType,
    bool isSigned = false,
    bool markDispatched = true,
  }) async {
    if (inputQuantity <= 0) {
      throw ArgumentError('La cantidad de salida debe ser mayor a cero.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();
    final resolvedTime =
        (movementTime == null || movementTime.trim().isEmpty)
            ? _nowTimeHm()
            : movementTime.trim();
    final cleanActor =
        createdByUser?.trim().isEmpty == true ? null : createdByUser?.trim();
    final cleanVoucher = voucherNumber.trim();

    return db.transaction((txn) async {
      final prodRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw StateError('Producto no encontrado.');
      }
      final product = Product.fromMap(prodRows.first);

      final requestedBase = UnitConverter.toBaseUnit(
        inputQuantity: inputQuantity,
        inputUnit: inputUnit,
        productBaseUnit: product.baseUnit,
        unitWeightInBase: product.unitWeightInBase,
      );

      final available =
          product.currentStock > 0 ? UnitConverter.roundQty(product.currentStock) : 0.0;
      final bool isShortage = requestedBase > available + 1e-6;

      if (isShortage && !allowPartialAndDebt) {
        throw StateError(
          'Stock insuficiente. Disponible: ${Formatters.qtyWithUnit(available, product.baseUnit)}.',
        );
      }

      final dispatchedBase = isShortage ? available : requestedBase;
      final missingBase = isShortage
          ? UnitConverter.roundQty(requestedBase - available)
          : 0.0;

      String? finalNotes = notes?.trim().isEmpty == true ? null : notes?.trim();
      if (isShortage) {
        final autoNote = available > 0
            ? 'Entrega parcial (${Formatters.qtyWithUnit(dispatchedBase, product.baseUnit)} de ${Formatters.qtyWithUnit(requestedBase, product.baseUnit)}). Pendiente: ${Formatters.qtyWithUnit(missingBase, product.baseUnit)}.'
            : 'Sin stock disponible (solicitado ${Formatters.qtyWithUnit(requestedBase, product.baseUnit)}). Registrado como deuda pendiente.';
        finalNotes = finalNotes == null ? autoNote : '$finalNotes | $autoNote';
      }

      final newBalance = UnitConverter.roundQty(available - dispatchedBase);
      final initialDispatchStatus = isShortage
          ? 'con_deuda'
          : (markDispatched ? 'despachado' : 'pendiente');

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'date': date,
        'movement_time': resolvedTime,
        'voucher_number': cleanVoucher,
        'partner_name': partnerName.trim(),
        'movement_type': 'salida',
        'entry_packages': null,
        'entry_base_qty': 0,
        'exit_input_qty': UnitConverter.roundQty(inputQuantity),
        'exit_input_unit': inputUnit,
        'exit_base_qty': dispatchedBase,
        'requested_base_qty': isShortage ? requestedBase : null,
        'balance_after': newBalance,
        'crop_name': cropName.trim(),
        'origin_destination': originDestination.trim(),
        'notes': finalNotes,
        'debt_id': null,
        'created_by_user': cleanActor,
        'created_at': now,
        'document_photo_path': documentPhotoPath?.trim().isEmpty == true
            ? null
            : documentPhotoPath?.trim(),
        'invoice_photo_path': null,
        'document_type': documentType ?? 'solicitud_despacho',
        'dispatch_status': initialDispatchStatus,
        'dispatched_at': initialDispatchStatus == 'despachado' ? now : null,
        'dispatched_by': initialDispatchStatus == 'despachado' ? cleanActor : null,
        'is_signed': isSigned ? 1 : 0,
        'signed_at': isSigned ? now : null,
        'signed_by': isSigned ? cleanActor : null,
      });

      WarehouseDebt? createdDebt;
      if (isShortage && missingBase > 1e-6) {
        final debtId = await txn.insert('debts', {
          'product_id': productId,
          'source_movement_id': movId,
          'date': date,
          'voucher_number': voucherNumber.trim(),
          'requester_name': partnerName.trim(),
          'crop_name': cropName.trim(),
          'destination_name': originDestination.trim(),
          'original_qty': missingBase,
          'remaining_qty': missingBase,
          'base_unit': product.baseUnit,
          'status': 'pendiente',
          'notes': finalNotes,
          'created_at': now,
          'updated_at': now,
        });

        await txn.update(
          'movements',
          {'debt_id': debtId},
          where: 'id = ?',
          whereArgs: [movId],
        );

        final debtRows = await txn.rawQuery('''
          SELECT d.*, p.name AS product_name, p.category AS product_category,
                 p.current_stock AS product_current_stock
          FROM debts d
          JOIN products p ON p.id = d.product_id
          WHERE d.id = ?
        ''', [debtId]);
        if (debtRows.isNotEmpty) {
          createdDebt = WarehouseDebt.fromMap(debtRows.first);
        }
      }

      await _recalculateProductKardex(txn, productId, now);

      final savedMov = await _getMovementByIdTxn(txn, movId);

      return MovementResult(
        movement: savedMov,
        createdDebt: createdDebt,
      );
    });
  }

  /// Edita un movimiento de INGRESO o SALIDA ya registrado para corregir errores
  /// (producto, fecha, hora, cantidad/unidad, comprobante, solicitante, cultivo,
  /// fundo, observaciones, fotos o firmas) y recalcula automáticamente el Kardex
  /// y cualquier deuda vinculada.
  Future<MovementResult> updateMovement({
    required int movementId,
    required int productId,
    required String date,
    String? movementTime,
    required String voucherNumber,
    required String partnerName,
    required double quantity,
    String? exitInputUnit,
    required String cropName,
    required String originDestination,
    String? notes,
    String? updatedByUser,
    String? documentPhotoPath,
    String? invoicePhotoPath,
    bool? isSigned,
    bool? companySigned,
    bool? deliveredToBoss,
    bool? markDispatched,
  }) async {
    if (quantity <= 0) {
      throw ArgumentError('La cantidad debe ser mayor a cero.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanEditor =
        updatedByUser?.trim().isEmpty == true ? null : updatedByUser?.trim();
    final cleanDocPhoto = documentPhotoPath?.trim().isEmpty == true
        ? null
        : documentPhotoPath?.trim();
    final cleanInvoicePhoto = invoicePhotoPath?.trim().isEmpty == true
        ? null
        : invoicePhotoPath?.trim();

    return db.transaction((txn) async {
      final existingRows = await txn.query(
        'movements',
        where: 'id = ?',
        whereArgs: [movementId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw StateError('Movimiento no encontrado.');
      }
      final existing = KardexMovement.fromMap(existingRows.first);
      if (existing.isInitialStock) {
        throw StateError(
          'El registro de Stock Inicial es único y no puede editarse como movimiento normal.',
        );
      }

      final oldProductId = existing.productId;
      final oldProdRows = await txn.query(
        'products',
        columns: ['name', 'presentation', 'base_unit'],
        where: 'id = ?',
        whereArgs: [oldProductId],
        limit: 1,
      );
      final oldProductName = oldProdRows.isNotEmpty
          ? (oldProdRows.first['name'] as String?) ?? 'Producto #$oldProductId'
          : 'Producto #$oldProductId';
      final oldPresentation = oldProdRows.isNotEmpty
          ? (oldProdRows.first['presentation'] as String?) ?? 'Unidad'
          : 'Unidad';

      final prodRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw StateError('Producto no encontrado.');
      }
      final product = Product.fromMap(prodRows.first);

      final resolvedTime =
          (movementTime != null && movementTime.trim().isNotEmpty)
              ? movementTime.trim()
              : (existing.movementTime?.trim().isNotEmpty == true
                  ? existing.movementTime!.trim()
                  : _nowTimeHm());

      // Preservar firma/hora original si el estado no cambió; actualizar si se firmó o quitó ahora
      final nextIsSigned = isSigned ?? existing.isSigned;
      final nextSignedAt = nextIsSigned
          ? (existing.isSigned ? (existing.signedAt ?? now) : now)
          : null;
      final nextSignedBy = nextIsSigned
          ? (existing.isSigned ? (existing.signedBy ?? cleanEditor) : cleanEditor)
          : null;

      final nextCompanySigned = companySigned ?? existing.companySigned;
      final nextCompanySignedAt = nextCompanySigned
          ? (existing.companySigned ? (existing.companySignedAt ?? now) : now)
          : null;
      final nextCompanySignedBy = nextCompanySigned
          ? (existing.companySigned
              ? (existing.companySignedBy ?? cleanEditor)
              : cleanEditor)
          : null;

      final nextDeliveredToBoss = deliveredToBoss ?? existing.deliveredToBoss;
      final nextDeliveredToBossAt = nextDeliveredToBoss
          ? (existing.deliveredToBoss
              ? (existing.deliveredToBossAt ?? now)
              : now)
          : null;
      final nextDeliveredToBossBy = nextDeliveredToBoss
          ? (existing.deliveredToBoss
              ? (existing.deliveredToBossBy ?? cleanEditor)
              : cleanEditor)
          : null;

      WarehouseDebt? updatedDebt;
      int activeDebtCount = 0;
      double activeDebtTotal = 0.0;
      final changes = <String>[];

      if (oldProductId != productId) {
        changes.add('Producto: "$oldProductName" → "${product.name}"');
      }
      if (existing.date != date) {
        changes.add(
          'Fecha: ${Formatters.dateDisplay(existing.date)} → ${Formatters.dateDisplay(date)}',
        );
      }
      if ((existing.movementTime ?? '').trim() != resolvedTime) {
        changes.add(
          'Hora: ${(existing.movementTime ?? '--:--')} → $resolvedTime',
        );
      }
      if (existing.voucherNumber.trim() != voucherNumber.trim()) {
        final oldV = existing.voucherNumber.trim().isEmpty
            ? 'Sin guía'
            : existing.voucherNumber.trim();
        final newV = voucherNumber.trim().isEmpty
            ? 'Sin guía'
            : voucherNumber.trim();
        changes.add('Comprobante: $oldV → $newV');
      }
      if (existing.partnerName.trim() != partnerName.trim()) {
        changes.add(
          'Prov./Solic.: ${existing.partnerName} → ${partnerName.trim()}',
        );
      }
      if (existing.cropName.trim() != cropName.trim()) {
        changes.add('Cultivo: ${existing.cropName} → ${cropName.trim()}');
      }
      if (existing.originDestination.trim() != originDestination.trim()) {
        changes.add(
          'Fundo: ${existing.originDestination} → ${originDestination.trim()}',
        );
      }
      final oldNotesClean = (existing.notes ?? '').trim();
      final newNotesClean = (notes ?? '').trim();
      if (oldNotesClean != newNotesClean) {
        changes.add('Observaciones actualizadas');
      }

      if (existing.isSupplierEntry) {
        final oldPkgs = existing.entryPackages ?? 0;
        final newPkgs = UnitConverter.roundQty(quantity);
        if ((oldPkgs - newPkgs).abs() > 1e-6 || oldProductId != productId) {
          changes.add(
            'Ingreso: ${Formatters.number(oldPkgs)} $oldPresentation → ${Formatters.number(newPkgs)} ${product.presentation}',
          );
        }
        if (existing.isSigned != nextIsSigned ||
            existing.companySigned != nextCompanySigned ||
            existing.deliveredToBoss != nextDeliveredToBoss) {
          changes.add('Estado de firmas actualizado');
        }
        final entryBaseQty = UnitConverter.packagesToBase(
          packageCount: quantity,
          unitWeightInBase: product.unitWeightInBase,
        );
        String resolvedDocType = existing.documentType ?? 'guia_proveedor';
        if (cleanDocPhoto != null && cleanInvoicePhoto != null) {
          resolvedDocType = 'guia_y_factura';
        } else if (cleanDocPhoto == null && cleanInvoicePhoto != null) {
          resolvedDocType = 'factura_proveedor';
        } else if (cleanDocPhoto != null && cleanInvoicePhoto == null) {
          resolvedDocType = 'guia_proveedor';
        }

        await txn.update(
          'movements',
          {
            'product_id': productId,
            'date': date,
            'movement_time': resolvedTime,
            'voucher_number': voucherNumber.trim(),
            'partner_name': partnerName.trim(),
            'entry_packages': UnitConverter.roundQty(quantity),
            'entry_base_qty': entryBaseQty,
            'crop_name': cropName.trim(),
            'origin_destination': originDestination.trim(),
            'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
            'document_photo_path': cleanDocPhoto,
            'invoice_photo_path': cleanInvoicePhoto,
            'document_type': resolvedDocType,
            'is_signed': nextIsSigned ? 1 : 0,
            'signed_at': nextSignedAt,
            'signed_by': nextSignedBy,
            'company_signed': nextCompanySigned ? 1 : 0,
            'company_signed_at': nextCompanySignedAt,
            'company_signed_by': nextCompanySignedBy,
            'delivered_to_boss': nextDeliveredToBoss ? 1 : 0,
            'delivered_to_boss_at': nextDeliveredToBossAt,
            'delivered_to_boss_by': nextDeliveredToBossBy,
            'updated_at': now,
            'updated_by_user': cleanEditor,
          },
          where: 'id = ?',
          whereArgs: [movementId],
        );

        await _recalculateProductKardex(txn, productId, now);
        if (oldProductId != productId) {
          await _recalculateProductKardex(txn, oldProductId, now);
        }

        final debtStats = await txn.rawQuery('''
          SELECT COUNT(*) AS cnt, COALESCE(SUM(remaining_qty), 0) AS total
          FROM debts
          WHERE product_id = ? AND status != 'saldado'
        ''', [productId]);
        activeDebtCount = (debtStats.first['cnt'] as num?)?.toInt() ?? 0;
        activeDebtTotal = (debtStats.first['total'] as num?)?.toDouble() ?? 0.0;
      } else {
        // Edición de SALIDA
        final resolvedUnit =
            (exitInputUnit != null && exitInputUnit.trim().isNotEmpty)
                ? exitInputUnit.trim()
                : (existing.exitInputUnit ?? product.baseUnit);
        final oldExitQty = existing.exitInputQty ?? existing.exitBaseQty;
        final oldExitUnit = existing.exitInputUnit ?? product.baseUnit;
        final newExitQty = UnitConverter.roundQty(quantity);
        if ((oldExitQty - newExitQty).abs() > 1e-6 ||
            oldExitUnit != resolvedUnit ||
            oldProductId != productId) {
          final oldU = oldExitUnit == 'presentation' ? oldPresentation : oldExitUnit;
          final newU = resolvedUnit == 'presentation' ? product.presentation : resolvedUnit;
          changes.add(
            'Salida: ${Formatters.number(oldExitQty)} $oldU → ${Formatters.number(newExitQty)} $newU',
          );
        }
        final requestedBase = UnitConverter.toBaseUnit(
          inputQuantity: quantity,
          inputUnit: resolvedUnit,
          productBaseUnit: product.baseUnit,
          unitWeightInBase: product.unitWeightInBase,
        );

        // Calcular stock disponible para este producto SIN contar esta salida
        final otherMovs = await txn.rawQuery('''
          SELECT COALESCE(SUM(entry_base_qty - exit_base_qty), 0) AS net_stock
          FROM movements
          WHERE product_id = ? AND id != ?
        ''', [productId, movementId]);
        final rawAvailable =
            ((otherMovs.first['net_stock'] as num?) ?? 0).toDouble();
        final available =
            rawAvailable > 0 ? UnitConverter.roundQty(rawAvailable) : 0.0;

        final isShortage = requestedBase > available + 1e-6;
        final dispatchedBase = isShortage ? available : requestedBase;
        final missingBase =
            isShortage ? UnitConverter.roundQty(requestedBase - available) : 0.0;

        final nextDispatchStatus = isShortage
            ? 'con_deuda'
            : ((markDispatched ?? existing.isDispatchedSuccessfully)
                ? 'despachado'
                : 'pendiente');

        // Buscar si existía deuda originada por este movimiento
        final linkedDebts = await txn.query(
          'debts',
          where: 'source_movement_id = ?',
          whereArgs: [movementId],
          limit: 1,
        );
        int? resolvedDebtId = existing.debtId;

        if (isShortage && missingBase > 1e-6) {
          if (linkedDebts.isNotEmpty) {
            final dId = linkedDebts.first['id'] as int;
            final prevOrig =
                ((linkedDebts.first['original_qty'] as num?) ?? 0).toDouble();
            final prevRem =
                ((linkedDebts.first['remaining_qty'] as num?) ?? 0).toDouble();
            final alreadyPaid =
                UnitConverter.roundQty((prevOrig - prevRem).clamp(0.0, prevOrig));
            final newRem =
                UnitConverter.roundQty((missingBase - alreadyPaid).clamp(0.0, missingBase));
            final newStatus = newRem <= 1e-6
                ? 'saldado'
                : (alreadyPaid > 1e-6 ? 'parcial' : 'pendiente');

            await txn.update(
              'debts',
              {
                'product_id': productId,
                'date': date,
                'voucher_number': voucherNumber.trim(),
                'requester_name': partnerName.trim(),
                'crop_name': cropName.trim(),
                'destination_name': originDestination.trim(),
                'original_qty': missingBase,
                'remaining_qty': newRem,
                'base_unit': product.baseUnit,
                'status': newStatus,
                'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
                'updated_at': now,
              },
              where: 'id = ?',
              whereArgs: [dId],
            );
            resolvedDebtId = dId;
          } else {
            final dId = await txn.insert('debts', {
              'product_id': productId,
              'source_movement_id': movementId,
              'date': date,
              'voucher_number': voucherNumber.trim(),
              'requester_name': partnerName.trim(),
              'crop_name': cropName.trim(),
              'destination_name': originDestination.trim(),
              'original_qty': missingBase,
              'remaining_qty': missingBase,
              'base_unit': product.baseUnit,
              'status': 'pendiente',
              'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
              'created_at': now,
              'updated_at': now,
            });
            resolvedDebtId = dId;
          }

          final dRows = await txn.rawQuery('''
            SELECT d.*, p.name AS product_name, p.category AS product_category,
                   p.current_stock AS product_current_stock
            FROM debts d
            JOIN products p ON p.id = d.product_id
            WHERE d.id = ?
          ''', [resolvedDebtId]);
          if (dRows.isNotEmpty) {
            updatedDebt = WarehouseDebt.fromMap(dRows.first);
          }
        } else {
          // Ya no hay faltante: eliminar deuda asociada si aún no tenía abonos
          if (linkedDebts.isNotEmpty) {
            await txn.delete(
              'debts',
              where: 'source_movement_id = ? AND remaining_qty = original_qty',
              whereArgs: [movementId],
            );
            final stillExists = await txn.query(
              'debts',
              where: 'source_movement_id = ?',
              whereArgs: [movementId],
              limit: 1,
            );
            if (stillExists.isEmpty) {
              resolvedDebtId = null;
            }
          }
        }

        await txn.update(
          'movements',
          {
            'product_id': productId,
            'date': date,
            'movement_time': resolvedTime,
            'voucher_number': voucherNumber.trim(),
            'partner_name': partnerName.trim(),
            'exit_input_qty': UnitConverter.roundQty(quantity),
            'exit_input_unit': resolvedUnit,
            'exit_base_qty': dispatchedBase,
            'requested_base_qty': isShortage ? requestedBase : null,
            'crop_name': cropName.trim(),
            'origin_destination': originDestination.trim(),
            'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
            'debt_id': resolvedDebtId,
            'document_photo_path': cleanDocPhoto,
            'invoice_photo_path': null,
            'dispatch_status': nextDispatchStatus,
            'dispatched_at': nextDispatchStatus == 'despachado'
                ? (existing.dispatchedAt ?? now)
                : null,
            'dispatched_by': nextDispatchStatus == 'despachado'
                ? (existing.dispatchedBy ?? cleanEditor)
                : null,
            'is_signed': nextIsSigned ? 1 : 0,
            'signed_at': nextSignedAt,
            'signed_by': nextSignedBy,
            'updated_at': now,
            'updated_by_user': cleanEditor,
          },
          where: 'id = ?',
          whereArgs: [movementId],
        );

        await _recalculateProductKardex(txn, productId, now);
        if (oldProductId != productId) {
          await _recalculateProductKardex(txn, oldProductId, now);
        }
      }

      // Guardar registro permanente de auditoría de edición (para notificación y control del Jefe)
      final summaryText = changes.isEmpty
          ? 'Edición guardada (actualización de fotos/estado)'
          : changes.join(' · ');
      await txn.insert('movement_edit_logs', {
        'movement_id': movementId,
        'product_id': productId,
        'product_name': product.name,
        'movement_type': existing.movementType,
        'action_type': 'editado',
        'edited_by_user': cleanEditor ?? 'Usuario',
        'edited_at': now,
        'changes_summary': summaryText,
        'seen_by_manager': 0,
      });

      final savedMov = await _getMovementByIdTxn(txn, movementId);
      return MovementResult(
        movement: savedMov,
        createdDebt: updatedDebt,
        activeProductDebtCount: activeDebtCount,
        activeProductDebtTotal: UnitConverter.roundQty(activeDebtTotal),
      );
    });
  }

  /// Regulariza / salda total o parcialmente una deuda pendiente usando el stock actual.
  /// Genera automáticamente el movimiento de salida en el Kardex.
  Future<KardexMovement> settleDebt({
    required int debtId,
    required double settleBaseQty,
    required String date,
    required String voucherNumber,
    String? notes,
    String? createdByUser,
  }) async {
    if (settleBaseQty <= 0) {
      throw ArgumentError('La cantidad a entregar debe ser mayor a cero.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanActor =
        createdByUser?.trim().isEmpty == true ? null : createdByUser?.trim();

    return db.transaction((txn) async {
      final debtRows = await txn.query(
        'debts',
        where: 'id = ?',
        whereArgs: [debtId],
        limit: 1,
      );
      if (debtRows.isEmpty) {
        throw StateError('Deuda no encontrada.');
      }
      final debt = WarehouseDebt.fromMap(debtRows.first);
      if (debt.isSettled) {
        throw StateError('Esta deuda ya fue saldada.');
      }

      final prodRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [debt.productId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw StateError('Producto asociado no encontrado.');
      }
      final product = Product.fromMap(prodRows.first);

      final qty = UnitConverter.roundQty(settleBaseQty);
      if (qty > debt.remainingQty + 1e-6) {
        throw ArgumentError(
          'La cantidad excede la deuda pendiente (${Formatters.qtyWithUnit(debt.remainingQty, debt.baseUnit)}).',
        );
      }
      if (qty > product.currentStock + 1e-6) {
        throw StateError(
          'Stock insuficiente para saldar. Disponible: ${Formatters.qtyWithUnit(product.currentStock, product.baseUnit)}.',
        );
      }

      final newRemaining = UnitConverter.roundQty(
        (debt.remainingQty - qty).clamp(0.0, debt.originalQty),
      );
      final newStatus = newRemaining <= 1e-6 ? 'saldado' : 'parcial';

      final defaultNote = newStatus == 'saldado'
          ? 'Regularización total de deuda (Guía orig. ${debt.voucherNumber})'
          : 'Abono parcial de deuda (Guía orig. ${debt.voucherNumber}). Resta: ${Formatters.qtyWithUnit(newRemaining, debt.baseUnit)}';
      final finalNote = (notes != null && notes.trim().isNotEmpty)
          ? '${notes.trim()} | $defaultNote'
          : defaultNote;

      final provisionalBalance =
          UnitConverter.roundQty(product.currentStock - qty);

      final movId = await txn.insert('movements', {
        'product_id': debt.productId,
        'date': date,
        'movement_time': _nowTimeHm(),
        'voucher_number': voucherNumber.trim(),
        'partner_name': debt.requesterName,
        'movement_type': 'salida',
        'entry_packages': null,
        'entry_base_qty': 0,
        'exit_input_qty': qty,
        'exit_input_unit': debt.baseUnit,
        'exit_base_qty': qty,
        'requested_base_qty': null,
        'balance_after': provisionalBalance,
        'crop_name': debt.cropName,
        'origin_destination': debt.destinationName,
        'notes': finalNote,
        'debt_id': debtId,
        'created_by_user': cleanActor,
        'created_at': now,
        'document_photo_path': null,
        'document_type': 'solicitud_despacho',
        'dispatch_status': 'despachado',
        'dispatched_at': now,
        'dispatched_by': cleanActor,
        'is_signed': 0,
        'signed_at': null,
        'signed_by': null,
      });

      await txn.update(
        'debts',
        {
          'remaining_qty': newRemaining,
          'status': newStatus,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [debtId],
      );

      // Si la deuda quedó completamente saldada, actualizar el estado de despacho de la salida original
      if (newStatus == 'saldado' && debt.sourceMovementId != null) {
        await txn.update(
          'movements',
          {
            'dispatch_status': 'despachado',
            'dispatched_at': now,
            'dispatched_by': cleanActor,
          },
          where: 'id = ?',
          whereArgs: [debt.sourceMovementId],
        );
      }

      await _recalculateProductKardex(txn, debt.productId, now);

      return _getMovementByIdTxn(txn, movId);
    });
  }

  /// Elimina un movimiento y recalcula el saldo histórico del producto.
  /// Un registro de `stock_inicial` solo puede ser eliminado por el Super Admin.
  /// Registra automáticamente la eliminación en `movement_edit_logs` para notificar al Jefe.
  Future<void> deleteMovement(
    int movementId, {
    AppUser? actor,
    String? actorLabel,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.rawQuery('''
        SELECT m.*,
               p.name AS product_name,
               p.presentation AS product_presentation,
               p.base_unit AS product_base_unit
        FROM movements m
        JOIN products p ON p.id = m.product_id
        WHERE m.id = ?
        LIMIT 1
      ''', [movementId]);
      if (rows.isEmpty) return;
      final row = rows.first;
      final productId = row['product_id'] as int;
      final movType = row['movement_type'] as String;
      final productName = (row['product_name'] as String?) ?? 'Producto #$productId';
      final baseUnit = (row['product_base_unit'] as String?) ?? 'kg';

      if (movType == 'stock_inicial' &&
          actor != null &&
          !actor.role.isSuperAdmin) {
        throw StateError(
          'El stock inicial solo puede registrarse una vez y no puede ser eliminado por este rol.',
        );
      }

      // Si el movimiento generó una deuda, la eliminamos también si aún no tuvo pagos parciales
      await txn.delete(
        'debts',
        where: 'source_movement_id = ? AND remaining_qty = original_qty',
        whereArgs: [movementId],
      );

      await txn.delete('movements', where: 'id = ?', whereArgs: [movementId]);

      if (movType == 'stock_inicial') {
        await txn.update(
          'products',
          {
            'initial_stock_set': 0,
            'initial_stock_qty': null,
            'initial_stock_at': null,
            'initial_stock_by': null,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [productId],
        );
      } else {
        final qtyVal = movType == 'ingreso'
            ? ((row['entry_base_qty'] as num?) ?? 0).toDouble()
            : ((row['exit_base_qty'] as num?) ?? 0).toDouble();
        final movDate = (row['date'] as String?) ?? '';
        final movTime = (row['movement_time'] as String?) ?? '';
        final voucher = ((row['voucher_number'] as String?) ?? '').trim();
        final partner = ((row['partner_name'] as String?) ?? '').trim();
        final dest = ((row['origin_destination'] as String?) ?? '').trim();

        final parts = <String>[
          'Eliminó ${movType == 'ingreso' ? 'Ingreso' : 'Salida'} de ${Formatters.qtyWithUnit(qtyVal, baseUnit)}',
          if (movDate.isNotEmpty)
            'Fecha mov.: ${Formatters.dateDisplay(movDate)}${movTime.isNotEmpty ? ' $movTime' : ''}',
          if (voucher.isNotEmpty) 'Guía: $voucher',
          if (partner.isNotEmpty) partner,
          if (movType == 'salida' && dest.isNotEmpty) dest,
        ];

        final resolvedActor = (actorLabel != null && actorLabel.trim().isNotEmpty)
            ? actorLabel.trim()
            : (actor != null
                ? '${actor.fullName} (${actor.role.label})'
                : 'Usuario');

        await txn.insert('movement_edit_logs', {
          'movement_id': movementId,
          'product_id': productId,
          'product_name': productName,
          'movement_type': movType,
          'action_type': 'eliminado',
          'edited_by_user': resolvedActor,
          'edited_at': now,
          'changes_summary': parts.join(' · '),
          'seen_by_manager': 0,
        });
      }

      await _recalculateProductKardex(txn, productId, now);
    });
  }

  /// Recalcula cronológicamente `balance_after` de todos los movimientos de un producto
  /// y sincroniza `products.current_stock`.
  Future<void> _recalculateProductKardex(
    Transaction txn,
    int productId,
    String nowIso,
  ) async {
    final rows = await txn.query(
      'movements',
      columns: ['id', 'entry_base_qty', 'exit_base_qty'],
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'date ASC, id ASC',
    );

    double runningBalance = 0.0;
    for (final row in rows) {
      final id = row['id'] as int;
      final entry = ((row['entry_base_qty'] as num?) ?? 0).toDouble();
      final exit = ((row['exit_base_qty'] as num?) ?? 0).toDouble();
      runningBalance = UnitConverter.roundQty(runningBalance + entry - exit);
      if (runningBalance < 0 && runningBalance > -1e-6) {
        runningBalance = 0.0;
      }
      await txn.update(
        'movements',
        {'balance_after': runningBalance},
        where: 'id = ?',
        whereArgs: [id],
      );
    }

    await txn.update(
      'products',
      {
        'current_stock': runningBalance < 0 ? 0.0 : runningBalance,
        'updated_at': nowIso,
      },
      where: 'id = ?',
      whereArgs: [productId],
    );
  }

  Future<KardexMovement> _getMovementByIdTxn(Transaction txn, int id) async {
    final rows = await txn.rawQuery('''
      SELECT m.*,
             p.name AS product_name,
             p.category AS product_category,
             p.presentation AS product_presentation,
             p.base_unit AS product_base_unit,
             COALESCE(d.remaining_qty, 0) AS linked_debt_remaining_qty,
             d.status AS linked_debt_status
      FROM movements m
      JOIN products p ON p.id = m.product_id
      LEFT JOIN debts d ON d.id = m.debt_id
      WHERE m.id = ?
      LIMIT 1
    ''', [id]);
    return KardexMovement.fromMap(rows.first);
  }

  Future<List<KardexMovement>> getMovements({
    int? productId,
    String? movementType,
    bool includeInitialStockInEntries = true,
    String? startDate,
    String? endDate,
    String? category,
    String? cropName,
    String? locationName,
    String? partnerName,
    String? searchQuery,
    bool? isSignedFilter,
    bool? companySignedFilter,
    bool? deliveredToBossFilter,
    String? dispatchStatusFilter,
    bool onlyWithPhoto = false,
    int? limit,
    bool ascending = false,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];

    if (productId != null) {
      whereParts.add('m.product_id = ?');
      args.add(productId);
    }
    if (movementType != null && movementType.isNotEmpty) {
      if (movementType == 'ingreso' && includeInitialStockInEntries) {
        whereParts.add("m.movement_type IN ('ingreso', 'stock_inicial')");
      } else {
        whereParts.add('m.movement_type = ?');
        args.add(movementType);
      }
    }
    if (startDate != null && startDate.isNotEmpty) {
      whereParts.add('m.date >= ?');
      args.add(startDate);
    }
    if (endDate != null && endDate.isNotEmpty) {
      whereParts.add('m.date <= ?');
      args.add(endDate);
    }
    if (category != null && category.isNotEmpty && category != 'Todos') {
      whereParts.add('p.category = ?');
      args.add(category);
    }
    if (cropName != null && cropName.isNotEmpty && cropName != 'Todos') {
      whereParts.add('m.crop_name = ?');
      args.add(cropName);
    }
    if (locationName != null &&
        locationName.isNotEmpty &&
        locationName != 'Todos') {
      whereParts.add('m.origin_destination = ?');
      args.add(locationName);
    }
    if (partnerName != null &&
        partnerName.isNotEmpty &&
        partnerName != 'Todos') {
      whereParts.add('m.partner_name = ?');
      args.add(partnerName);
    }
    if (isSignedFilter != null) {
      whereParts.add('m.is_signed = ?');
      args.add(isSignedFilter ? 1 : 0);
    }
    if (companySignedFilter != null) {
      whereParts.add('m.company_signed = ?');
      args.add(companySignedFilter ? 1 : 0);
    }
    if (deliveredToBossFilter != null) {
      whereParts.add('m.delivered_to_boss = ?');
      args.add(deliveredToBossFilter ? 1 : 0);
    }
    if (dispatchStatusFilter != null && dispatchStatusFilter.isNotEmpty) {
      if (dispatchStatusFilter == 'con_deuda') {
        whereParts.add(
          "(m.dispatch_status = 'con_deuda' OR (d.id IS NOT NULL AND d.status != 'saldado'))",
        );
      } else {
        whereParts.add('m.dispatch_status = ?');
        args.add(dispatchStatusFilter);
      }
    }
    if (onlyWithPhoto) {
      whereParts.add(
        "((m.document_photo_path IS NOT NULL AND TRIM(m.document_photo_path) != '') OR (m.invoice_photo_path IS NOT NULL AND TRIM(m.invoice_photo_path) != ''))",
      );
    }
    final hasSearch = searchQuery != null && searchQuery.trim().isNotEmpty;
    final whereClause =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final orderDir = ascending ? 'ASC' : 'DESC';
    final limitClause = (!hasSearch && limit != null) ? 'LIMIT $limit' : '';

    final rows = await db.rawQuery('''
      SELECT m.*,
             p.name AS product_name,
             p.category AS product_category,
             p.presentation AS product_presentation,
             p.base_unit AS product_base_unit,
             COALESCE(d.remaining_qty, 0) AS linked_debt_remaining_qty,
             d.status AS linked_debt_status
      FROM movements m
      JOIN products p ON p.id = m.product_id
      LEFT JOIN debts d ON d.id = m.debt_id
      $whereClause
      ORDER BY m.date $orderDir, m.id $orderDir
      $limitClause
    ''', args);

    var results = rows.map(KardexMovement.fromMap).toList();
    if (hasSearch) {
      results = results
          .where((m) =>
              Formatters.matchesQuery(m.productName, searchQuery) ||
              Formatters.matchesQuery(m.voucherNumber, searchQuery) ||
              Formatters.matchesQuery(m.partnerName, searchQuery) ||
              Formatters.matchesQuery(m.originDestination, searchQuery) ||
              Formatters.matchesQuery(m.cropName, searchQuery) ||
              Formatters.matchesQuery(m.notes ?? '', searchQuery))
          .toList();
      if (limit != null && results.length > limit) {
        results = results.take(limit).toList();
      }
    }
    return results;
  }

  // ===========================================================================
  // CONTROL DE GUÍAS, FIRMAS, FOTOS DE DOCUMENTOS Y ESTADO DE DESPACHO
  // ===========================================================================

  /// Marca o desmarca la firma 1: recepción para el proveedor (o firma de solicitud en salidas).
  /// Registra exactamente quién firmó (nombre + rol) y la fecha/hora.
  Future<void> updateMovementSignature({
    required int movementId,
    required bool isSigned,
    String? actorLabel,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanActor = actorLabel?.trim().isEmpty == true ? null : actorLabel?.trim();
    await db.update(
      'movements',
      {
        'is_signed': isSigned ? 1 : 0,
        'signed_at': isSigned ? now : null,
        'signed_by': isSigned ? cleanActor : null,
      },
      where: 'id = ?',
      whereArgs: [movementId],
    );
  }

  /// Marca o desmarca la firma 2 (copia interna para la empresa) en un ingreso.
  /// Registra quién firmó (Ayudante, Jefe o Super Admin) y la fecha/hora.
  Future<void> updateMovementCompanySignature({
    required int movementId,
    required bool companySigned,
    String? actorLabel,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanActor = actorLabel?.trim().isEmpty == true ? null : actorLabel?.trim();
    await db.update(
      'movements',
      {
        'company_signed': companySigned ? 1 : 0,
        'company_signed_at': companySigned ? now : null,
        'company_signed_by': companySigned ? cleanActor : null,
      },
      where: 'id = ?',
      whereArgs: [movementId],
    );
  }

  /// Marca o desmarca el paso 3: entrega de la guía/factura firmada al Jefe de Almacén.
  /// Registra quién realizó la entrega o confirmó la recepción y la fecha/hora.
  Future<void> updateMovementBossDelivery({
    required int movementId,
    required bool deliveredToBoss,
    String? actorLabel,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanActor = actorLabel?.trim().isEmpty == true ? null : actorLabel?.trim();
    await db.update(
      'movements',
      {
        'delivered_to_boss': deliveredToBoss ? 1 : 0,
        'delivered_to_boss_at': deliveredToBoss ? now : null,
        'delivered_to_boss_by': deliveredToBoss ? cleanActor : null,
      },
      where: 'id = ?',
      whereArgs: [movementId],
    );
  }

  /// Actualiza el estado de despacho de una salida ('despachado' | 'pendiente').
  /// No permite marcar como despachado si la salida tiene una deuda abierta sin saldar.
  Future<void> updateMovementDispatchStatus({
    required int movementId,
    required String status,
    String? actorLabel,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.movement_type, m.debt_id, d.status AS debt_status, d.remaining_qty
      FROM movements m
      LEFT JOIN debts d ON d.id = m.debt_id
      WHERE m.id = ?
      LIMIT 1
    ''', [movementId]);
    if (rows.isEmpty) {
      throw StateError('Movimiento no encontrado.');
    }
    final row = rows.first;
    if (row['movement_type'] != 'salida') {
      throw StateError('El estado de despacho solo aplica a salidas.');
    }
    final debtStatus = row['debt_status'] as String?;
    final debtRemaining = ((row['remaining_qty'] as num?) ?? 0).toDouble();
    if (status == 'despachado' &&
        debtStatus != null &&
        debtStatus != 'saldado' &&
        debtRemaining > 1e-6) {
      throw StateError(
        'Esta salida tiene una deuda pendiente por saldar. Regularice primero en la pestaña Deudas.',
      );
    }

    final now = DateTime.now().toIso8601String();
    await db.update(
      'movements',
      {
        'dispatch_status': status,
        'dispatched_at': status == 'despachado' ? now : null,
        'dispatched_by': status == 'despachado' ? actorLabel : null,
      },
      where: 'id = ?',
      whereArgs: [movementId],
    );
  }

  /// Adjunta o reemplaza la foto de la guía de remisión (o solicitud en salidas).
  Future<void> updateMovementDocumentPhoto({
    required int movementId,
    String? photoPath,
    String? documentType,
  }) async {
    final db = await database;
    final cleanPath =
        (photoPath == null || photoPath.trim().isEmpty) ? null : photoPath.trim();
    final rows = await db.query(
      'movements',
      columns: ['movement_type', 'invoice_photo_path'],
      where: 'id = ?',
      whereArgs: [movementId],
      limit: 1,
    );
    String? resolvedType = documentType;
    if (resolvedType == null && rows.isNotEmpty && rows.first['movement_type'] == 'ingreso') {
      final hasInv = ((rows.first['invoice_photo_path'] as String?) ?? '').trim().isNotEmpty;
      if (cleanPath != null && hasInv) {
        resolvedType = 'guia_y_factura';
      } else if (cleanPath == null && hasInv) {
        resolvedType = 'factura_proveedor';
      } else {
        resolvedType = 'guia_proveedor';
      }
    }
    final values = <String, Object?>{'document_photo_path': cleanPath};
    if (resolvedType != null && resolvedType.trim().isNotEmpty) {
      values['document_type'] = resolvedType.trim();
    }
    await db.update('movements', values, where: 'id = ?', whereArgs: [movementId]);
  }

  /// Adjunta o reemplaza la foto de la factura del proveedor en un ingreso (segunda foto).
  Future<void> updateMovementInvoicePhoto({
    required int movementId,
    String? invoicePhotoPath,
  }) async {
    final db = await database;
    final cleanPath = (invoicePhotoPath == null || invoicePhotoPath.trim().isEmpty)
        ? null
        : invoicePhotoPath.trim();
    final rows = await db.query(
      'movements',
      columns: ['movement_type', 'document_photo_path'],
      where: 'id = ?',
      whereArgs: [movementId],
      limit: 1,
    );
    String? resolvedType;
    if (rows.isNotEmpty && rows.first['movement_type'] == 'ingreso') {
      final hasGuide = ((rows.first['document_photo_path'] as String?) ?? '').trim().isNotEmpty;
      if (hasGuide && cleanPath != null) {
        resolvedType = 'guia_y_factura';
      } else if (cleanPath != null) {
        resolvedType = 'factura_proveedor';
      } else {
        resolvedType = 'guia_proveedor';
      }
    }
    final values = <String, Object?>{'invoice_photo_path': cleanPath};
    if (resolvedType != null) {
      values['document_type'] = resolvedType;
    }
    await db.update('movements', values, where: 'id = ?', whereArgs: [movementId]);
  }

  /// Resumen rápido de guías recibidas, doble firma (proveedor + empresa),
  /// entregas al Jefe de Almacén, salidas despachadas y con deuda.
  Future<GuidesSummary> getGuidesSummary() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        SUM(CASE WHEN m.movement_type = 'ingreso' THEN 1 ELSE 0 END) AS total_received,
        SUM(CASE WHEN m.movement_type = 'ingreso' AND m.is_signed = 1 THEN 1 ELSE 0 END) AS signed_received,
        SUM(CASE WHEN m.movement_type = 'ingreso' AND m.is_signed = 0 THEN 1 ELSE 0 END) AS unsigned_received,
        SUM(CASE WHEN m.movement_type = 'ingreso' AND m.company_signed = 1 THEN 1 ELSE 0 END) AS company_signed_received,
        SUM(CASE WHEN m.movement_type = 'ingreso' AND m.delivered_to_boss = 1 THEN 1 ELSE 0 END) AS delivered_to_boss_received,
        SUM(CASE WHEN m.movement_type = 'ingreso' AND m.delivered_to_boss = 0 THEN 1 ELSE 0 END) AS pending_boss_delivery,
        SUM(CASE WHEN m.movement_type = 'salida' THEN 1 ELSE 0 END) AS total_exits,
        SUM(CASE WHEN m.movement_type = 'salida'
                  AND m.dispatch_status = 'despachado'
                  AND (d.id IS NULL OR d.status = 'saldado') THEN 1 ELSE 0 END) AS dispatched_exits,
        SUM(CASE WHEN m.movement_type = 'salida'
                  AND m.dispatch_status = 'pendiente'
                  AND (d.id IS NULL OR d.status = 'saldado') THEN 1 ELSE 0 END) AS pending_exits,
        SUM(CASE WHEN m.movement_type = 'salida'
                  AND (m.dispatch_status = 'con_deuda' OR (d.id IS NOT NULL AND d.status != 'saldado')) THEN 1 ELSE 0 END) AS debt_exits,
        SUM(CASE WHEN (m.document_photo_path IS NOT NULL AND TRIM(m.document_photo_path) != '')
                   OR (m.invoice_photo_path IS NOT NULL AND TRIM(m.invoice_photo_path) != '') THEN 1 ELSE 0 END) AS with_photo
      FROM movements m
      LEFT JOIN debts d ON d.id = m.debt_id
      WHERE m.movement_type IN ('ingreso', 'salida')
    ''');
    final r = rows.first;
    int readInt(String k) => (r[k] as num?)?.toInt() ?? 0;

    return GuidesSummary(
      totalReceivedGuides: readInt('total_received'),
      signedReceivedGuides: readInt('signed_received'),
      unsignedReceivedGuides: readInt('unsigned_received'),
      companySignedGuides: readInt('company_signed_received'),
      deliveredToBossGuides: readInt('delivered_to_boss_received'),
      pendingBossDeliveryGuides: readInt('pending_boss_delivery'),
      totalExitRequests: readInt('total_exits'),
      dispatchedExits: readInt('dispatched_exits'),
      pendingDispatchExits: readInt('pending_exits'),
      exitsWithDebt: readInt('debt_exits'),
      totalDocumentsWithPhoto: readInt('with_photo'),
    );
  }

  // ===========================================================================
  // DEUDAS / PENDIENTES
  // ===========================================================================

  Future<List<WarehouseDebt>> getDebts({
    bool onlyActive = true,
    int? productId,
    String? startDate,
    String? endDate,
    String? category,
    String? cropName,
    String? locationName,
    String? partnerName,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];

    if (onlyActive) {
      whereParts.add("d.status != 'saldado'");
    }
    if (productId != null) {
      whereParts.add('d.product_id = ?');
      args.add(productId);
    }
    if (startDate != null && startDate.isNotEmpty) {
      whereParts.add('d.date >= ?');
      args.add(startDate);
    }
    if (endDate != null && endDate.isNotEmpty) {
      whereParts.add('d.date <= ?');
      args.add(endDate);
    }
    if (category != null && category.isNotEmpty && category != 'Todos') {
      whereParts.add('p.category = ?');
      args.add(category);
    }
    if (cropName != null && cropName.isNotEmpty && cropName != 'Todos') {
      whereParts.add('d.crop_name = ?');
      args.add(cropName);
    }
    if (locationName != null &&
        locationName.isNotEmpty &&
        locationName != 'Todos') {
      whereParts.add('d.destination_name = ?');
      args.add(locationName);
    }
    if (partnerName != null &&
        partnerName.isNotEmpty &&
        partnerName != 'Todos') {
      whereParts.add('d.requester_name = ?');
      args.add(partnerName);
    }

    final whereClause =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';

    final rows = await db.rawQuery('''
      SELECT d.*,
             p.name AS product_name,
             p.category AS product_category,
             p.current_stock AS product_current_stock
      FROM debts d
      JOIN products p ON p.id = d.product_id
      $whereClause
      ORDER BY CASE WHEN d.status = 'saldado' THEN 1 ELSE 0 END ASC,
               d.date DESC, d.id DESC
    ''', args);

    return rows.map(WarehouseDebt.fromMap).toList();
  }

  Future<void> deleteDebt(int debtId) async {
    final db = await database;
    await db.delete('debts', where: 'id = ?', whereArgs: [debtId]);
  }

  // ===========================================================================
  // DASHBOARD SUMMARY
  // ===========================================================================

  /// Lista todos los ingresos a los que aún les falta al menos 1 de los 3 pasos
  /// (Firma proveedor, Firma empresa o Entrega firmada al Jefe).
  Future<List<KardexMovement>> getIncompleteSignatureEntries() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.*,
             p.name AS product_name,
             p.category AS product_category,
             p.presentation AS product_presentation,
             p.base_unit AS product_base_unit,
             COALESCE(d.remaining_qty, 0) AS linked_debt_remaining_qty,
             d.status AS linked_debt_status
      FROM movements m
      JOIN products p ON p.id = m.product_id
      LEFT JOIN debts d ON d.id = m.debt_id
      WHERE m.movement_type = 'ingreso'
        AND (m.is_signed = 0 OR m.company_signed = 0 OR m.delivered_to_boss = 0)
      ORDER BY m.date DESC, m.id DESC
    ''');
    return rows.map(KardexMovement.fromMap).toList();
  }

  Future<DashboardSummary> getDashboardSummary() async {
    final db = await database;
    final today = Formatters.dateIso(DateTime.now());

    final totalProducts = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM products'),
        ) ??
        0;
    final todayMovements = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM movements WHERE date = ?',
            [today],
          ),
        ) ??
        0;
    final lowStockCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM products WHERE min_stock > 0 AND current_stock <= min_stock',
          ),
        ) ??
        0;
    final debtRows = await db.rawQuery('''
      SELECT COUNT(*) AS cnt,
             COALESCE(SUM(CASE WHEN base_unit = 'kg' THEN remaining_qty ELSE 0 END), 0) AS total_kg,
             COALESCE(SUM(CASE WHEN base_unit = 'L' THEN remaining_qty ELSE 0 END), 0) AS total_l
      FROM debts
      WHERE status != 'saldado'
    ''');
    final sigRows = await db.rawQuery('''
      SELECT
        SUM(CASE WHEN is_signed = 0 OR company_signed = 0 OR delivered_to_boss = 0 THEN 1 ELSE 0 END) AS incomplete_cnt,
        COALESCE(SUM((1 - is_signed) + (1 - company_signed) + (1 - delivered_to_boss)), 0) AS missing_steps
      FROM movements
      WHERE movement_type = 'ingreso'
    ''');
    final guides = await getGuidesSummary();
    final unreadAuditCount = Sqflite.firstIntValue(await db.rawQuery('''
          SELECT COUNT(*)
          FROM movement_edit_logs
          WHERE seen_by_manager = 0
        ''')) ??
        0;

    return DashboardSummary(
      totalProducts: totalProducts,
      todayMovements: todayMovements,
      lowStockCount: lowStockCount,
      activeDebtCount: (debtRows.first['cnt'] as num?)?.toInt() ?? 0,
      activeDebtKg: ((debtRows.first['total_kg'] as num?) ?? 0).toDouble(),
      activeDebtLiters: ((debtRows.first['total_l'] as num?) ?? 0).toDouble(),
      receivedGuidesCount: guides.totalReceivedGuides,
      unsignedGuidesCount: guides.unsignedReceivedGuides,
      pendingDispatchCount: guides.pendingDispatchExits,
      incompleteEntrySignaturesCount:
          (sigRows.first['incomplete_cnt'] as num?)?.toInt() ?? 0,
      totalMissingEntrySteps:
          (sigRows.first['missing_steps'] as num?)?.toInt() ?? 0,
      unreadAuditCount: unreadAuditCount,
    );
  }

  /// Devuelve las fechas distintas (YYYY-MM-DD, orden descendente) que tienen
  /// movimientos registrados, opcionalmente filtradas por tipo.
  Future<List<String>> getDistinctMovementDates({String? movementType}) async {
    final db = await database;
    String where = '';
    final args = <Object?>[];
    if (movementType != null && movementType.isNotEmpty) {
      if (movementType == 'ingreso') {
        where = "WHERE movement_type IN ('ingreso', 'stock_inicial')";
      } else {
        where = 'WHERE movement_type = ?';
        args.add(movementType);
      }
    }
    final rows = await db.rawQuery('''
      SELECT DISTINCT date
      FROM movements
      $where
      ORDER BY date DESC
    ''', args);
    return rows
        .map((r) => (r['date'] as String?) ?? '')
        .where((d) => d.isNotEmpty)
        .toList();
  }

  // ===========================================================================
  // MAESTROS (SOLICITANTES/PROVEEDORES, CULTIVOS, FUNDOS)
  // ===========================================================================

  Future<List<Partner>> getPartners() async {
    final db = await database;
    final rows = await db.query('partners', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(Partner.fromMap).toList();
  }

  Future<int> savePartner(Partner partner) async {
    final db = await database;
    if (partner.id != null) {
      return db.update(
        'partners',
        partner.toMap(),
        where: 'id = ?',
        whereArgs: [partner.id],
      );
    }
    return db.insert(
      'partners',
      partner.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deletePartner(int id) async {
    final db = await database;
    await db.delete('partners', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<CropItem>> getCrops() async {
    final db = await database;
    final rows = await db.query('crops', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(CropItem.fromMap).toList();
  }

  Future<int> saveCrop(CropItem crop) async {
    final db = await database;
    if (crop.id != null) {
      return db.update(
        'crops',
        crop.toMap(),
        where: 'id = ?',
        whereArgs: [crop.id],
      );
    }
    return db.insert(
      'crops',
      crop.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> deleteCrop(int id) async {
    final db = await database;
    await db.delete('crops', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<FarmLocation>> getLocations() async {
    final db = await database;
    final rows = await db.query('locations', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(FarmLocation.fromMap).toList();
  }

  Future<int> saveLocation(FarmLocation loc) async {
    final db = await database;
    if (loc.id != null) {
      return db.update(
        'locations',
        loc.toMap(),
        where: 'id = ?',
        whereArgs: [loc.id],
      );
    }
    return db.insert(
      'locations',
      loc.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> deleteLocation(int id) async {
    final db = await database;
    await db.delete('locations', where: 'id = ?', whereArgs: [id]);
  }

  // ===========================================================================
  // USUARIOS, AUTENTICACIÓN Y CONTROL DE ROLES
  // ===========================================================================

  Future<List<AppUser>> getUsers({bool onlyActive = false}) async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: '''
        CASE role
          WHEN 'super_admin' THEN 1
          WHEN 'jefe_almacen' THEN 2
          ELSE 3
        END ASC,
        full_name COLLATE NOCASE ASC
      ''',
    );
    return rows.map(AppUser.fromMap).toList();
  }

  /// Lista usuarios visibles para [actor].
  /// El Jefe de Almacén nunca puede ver usuarios con rol Super Admin.
  Future<List<AppUser>> getUsersVisibleTo(AppUser actor) async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: actor.role.canSeeSuperAdmins ? null : "role != 'super_admin'",
      orderBy: '''
        CASE role
          WHEN 'super_admin' THEN 1
          WHEN 'jefe_almacen' THEN 2
          ELSE 3
        END ASC,
        full_name COLLATE NOCASE ASC
      ''',
    );
    return rows.map(AppUser.fromMap).toList();
  }

  /// Lista de usuarios operativos para selección rápida en inicio de sesión
  /// (oculta cuentas Super Admin para mantener privacidad ante Jefes y Ayudantes).
  Future<List<AppUser>> getUsersForQuickLogin() async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: "is_active = 1 AND role != 'super_admin'",
      orderBy: '''
        CASE role
          WHEN 'jefe_almacen' THEN 1
          ELSE 2
        END ASC,
        full_name COLLATE NOCASE ASC
      ''',
    );
    return rows.map(AppUser.fromMap).toList();
  }

  Future<AppUser?> getUserById(int id) async {
    final db = await database;
    final rows = await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.first);
  }

  Future<AppUser?> authenticate(String username, String pin) async {
    final db = await database;
    final normalized = username.trim().toLowerCase();
    final rows = await db.query(
      'users',
      where: 'LOWER(username) = ? AND is_active = 1',
      whereArgs: [normalized],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final user = AppUser.fromMap(rows.first);
    if (!user.verifyPin(pin)) return null;
    await saveSessionUser(user.id!);
    return user;
  }

  Future<void> saveSessionUser(int userId) async {
    final db = await database;
    await db.insert(
      'app_session',
      {
        'id': 1,
        'user_id': userId,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearSession() async {
    final db = await database;
    await db.delete('app_session');
  }

  Future<AppUser?> getCurrentSessionUser() async {
    final db = await database;
    final sessionRows = await db.query('app_session', where: 'id = 1', limit: 1);
    if (sessionRows.isEmpty) return null;
    final userId = sessionRows.first['user_id'] as int?;
    if (userId == null) return null;
    final user = await getUserById(userId);
    if (user == null || !user.isActive) {
      await clearSession();
      return null;
    }
    return user;
  }

  /// Crea un nuevo usuario validando estrictamente los permisos del usuario [actor].
  Future<AppUser> createUser({
    required AppUser actor,
    required String username,
    required String fullName,
    required UserRole role,
    required String pin,
  }) async {
    if (!actor.role.canManageRole(role)) {
      throw StateError(
        'Su rol (${actor.role.label}) no tiene permiso para crear usuarios con rol ${role.label}.',
      );
    }
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.length < 3 || cleanUsername.contains(' ')) {
      throw ArgumentError(
        'El usuario debe tener al menos 3 caracteres y sin espacios.',
      );
    }
    if (fullName.trim().isEmpty) {
      throw ArgumentError('Ingrese el nombre completo del usuario.');
    }
    if (pin.trim().length < 4) {
      throw ArgumentError('El PIN / clave debe tener al menos 4 caracteres.');
    }

    final db = await database;
    final existing = await db.query(
      'users',
      where: 'LOWER(username) = ?',
      whereArgs: [cleanUsername],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError('Ya existe un usuario con el identificador "$cleanUsername".');
    }

    final now = DateTime.now().toIso8601String();
    final newUser = AppUser(
      username: cleanUsername,
      fullName: fullName.trim(),
      role: role,
      pinHash: AppUser.hashPin(cleanUsername, pin),
      isActive: true,
      createdBy: actor.fullName,
      createdAt: now,
      updatedAt: now,
    );

    final id = await db.insert('users', newUser.toMap());
    return newUser.copyWith(id: id);
  }

  /// Actualiza datos, rol, estado o PIN de un usuario existente validando permisos de [actor].
  Future<AppUser> updateUser({
    required AppUser actor,
    required int targetUserId,
    required String fullName,
    required UserRole role,
    required bool isActive,
    String? newPin,
  }) async {
    final target = await getUserById(targetUserId);
    if (target == null) {
      throw StateError('Usuario no encontrado.');
    }
    if (!actor.role.canManageRole(target.role) || !actor.role.canManageRole(role)) {
      throw StateError(
        'Su rol (${actor.role.label}) no tiene permiso para modificar este usuario o asignar el rol ${role.label}.',
      );
    }
    if (fullName.trim().isEmpty) {
      throw ArgumentError('El nombre completo no puede estar vacío.');
    }
    if (newPin != null && newPin.trim().isNotEmpty && newPin.trim().length < 4) {
      throw ArgumentError('El nuevo PIN / clave debe tener al menos 4 caracteres.');
    }

    final db = await database;
    // Proteger al último Super Admin activo
    if (target.role == UserRole.superAdmin &&
        (!isActive || role != UserRole.superAdmin)) {
      final activeSuperAdmins = Sqflite.firstIntValue(await db.rawQuery(
            "SELECT COUNT(*) FROM users WHERE role = 'super_admin' AND is_active = 1 AND id != ?",
            [targetUserId],
          )) ??
          0;
      if (activeSuperAdmins == 0) {
        throw StateError(
          'Debe permanecer al menos un Super Admin activo en el sistema.',
        );
      }
    }

    final now = DateTime.now().toIso8601String();
    final updated = target.copyWith(
      fullName: fullName.trim(),
      role: role,
      isActive: isActive,
      pinHash: (newPin != null && newPin.trim().isNotEmpty)
          ? AppUser.hashPin(target.username, newPin)
          : target.pinHash,
      updatedAt: now,
    );

    await db.update(
      'users',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [targetUserId],
    );
    return updated;
  }

  /// Permite que cualquier usuario cambie su propio PIN verificando su PIN actual.
  Future<AppUser> changeOwnPin({
    required int userId,
    required String currentPin,
    required String newPin,
  }) async {
    final user = await getUserById(userId);
    if (user == null) {
      throw StateError('Usuario no encontrado.');
    }
    if (!user.verifyPin(currentPin)) {
      throw ArgumentError('El PIN actual es incorrecto.');
    }
    if (newPin.trim().length < 4) {
      throw ArgumentError('El nuevo PIN debe tener al menos 4 caracteres.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();
    final updated = user.copyWith(
      pinHash: AppUser.hashPin(user.username, newPin),
      updatedAt: now,
    );
    await db.update(
      'users',
      {'pin_hash': updated.pinHash, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [userId],
    );
    return updated;
  }

  /// Elimina un usuario validando permisos de [actor] y protegiendo al propio usuario y último Super Admin.
  Future<void> deleteUser({
    required AppUser actor,
    required int targetUserId,
  }) async {
    if (actor.id == targetUserId) {
      throw StateError('No puede eliminar su propio usuario con sesión activa.');
    }
    final target = await getUserById(targetUserId);
    if (target == null) return;
    if (!actor.role.canManageRole(target.role)) {
      throw StateError(
        'Su rol (${actor.role.label}) no tiene permiso para eliminar usuarios con rol ${target.role.label}.',
      );
    }

    final db = await database;
    if (target.role == UserRole.superAdmin) {
      final activeSuperAdmins = Sqflite.firstIntValue(await db.rawQuery(
            "SELECT COUNT(*) FROM users WHERE role = 'super_admin' AND is_active = 1 AND id != ?",
            [targetUserId],
          )) ??
          0;
      if (activeSuperAdmins == 0) {
        throw StateError('Debe existir al menos un Super Admin activo.');
      }
    }

    await db.delete('users', where: 'id = ?', whereArgs: [targetUserId]);
  }

  // ===========================================================================
  // CONFIGURACIÓN LOCAL (APP SETTINGS — EJ. GOOGLE DRIVE SYNC)
  // ===========================================================================

  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String? value) async {
    final db = await database;
    if (value == null) {
      await db.delete('app_settings', where: 'key = ?', whereArgs: [key]);
      return;
    }
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ===========================================================================
  // COPIA DE SEGURIDAD LOCAL Y SINCRONIZACIÓN GOOGLE DRIVE (JSON ATÓMICO)
  // ===========================================================================

  Future<String> exportBackupJson({bool includePhotos = false}) async {
    final db = await database;
    final products = await db.query('products', orderBy: 'id ASC');
    final movements = await db.query('movements', orderBy: 'id ASC');

    final Map<String, Map<String, String>> embeddedPhotos = {};
    if (includePhotos) {
      for (final row in products) {
        final photoPath = row['photo_path'] as String?;
        if (photoPath != null && photoPath.isNotEmpty) {
          final b64 = await ImageService.encodeImageToBase64(photoPath);
          if (b64 != null) {
            embeddedPhotos[photoPath] = {
              'folder': 'product_photos',
              'name': p.basename(photoPath),
              'data': b64,
            };
          }
        }
        for (final extraPath in Product.decodeExtraPhotos(row['extra_photo_paths'])) {
          if (extraPath.isNotEmpty && !embeddedPhotos.containsKey(extraPath)) {
            final b64 = await ImageService.encodeImageToBase64(extraPath);
            if (b64 != null) {
              embeddedPhotos[extraPath] = {
                'folder': 'product_photos',
                'name': p.basename(extraPath),
                'data': b64,
              };
            }
          }
        }
      }
      for (final row in movements) {
        for (final col in const ['document_photo_path', 'invoice_photo_path']) {
          final docPath = row[col] as String?;
          if (docPath != null && docPath.isNotEmpty) {
            final b64 = await ImageService.encodeImageToBase64(docPath);
            if (b64 != null) {
              embeddedPhotos[docPath] = {
                'folder': 'document_photos',
                'name': p.basename(docPath),
                'data': b64,
              };
            }
          }
        }
      }
    }

    final payload = {
      'app': 'AgroAlmacenPro',
      'schema_version': _dbVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'users': await db.query('users', orderBy: 'id ASC'),
      'products': products,
      'movements': movements,
      'debts': await db.query('debts', orderBy: 'id ASC'),
      'partners': await db.query('partners', orderBy: 'id ASC'),
      'crops': await db.query('crops', orderBy: 'id ASC'),
      'locations': await db.query('locations', orderBy: 'id ASC'),
      'warehouse_notes': await db.query('warehouse_notes', orderBy: 'id ASC'),
      'movement_edit_logs':
          await db.query('movement_edit_logs', orderBy: 'id ASC'),
      if (embeddedPhotos.isNotEmpty) 'photos': embeddedPhotos,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<void> importBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic> ||
        decoded['app'] != 'AgroAlmacenPro' ||
        decoded['products'] is! List) {
      throw const FormatException(
        'Archivo de respaldo inválido. Seleccione un backup generado por AgroAlmacén Pro.',
      );
    }

    // Restaurar fotos embebidas (si existen) y mapear rutas antiguas -> nuevas rutas locales
    final Map<String, String> remappedPaths = {};
    final rawPhotos = decoded['photos'];
    if (rawPhotos is Map<String, dynamic>) {
      for (final entry in rawPhotos.entries) {
        final info = entry.value;
        if (info is Map<String, dynamic>) {
          final b64 = info['data'] as String?;
          final folder = (info['folder'] as String?) ?? 'product_photos';
          final name = (info['name'] as String?) ?? p.basename(entry.key);
          if (b64 != null && b64.isNotEmpty) {
            final restored = await ImageService.restoreImageFromBase64(
              base64Data: b64,
              subFolder: folder,
              fileName: name,
            );
            if (restored != null) {
              remappedPaths[entry.key] = restored;
            }
          }
        }
      }
    }

    final db = await database;
    await db.transaction((txn) async {
      await txn.execute('PRAGMA foreign_keys = OFF');
      await txn.delete('debts');
      await txn.delete('movements');
      await txn.delete('products');
      await txn.delete('partners');
      await txn.delete('crops');
      await txn.delete('locations');
      await txn.delete('warehouse_notes');
      await txn.delete('movement_edit_logs');

      if (decoded['users'] is List && (decoded['users'] as List).isNotEmpty) {
        await txn.delete('users');
      }

      Future<void> insertRows(
        String table,
        dynamic list, {
        List<String> photoColumns = const [],
        List<String> photoListColumns = const [],
      }) async {
        if (list is! List) return;
        final colInfo = await txn.rawQuery('PRAGMA table_info($table)');
        final allowedCols = colInfo.map((c) => c['name'] as String).toSet();

        for (final item in list) {
          if (item is Map<String, dynamic>) {
            final filtered = <String, Object?>{};
            for (final kv in item.entries) {
              if (allowedCols.contains(kv.key)) {
                filtered[kv.key] = kv.value;
              }
            }
            for (final photoColumn in photoColumns) {
              if (filtered[photoColumn] is String) {
                final oldPath = filtered[photoColumn] as String;
                if (remappedPaths.containsKey(oldPath)) {
                  filtered[photoColumn] = remappedPaths[oldPath];
                }
              }
            }
            for (final listCol in photoListColumns) {
              if (filtered[listCol] != null) {
                final paths = Product.decodeExtraPhotos(filtered[listCol]);
                if (paths.isNotEmpty) {
                  final remapped =
                      paths.map((p) => remappedPaths[p] ?? p).toList();
                  filtered[listCol] = jsonEncode(remapped);
                }
              }
            }
            await txn.insert(table, filtered);
          }
        }
      }

      if (decoded['users'] is List && (decoded['users'] as List).isNotEmpty) {
        await insertRows('users', decoded['users']);
      }
      await insertRows(
        'products',
        decoded['products'],
        photoColumns: const ['photo_path'],
        photoListColumns: const ['extra_photo_paths'],
      );
      await insertRows(
        'movements',
        decoded['movements'],
        photoColumns: const ['document_photo_path', 'invoice_photo_path'],
      );
      await insertRows('debts', decoded['debts']);
      await insertRows('partners', decoded['partners']);
      await insertRows('crops', decoded['crops']);
      await insertRows('locations', decoded['locations']);
      await insertRows('warehouse_notes', decoded['warehouse_notes']);
      await insertRows('movement_edit_logs', decoded['movement_edit_logs']);
      await txn.execute('PRAGMA foreign_keys = ON');
    });
  }

  // ===========================================================================
  // ANOTACIONES LIBRES GENERALES CON FECHA Y HORA
  // ===========================================================================

  Future<List<WarehouseNote>> getWarehouseNotes({
    String? searchQuery,
    bool? isCompletedFilter,
    int? ownerUserId,
    String? ownerUserLabel,
  }) async {
    final db = await database;
    final rows = await db.query(
      'warehouse_notes',
      where: isCompletedFilter == null ? null : 'is_completed = ?',
      whereArgs: isCompletedFilter == null
          ? null
          : [isCompletedFilter ? 1 : 0],
      orderBy: 'is_completed ASC, created_at DESC, id DESC',
    );
    var list = rows.map(WarehouseNote.fromMap).toList();
    if (ownerUserId != null || ownerUserLabel != null) {
      list = list
          .where((n) => n.canEditBy(
                userId: ownerUserId,
                userLabel: ownerUserLabel,
              ))
          .toList();
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      return list
          .where((n) =>
              Formatters.matchesQuery(n.title ?? '', searchQuery) ||
              Formatters.matchesQuery(n.content, searchQuery) ||
              Formatters.matchesQuery(n.createdByUser ?? '', searchQuery) ||
              Formatters.matchesQuery(n.completedBy ?? '', searchQuery))
          .toList();
    }
    return list;
  }

  Future<WarehouseNote> insertWarehouseNote({
    String? title,
    required String content,
    int? createdByUserId,
    String? createdByUser,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) {
      throw ArgumentError('El contenido de la anotación no puede estar vacío.');
    }
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanTitle =
        (title == null || title.trim().isEmpty) ? null : title.trim();
    final cleanUser = (createdByUser == null || createdByUser.trim().isEmpty)
        ? null
        : createdByUser.trim();
    final id = await db.insert('warehouse_notes', {
      'title': cleanTitle,
      'content': cleanContent,
      'created_by_user_id': createdByUserId,
      'created_by_user': cleanUser,
      'created_at': now,
      'updated_at': null,
      'is_completed': 0,
      'completed_at': null,
      'completed_by': null,
    });
    return WarehouseNote(
      id: id,
      title: cleanTitle,
      content: cleanContent,
      createdByUserId: createdByUserId,
      createdByUser: cleanUser,
      createdAt: now,
      isCompleted: false,
    );
  }

  /// Edita una nota existente. Si se indican datos del usuario actor, verifica
  /// estrictamente que sea el mismo usuario que creó la nota.
  Future<void> updateWarehouseNote({
    required int id,
    String? title,
    required String content,
    int? actorUserId,
    String? actorUserLabel,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) {
      throw ArgumentError('El contenido de la anotación no puede estar vacío.');
    }
    final db = await database;
    final rows = await db.query(
      'warehouse_notes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Anotación no encontrada.');
    }
    final existing = WarehouseNote.fromMap(rows.first);
    if ((actorUserId != null || actorUserLabel != null) &&
        !existing.canEditBy(userId: actorUserId, userLabel: actorUserLabel)) {
      throw StateError('Solo el usuario que creó esta anotación puede editarla.');
    }

    final now = DateTime.now().toIso8601String();
    final cleanTitle =
        (title == null || title.trim().isEmpty) ? null : title.trim();
    await db.update(
      'warehouse_notes',
      {
        'title': cleanTitle,
        'content': cleanContent,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Marca o desmarca una nota como REALIZADA, registrando quién y cuándo lo hizo.
  Future<void> toggleWarehouseNoteCompleted({
    required int id,
    required bool isCompleted,
    String? completedByUser,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final cleanUser =
        (completedByUser == null || completedByUser.trim().isEmpty)
            ? null
            : completedByUser.trim();
    await db.update(
      'warehouse_notes',
      {
        'is_completed': isCompleted ? 1 : 0,
        'completed_at': isCompleted ? now : null,
        'completed_by': isCompleted ? cleanUser : null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteWarehouseNote(
    int id, {
    int? actorUserId,
    String? actorUserLabel,
  }) async {
    final db = await database;
    if (actorUserId != null || actorUserLabel != null) {
      final rows = await db.query(
        'warehouse_notes',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final existing = WarehouseNote.fromMap(rows.first);
      if (!existing.canEditBy(userId: actorUserId, userLabel: actorUserLabel)) {
        throw StateError(
          'Solo el usuario que creó esta anotación puede eliminarla.',
        );
      }
    }
    await db.delete('warehouse_notes', where: 'id = ?', whereArgs: [id]);
  }

  // ===========================================================================
  // HISTORIAL DE EDICIONES / ELIMINACIONES Y ESTADÍSTICAS PARA JEFE DE ALMACÉN
  // ===========================================================================

  Future<List<MovementEditLog>> getUnreadAuditLogs() async {
    final db = await database;
    final rows = await db.query(
      'movement_edit_logs',
      where: 'seen_by_manager = 0',
      orderBy: 'edited_at DESC, id DESC',
    );
    return rows.map(MovementEditLog.fromMap).toList();
  }

  Future<void> markAllAuditLogsSeen() async {
    final db = await database;
    await db.update(
      'movement_edit_logs',
      {'seen_by_manager': 1},
      where: 'seen_by_manager = 0',
    );
  }

  Future<List<MovementEditLog>> getMovementEditLogs({
    int? movementId,
    String? searchQuery,
    String? startDate,
    String? endDate,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];

    if (movementId != null) {
      whereParts.add('movement_id = ?');
      args.add(movementId);
    }
    if (startDate != null && startDate.isNotEmpty) {
      whereParts.add('SUBSTR(edited_at, 1, 10) >= ?');
      args.add(startDate);
    }
    if (endDate != null && endDate.isNotEmpty) {
      whereParts.add('SUBSTR(edited_at, 1, 10) <= ?');
      args.add(endDate);
    }

    final rows = await db.query(
      'movement_edit_logs',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'edited_at DESC, id DESC',
    );
    final list = rows.map(MovementEditLog.fromMap).toList();
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      return list
          .where((l) =>
              Formatters.matchesQuery(l.productName, searchQuery) ||
              Formatters.matchesQuery(l.editedByUser, searchQuery) ||
              Formatters.matchesQuery(l.changesSummary, searchQuery) ||
              Formatters.matchesQuery(l.movementType, searchQuery))
          .toList();
    }
    return list;
  }

  Future<PeriodStats> getPeriodStats({
    required String startDate,
    required String endDate,
  }) async {
    final db = await database;

    final summaryRows = await db.rawQuery('''
      SELECT
        SUM(CASE WHEN m.movement_type = 'ingreso' THEN 1 ELSE 0 END) AS entries_cnt,
        SUM(CASE WHEN m.movement_type = 'salida' THEN 1 ELSE 0 END) AS exits_cnt,
        COALESCE(SUM(CASE WHEN m.movement_type = 'ingreso' AND p.base_unit = 'kg' THEN m.entry_base_qty ELSE 0 END), 0) AS entries_kg,
        COALESCE(SUM(CASE WHEN m.movement_type = 'ingreso' AND p.base_unit = 'L' THEN m.entry_base_qty ELSE 0 END), 0) AS entries_l,
        COALESCE(SUM(CASE WHEN m.movement_type = 'salida' AND p.base_unit = 'kg' THEN m.exit_base_qty ELSE 0 END), 0) AS exits_kg,
        COALESCE(SUM(CASE WHEN m.movement_type = 'salida' AND p.base_unit = 'L' THEN m.exit_base_qty ELSE 0 END), 0) AS exits_l,
        COUNT(DISTINCT CASE WHEN m.movement_type = 'ingreso' THEN m.product_id END) AS distinct_in,
        COUNT(DISTINCT CASE WHEN m.movement_type = 'salida' THEN m.product_id END) AS distinct_out
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.date >= ? AND m.date <= ?
        AND m.movement_type IN ('ingreso', 'salida')
    ''', [startDate, endDate]);

    final s = summaryRows.first;
    final editsCount = Sqflite.firstIntValue(await db.rawQuery('''
          SELECT COUNT(*)
          FROM movement_edit_logs
          WHERE SUBSTR(edited_at, 1, 10) >= ? AND SUBSTR(edited_at, 1, 10) <= ?
        ''', [startDate, endDate])) ??
        0;

    final topExitRows = await db.rawQuery('''
      SELECT
        p.id AS product_id,
        p.name AS product_name,
        p.category AS category,
        p.presentation AS presentation,
        p.unit_weight AS unit_weight,
        p.presentation_unit AS presentation_unit,
        p.base_unit AS base_unit,
        COALESCE(SUM(m.exit_base_qty), 0) AS total_qty,
        COUNT(m.id) AS mov_cnt
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.movement_type = 'salida'
        AND m.date >= ? AND m.date <= ?
      GROUP BY p.id
      HAVING total_qty > 0
      ORDER BY total_qty DESC, mov_cnt DESC
    ''', [startDate, endDate]);

    final topEntryRows = await db.rawQuery('''
      SELECT
        p.id AS product_id,
        p.name AS product_name,
        p.category AS category,
        p.presentation AS presentation,
        p.unit_weight AS unit_weight,
        p.presentation_unit AS presentation_unit,
        p.base_unit AS base_unit,
        COALESCE(SUM(m.entry_base_qty), 0) AS total_qty,
        COUNT(m.id) AS mov_cnt
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.movement_type = 'ingreso'
        AND m.date >= ? AND m.date <= ?
      GROUP BY p.id
      HAVING total_qty > 0
      ORDER BY total_qty DESC, mov_cnt DESC
    ''', [startDate, endDate]);

    ProductFlowStat mapFlow(Map<String, Object?> r) {
      final uw = ((r['unit_weight'] as num?) ?? 1).toDouble();
      final pu = (r['presentation_unit'] as String?) ?? 'kg';
      return ProductFlowStat(
        productId: (r['product_id'] as num).toInt(),
        productName: (r['product_name'] as String?) ?? '',
        category: (r['category'] as String?) ?? '',
        presentation: (r['presentation'] as String?) ?? 'Saco',
        unitWeightInBase: UnitConverter.presentationToBaseWeight(uw, pu),
        baseUnit: (r['base_unit'] as String?) ?? 'kg',
        totalBaseQty: UnitConverter.roundQty(
          ((r['total_qty'] as num?) ?? 0).toDouble(),
        ),
        movementsCount: (r['mov_cnt'] as num?)?.toInt() ?? 0,
      );
    }

    final byLocRows = await db.rawQuery('''
      SELECT
        m.origin_destination AS label,
        COALESCE(SUM(CASE WHEN p.base_unit = 'kg' THEN m.exit_base_qty ELSE 0 END), 0) AS total_kg,
        COALESCE(SUM(CASE WHEN p.base_unit = 'L' THEN m.exit_base_qty ELSE 0 END), 0) AS total_l,
        COUNT(m.id) AS mov_cnt
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.movement_type = 'salida'
        AND m.date >= ? AND m.date <= ?
      GROUP BY m.origin_destination
      ORDER BY (total_kg + total_l) DESC, mov_cnt DESC
    ''', [startDate, endDate]);

    final byCropRows = await db.rawQuery('''
      SELECT
        m.crop_name AS label,
        COALESCE(SUM(CASE WHEN p.base_unit = 'kg' THEN m.exit_base_qty ELSE 0 END), 0) AS total_kg,
        COALESCE(SUM(CASE WHEN p.base_unit = 'L' THEN m.exit_base_qty ELSE 0 END), 0) AS total_l,
        COUNT(m.id) AS mov_cnt
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.movement_type = 'salida'
        AND m.date >= ? AND m.date <= ?
      GROUP BY m.crop_name
      ORDER BY (total_kg + total_l) DESC, mov_cnt DESC
    ''', [startDate, endDate]);

    GroupFlowStat mapGroup(Map<String, Object?> r) => GroupFlowStat(
          label: (r['label'] as String?) ?? 'Sin especificar',
          totalKg: UnitConverter.roundQty(
            ((r['total_kg'] as num?) ?? 0).toDouble(),
          ),
          totalLiters: UnitConverter.roundQty(
            ((r['total_l'] as num?) ?? 0).toDouble(),
          ),
          movementsCount: (r['mov_cnt'] as num?)?.toInt() ?? 0,
        );

    return PeriodStats(
      entriesCount: (s['entries_cnt'] as num?)?.toInt() ?? 0,
      exitsCount: (s['exits_cnt'] as num?)?.toInt() ?? 0,
      totalEntriesKg: UnitConverter.roundQty(
        ((s['entries_kg'] as num?) ?? 0).toDouble(),
      ),
      totalEntriesLiters: UnitConverter.roundQty(
        ((s['entries_l'] as num?) ?? 0).toDouble(),
      ),
      totalExitsKg: UnitConverter.roundQty(
        ((s['exits_kg'] as num?) ?? 0).toDouble(),
      ),
      totalExitsLiters: UnitConverter.roundQty(
        ((s['exits_l'] as num?) ?? 0).toDouble(),
      ),
      distinctProductsEntered: (s['distinct_in'] as num?)?.toInt() ?? 0,
      distinctProductsExited: (s['distinct_out'] as num?)?.toInt() ?? 0,
      editsCount: editsCount,
      topExitedProducts: topExitRows.map(mapFlow).toList(),
      topEnteredProducts: topEntryRows.map(mapFlow).toList(),
      exitsByLocation: byLocRows.map(mapGroup).toList(),
      exitsByCrop: byCropRows.map(mapGroup).toList(),
    );
  }
}

import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../models/product.dart';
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
  static const int _dbVersion = 1;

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
      ),
    );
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
        min_stock REAL NOT NULL DEFAULT 0,
        current_stock REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        date TEXT NOT NULL,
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
        created_at TEXT NOT NULL,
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
        default_crop TEXT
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

    await db.execute('CREATE INDEX idx_movements_product_date ON movements(product_id, date, id)');
    await db.execute('CREATE INDEX idx_movements_date ON movements(date)');
    await db.execute('CREATE INDEX idx_debts_product_status ON debts(product_id, status)');
  }

  Future<void> _seedInitialData(Database db) async {
    final now = DateTime.now().toIso8601String();
    final batch = db.batch();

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

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      whereParts.add('LOWER(p.name) LIKE ?');
      args.add('%${searchQuery.trim().toLowerCase()}%');
    }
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

    return rows.map(Product.fromMap).toList();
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
  // MOVIMIENTOS (KARDEX) + LÓGICA DE DEUDAS
  // ===========================================================================

  /// Registra un INGRESO en unidades de presentación (sacos, bolsas, cajas, bidones).
  /// Convierte automáticamente a la unidad base (kg o L) y actualiza el saldo.
  Future<MovementResult> recordEntry({
    required int productId,
    required String date,
    required String voucherNumber,
    required String partnerName,
    required double packagesCount,
    required String cropName,
    required String originDestination,
    String? notes,
  }) async {
    if (packagesCount <= 0) {
      throw ArgumentError('La cantidad de ingreso debe ser mayor a cero.');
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
      final entryBaseQty = UnitConverter.packagesToBase(
        packageCount: packagesCount,
        unitWeightInBase: product.unitWeightInBase,
      );

      final provisionalBalance =
          UnitConverter.roundQty(product.currentStock + entryBaseQty);

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'date': date,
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
        'created_at': now,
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

  /// Registra una SALIDA en peso/volumen total (kg, g, L o mL).
  /// Si el stock disponible es menor a lo solicitado, despacha lo disponible
  /// (dejando saldo físico en 0) y registra automáticamente la Deuda / Pendiente
  /// por la diferencia faltante.
  Future<MovementResult> recordExit({
    required int productId,
    required String date,
    required String voucherNumber,
    required String partnerName,
    required double inputQuantity,
    required String inputUnit,
    required String cropName,
    required String originDestination,
    String? notes,
    bool allowPartialAndDebt = true,
  }) async {
    if (inputQuantity <= 0) {
      throw ArgumentError('La cantidad de salida debe ser mayor a cero.');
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

      final requestedBase = UnitConverter.toBaseUnit(
        inputQuantity: inputQuantity,
        inputUnit: inputUnit,
        productBaseUnit: product.baseUnit,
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

      final movId = await txn.insert('movements', {
        'product_id': productId,
        'date': date,
        'voucher_number': voucherNumber.trim(),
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
        'created_at': now,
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

  /// Regulariza / salda total o parcialmente una deuda pendiente usando el stock actual.
  /// Genera automáticamente el movimiento de salida en el Kardex.
  Future<KardexMovement> settleDebt({
    required int debtId,
    required double settleBaseQty,
    required String date,
    required String voucherNumber,
    String? notes,
  }) async {
    if (settleBaseQty <= 0) {
      throw ArgumentError('La cantidad a entregar debe ser mayor a cero.');
    }

    final db = await database;
    final now = DateTime.now().toIso8601String();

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
        'created_at': now,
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

      await _recalculateProductKardex(txn, debt.productId, now);

      return _getMovementByIdTxn(txn, movId);
    });
  }

  /// Elimina un movimiento y recalcula el saldo histórico del producto.
  Future<void> deleteMovement(int movementId) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'movements',
        where: 'id = ?',
        whereArgs: [movementId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final productId = rows.first['product_id'] as int;

      // Si el movimiento generó una deuda, la eliminamos también si aún no tuvo pagos parciales
      await txn.delete(
        'debts',
        where: 'source_movement_id = ? AND remaining_qty = original_qty',
        whereArgs: [movementId],
      );

      await txn.delete('movements', where: 'id = ?', whereArgs: [movementId]);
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
             p.base_unit AS product_base_unit
      FROM movements m
      JOIN products p ON p.id = m.product_id
      WHERE m.id = ?
      LIMIT 1
    ''', [id]);
    return KardexMovement.fromMap(rows.first);
  }

  Future<List<KardexMovement>> getMovements({
    int? productId,
    String? movementType,
    String? startDate,
    String? endDate,
    String? category,
    String? cropName,
    String? locationName,
    String? partnerName,
    String? searchQuery,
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
      whereParts.add('m.movement_type = ?');
      args.add(movementType);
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
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = '%${searchQuery.trim().toLowerCase()}%';
      whereParts.add(
        '(LOWER(p.name) LIKE ? OR LOWER(m.voucher_number) LIKE ? OR LOWER(m.partner_name) LIKE ? OR LOWER(m.origin_destination) LIKE ?)',
      );
      args.addAll([q, q, q, q]);
    }

    final whereClause =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final orderDir = ascending ? 'ASC' : 'DESC';
    final limitClause = limit != null ? 'LIMIT $limit' : '';

    final rows = await db.rawQuery('''
      SELECT m.*,
             p.name AS product_name,
             p.category AS product_category,
             p.presentation AS product_presentation,
             p.base_unit AS product_base_unit
      FROM movements m
      JOIN products p ON p.id = m.product_id
      $whereClause
      ORDER BY m.date $orderDir, m.id $orderDir
      $limitClause
    ''', args);

    return rows.map(KardexMovement.fromMap).toList();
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

    return DashboardSummary(
      totalProducts: totalProducts,
      todayMovements: todayMovements,
      lowStockCount: lowStockCount,
      activeDebtCount: (debtRows.first['cnt'] as num?)?.toInt() ?? 0,
      activeDebtKg: ((debtRows.first['total_kg'] as num?) ?? 0).toDouble(),
      activeDebtLiters: ((debtRows.first['total_l'] as num?) ?? 0).toDouble(),
    );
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
  // COPIA DE SEGURIDAD LOCAL (EXPORTAR / IMPORTAR JSON ATÓMICO)
  // ===========================================================================

  Future<String> exportBackupJson() async {
    final db = await database;
    final payload = {
      'app': 'AgroAlmacenPro',
      'schema_version': _dbVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'products': await db.query('products', orderBy: 'id ASC'),
      'movements': await db.query('movements', orderBy: 'id ASC'),
      'debts': await db.query('debts', orderBy: 'id ASC'),
      'partners': await db.query('partners', orderBy: 'id ASC'),
      'crops': await db.query('crops', orderBy: 'id ASC'),
      'locations': await db.query('locations', orderBy: 'id ASC'),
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

    final db = await database;
    await db.transaction((txn) async {
      await txn.execute('PRAGMA foreign_keys = OFF');
      await txn.delete('debts');
      await txn.delete('movements');
      await txn.delete('products');
      await txn.delete('partners');
      await txn.delete('crops');
      await txn.delete('locations');

      Future<void> insertRows(String table, dynamic list) async {
        if (list is! List) return;
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            await txn.insert(table, item);
          }
        }
      }

      await insertRows('products', decoded['products']);
      await insertRows('movements', decoded['movements']);
      await insertRows('debts', decoded['debts']);
      await insertRows('partners', decoded['partners']);
      await insertRows('crops', decoded['crops']);
      await insertRows('locations', decoded['locations']);
      await txn.execute('PRAGMA foreign_keys = ON');
    });
  }
}

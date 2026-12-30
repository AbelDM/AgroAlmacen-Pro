import 'package:agro_almacen_pro/database/database_helper.dart';
import 'package:agro_almacen_pro/models/app_user.dart';
import 'package:agro_almacen_pro/services/drive_sync_service.dart';
import 'package:agro_almacen_pro/services/report_service.dart';
import 'package:agro_almacen_pro/services/unit_converter.dart';
import 'package:agro_almacen_pro/services/update_service.dart';
import 'package:agro_almacen_pro/theme/app_theme.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  Future<DatabaseHelper> createInMemoryDb() async {
    return DatabaseHelper.forTest(
      customDatabaseFactory: databaseFactoryFfi,
      customPath: inMemoryDatabasePath,
    );
  }

  group('UnitConverter', () {
    test('convierte sacos, gramos y litros correctamente', () {
      expect(
        UnitConverter.packagesToBase(packageCount: 4, unitWeightInBase: 50),
        200.0,
      );
      expect(
        UnitConverter.toBaseUnit(
          inputQuantity: 500,
          inputUnit: 'g',
          productBaseUnit: 'kg',
        ),
        0.5,
      );
      expect(
        UnitConverter.toBaseUnit(
          inputQuantity: 12.5,
          inputUnit: 'L',
          productBaseUnit: 'L',
        ),
        12.5,
      );
      expect(
        UnitConverter.baseToPackages(baseQuantity: 175, unitWeightInBase: 50),
        3.5,
      );
      expect(
        () => UnitConverter.toBaseUnit(
          inputQuantity: 5,
          inputUnit: 'L',
          productBaseUnit: 'kg',
        ),
        throwsArgumentError,
      );
    });
  });

  group('DatabaseHelper - Seed Data, Kardex, Deudas y Backup', () {
    test('precarga los 30 productos exactos y maestros iniciales', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final products = await db.getProducts();
      expect(products.length, 30);

      final ferts = products.where((p) => p.category == 'Fertilizante').toList();
      final agros = products.where((p) => p.category == 'Agroquímico').toList();
      expect(ferts.length, 27);
      expect(agros.length, 3);

      final urea = products.firstWhere((p) => p.name == 'Urea');
      expect(urea.presentation, 'Saco');
      expect(urea.unitWeight, 50);
      expect(urea.baseUnit, 'kg');

      final ultraferro = products.firstWhere((p) => p.name == 'Ultraferro');
      expect(ultraferro.unitWeight, 12.5);

      final vitaris = products.firstWhere((p) => p.name == 'Vitaris');
      expect(vitaris.presentation, 'Bidón');
      expect(vitaris.unitWeight, 20);
      expect(vitaris.baseUnit, 'L');

      final partners = await db.getPartners();
      expect(partners.map((p) => p.name), containsAll(['Ing. Mariela', 'Ing. Noni Nony']));

      final crops = await db.getCrops();
      expect(crops.map((c) => c.name), containsAll(['Cebolla', 'Almácigo']));

      final locations = await db.getLocations();
      expect(locations.map((l) => l.name), containsAll(['Fundo Cayma', 'Fundo Posada']));
    });

    test('flujo completo: ingreso en sacos, salida en gramos, faltante con deuda y saldado parcial/total', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final products = await db.getProducts();
      final urea = products.firstWhere((p) => p.name == 'Urea'); // Saco 50 kg

      // 1. Ingreso de 2 sacos = +100 kg
      final entry1 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-10',
        voucherNumber: 'G-001',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 2,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );
      expect(entry1.movement.entryBaseQty, 100.0);
      expect(entry1.movement.balanceAfter, 100.0);

      // 2. Salida de 40 kg -> saldo queda en 60 kg
      final exit1 = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-11',
        voucherNumber: 'G-002',
        partnerName: 'Ing. Mariela',
        inputQuantity: 40,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );
      expect(exit1.createdDebt, isNull);
      expect(exit1.movement.balanceAfter, 60.0);

      // 3. Salida solicitada de 100 kg cuando solo hay 60 kg -> despacha 60 kg, saldo 0, deuda 40 kg
      final exitShortage = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-12',
        voucherNumber: 'G-003',
        partnerName: 'Ing. Noni Nony',
        inputQuantity: 100,
        inputUnit: 'kg',
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      expect(exitShortage.movement.exitBaseQty, 60.0);
      expect(exitShortage.movement.balanceAfter, 0.0);
      expect(exitShortage.createdDebt, isNotNull);
      expect(exitShortage.createdDebt!.originalQty, 40.0);
      expect(exitShortage.createdDebt!.remainingQty, 40.0);
      expect(exitShortage.createdDebt!.status, 'pendiente');

      // 4. Llega nueva compra de 2 sacos (100 kg) -> debe avisar deuda activa de 40 kg
      final entry2 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-15',
        voucherNumber: 'G-004',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 2,
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      expect(entry2.hasOpenDebts, isTrue);
      expect(entry2.activeProductDebtCount, 1);
      expect(entry2.activeProductDebtTotal, 40.0);
      expect(entry2.movement.balanceAfter, 100.0);

      // 5. Regularización parcial de 15 kg
      final debtId = exitShortage.createdDebt!.id!;
      final settle1 = await db.settleDebt(
        debtId: debtId,
        settleBaseQty: 15,
        date: '2026-12-16',
        voucherNumber: 'G-003-REG1',
      );
      expect(settle1.balanceAfter, 85.0);

      var debts = await db.getDebts(onlyActive: true, productId: urea.id!);
      expect(debts.length, 1);
      expect(debts.first.status, 'parcial');
      expect(debts.first.remainingQty, 25.0);

      // 6. Regularización total de los 25 kg restantes
      final settle2 = await db.settleDebt(
        debtId: debtId,
        settleBaseQty: 25,
        date: '2026-12-17',
        voucherNumber: 'G-003-REG2',
      );
      expect(settle2.balanceAfter, 60.0);

      debts = await db.getDebts(onlyActive: true, productId: urea.id!);
      expect(debts, isEmpty);

      // 7. Salida en gramos (500 g = 0.5 kg) -> saldo 59.5 kg
      final exitGrams = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-18',
        voucherNumber: 'G-005',
        partnerName: 'Ing. Mariela',
        inputQuantity: 500,
        inputUnit: 'g',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );
      expect(exitGrams.movement.exitBaseQty, 0.5);
      expect(exitGrams.movement.balanceAfter, 59.5);

      // 8. Exportar respaldo JSON y restaurar en otra BD limpia
      final backupJson = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(backupJson);

      final restoredUrea = await db2.getProductById(urea.id!);
      expect(restoredUrea?.currentStock, 59.5);
      final restoredMovs = await db2.getMovements(productId: urea.id!);
      expect(restoredMovs.length, 7);
    });

    test('genera archivos PDF y Excel (.xlsx) válidos para los 3 tipos de reporte', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final products = await db.getProducts();
      final urea = products.firstWhere((p) => p.name == 'Urea');
      await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-20',
        voucherNumber: 'G-100',
        partnerName: 'Proveedor Norte',
        packagesCount: 1,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );
      await db.recordExit(
        productId: urea.id!,
        date: '2026-12-21',
        voucherNumber: 'G-101',
        partnerName: 'Ing. Mariela',
        inputQuantity: 80,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );

      final movs = await db.getMovements(ascending: true);
      final prods = await db.getProducts();
      final debts = await db.getDebts(onlyActive: false);

      // PDF headers start with %PDF (0x25 0x50 0x44 0x46)
      final kardexPdf = await ReportService.buildKardexPdf(
        movements: movs,
        periodLabel: 'Diciembre 2026',
        filtersSummary: 'Todos',
      );
      expect(kardexPdf.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);

      final stockPdf = await ReportService.buildStockPdf(
        products: prods,
        filtersSummary: 'Todos',
      );
      expect(stockPdf.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);

      final debtsPdf = await ReportService.buildDebtsPdf(
        debts: debts,
        periodLabel: 'Diciembre 2026',
        filtersSummary: 'Todos',
      );
      expect(debtsPdf.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);

      // XLSX files are ZIP archives starting with PK (0x50 0x4B)
      final kardexXlsx = ReportService.buildKardexExcel(
        movements: movs,
        periodLabel: 'Diciembre 2026',
      );
      expect(kardexXlsx.sublist(0, 2), [0x50, 0x4B]);

      final stockXlsx = ReportService.buildStockExcel(products: prods);
      expect(stockXlsx.sublist(0, 2), [0x50, 0x4B]);

      final debtsXlsx = ReportService.buildDebtsExcel(
        debts: debts,
        periodLabel: 'Diciembre 2026',
      );
      expect(debtsXlsx.sublist(0, 2), [0x50, 0x4B]);
    });

    test('sistema de 3 usuarios, roles, permisos y creación controlada', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      // 1. Precarga exacta de los 3 usuarios iniciales
      final users = await db.getUsers();
      expect(users.length, 3);
      expect(users.map((u) => u.username), containsAll(['admin', 'jefe', 'ayudante']));

      // 2. Autenticación y persistencia de sesión
      expect(await db.authenticate('admin', '0000'), isNull);
      final superAdmin = await db.authenticate('admin', '1234');
      expect(superAdmin, isNotNull);
      expect(superAdmin!.role, UserRole.superAdmin);
      expect((await db.getCurrentSessionUser())?.username, 'admin');

      final jefe = await db.authenticate('jefe', '1234');
      expect(jefe, isNotNull);
      expect(jefe!.role, UserRole.warehouseManager);

      final ayudante = await db.authenticate('ayudante', '1234');
      expect(ayudante, isNotNull);
      expect(ayudante!.role, UserRole.warehouseAssistant);

      // 3. Matriz de permisos por rol
      expect(superAdmin.role.canManageProducts, isTrue);
      expect(superAdmin.role.canManageUsers, isTrue);
      expect(superAdmin.role.canRestoreBackup, isTrue);
      expect(superAdmin.role.assignableRoles.length, 3);

      expect(jefe.role.canManageProducts, isTrue);
      expect(jefe.role.canViewAndExportReports, isTrue);
      expect(jefe.role.canManageUsers, isTrue);
      expect(jefe.role.assignableRoles, [UserRole.warehouseAssistant]);
      expect(jefe.role.canRestoreBackup, isFalse);

      expect(ayudante.role.canRegisterMovements, isTrue);
      expect(ayudante.role.canViewAndExportReports, isTrue);
      expect(ayudante.role.canManageProducts, isFalse);
      expect(ayudante.role.canDeleteMovements, isTrue);
      expect(ayudante.role.canManageUsers, isFalse);

      // 4. Jefe de Almacén puede crear ayudantes, pero NO jefes ni super admins
      final nuevoAyudante = await db.createUser(
        actor: jefe,
        username: 'ayudante2',
        fullName: 'Luis Mamani',
        role: UserRole.warehouseAssistant,
        pin: '5678',
      );
      expect(nuevoAyudante.role, UserRole.warehouseAssistant);
      expect(await db.authenticate('ayudante2', '5678'), isNotNull);

      await expectLater(
        db.createUser(
          actor: jefe,
          username: 'jefe2',
          fullName: 'Otro Jefe',
          role: UserRole.warehouseManager,
          pin: '5678',
        ),
        throwsStateError,
      );
      await expectLater(
        db.createUser(
          actor: jefe,
          username: 'admin2',
          fullName: 'Otro Admin',
          role: UserRole.superAdmin,
          pin: '5678',
        ),
        throwsStateError,
      );

      // 5. Ayudante de Almacén no puede crear ningún usuario
      await expectLater(
        db.createUser(
          actor: ayudante,
          username: 'ayudante3',
          fullName: 'No permitido',
          role: UserRole.warehouseAssistant,
          pin: '5678',
        ),
        throwsStateError,
      );

      // 6. Super Admin puede crear cualquier rol y protege al último Super Admin activo
      final nuevoJefe = await db.createUser(
        actor: superAdmin,
        username: 'jefe2',
        fullName: 'Ana Torres',
        role: UserRole.warehouseManager,
        pin: '4321',
      );
      expect(nuevoJefe.role, UserRole.warehouseManager);

      await expectLater(
        db.updateUser(
          actor: superAdmin,
          targetUserId: superAdmin.id!,
          fullName: superAdmin.fullName,
          role: UserRole.superAdmin,
          isActive: false,
        ),
        throwsStateError,
      );

      // 7. Cambio de propio PIN y auditoría en movimientos
      await db.changeOwnPin(
        userId: ayudante.id!,
        currentPin: '1234',
        newPin: '9999',
      );
      expect(await db.authenticate('ayudante', '1234'), isNull);
      expect(await db.authenticate('ayudante', '9999'), isNotNull);

      final urea = (await db.getProducts()).firstWhere((p) => p.name == 'Urea');
      final mov = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-22',
        voucherNumber: 'G-777',
        partnerName: 'AgroProveedor',
        packagesCount: 1,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: '${nuevoAyudante.fullName} (${nuevoAyudante.role.label})',
      );
      expect(mov.movement.createdByUser, 'Luis Mamani (Ayudante de Almacén)');

      // 8. El Jefe de Almacén nunca debe ver cuentas Super Admin ni en usuarios ni en acceso rápido
      expect(jefe.role.canSeeSuperAdmins, isFalse);
      final visibleToJefe = await db.getUsersVisibleTo(jefe);
      expect(visibleToJefe.any((u) => u.role == UserRole.superAdmin), isFalse);
      expect(visibleToJefe.any((u) => u.username == 'jefe'), isTrue);
      expect(visibleToJefe.any((u) => u.username == 'ayudante'), isTrue);

      final quickLoginUsers = await db.getUsersForQuickLogin();
      expect(quickLoginUsers.any((u) => u.role == UserRole.superAdmin), isFalse);

      final visibleToSuper = await db.getUsersVisibleTo(superAdmin);
      expect(visibleToSuper.any((u) => u.role == UserRole.superAdmin), isTrue);
    });

    test('stock inicial por única vez (Jefe por peso total), cálculo de sacos + sobrantes y operación del Ayudante', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final jefe = (await db.authenticate('jefe', '1234'))!;
      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      final urea = (await db.getProducts()).firstWhere((p) => p.name == 'Urea'); // 50 kg

      // Separación de permisos: Jefe carga stock inicial, Ayudante registra ingresos/salidas
      expect(jefe.role.canSetInitialStock, isTrue);
      expect(jefe.role.canRegisterMovements, isFalse);
      expect(ayudante.role.canSetInitialStock, isFalse);
      expect(ayudante.role.canRegisterMovements, isTrue);

      // Ayudante no puede ingresar stock inicial
      await expectLater(
        db.setInitialStock(
          actor: ayudante,
          productId: urea.id!,
          inputQuantity: 175,
          inputUnit: 'kg',
          date: '2026-12-22',
        ),
        throwsStateError,
      );

      // Jefe ingresa 175 kg por peso total -> 3 sacos + 25 kg sobrantes
      final initRes = await db.setInitialStock(
        actor: jefe,
        productId: urea.id!,
        inputQuantity: 175,
        inputUnit: 'kg',
        date: '2026-12-22',
      );
      expect(initRes.movement.isInitialStock, isTrue);
      expect(initRes.movement.balanceAfter, 175.0);

      var prod = (await db.getProductById(urea.id!))!;
      expect(prod.initialStockSet, isTrue);
      expect(prod.currentStock, 175.0);
      expect(prod.fullPackagesCount, 3);
      expect(prod.remainderBaseQty, 25.0);
      expect(prod.stockBreakdownLabel, '3 sacos + 25 kg');

      // Jefe NO puede volver a ingresar stock inicial para el mismo producto
      await expectLater(
        db.setInitialStock(
          actor: jefe,
          productId: urea.id!,
          inputQuantity: 200,
          inputUnit: 'kg',
          date: '2026-12-22',
        ),
        throwsStateError,
      );

      // Jefe NO puede eliminar el registro de stock inicial
      await expectLater(
        db.deleteMovement(initRes.movement.id!, actor: jefe),
        throwsStateError,
      );

      // A partir del stock inicial, el Ayudante registra ingreso (+1 saco = +50 kg -> 225 kg)
      await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-23',
        voucherNumber: 'G-501',
        partnerName: 'Proveedor Agrícola',
        packagesCount: 1,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: '${ayudante.fullName} (${ayudante.role.label})',
      );
      prod = (await db.getProductById(urea.id!))!;
      expect(prod.currentStock, 225.0);
      expect(prod.stockBreakdownLabel, '4 sacos + 25 kg');

      // Ayudante registra salida de 40 kg -> 185 kg (3 sacos + 35 kg)
      await db.recordExit(
        productId: urea.id!,
        date: '2026-12-24',
        voucherNumber: 'G-502',
        partnerName: 'Ing. Mariela',
        inputQuantity: 40,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: '${ayudante.fullName} (${ayudante.role.label})',
      );
      prod = (await db.getProductById(urea.id!))!;
      expect(prod.currentStock, 185.0);
      expect(prod.fullPackagesCount, 3);
      expect(prod.remainderBaseQty, 35.0);
      expect(prod.stockBreakdownLabel, '3 sacos + 35 kg');

      // Verificar formato exacto sin sobrantes
      expect(
        Formatters.packagesBreakdown(
          totalBaseQty: 150,
          unitWeightInBase: 50,
          presentation: 'Saco',
          baseUnit: 'kg',
        ),
        '3 sacos exactos',
      );
    });

    test('UpdateService compara versiones semánticas correctamente', () {
      expect(UpdateService.compareVersions('1.2.0', '1.1.1'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.2.0', '1.2.0'), 0);
      expect(UpdateService.compareVersions('1.1.9', '1.2.0'), lessThan(0));
      expect(UpdateService.compareVersions('2.0.0', '1.9.9'), greaterThan(0));
    });

    test('Calculadora de Pesaje calcula sacos cerrados, suelto, tara y faltante', () {
      // 135.5 kg de Urea (saco 50 kg), stock 200 kg, tara de balde 1.2 kg
      final ok = UnitConverter.calculateWeighing(
        targetBaseQty: 135.5,
        unitWeightInBase: 50,
        currentStockBase: 200,
        tareBaseQty: 1.2,
      );
      expect(ok.fullPackages, 2);
      expect(ok.fullPackagesBaseQty, 100.0);
      expect(ok.looseBaseQty, 35.5);
      expect(ok.looseSubUnitQty, 35500.0);
      expect(ok.looseGrossWithTare, 36.7);
      expect(ok.isShortage, isFalse);
      expect(ok.remainingStockAfter, 64.5);

      // Pedido mayor al stock actual -> detecta faltante exacto
      final shortage = UnitConverter.calculateWeighing(
        targetBaseQty: 80,
        unitWeightInBase: 25,
        currentStockBase: 55,
      );
      expect(shortage.fullPackages, 3);
      expect(shortage.looseBaseQty, 5.0);
      expect(shortage.isShortage, isTrue);
      expect(shortage.shortageBaseQty, 25.0);
      expect(shortage.remainingStockAfter, 0.0);
    });

    test('fotos de guías/solicitudes, control de firmas, estado de despacho y settings Drive', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final urea = (await db.getProducts()).firstWhere((p) => p.name == 'Urea');

      // 1. Ingreso con foto de factura del proveedor y SIN firmar aún
      final entry1 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-22',
        voucherNumber: 'F001-0098',
        partnerName: 'AgroInsumos SAC',
        packagesCount: 2,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        documentPhotoPath: '/tmp/factura_0098.jpg',
        documentType: 'factura_proveedor',
        isSigned: false,
      );
      expect(entry1.movement.documentPhotoPath, '/tmp/factura_0098.jpg');
      expect(entry1.movement.documentType, 'factura_proveedor');
      expect(entry1.movement.isSigned, isFalse);

      // 2. Ingreso con guía ya firmada
      await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-22',
        voucherNumber: 'GR-0050',
        partnerName: 'AgroInsumos SAC',
        packagesCount: 1,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        documentType: 'guia_proveedor',
        isSigned: true,
      );

      var guides = await db.getGuidesSummary();
      expect(guides.totalReceivedGuides, 2);
      expect(guides.signedReceivedGuides, 1);
      expect(guides.unsignedReceivedGuides, 1);
      expect(guides.totalDocumentsWithPhoto, 1);

      // 3. Firmar la primera guía -> 2 firmadas, 0 sin firmar
      await db.updateMovementSignature(
        movementId: entry1.movement.id!,
        isSigned: true,
        actorLabel: 'Ayudante de Almacén',
      );
      guides = await db.getGuidesSummary();
      expect(guides.signedReceivedGuides, 2);
      expect(guides.unsignedReceivedGuides, 0);

      // 4. Salida con foto de solicitud marcada inicialmente como pendiente de despacho
      final exitPending = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-22',
        voucherNumber: 'SOL-010',
        partnerName: 'Ing. Mariela',
        inputQuantity: 50,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        documentPhotoPath: '/tmp/solicitud_010.jpg',
        markDispatched: false,
      );
      expect(exitPending.movement.isDispatchPending, isTrue);
      expect(exitPending.movement.documentPhotoPath, '/tmp/solicitud_010.jpg');

      // Marcarla como despachada con éxito
      await db.updateMovementDispatchStatus(
        movementId: exitPending.movement.id!,
        status: 'despachado',
        actorLabel: 'Ayudante de Almacén',
      );
      final updatedExit = (await db.getMovements(
        productId: urea.id!,
        searchQuery: 'SOL-010',
      ))
          .first;
      expect(updatedExit.isDispatchedSuccessfully, isTrue);

      // 5. Salida con stock insuficiente -> marcada automáticamente con_deuda y bloqueada de despachado manual
      final exitDebt = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-22',
        voucherNumber: 'SOL-011',
        partnerName: 'Ing. Noni Nony',
        inputQuantity: 150,
        inputUnit: 'kg',
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      expect(exitDebt.movement.isDispatchWithDebt, isTrue);
      await expectLater(
        db.updateMovementDispatchStatus(
          movementId: exitDebt.movement.id!,
          status: 'despachado',
        ),
        throwsStateError,
      );

      // 6. Al ingresar nuevo stock y saldar toda la deuda, la salida original pasa a despachado automáticamente
      await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-23',
        voucherNumber: 'GR-0051',
        partnerName: 'AgroInsumos SAC',
        packagesCount: 2,
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      await db.settleDebt(
        debtId: exitDebt.createdDebt!.id!,
        settleBaseQty: 50,
        date: '2026-12-23',
        voucherNumber: 'SOL-011-REG',
      );
      final resolvedExit = (await db.getMovements(
        productId: urea.id!,
        searchQuery: 'SOL-011',
      ))
          .firstWhere((m) => m.voucherNumber == 'SOL-011');
      expect(resolvedExit.isDispatchedSuccessfully, isTrue);

      // 7. Persistencia de settings locales (Google Drive URI & timestamp)
      await db.setSetting('drive_file_name', 'AgroAlmacen_DriveSync.json');
      expect(await db.getSetting('drive_file_name'), 'AgroAlmacen_DriveSync.json');
      await db.setSetting('drive_file_name', null);
      expect(await db.getSetting('drive_file_name'), isNull);

      // 8. Backup & Restore mantiene firmas, estados y rutas de documentos
      final json = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(json);
      final restoredGuides = await db2.getGuidesSummary();
      expect(restoredGuides.totalReceivedGuides, 3);
      expect(restoredGuides.signedReceivedGuides, 2);
      expect(restoredGuides.totalDocumentsWithPhoto, 2);
    });

    test('salidas por presentaciones enteras sin comprobante, doble foto Guía+Factura y permisos Drive Ayudante', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      expect(ayudante.role.canExportBackup, isTrue);

      final products = await db.getProducts();
      final urea = products.firstWhere((p) => p.name == 'Urea'); // Saco 50 kg
      final vitaris = products.firstWhere((p) => p.name == 'Vitaris'); // Bidón 20 L

      // 1. Ingreso con AMBAS fotos: Guía de Remisión + Factura del proveedor
      final entryBoth = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-23',
        voucherNumber: 'GR-0200 / F001-88',
        partnerName: 'AgroInsumos SAC',
        packagesCount: 5, // 250 kg
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        documentPhotoPath: '/tmp/guia_200.jpg',
        invoicePhotoPath: '/tmp/factura_88.jpg',
        isSigned: true,
      );
      expect(entryBoth.movement.hasDocumentPhoto, isTrue);
      expect(entryBoth.movement.hasInvoicePhoto, isTrue);
      expect(entryBoth.movement.documentPhotosCount, 2);
      expect(entryBoth.movement.documentType, 'guia_y_factura');
      expect(entryBoth.movement.documentTypeLabel, 'Guía y Factura');

      // 2. Salida de Urea en SACOS ENTEROS (3 sacos = 150 kg) SIN Nro. Comprobante
      final exitSacos = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-23',
        partnerName: 'Ing. Mariela',
        inputQuantity: 3,
        inputUnit: 'Saco',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
      );
      expect(exitSacos.movement.hasVoucherNumber, isFalse);
      expect(exitSacos.movement.exitInputQty, 3.0);
      expect(exitSacos.movement.exitInputUnit, 'Saco');
      expect(exitSacos.movement.exitBaseQty, 150.0);
      expect(exitSacos.movement.balanceAfter, 100.0);
      expect(exitSacos.createdDebt, isNull);

      // 3. Salida de Vitaris en BIDONES ENTEROS (2 bidones = 40 L) cuando hay 1 bidón (20 L) -> deuda 20 L
      await db.recordEntry(
        productId: vitaris.id!,
        date: '2026-12-23',
        voucherNumber: 'GR-0201',
        partnerName: 'AgroQuim SAC',
        packagesCount: 1, // 20 L
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      final exitBidones = await db.recordExit(
        productId: vitaris.id!,
        date: '2026-12-23',
        partnerName: 'Ing. Noni Nony',
        inputQuantity: 2,
        inputUnit: 'Bidón',
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
      );
      expect(exitBidones.movement.exitBaseQty, 20.0);
      expect(exitBidones.createdDebt, isNotNull);
      expect(exitBidones.createdDebt!.remainingQty, 20.0);

      // 4. Adjuntar foto de factura posteriormente a un ingreso sin foto
      final entryMov = (await db.getMovements(
        productId: vitaris.id!,
        movementType: 'ingreso',
      ))
          .first;
      await db.updateMovementInvoicePhoto(
        movementId: entryMov.id!,
        invoicePhotoPath: '/tmp/factura_vitaris.jpg',
      );
      final updatedVitarisEntry = (await db.getMovements(
        productId: vitaris.id!,
        movementType: 'ingreso',
      ))
          .first;
      expect(updatedVitarisEntry.hasInvoicePhoto, isTrue);
      expect(updatedVitarisEntry.documentType, 'factura_proveedor');

      // 5. Respaldo y restauración conserva ambas columnas de foto
      final backupJson = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(backupJson);
      final restoredEntry = (await db2.getMovements(
        productId: urea.id!,
        movementType: 'ingreso',
      ))
          .first;
      expect(restoredEntry.documentPhotoPath, '/tmp/guia_200.jpg');
      expect(restoredEntry.invoicePhotoPath, '/tmp/factura_88.jpg');
    });

    test('v1.5.0: doble firma en ingresos (Proveedor + Empresa), entrega al Jefe, registro de firmante y backup JSON', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      final jefe = (await db.authenticate('jefe', '1234'))!;
      final ayudanteLabel = '${ayudante.fullName} (${ayudante.role.label})';
      final jefeLabel = '${jefe.fullName} (${jefe.role.label})';

      final urea = (await db.getProducts()).firstWhere((p) => p.name == 'Urea');

      // 1. Ayudante recibe producto y firma Paso 1 (para el proveedor)
      final entry1 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-24',
        voucherNumber: 'GR-0501',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 3,
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: ayudanteLabel,
        isSigned: true,
      );
      expect(entry1.movement.isSigned, isTrue);
      expect(entry1.movement.signedBy, ayudanteLabel);
      expect(entry1.movement.signedAt, isNotNull);
      expect(entry1.movement.companySigned, isFalse);
      expect(entry1.movement.deliveredToBoss, isFalse);
      expect(entry1.movement.isEntryWorkflowComplete, isFalse);

      // 2. Ayudante firma Paso 2 (para la empresa) y marca Paso 3 (entregado firmado al Jefe)
      await db.updateMovementCompanySignature(
        movementId: entry1.movement.id!,
        companySigned: true,
        actorLabel: ayudanteLabel,
      );
      await db.updateMovementBossDelivery(
        movementId: entry1.movement.id!,
        deliveredToBoss: true,
        actorLabel: ayudanteLabel,
      );

      final mov1Updated = (await db.getMovements(
        productId: urea.id!,
        searchQuery: 'GR-0501',
      ))
          .first;
      expect(mov1Updated.companySigned, isTrue);
      expect(mov1Updated.companySignedBy, ayudanteLabel);
      expect(mov1Updated.companySignedAt, isNotNull);
      expect(mov1Updated.deliveredToBoss, isTrue);
      expect(mov1Updated.deliveredToBossBy, ayudanteLabel);
      expect(mov1Updated.deliveredToBossAt, isNotNull);
      expect(mov1Updated.isEntryWorkflowComplete, isTrue);

      // 3. Un segundo ingreso donde el Jefe de Almacén firma para proveedor y empresa,
      //    y queda pendiente de entrega/archivo final
      final entry2 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-24',
        voucherNumber: 'GR-0502',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 2,
        cropName: 'Almácigo',
        originDestination: 'Fundo Posada',
        createdByUser: jefeLabel,
        isSigned: true,
        companySigned: true,
        deliveredToBoss: false,
      );
      expect(entry2.movement.signedBy, jefeLabel);
      expect(entry2.movement.companySignedBy, jefeLabel);
      expect(entry2.movement.deliveredToBoss, isFalse);
      expect(entry2.movement.isEntryWorkflowComplete, isFalse);

      // 4. Verificar contadores de GuidesSummary y filtros específicos
      final summary = await db.getGuidesSummary();
      expect(summary.totalReceivedGuides, 2);
      expect(summary.signedReceivedGuides, 2);
      expect(summary.companySignedGuides, 2);
      expect(summary.deliveredToBossGuides, 1);
      expect(summary.pendingBossDeliveryGuides, 1);

      final pendingBoss = await db.getMovements(
        movementType: 'ingreso',
        includeInitialStockInEntries: false,
        deliveredToBossFilter: false,
      );
      expect(pendingBoss.length, 1);
      expect(pendingBoss.first.voucherNumber, 'GR-0502');

      // 5. Respaldo JSON y restauración conserva las 6 nuevas columnas v6
      final json = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(json);

      final restored1 = (await db2.getMovements(searchQuery: 'GR-0501')).first;
      expect(restored1.isEntryWorkflowComplete, isTrue);
      expect(restored1.signedBy, ayudanteLabel);
      expect(restored1.companySignedBy, ayudanteLabel);
      expect(restored1.deliveredToBossBy, ayudanteLabel);

      final restored2 = (await db2.getMovements(searchQuery: 'GR-0502')).first;
      expect(restored2.signedBy, jefeLabel);
      expect(restored2.companySignedBy, jefeLabel);
      expect(restored2.deliveredToBoss, isFalse);
    });

    test('v1.5.0: Google Drive auto-sync persiste frecuencia y calcula isAutoSyncDue correctamente', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      // Por defecto no está vinculado -> autoSync activo es false
      var status = await DriveSyncService.getStatus(dbHelper: db);
      expect(status.isLinked, isFalse);
      expect(status.isAutoSyncActive, isFalse);
      expect(status.autoSyncIntervalMinutes, 30);
      expect(status.isAutoSyncDue(), isFalse);

      // Simular vinculación de la 1ra sincronización en Google Drive
      final t0 = DateTime(2026, 12, 24, 10, 0);
      await db.setSetting('drive_file_uri', 'content://com.google.android.apps.docs.storage/123');
      await db.setSetting('drive_file_name', 'AgroAlmacen_DriveSync.json');
      await db.setSetting('drive_last_sync_at', t0.toIso8601String());

      status = await DriveSyncService.getStatus(dbHelper: db);
      expect(status.isLinked, isTrue);
      expect(status.isAutoSyncActive, isTrue);
      expect(status.intervalLabel, 'Cada 30 min');

      // Antes de los 30 min -> no corresponde aún; a los 30 min -> sí corresponde
      expect(status.isAutoSyncDue(now: t0.add(const Duration(minutes: 29))), isFalse);
      expect(status.isAutoSyncDue(now: t0.add(const Duration(minutes: 30))), isTrue);

      // Cambiar frecuencia a 15 minutos
      await DriveSyncService.setAutoSyncIntervalMinutes(15, dbHelper: db);
      status = await DriveSyncService.getStatus(dbHelper: db);
      expect(status.autoSyncIntervalMinutes, 15);
      expect(status.intervalLabel, 'Cada 15 min');
      expect(status.isAutoSyncDue(now: t0.add(const Duration(minutes: 14))), isFalse);
      expect(status.isAutoSyncDue(now: t0.add(const Duration(minutes: 15))), isTrue);

      // Pausar auto-sincronización -> nunca se dispara sola
      await DriveSyncService.setAutoSyncEnabled(false, dbHelper: db);
      status = await DriveSyncService.getStatus(dbHelper: db);
      expect(status.isAutoSyncActive, isFalse);
      expect(status.isAutoSyncDue(now: t0.add(const Duration(hours: 5))), isFalse);
    });

    test('v1.6.0: edición de ingresos/salidas con recálculo de Kardex y deudas, hora exacta, múltiples fotos y notificaciones de firmas pendientes', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      final actor = '${ayudante.fullName} (${ayudante.role.label})';
      final products = await db.getProducts();
      final urea = products.firstWhere((p) => p.name == 'Urea'); // Saco 50 kg
      final azufertil = products.firstWhere((p) => p.name == 'Azufertil'); // Saco 50 kg

      // 1. Múltiples fotos en un producto (varios diseños según proveedor)
      await db.updateProduct(
        urea.copyWith(
          photoPath: '/tmp/urea_prov_a.jpg',
          extraPhotoPaths: ['/tmp/urea_prov_b.jpg', '/tmp/urea_prov_c.jpg'],
        ),
      );
      final ureaWithPhotos = (await db.getProductById(urea.id!))!;
      expect(ureaWithPhotos.photosCount, 3);
      expect(ureaWithPhotos.allPhotoPaths, [
        '/tmp/urea_prov_a.jpg',
        '/tmp/urea_prov_b.jpg',
        '/tmp/urea_prov_c.jpg',
      ]);

      // 2. Ingreso con hora exacta y solo 2 de 3 firmas -> debe notificar que falta 1
      final entry = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-26',
        movementTime: '08:15',
        voucherNumber: 'GR-0601',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 2, // 100 kg
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: actor,
        isSigned: true,
        companySigned: true,
        deliveredToBoss: false,
      );
      expect(entry.movement.effectiveTimeDisplay, '08:15');
      expect(entry.movement.completedEntryStepsCount, 2);
      expect(entry.movement.missingEntryStepsCount, 1);
      expect(
        entry.movement.pendingEntryNotificationText,
        'Falta 1 de 3: Entrega firmada al Jefe',
      );

      var incomplete = await db.getIncompleteSignatureEntries();
      expect(incomplete.length, 1);
      var dash = await db.getDashboardSummary();
      expect(dash.incompleteEntrySignaturesCount, 1);
      expect(dash.totalMissingEntrySteps, 1);

      // 3. Editar el ingreso para corregir cantidad (2 -> 4 sacos = 200 kg) y hora (08:30)
      final editedEntry = await db.updateMovement(
        movementId: entry.movement.id!,
        productId: urea.id!,
        date: '2026-12-26',
        movementTime: '08:30',
        voucherNumber: 'GR-0601-CORR',
        partnerName: 'AgroProveedor SAC',
        quantity: 4, // 200 kg
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        notes: 'Cantidad corregida de 2 a 4 sacos',
        updatedByUser: actor,
        isSigned: true,
        companySigned: true,
        deliveredToBoss: true,
      );
      expect(editedEntry.movement.entryBaseQty, 200.0);
      expect(editedEntry.movement.balanceAfter, 200.0);
      expect(editedEntry.movement.effectiveTimeDisplay, '08:30');
      expect(editedEntry.movement.wasEdited, isTrue);
      expect(editedEntry.movement.updatedByUser, actor);
      expect(editedEntry.movement.missingEntryStepsCount, 0);

      // Ya completó 3/3 -> desaparece de pendientes
      incomplete = await db.getIncompleteSignatureEntries();
      expect(incomplete, isEmpty);
      dash = await db.getDashboardSummary();
      expect(dash.incompleteEntrySignaturesCount, 0);
      expect(dash.totalMissingEntrySteps, 0);

      // 4. Registrar salida errónea por 250 kg (genera deuda de 50 kg) y corregirla a 120 kg
      final exitRes = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-26',
        movementTime: '14:10',
        partnerName: 'Ing. Mariela',
        inputQuantity: 250,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        createdByUser: actor,
      );
      expect(exitRes.createdDebt, isNotNull);
      expect(exitRes.createdDebt!.remainingQty, 50.0);
      expect((await db.getProductById(urea.id!))!.currentStock, 0.0);

      final editedExit = await db.updateMovement(
        movementId: exitRes.movement.id!,
        productId: urea.id!,
        date: '2026-12-26',
        movementTime: '14:25',
        voucherNumber: '',
        partnerName: 'Ing. Mariela',
        quantity: 120,
        exitInputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        notes: 'Error corregido: solo salieron 120 kg',
        updatedByUser: actor,
        markDispatched: true,
      );
      expect(editedExit.movement.exitBaseQty, 120.0);
      expect(editedExit.movement.balanceAfter, 80.0);
      expect(editedExit.movement.effectiveTimeDisplay, '14:25');
      expect(editedExit.movement.isDispatchedSuccessfully, isTrue);
      expect((await db.getProductById(urea.id!))!.currentStock, 80.0);
      expect(await db.getDebts(onlyActive: true, productId: urea.id!), isEmpty);

      // 5. Cambiar el producto de un ingreso al editar -> recalcula stock de ambos productos
      await db.updateMovement(
        movementId: entry.movement.id!,
        productId: azufertil.id!,
        date: '2026-12-26',
        movementTime: '08:30',
        voucherNumber: 'GR-0601-AZU',
        partnerName: 'AgroProveedor SAC',
        quantity: 3, // 150 kg en Azufertil
        cropName: 'Cebolla',
        originDestination: 'Fundo Cayma',
        updatedByUser: actor,
        isSigned: true,
        companySigned: true,
        deliveredToBoss: true,
      );
      expect((await db.getProductById(azufertil.id!))!.currentStock, 150.0);
      expect((await db.getProductById(urea.id!))!.currentStock, 0.0);

      // 6. Backup & Restore conserva múltiples fotos y hora exacta
      final json = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(json);

      final restoredUrea = (await db2.getProductById(urea.id!))!;
      expect(restoredUrea.photosCount, 3);
      final restoredMovs = await db2.getMovements(productId: azufertil.id!);
      expect(restoredMovs.first.effectiveTimeDisplay, '08:30');
      expect(restoredMovs.first.wasEdited, isTrue);
    });

    test('v1.7.0: relación Mariela/Nony, búsqueda sin tildes, autor en reporte Stock, notas generales, auditoría de ediciones y estadísticas', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      // 1. Relación automática Ingeniero -> Cultivo -> Fundo en SeedData
      final partners = await db.getPartners();
      final mariela = partners.firstWhere((p) => p.name == 'Ing. Mariela');
      expect(mariela.defaultCrop, 'Cebolla');
      expect(mariela.defaultLocation, 'Fundo Posada');

      final nony = partners.firstWhere((p) => p.name == 'Ing. Noni Nony');
      expect(nony.defaultCrop, 'Almácigo');
      expect(nony.defaultLocation, 'Fundo Cayma');

      // 2. Búsqueda sin importar tildes (productos y movimientos)
      expect(Formatters.matchesQuery('Ácido bórico', 'acido borico'), isTrue);
      expect(
        Formatters.matchesQuery('Fosfato Monopotásico', 'fosfato monopotasico'),
        isTrue,
      );
      final foundBorico = await db.getProducts(searchQuery: 'acido borico');
      expect(foundBorico.any((p) => p.name == 'Ácido bórico'), isTrue);
      final foundMonopot =
          await db.getProducts(searchQuery: 'fosfato monopotasico');
      expect(foundMonopot.any((p) => p.name == 'Fosfato Monopotásico'), isTrue);

      // 3. Reporte de Stock PDF y Excel incluye quién elabora el reporte
      final allProds = await db.getProducts();
      final stockPdf = await ReportService.buildStockPdf(
        products: allProds,
        filtersSummary: 'Todos',
        generatedBy: 'Jefe de Almacén (Jefe de Almacén)',
      );
      expect(stockPdf.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);

      final stockExcel = ReportService.buildStockExcel(
        products: allProds,
        generatedBy: 'Jefe de Almacén (Jefe de Almacén)',
      );
      expect(stockExcel.sublist(0, 2), [0x50, 0x4B]);

      // 4. Notas Generales con fecha, hora, búsqueda sin tildes y edición
      final note = await db.insertWarehouseNote(
        title: 'Revisión de almacén',
        content: 'Llegó camión con ácido cítrico y sacos de urea',
        createdByUser: 'Ayudante de Almacén (Ayudante de Almacén)',
      );
      expect(note.id, isNotNull);
      expect(note.createdAt, isNotEmpty);

      final notesFound = await db.getWarehouseNotes(searchQuery: 'acido citrico');
      expect(notesFound.length, 1);
      expect(notesFound.first.title, 'Revisión de almacén');

      await db.updateWarehouseNote(
        id: note.id!,
        title: 'Revisión completada',
        content: 'Todo conforme en el depósito',
      );
      final updatedNotes = await db.getWarehouseNotes();
      expect(updatedNotes.first.title, 'Revisión completada');
      expect(updatedNotes.first.updatedAt, isNotNull);

      // 5. Auditoría de ediciones de movimientos y Estadísticas semanales/mensuales
      final urea = allProds.firstWhere((p) => p.name == 'Urea'); // 50 kg
      final vitaris = allProds.firstWhere((p) => p.name == 'Vitaris'); // 20 L

      final entryUrea = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-28',
        movementTime: '08:00',
        voucherNumber: 'GR-0701',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 4, // 200 kg
        cropName: 'Cebolla',
        originDestination: 'Fundo Posada',
        createdByUser: 'Ayudante de Almacén (Ayudante de Almacén)',
      );
      await db.recordEntry(
        productId: vitaris.id!,
        date: '2026-12-28',
        movementTime: '09:00',
        voucherNumber: 'GR-0702',
        partnerName: 'AgroQuim SAC',
        packagesCount: 2, // 40 L
        cropName: 'Almácigo',
        originDestination: 'Fundo Cayma',
        createdByUser: 'Ayudante de Almacén (Ayudante de Almacén)',
      );
      final exitUrea = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-28',
        movementTime: '10:30',
        partnerName: 'Ing. Mariela',
        inputQuantity: 80,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Posada',
        createdByUser: 'Ayudante de Almacén (Ayudante de Almacén)',
      );
      await db.recordExit(
        productId: vitaris.id!,
        date: '2026-12-28',
        movementTime: '11:15',
        partnerName: 'Ing. Noni Nony',
        inputQuantity: 10,
        inputUnit: 'L',
        cropName: 'Almácigo',
        originDestination: 'Fundo Cayma',
        createdByUser: 'Ayudante de Almacén (Ayudante de Almacén)',
      );

      // Búsqueda sin tildes en movimientos (Almacigo -> Almácigo)
      final movsAlmacigo = await db.getMovements(searchQuery: 'almacigo');
      expect(movsAlmacigo.length, 2);

      // Editar salida de Urea (80 -> 90 kg) -> debe crear registro en movement_edit_logs
      await db.updateMovement(
        movementId: exitUrea.movement.id!,
        productId: urea.id!,
        date: '2026-12-28',
        movementTime: '10:45',
        voucherNumber: '',
        partnerName: 'Ing. Mariela',
        quantity: 90,
        exitInputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Posada',
        updatedByUser: 'Luis Ayudante (Ayudante de Almacén)',
        markDispatched: true,
      );
      final editLogs =
          await db.getMovementEditLogs(movementId: exitUrea.movement.id!);
      expect(editLogs.length, 1);
      expect(editLogs.first.editedByUser, 'Luis Ayudante (Ayudante de Almacén)');
      expect(editLogs.first.changesSummary, contains('80 kg → 90 kg'));
      expect(editLogs.first.changesSummary, contains('10:30 → 10:45'));
      expect(entryUrea.movement.id, isNotNull);

      // Estadísticas del período
      final stats = await db.getPeriodStats(
        startDate: '2026-12-22',
        endDate: '2026-12-31',
      );
      expect(stats.entriesCount, 2);
      expect(stats.exitsCount, 2);
      expect(stats.totalEntriesKg, 200.0);
      expect(stats.totalEntriesLiters, 40.0);
      expect(stats.totalExitsKg, 90.0);
      expect(stats.totalExitsLiters, 10.0);
      expect(stats.distinctProductsEntered, 2);
      expect(stats.distinctProductsExited, 2);
      expect(stats.topExitedProducts.first.productName, 'Urea');
      expect(stats.topExitedProducts.first.totalBaseQty, 90.0);
      expect(stats.topEnteredProducts.first.productName, 'Urea');
      expect(stats.topEnteredProducts.first.totalBaseQty, 200.0);
      expect(stats.exitsByLocation.map((e) => e.label),
          containsAll(['Fundo Posada', 'Fundo Cayma']));
      expect(stats.exitsByCrop.map((e) => e.label),
          containsAll(['Cebolla', 'Almácigo']));

      // 6. Backup & Restore conserva warehouse_notes y movement_edit_logs
      final backup = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(backup);

      final restoredNotes = await db2.getWarehouseNotes();
      expect(restoredNotes.length, 1);
      expect(restoredNotes.first.title, 'Revisión completada');

      final restoredLogs = await db2.getMovementEditLogs();
      expect(restoredLogs.length, 1);
      expect(restoredLogs.first.editedByUser, 'Luis Ayudante (Ayudante de Almacén)');
    });

    test('v1.8.0: notas generales solo editables por su creador, marcar como realizado y fecha día-mes-año en archivos', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      final jefe = (await db.authenticate('jefe', '1234'))!;
      final ayudanteLabel = '${ayudante.fullName} (${ayudante.role.label})';
      final jefeLabel = '${jefe.fullName} (${jefe.role.label})';

      // 1. Ayudante crea una nota
      final note = await db.insertWarehouseNote(
        title: 'Revisar lote de Urea',
        content: 'Separar 5 sacos para el fundo Posada',
        createdByUserId: ayudante.id,
        createdByUser: ayudanteLabel,
      );
      expect(note.isCompleted, isFalse);
      expect(note.canEditBy(userId: ayudante.id, userLabel: ayudanteLabel), isTrue);
      expect(note.canEditBy(userId: jefe.id, userLabel: jefeLabel), isFalse);

      // 2. Otro usuario (Jefe) NO puede editar ni eliminar la nota del Ayudante
      await expectLater(
        db.updateWarehouseNote(
          id: note.id!,
          title: 'Intento de edición',
          content: 'No permitido',
          actorUserId: jefe.id,
          actorUserLabel: jefeLabel,
        ),
        throwsStateError,
      );
      await expectLater(
        db.deleteWarehouseNote(
          note.id!,
          actorUserId: jefe.id,
          actorUserLabel: jefeLabel,
        ),
        throwsStateError,
      );

      // 3. El creador (Ayudante) SÍ puede editar su propia nota
      await db.updateWarehouseNote(
        id: note.id!,
        title: 'Revisar lote de Urea (actualizado)',
        content: 'Separar 6 sacos para el fundo Posada',
        actorUserId: ayudante.id,
        actorUserLabel: ayudanteLabel,
      );

      // 4. Marcar como REALIZADO y filtrar por pendientes / realizadas
      expect((await db.getWarehouseNotes(isCompletedFilter: false)).length, 1);
      expect((await db.getWarehouseNotes(isCompletedFilter: true)), isEmpty);

      await db.toggleWarehouseNoteCompleted(
        id: note.id!,
        isCompleted: true,
        completedByUser: jefeLabel,
      );
      expect((await db.getWarehouseNotes(isCompletedFilter: false)), isEmpty);
      final doneNotes = await db.getWarehouseNotes(isCompletedFilter: true);
      expect(doneNotes.length, 1);
      expect(doneNotes.first.isCompleted, isTrue);
      expect(doneNotes.first.completedBy, jefeLabel);
      expect(doneNotes.first.completedAt, isNotNull);

      // 5. Respaldo JSON conserva created_by_user_id y estado realizado
      final backup = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(backup);
      final restored = await db2.getWarehouseNotes();
      expect(restored.length, 1);
      expect(restored.first.createdByUserId, ayudante.id);
      expect(restored.first.isCompleted, isTrue);
      expect(restored.first.completedBy, jefeLabel);

      // 6. Formato de fecha día-mes-año en nombres de archivo descargados
      final sampleDt = DateTime(2026, 12, 30, 9, 5, 7);
      expect(Formatters.fileDateStamp(sampleDt), '30-12-2026_0905');
      expect(
        Formatters.fileDateStamp(sampleDt, includeSeconds: true),
        '30-12-2026_090507',
      );
    });

    test('v1.9.0: notas privadas por usuario, ingresos sin cultivo/fundo, reportes limpios, eliminación auditada con notificación al Jefe y fechas del Kardex', () async {
      final db = await createInMemoryDb();
      addTearDown(db.close);

      final ayudante = (await db.authenticate('ayudante', '1234'))!;
      final jefe = (await db.authenticate('jefe', '1234'))!;
      final ayudanteLabel = '${ayudante.fullName} (${ayudante.role.label})';
      final jefeLabel = '${jefe.fullName} (${jefe.role.label})';

      // 1. Notas privadas por usuario: el Jefe NO ve las notas del Ayudante ni viceversa
      await db.insertWarehouseNote(
        title: 'Nota privada del Jefe',
        content: 'Coordinar compra de Nitrato de Calcio',
        createdByUserId: jefe.id,
        createdByUser: jefeLabel,
      );
      await db.insertWarehouseNote(
        title: 'Nota privada del Ayudante',
        content: 'Revisar balanza electrónica',
        createdByUserId: ayudante.id,
        createdByUser: ayudanteLabel,
      );

      final jefeNotes = await db.getWarehouseNotes(
        ownerUserId: jefe.id,
        ownerUserLabel: jefeLabel,
      );
      expect(jefeNotes.length, 1);
      expect(jefeNotes.first.title, 'Nota privada del Jefe');

      final ayudanteNotes = await db.getWarehouseNotes(
        ownerUserId: ayudante.id,
        ownerUserLabel: ayudanteLabel,
      );
      expect(ayudanteNotes.length, 1);
      expect(ayudanteNotes.first.title, 'Nota privada del Ayudante');

      // 2. Ingreso sin cultivo ni fundo (va a la empresa) + fechas distintas en Kardex
      final urea = (await db.getProducts()).firstWhere((p) => p.name == 'Urea');
      final entryDay1 = await db.recordEntry(
        productId: urea.id!,
        date: '2026-12-29',
        movementTime: '08:15',
        voucherNumber: 'GR-0901',
        partnerName: 'AgroProveedor SAC',
        packagesCount: 3, // 150 kg
        cropName: '',
        originDestination: 'Empresa',
        createdByUser: ayudanteLabel,
      );
      expect(entryDay1.movement.cropName, '');
      expect(entryDay1.movement.originDestination, 'Empresa');

      final exitDay2 = await db.recordExit(
        productId: urea.id!,
        date: '2026-12-30',
        movementTime: '09:40',
        partnerName: 'Ing. Mariela',
        inputQuantity: 50,
        inputUnit: 'kg',
        cropName: 'Cebolla',
        originDestination: 'Fundo Posada',
        createdByUser: ayudanteLabel,
      );
      expect((await db.getProductById(urea.id!))!.currentStock, 100.0);

      // Fechas distintas para el selector diario del Kardex (descendente)
      final distinctDates = await db.getDistinctMovementDates();
      expect(distinctDates, ['2026-12-30', '2026-12-29']);
      final onlyDay2 = await db.getMovements(
        startDate: '2026-12-30',
        endDate: '2026-12-30',
      );
      expect(onlyDay2.length, 1);
      expect(onlyDay2.first.id, exitDay2.movement.id);

      // 3. Reportes exportados limpios: sin nombre de app, sin deuda pendiente, sin estado,
      //    sin "Sin filtros adicionales" y "Elaborado por:" exactamente 1 vez
      final prods = await db.getProducts();
      final stockExcelBytes = ReportService.buildStockExcel(
        products: prods,
        generatedBy: jefeLabel,
      );
      final decodedStock = Excel.decodeBytes(stockExcelBytes);
      final stockSheet = decodedStock.tables.values.first;
      final allStockCells = <String>[];
      for (final row in stockSheet.rows) {
        for (final cell in row) {
          final v = cell?.value?.toString() ?? '';
          if (v.isNotEmpty) allStockCells.add(v);
        }
      }
      final joinedStock = allStockCells.join('\n');
      expect(joinedStock.toLowerCase(), isNot(contains('agroalmacén')));
      expect(joinedStock.toLowerCase(), isNot(contains('agroalmacen')));
      expect(joinedStock.toLowerCase(), isNot(contains('deuda pendiente')));
      expect(joinedStock.toLowerCase(), isNot(contains('sin filtros adicionales')));
      expect(allStockCells.contains('Estado'), isFalse);
      final elaboradoCount =
          allStockCells.where((c) => c.startsWith('Elaborado por:')).length;
      expect(elaboradoCount, 1);

      final stockPdfBytes = await ReportService.buildStockPdf(
        products: prods,
        filtersSummary: '',
        generatedBy: jefeLabel,
      );
      expect(stockPdfBytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);

      final kardexExcelBytes = ReportService.buildKardexExcel(
        movements: await db.getMovements(),
        periodLabel: '30/12/2026',
      );
      final decodedKardex = Excel.decodeBytes(kardexExcelBytes);
      final kardexCells = decodedKardex.tables.values.first.rows
          .expand((r) => r)
          .map((c) => c?.value?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      final joinedKardex = kardexCells.join('\n');
      expect(joinedKardex.toLowerCase(), isNot(contains('agroalmacén')));
      expect(joinedKardex.toLowerCase(), isNot(contains('agroalmacen')));
      expect(joinedKardex.toLowerCase(), isNot(contains('sin filtros adicionales')));

      // 4. Eliminación de salida por Ayudante recalcula stock y genera notificación con hora exacta al Jefe
      await db.deleteMovement(
        exitDay2.movement.id!,
        actor: ayudante,
        actorLabel: ayudanteLabel,
      );
      expect((await db.getProductById(urea.id!))!.currentStock, 150.0);

      final unreadAudits = await db.getUnreadAuditLogs();
      expect(unreadAudits.length, 1);
      expect(unreadAudits.first.isDeletion, isTrue);
      expect(unreadAudits.first.actionType, 'eliminado');
      expect(unreadAudits.first.editedByUser, ayudanteLabel);
      expect(unreadAudits.first.editedAt, isNotEmpty);
      expect(unreadAudits.first.changesSummary, contains('Eliminó Salida'));

      var dash = await db.getDashboardSummary();
      expect(dash.unreadAuditCount, 1);
      expect(
        dash.totalAlertsForRole(isBoss: true),
        dash.totalAlertsForRole(isBoss: false) + 1,
      );

      // Al marcar como vistas por el Jefe, el contador baja a 0
      await db.markAllAuditLogsSeen();
      dash = await db.getDashboardSummary();
      expect(dash.unreadAuditCount, 0);
      expect(await db.getUnreadAuditLogs(), isEmpty);

      // 5. Respaldo JSON conserva action_type y seen_by_manager de movement_edit_logs
      final backup = await db.exportBackupJson();
      final db2 = await createInMemoryDb();
      addTearDown(db2.close);
      await db2.importBackupJson(backup);
      final restoredAudits = await db2.getMovementEditLogs();
      expect(restoredAudits.length, 1);
      expect(restoredAudits.first.isDeletion, isTrue);
      expect(restoredAudits.first.seenByManager, isTrue);
    });
  });
}

import 'package:agro_almacen_pro/database/database_helper.dart';
import 'package:agro_almacen_pro/services/report_service.dart';
import 'package:agro_almacen_pro/services/unit_converter.dart';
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
  });
}

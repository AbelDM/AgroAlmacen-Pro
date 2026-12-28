import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/debt.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../theme/app_theme.dart';

enum ReportType {
  kardex,
  stock,
  debts,
}

class ReportService {
  static const PdfColor _pdfGreen = PdfColor.fromInt(0xFF1B5E20);
  static const PdfColor _pdfGreenLight = PdfColor.fromInt(0xFFE8F5E9);
  static const PdfColor _pdfDanger = PdfColor.fromInt(0xFFC62828);
  static const PdfColor _pdfStripe = PdfColor.fromInt(0xFFF6F9F6);

  static pw.ThemeData? _cachedPdfTheme;

  /// Carga fuentes Roboto TTF embebidas (100% offline, soporte completo para tildes y ñ).
  static Future<pw.ThemeData?> _loadPdfTheme() async {
    if (_cachedPdfTheme != null) return _cachedPdfTheme;
    try {
      final regularData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      _cachedPdfTheme = pw.ThemeData.withFont(
        base: pw.Font.ttf(regularData),
        bold: pw.Font.ttf(boldData),
      );
      return _cachedPdfTheme;
    } catch (_) {
      return null;
    }
  }

  static String _pdfSafe(String text) => text;

  // ===========================================================================
  // GENERACIÓN DE PDF (bytes puros, verificable en tests y usable con printing/share)
  // ===========================================================================

  static Future<Uint8List> buildKardexPdf({
    required List<KardexMovement> movements,
    required String periodLabel,
    required String filtersSummary,
  }) async {
    final theme = await _loadPdfTheme();
    final doc = pw.Document(
      theme: theme,
      title: 'Reporte de Movimientos Kardex - AgroAlmacén Pro',
      author: 'AgroAlmacén Pro',
    );

    final totalInKg = movements
        .where((m) => m.isEntry && m.productBaseUnit == 'kg')
        .fold(0.0, (s, m) => s + m.entryBaseQty);
    final totalOutKg = movements
        .where((m) => m.isExit && m.productBaseUnit == 'kg')
        .fold(0.0, (s, m) => s + m.exitBaseQty);
    final totalInL = movements
        .where((m) => m.isEntry && m.productBaseUnit == 'L')
        .fold(0.0, (s, m) => s + m.entryBaseQty);
    final totalOutL = movements
        .where((m) => m.isExit && m.productBaseUnit == 'L')
        .fold(0.0, (s, m) => s + m.exitBaseQty);

    final headers = [
      'Fecha / Hora',
      'Nro. Comp.',
      'Producto',
      'Prov. / Solicitante',
      'Ingreso',
      'Salida',
      'Saldo',
      'Cultivo',
      'Origen / Destino',
    ];

    final rows = movements.map((m) {
      final entryStr = m.isInitialStock
          ? 'Stock Inicial\n(+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)})'
          : (m.isEntry
              ? '${Formatters.packages(m.entryPackages ?? 0, m.productPresentation)}\n(+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)})'
              : '-');
      final exitStr = m.isExit
          ? '${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}${m.hadShortage ? '\n(Falt: ${Formatters.qtyWithUnit(m.shortageQty, m.productBaseUnit)})' : ''}'
          : '-';
      final timeStr = m.effectiveTimeDisplay;
      return [
        timeStr.isNotEmpty
            ? '${Formatters.dateDisplay(m.date)}\n$timeStr'
            : Formatters.dateDisplay(m.date),
        _pdfSafe(m.hasVoucherNumber ? m.voucherNumber : '-'),
        _pdfSafe(m.productName),
        _pdfSafe(m.partnerName),
        _pdfSafe(entryStr),
        _pdfSafe(exitStr),
        Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit),
        _pdfSafe(m.cropName),
        _pdfSafe(m.originDestination),
      ];
    }).toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => _buildPdfHeader(
          title: 'REPORTE DE MOVIMIENTOS (KARDEX)',
          periodLabel: periodLabel,
          filtersSummary: filtersSummary,
        ),
        footer: (ctx) => _buildPdfFooter(ctx),
        build: (ctx) => [
          pw.SizedBox(height: 8),
          if (rows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 24),
              child: pw.Center(
                child: pw.Text(
                  'No existen movimientos para los filtros seleccionados.',
                  style: const pw.TextStyle(fontSize: 11),
                ),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 8.5,
              ),
              headerDecoration: const pw.BoxDecoration(color: _pdfGreen),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellAlignment: pw.Alignment.centerLeft,
              oddRowDecoration: const pw.BoxDecoration(color: _pdfStripe),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _pdfGreenLight,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Total registros: ${movements.length}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                ),
                pw.Text(
                  'Ingresos: ${Formatters.qtyWithUnit(totalInKg, 'kg')} | ${Formatters.qtyWithUnit(totalInL, 'L')}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                ),
                pw.Text(
                  'Salidas: ${Formatters.qtyWithUnit(totalOutKg, 'kg')} | ${Formatters.qtyWithUnit(totalOutL, 'L')}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static Future<Uint8List> buildStockPdf({
    required List<Product> products,
    required String filtersSummary,
    String? generatedBy,
  }) async {
    final theme = await _loadPdfTheme();
    final cleanAuthor = (generatedBy != null && generatedBy.trim().isNotEmpty)
        ? generatedBy.trim()
        : null;
    final doc = pw.Document(
      theme: theme,
      title: 'Reporte de Stock Actual - AgroAlmacén Pro',
      author: cleanAuthor ?? 'AgroAlmacén Pro',
    );

    final totalStockKg = products
        .where((p) => p.baseUnit == 'kg')
        .fold(0.0, (s, p) => s + p.currentStock);
    final totalStockL = products
        .where((p) => p.baseUnit == 'L')
        .fold(0.0, (s, p) => s + p.currentStock);
    final totalDebtKg = products
        .where((p) => p.baseUnit == 'kg')
        .fold(0.0, (s, p) => s + p.activeDebtQty);
    final totalDebtL = products
        .where((p) => p.baseUnit == 'L')
        .fold(0.0, (s, p) => s + p.activeDebtQty);

    final headers = [
      'Producto',
      'Categoría',
      'Presentación',
      'Stock Físico',
      'Equiv. Unidades',
      'Deuda Pendiente',
      'Estado',
    ];

    final rows = products.map((prod) {
      final status = prod.hasDebt
          ? 'CON DEUDA'
          : (prod.isLowStock
              ? 'STOCK BAJO'
              : (prod.currentStock <= 0 ? 'SIN STOCK' : 'OK'));
      return [
        _pdfSafe(prod.name),
        _pdfSafe(prod.category),
        _pdfSafe(prod.presentationSummary),
        Formatters.qtyWithUnit(prod.currentStock, prod.baseUnit),
        _pdfSafe(prod.stockBreakdownLabel),
        prod.hasDebt
            ? Formatters.qtyWithUnit(prod.activeDebtQty, prod.baseUnit)
            : '-',
        status,
      ];
    }).toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => _buildPdfHeader(
          title: 'REPORTE DE STOCK ACTUAL Y DEUDAS',
          periodLabel: 'Corte al ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
          filtersSummary: filtersSummary,
          generatedBy: cleanAuthor,
        ),
        footer: (ctx) => _buildPdfFooter(ctx),
        build: (ctx) => [
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 8.5,
            ),
            headerDecoration: const pw.BoxDecoration(color: _pdfGreen),
            cellStyle: const pw.TextStyle(fontSize: 8.2),
            oddRowDecoration: const pw.BoxDecoration(color: _pdfStripe),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _pdfGreenLight,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Resumen consolidado (${products.length} productos):',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Stock total físico: ${Formatters.qtyWithUnit(totalStockKg, 'kg')}  |  ${Formatters.qtyWithUnit(totalStockL, 'L')}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
                pw.Text(
                  'Total en deuda pendiente: ${Formatters.qtyWithUnit(totalDebtKg, 'kg')}  |  ${Formatters.qtyWithUnit(totalDebtL, 'L')}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: (totalDebtKg > 0 || totalDebtL > 0) ? _pdfDanger : PdfColors.black,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (cleanAuthor != null) ...[
                  pw.SizedBox(height: 4),
                  pw.Text(
                    _pdfSafe('Elaborado por: $cleanAuthor'),
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: _pdfGreen,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static Future<Uint8List> buildDebtsPdf({
    required List<WarehouseDebt> debts,
    required String periodLabel,
    required String filtersSummary,
  }) async {
    final theme = await _loadPdfTheme();
    final doc = pw.Document(
      theme: theme,
      title: 'Reporte de Deudas y Pendientes - AgroAlmacén Pro',
      author: 'AgroAlmacén Pro',
    );

    final pendingKg = debts
        .where((d) => !d.isSettled && d.baseUnit == 'kg')
        .fold(0.0, (s, d) => s + d.remainingQty);
    final pendingL = debts
        .where((d) => !d.isSettled && d.baseUnit == 'L')
        .fold(0.0, (s, d) => s + d.remainingQty);

    final headers = [
      'Fecha',
      'Nro. Guía',
      'Producto',
      'Solicitante',
      'Cultivo',
      'Fundo',
      'Faltante Orig.',
      'Pendiente',
      'Estado',
    ];

    final rows = debts.map((d) {
      return [
        Formatters.dateDisplay(d.date),
        _pdfSafe(d.voucherNumber),
        _pdfSafe(d.productName),
        _pdfSafe(d.requesterName),
        _pdfSafe(d.cropName),
        _pdfSafe(d.destinationName),
        Formatters.qtyWithUnit(d.originalQty, d.baseUnit),
        Formatters.qtyWithUnit(d.remainingQty, d.baseUnit),
        d.statusLabel.toUpperCase(),
      ];
    }).toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => _buildPdfHeader(
          title: 'REPORTE DE DEUDAS / PENDIENTES DE ENTREGA',
          periodLabel: periodLabel,
          filtersSummary: filtersSummary,
        ),
        footer: (ctx) => _buildPdfFooter(ctx),
        build: (ctx) => [
          pw.SizedBox(height: 8),
          if (rows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 24),
              child: pw.Center(
                child: pw.Text(
                  'No hay deudas registradas para los filtros seleccionados.',
                  style: const pw.TextStyle(fontSize: 11),
                ),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 8.5,
              ),
              headerDecoration: const pw.BoxDecoration(color: _pdfDanger),
              cellStyle: const pw.TextStyle(fontSize: 8.2),
              oddRowDecoration: const pw.BoxDecoration(color: _pdfStripe),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: const PdfColor.fromInt(0xFFFFEBEE),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Registros mostrados: ${debts.length}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                ),
                pw.Text(
                  'Total pendiente por entregar: ${Formatters.qtyWithUnit(pendingKg, 'kg')}  |  ${Formatters.qtyWithUnit(pendingL, 'L')}',
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 9.5,
                    color: _pdfDanger,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildPdfHeader({
    required String title,
    required String periodLabel,
    required String filtersSummary,
    String? generatedBy,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'AGROALMACEN PRO',
              style: pw.TextStyle(
                color: _pdfGreen,
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.Text(
              'Emitido: ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
            ),
          ],
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          _pdfSafe(title),
          style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          _pdfSafe('$periodLabel  |  $filtersSummary'),
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
        ),
        if (generatedBy != null && generatedBy.trim().isNotEmpty) ...[
          pw.SizedBox(height: 2),
          pw.Text(
            _pdfSafe('Elaborado por: ${generatedBy.trim()}'),
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: _pdfGreen,
            ),
          ),
        ],
        pw.Divider(color: _pdfGreen, thickness: 1.2),
      ],
    );
  }

  static pw.Widget _buildPdfFooter(pw.Context ctx) {
    return pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 8),
      child: pw.Text(
        'Página ${ctx.pageNumber} de ${ctx.pagesCount} - AgroAlmacén Pro',
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
      ),
    );
  }

  // ===========================================================================
  // GENERACIÓN DE EXCEL (.xlsx)
  // ===========================================================================

  static Uint8List buildKardexExcel({
    required List<KardexMovement> movements,
    required String periodLabel,
  }) {
    final excel = Excel.createExcel();
    final sheetName = 'Kardex';
    excel.rename(excel.getDefaultSheet() ?? 'Sheet1', sheetName);
    final sheet = excel[sheetName];

    final headerStyle = CellStyle(
      bold: true,
      fontColorHex: ExcelColor.white,
      backgroundColorHex: ExcelColor.fromHexString('#1B5E20'),
    );

    sheet.appendRow([TextCellValue('AGROALMACÉN PRO - REPORTE KARDEX ($periodLabel)')]);
    sheet.appendRow([]);

    final headers = [
      'Fecha',
      'Hora',
      'Nro. Comprobante',
      'Producto',
      'Categoría',
      'Proveedor / Solicitante',
      'Tipo',
      'Ingreso (Unid.)',
      'Ingreso (Base)',
      'Salida (Base)',
      'Faltante / Deuda',
      'Saldo',
      'Unidad',
      'Cultivo',
      'Origen / Destino',
      'Registrado por',
      'Observaciones',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());
    for (int col = 0; col < headers.length; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 2))
          .cellStyle = headerStyle;
    }

    double sumEntry = 0;
    double sumExit = 0;
    double sumShortage = 0;

    for (final m in movements) {
      sumEntry += m.entryBaseQty;
      sumExit += m.exitBaseQty;
      sumShortage += m.shortageQty;

      sheet.appendRow([
        TextCellValue(Formatters.dateDisplay(m.date)),
        TextCellValue(m.effectiveTimeDisplay),
        TextCellValue(m.hasVoucherNumber ? m.voucherNumber : '-'),
        TextCellValue(m.productName),
        TextCellValue(m.productCategory),
        TextCellValue(m.partnerName),
        TextCellValue(m.typeLabel),
        m.isInitialStock
            ? TextCellValue('Stock Inicial')
            : (m.entryPackages != null
                ? TextCellValue(Formatters.packages(m.entryPackages!, m.productPresentation))
                : TextCellValue('-')),
        DoubleCellValue(m.entryBaseQty),
        DoubleCellValue(m.exitBaseQty),
        DoubleCellValue(m.shortageQty),
        DoubleCellValue(m.balanceAfter),
        TextCellValue(m.productBaseUnit),
        TextCellValue(m.cropName),
        TextCellValue(m.originDestination),
        TextCellValue(m.createdByUser ?? ''),
        TextCellValue(m.notes ?? ''),
      ]);
    }

    sheet.appendRow([]);
    sheet.appendRow([
      TextCellValue('TOTALES'),
      TextCellValue(''),
      TextCellValue('${movements.length} mov.'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      DoubleCellValue(sumEntry),
      DoubleCellValue(sumExit),
      DoubleCellValue(sumShortage),
    ]);

    final bytes = excel.save();
    return Uint8List.fromList(bytes ?? []);
  }

  static Uint8List buildStockExcel({
    required List<Product> products,
    String? generatedBy,
  }) {
    final excel = Excel.createExcel();
    const sheetName = 'Stock_Actual';
    excel.rename(excel.getDefaultSheet() ?? 'Sheet1', sheetName);
    final sheet = excel[sheetName];

    final headerStyle = CellStyle(
      bold: true,
      fontColorHex: ExcelColor.white,
      backgroundColorHex: ExcelColor.fromHexString('#1B5E20'),
    );

    final cleanAuthor = (generatedBy != null && generatedBy.trim().isNotEmpty)
        ? generatedBy.trim()
        : null;

    sheet.appendRow([
      TextCellValue(
        'AGROALMACÉN PRO - STOCK ACTUAL (${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())})',
      ),
    ]);
    sheet.appendRow([
      if (cleanAuthor != null) TextCellValue('Elaborado por: $cleanAuthor'),
    ]);

    final headers = [
      'Producto',
      'Categoría',
      'Presentación',
      'Peso/Vol. Unit.',
      'Unidad Base',
      'Stock Físico',
      'Equiv. Presentaciones',
      'Deuda Pendiente',
      'Stock Mínimo',
      'Estado',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());
    for (int col = 0; col < headers.length; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 2))
          .cellStyle = headerStyle;
    }

    double sumKg = 0;
    double sumL = 0;
    double sumDebtKg = 0;
    double sumDebtL = 0;

    for (final prod in products) {
      if (prod.baseUnit == 'kg') {
        sumKg += prod.currentStock;
        sumDebtKg += prod.activeDebtQty;
      } else {
        sumL += prod.currentStock;
        sumDebtL += prod.activeDebtQty;
      }

      final estado = prod.hasDebt
          ? 'CON DEUDA'
          : (prod.isLowStock
              ? 'STOCK BAJO'
              : (prod.currentStock <= 0 ? 'SIN STOCK' : 'OK'));

      sheet.appendRow([
        TextCellValue(prod.name),
        TextCellValue(prod.category),
        TextCellValue(prod.presentation),
        TextCellValue('${Formatters.number(prod.unitWeight)} ${prod.presentationUnit}'),
        TextCellValue(prod.baseUnit),
        DoubleCellValue(prod.currentStock),
        TextCellValue(prod.stockBreakdownLabel),
        DoubleCellValue(prod.activeDebtQty),
        DoubleCellValue(prod.minStock),
        TextCellValue(estado),
      ]);
    }

    sheet.appendRow([]);
    sheet.appendRow([
      TextCellValue('TOTALES (kg)'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue('kg'),
      DoubleCellValue(sumKg),
      TextCellValue(''),
      DoubleCellValue(sumDebtKg),
    ]);
    sheet.appendRow([
      TextCellValue('TOTALES (L)'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue('L'),
      DoubleCellValue(sumL),
      TextCellValue(''),
      DoubleCellValue(sumDebtL),
    ]);

    final bytes = excel.save();
    return Uint8List.fromList(bytes ?? []);
  }

  static Uint8List buildDebtsExcel({
    required List<WarehouseDebt> debts,
    required String periodLabel,
  }) {
    final excel = Excel.createExcel();
    const sheetName = 'Deudas_Pendientes';
    excel.rename(excel.getDefaultSheet() ?? 'Sheet1', sheetName);
    final sheet = excel[sheetName];

    final headerStyle = CellStyle(
      bold: true,
      fontColorHex: ExcelColor.white,
      backgroundColorHex: ExcelColor.fromHexString('#C62828'),
    );

    sheet.appendRow([
      TextCellValue('AGROALMACÉN PRO - DEUDAS Y PENDIENTES ($periodLabel)'),
    ]);
    sheet.appendRow([]);

    final headers = [
      'Fecha',
      'Nro. Comprobante / Guía',
      'Producto',
      'Solicitante',
      'Cultivo',
      'Fundo Destino',
      'Faltante Original',
      'Pendiente Actual',
      'Unidad',
      'Estado',
      'Observaciones',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());
    for (int col = 0; col < headers.length; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 2))
          .cellStyle = headerStyle;
    }

    double sumOrig = 0;
    double sumRem = 0;

    for (final d in debts) {
      sumOrig += d.originalQty;
      sumRem += d.remainingQty;

      sheet.appendRow([
        TextCellValue(Formatters.dateDisplay(d.date)),
        TextCellValue(d.voucherNumber),
        TextCellValue(d.productName),
        TextCellValue(d.requesterName),
        TextCellValue(d.cropName),
        TextCellValue(d.destinationName),
        DoubleCellValue(d.originalQty),
        DoubleCellValue(d.remainingQty),
        TextCellValue(d.baseUnit),
        TextCellValue(d.statusLabel),
        TextCellValue(d.notes ?? ''),
      ]);
    }

    sheet.appendRow([]);
    sheet.appendRow([
      TextCellValue('TOTALES'),
      TextCellValue('${debts.length} reg.'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      DoubleCellValue(sumOrig),
      DoubleCellValue(sumRem),
    ]);

    final bytes = excel.save();
    return Uint8List.fromList(bytes ?? []);
  }

  // ===========================================================================
  // GUARDADO Y COMPARTIR EN DISPOSITIVO
  // ===========================================================================

  static Future<File> saveReportFile(Uint8List bytes, String fileName) async {
    final dir = await getApplicationDocumentsDirectory();
    final reportsDir = Directory(p.join(dir.path, 'reportes'));
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    final file = File(p.join(reportsDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> shareFile(File file, {required String subject}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: subject,
        text: subject,
      ),
    );
  }

  static Future<void> previewOrPrintPdf(Uint8List pdfBytes, String name) async {
    await Printing.layoutPdf(
      name: name,
      onLayout: (_) async => pdfBytes,
    );
  }
}

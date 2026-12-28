import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/drive_sync_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';

enum PeriodPreset {
  day,
  currentWeek,
  lastWeek,
  currentMonth,
  customRange,
}

class ReportsScreen extends StatefulWidget {
  final int refreshToken;

  const ReportsScreen({super.key, required this.refreshToken});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportType _reportType = ReportType.kardex;
  PeriodPreset _period = PeriodPreset.currentMonth;
  late DateTime _startDate;
  late DateTime _endDate;

  // Filtros opcionales combinables
  int? _selectedProductId;
  String _selectedCategory = 'Todos';
  String _selectedCrop = 'Todos';
  String _selectedLocation = 'Todos';
  String _selectedPartner = 'Todos';
  bool _showExtraFilters = false;

  // Catálogos para filtros
  List<Product> _allProducts = [];
  List<CropItem> _crops = [];
  List<FarmLocation> _locations = [];
  List<Partner> _partners = [];

  // Resultados en vista previa
  List<KardexMovement> _movements = [];
  List<Product> _stockProducts = [];
  List<WarehouseDebt> _debts = [];

  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _applyPresetDates(PeriodPreset.currentMonth, reload: false);
    _loadFilterListsAndData();
  }

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _loadFilterListsAndData();
    }
  }

  void _applyPresetDates(PeriodPreset preset, {bool reload = true}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    late DateTime start;
    late DateTime end;

    switch (preset) {
      case PeriodPreset.day:
        start = today;
        end = today;
        break;
      case PeriodPreset.currentWeek:
        final weekday = today.weekday; // 1 = lunes
        start = today.subtract(Duration(days: weekday - 1));
        end = start.add(const Duration(days: 6));
        break;
      case PeriodPreset.lastWeek:
        final weekday = today.weekday;
        final thisMonday = today.subtract(Duration(days: weekday - 1));
        start = thisMonday.subtract(const Duration(days: 7));
        end = thisMonday.subtract(const Duration(days: 1));
        break;
      case PeriodPreset.currentMonth:
        start = DateTime(today.year, today.month, 1);
        end = DateTime(today.year, today.month + 1, 0);
        break;
      case PeriodPreset.customRange:
        start = _startDate;
        end = _endDate;
        break;
    }

    setState(() {
      _period = preset;
      _startDate = start;
      _endDate = end;
    });
    if (reload) _loadData();
  }

  Future<void> _pickSingleDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      locale: const Locale('es'),
    );
    if (picked != null) {
      setState(() {
        _period = PeriodPreset.day;
        _startDate = picked;
        _endDate = picked;
      });
      await _loadData();
    }
  }

  Future<void> _pickCustomRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      locale: const Locale('es'),
    );
    if (range != null) {
      setState(() {
        _period = PeriodPreset.customRange;
        _startDate = range.start;
        _endDate = range.end;
      });
      await _loadData();
    }
  }

  Future<void> _loadFilterListsAndData() async {
    final products = await DatabaseHelper.instance.getProducts();
    final crops = await DatabaseHelper.instance.getCrops();
    final locations = await DatabaseHelper.instance.getLocations();
    final partners = await DatabaseHelper.instance.getPartners();

    if (mounted) {
      setState(() {
        _allProducts = products;
        _crops = crops;
        _locations = locations;
        _partners = partners;
      });
    }
    await _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final startIso = Formatters.dateIso(_startDate);
    final endIso = Formatters.dateIso(_endDate);

    final movements = await DatabaseHelper.instance.getMovements(
      productId: _selectedProductId,
      startDate: startIso,
      endDate: endIso,
      category: _selectedCategory == 'Todos' ? null : _selectedCategory,
      cropName: _selectedCrop == 'Todos' ? null : _selectedCrop,
      locationName: _selectedLocation == 'Todos' ? null : _selectedLocation,
      partnerName: _selectedPartner == 'Todos' ? null : _selectedPartner,
      ascending: true,
    );

    final stockAll = await DatabaseHelper.instance.getProducts(
      category: _selectedCategory == 'Todos' ? null : _selectedCategory,
    );
    final stockFiltered = _selectedProductId == null
        ? stockAll
        : stockAll.where((p) => p.id == _selectedProductId).toList();

    final debts = await DatabaseHelper.instance.getDebts(
      onlyActive: false,
      productId: _selectedProductId,
      startDate: startIso,
      endDate: endIso,
      category: _selectedCategory == 'Todos' ? null : _selectedCategory,
      cropName: _selectedCrop == 'Todos' ? null : _selectedCrop,
      locationName: _selectedLocation == 'Todos' ? null : _selectedLocation,
      partnerName: _selectedPartner == 'Todos' ? null : _selectedPartner,
    );

    if (mounted) {
      setState(() {
        _movements = movements;
        _stockProducts = stockFiltered;
        _debts = debts;
        _loading = false;
      });
    }
  }

  String get _periodLabel {
    final s = Formatters.dateDisplay(Formatters.dateIso(_startDate));
    final e = Formatters.dateDisplay(Formatters.dateIso(_endDate));
    if (s == e) return 'Fecha: $s';
    return 'Del $s al $e';
  }

  String get _filtersSummary {
    final parts = <String>[];
    if (_selectedProductId != null) {
      final prod = _allProducts.where((p) => p.id == _selectedProductId).firstOrNull;
      if (prod != null) parts.add('Producto: ${prod.name}');
    }
    if (_selectedCategory != 'Todos') parts.add('Cat: $_selectedCategory');
    if (_selectedCrop != 'Todos') parts.add('Cultivo: $_selectedCrop');
    if (_selectedLocation != 'Todos') parts.add('Fundo: $_selectedLocation');
    if (_selectedPartner != 'Todos') parts.add('Solic: $_selectedPartner');
    return parts.isEmpty ? 'Sin filtros adicionales' : parts.join(' | ');
  }

  String? get _currentAuthorLabel {
    final user = AuthService.instance.currentUser;
    if (user == null) return null;
    return '${user.fullName} (${user.role.label})';
  }

  Future<void> _exportPdf({
    required bool shareDirectly,
    bool saveToDrive = false,
  }) async {
    setState(() => _exporting = true);
    try {
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      late final Uint8List bytes;
      late final String fileName;
      late final String title;

      switch (_reportType) {
        case ReportType.kardex:
          bytes = await ReportService.buildKardexPdf(
            movements: _movements,
            periodLabel: _periodLabel,
            filtersSummary: _filtersSummary,
          );
          fileName = 'Kardex_AgroAlmacen_$stamp.pdf';
          title = 'Reporte Kardex AgroAlmacén Pro';
          break;
        case ReportType.stock:
          bytes = await ReportService.buildStockPdf(
            products: _stockProducts,
            filtersSummary: _filtersSummary,
            generatedBy: _currentAuthorLabel,
          );
          fileName = 'Stock_Actual_AgroAlmacen_$stamp.pdf';
          title = 'Reporte Stock Actual AgroAlmacén Pro';
          break;
        case ReportType.debts:
          bytes = await ReportService.buildDebtsPdf(
            debts: _debts,
            periodLabel: _periodLabel,
            filtersSummary: _filtersSummary,
          );
          fileName = 'Deudas_Pendientes_AgroAlmacen_$stamp.pdf';
          title = 'Reporte Deudas Pendientes AgroAlmacén Pro';
          break;
      }

      if (saveToDrive) {
        final res = await DriveSyncService.saveBinaryReportToDrive(
          bytes: bytes,
          fileName: fileName,
          mimeType: 'application/pdf',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor:
                  res.completed ? AppColors.primary : AppColors.textSecondary,
              content: Text(res.message),
            ),
          );
        }
        return;
      }

      final file = await ReportService.saveReportFile(bytes, fileName);
      if (shareDirectly) {
        await ReportService.shareFile(file, subject: title);
      } else {
        await ReportService.previewOrPrintPdf(bytes, fileName);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al generar PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportExcel({bool saveToDrive = false}) async {
    setState(() => _exporting = true);
    try {
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      late final Uint8List bytes;
      late final String fileName;
      late final String subject;

      switch (_reportType) {
        case ReportType.kardex:
          bytes = ReportService.buildKardexExcel(
            movements: _movements,
            periodLabel: _periodLabel,
          );
          fileName = 'Kardex_AgroAlmacen_$stamp.xlsx';
          subject = 'Excel Kardex - AgroAlmacén Pro';
          break;
        case ReportType.stock:
          bytes = ReportService.buildStockExcel(
            products: _stockProducts,
            generatedBy: _currentAuthorLabel,
          );
          fileName = 'Stock_Actual_AgroAlmacen_$stamp.xlsx';
          subject = 'Excel Stock Actual - AgroAlmacén Pro';
          break;
        case ReportType.debts:
          bytes = ReportService.buildDebtsExcel(
            debts: _debts,
            periodLabel: _periodLabel,
          );
          fileName = 'Deudas_Pendientes_AgroAlmacen_$stamp.xlsx';
          subject = 'Excel Deudas Pendientes - AgroAlmacén Pro';
          break;
      }

      if (saveToDrive) {
        final res = await DriveSyncService.saveBinaryReportToDrive(
          bytes: bytes,
          fileName: fileName,
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor:
                  res.completed ? AppColors.primary : AppColors.textSecondary,
              content: Text(res.message),
            ),
          );
        }
        return;
      }

      final file = await ReportService.saveReportFile(bytes, fileName);
      await ReportService.shareFile(file, subject: subject);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Excel generado: $fileName'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al generar Excel: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showPdfOptions() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_to_drive_rounded, color: AppColors.info),
              title: const Text('Guardar PDF en Google Drive'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(shareDirectly: false, saveToDrive: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded, color: AppColors.primary),
              title: const Text('Guardar y compartir PDF (WhatsApp / Correo)'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(shareDirectly: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.print_rounded, color: AppColors.primary),
              title: const Text('Vista previa / Imprimir PDF'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(shareDirectly: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showDriveReportOptions() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_rounded,
                  color: Color(0xFFC62828)),
              title: const Text('Guardar este reporte en PDF en Google Drive'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(shareDirectly: false, saveToDrive: true);
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.table_chart_rounded, color: AppColors.primary),
              title: const Text('Guardar este reporte en Excel (.xlsx) en Google Drive'),
              onTap: () {
                Navigator.pop(ctx);
                _exportExcel(saveToDrive: true);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Selector de tipo de reporte
        SegmentedButton<ReportType>(
          segments: const [
            ButtonSegment(
              value: ReportType.kardex,
              label: Text('Kardex'),
              icon: Icon(Icons.swap_vert_rounded, size: 18),
            ),
            ButtonSegment(
              value: ReportType.stock,
              label: Text('Stock'),
              icon: Icon(Icons.inventory_2_outlined, size: 18),
            ),
            ButtonSegment(
              value: ReportType.debts,
              label: Text('Deudas'),
              icon: Icon(Icons.pending_actions_rounded, size: 18),
            ),
          ],
          selected: {_reportType},
          onSelectionChanged: (sel) => setState(() => _reportType = sel.first),
        ),
        const SizedBox(height: 14),

        // Selector de período (para Kardex y Deudas)
        if (_reportType != ReportType.stock) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Período del Reporte',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _periodLabel,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Día'),
                        selected: _period == PeriodPreset.day,
                        onSelected: (_) => _pickSingleDay(),
                      ),
                      ChoiceChip(
                        label: const Text('Semana actual'),
                        selected: _period == PeriodPreset.currentWeek,
                        onSelected: (_) => _applyPresetDates(PeriodPreset.currentWeek),
                      ),
                      ChoiceChip(
                        label: const Text('Sem. anterior'),
                        selected: _period == PeriodPreset.lastWeek,
                        onSelected: (_) => _applyPresetDates(PeriodPreset.lastWeek),
                      ),
                      ChoiceChip(
                        label: const Text('Mes actual'),
                        selected: _period == PeriodPreset.currentMonth,
                        onSelected: (_) => _applyPresetDates(PeriodPreset.currentMonth),
                      ),
                      ChoiceChip(
                        avatar: const Icon(Icons.date_range_rounded, size: 16),
                        label: const Text('Rango fechas'),
                        selected: _period == PeriodPreset.customRange,
                        onSelected: (_) => _pickCustomRange(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Filtros adicionales colapsables
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.filter_list_rounded, color: AppColors.primary),
                title: const Text(
                  'Filtros adicionales',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                ),
                subtitle: Text(
                  _filtersSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Icon(
                  _showExtraFilters ? Icons.expand_less : Icons.expand_more,
                ),
                onTap: () => setState(() => _showExtraFilters = !_showExtraFilters),
              ),
              if (_showExtraFilters)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(
                    children: [
                      DropdownButtonFormField<int?>(
                        initialValue: _selectedProductId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Producto'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Todos los productos'),
                          ),
                          ..._allProducts.map(
                            (p) => DropdownMenuItem<int?>(
                              value: p.id,
                              child: Text(p.name, overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _selectedProductId = v);
                          _loadData();
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedCategory,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Categoría'),
                              items: const ['Todos', 'Fertilizante', 'Agroquímico']
                                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedCategory = v);
                                  _loadData();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedCrop,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Cultivo'),
                              items: [
                                'Todos',
                                ..._crops.map((c) => c.name),
                              ]
                                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedCrop = v);
                                  _loadData();
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedLocation,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Fundo'),
                              items: [
                                'Todos',
                                ..._locations.map((l) => l.name),
                              ]
                                  .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedLocation = v);
                                  _loadData();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedPartner,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Solicitante'),
                              items: [
                                'Todos',
                                ..._partners.map((p) => p.name),
                              ]
                                  .map((p) => DropdownMenuItem(
                                        value: p,
                                        child: Text(p, overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedPartner = v);
                                  _loadData();
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _selectedProductId = null;
                              _selectedCategory = 'Todos';
                              _selectedCrop = 'Todos';
                              _selectedLocation = 'Todos';
                              _selectedPartner = 'Todos';
                            });
                            _loadData();
                          },
                          icon: const Icon(Icons.clear_all_rounded, size: 18),
                          label: const Text('Limpiar filtros'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Botones claros de Exportación PDF, Excel (.xlsx) y Google Drive
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                ),
                onPressed: _exporting ? null : _showPdfOptions,
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: const Text('Exportar PDF'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B5E20),
                ),
                onPressed: _exporting ? null : () => _exportExcel(),
                icon: const Icon(Icons.table_chart_rounded),
                label: const Text('Exportar Excel'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.info,
              backgroundColor: Colors.white,
            ),
            onPressed: _exporting ? null : _showDriveReportOptions,
            icon: const Icon(Icons.add_to_drive_rounded, size: 20),
            label: const Text('Guardar reporte en Google Drive (PDF / Excel)'),
          ),
        ),
        if (_exporting) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 16),

        // Vista previa en pantalla
        Text(
          'Vista previa (${_previewCount()} registros)',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          _buildPreviewTable(),
      ],
    );
  }

  int _previewCount() {
    switch (_reportType) {
      case ReportType.kardex:
        return _movements.length;
      case ReportType.stock:
        return _stockProducts.length;
      case ReportType.debts:
        return _debts.length;
    }
  }

  Widget _buildPreviewTable() {
    switch (_reportType) {
      case ReportType.kardex:
        if (_movements.isEmpty) {
          return _emptyPreview('Sin movimientos en este período.');
        }
        return Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 16,
              headingRowColor: WidgetStateProperty.all(AppColors.primaryContainer),
              columns: const [
                DataColumn(label: Text('Fecha')),
                DataColumn(label: Text('Comprobante')),
                DataColumn(label: Text('Producto')),
                DataColumn(label: Text('Prov./Solic.')),
                DataColumn(label: Text('Ingreso')),
                DataColumn(label: Text('Salida')),
                DataColumn(label: Text('Saldo')),
                DataColumn(label: Text('Cultivo')),
                DataColumn(label: Text('Origen/Dest.')),
              ],
              rows: _movements.map((m) {
                return DataRow(cells: [
                  DataCell(Text(Formatters.dateDisplay(m.date))),
                  DataCell(Text(m.voucherNumber)),
                  DataCell(Text(m.productName,
                      style: const TextStyle(fontWeight: FontWeight.w600))),
                  DataCell(Text(m.partnerName)),
                  DataCell(Text(
                    m.isEntry
                        ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}'
                        : '-',
                    style: TextStyle(
                      color: m.isEntry ? AppColors.primary : AppColors.textSecondary,
                      fontWeight: m.isEntry ? FontWeight.w700 : FontWeight.normal,
                    ),
                  )),
                  DataCell(Text(
                    m.isExit
                        ? '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}'
                        : '-',
                    style: TextStyle(
                      color: m.isExit ? AppColors.danger : AppColors.textSecondary,
                      fontWeight: m.isExit ? FontWeight.w700 : FontWeight.normal,
                    ),
                  )),
                  DataCell(Text(
                    Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  )),
                  DataCell(Text(m.cropName)),
                  DataCell(Text(m.originDestination)),
                ]);
              }).toList(),
            ),
          ),
        );

      case ReportType.stock:
        if (_stockProducts.isEmpty) {
          return _emptyPreview('Sin productos para mostrar.');
        }
        final author = _currentAuthorLabel;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (author != null)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.badge_outlined,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Elaborado por: $author',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Card(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 16,
                  headingRowColor:
                      WidgetStateProperty.all(AppColors.primaryContainer),
                  columns: const [
                    DataColumn(label: Text('Producto')),
                    DataColumn(label: Text('Presentación')),
                    DataColumn(label: Text('Stock Físico')),
                    DataColumn(label: Text('Equiv. Unid.')),
                    DataColumn(label: Text('Deuda')),
                  ],
                  rows: _stockProducts.map((p) {
                    return DataRow(cells: [
                      DataCell(Text(p.name,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(p.presentationSummary)),
                      DataCell(Text(
                        Formatters.qtyWithUnit(p.currentStock, p.baseUnit),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.currentStock > 0
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      )),
                      DataCell(Text(p.stockBreakdownLabel)),
                      DataCell(Text(
                        p.hasDebt
                            ? Formatters.qtyWithUnit(
                                p.activeDebtQty, p.baseUnit)
                            : '-',
                        style: TextStyle(
                          color: p.hasDebt
                              ? AppColors.danger
                              : AppColors.textSecondary,
                          fontWeight: p.hasDebt
                              ? FontWeight.w700
                              : FontWeight.normal,
                        ),
                      )),
                    ]);
                  }).toList(),
                ),
              ),
            ),
          ],
        );

      case ReportType.debts:
        if (_debts.isEmpty) {
          return _emptyPreview('No hay deudas registradas en este período.');
        }
        return Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 16,
              headingRowColor: WidgetStateProperty.all(AppColors.dangerContainer),
              columns: const [
                DataColumn(label: Text('Fecha')),
                DataColumn(label: Text('Guía')),
                DataColumn(label: Text('Producto')),
                DataColumn(label: Text('Solicitante')),
                DataColumn(label: Text('Fundo')),
                DataColumn(label: Text('Pendiente')),
                DataColumn(label: Text('Estado')),
              ],
              rows: _debts.map((d) {
                return DataRow(cells: [
                  DataCell(Text(Formatters.dateDisplay(d.date))),
                  DataCell(Text(d.voucherNumber)),
                  DataCell(Text(d.productName,
                      style: const TextStyle(fontWeight: FontWeight.w600))),
                  DataCell(Text(d.requesterName)),
                  DataCell(Text(d.destinationName)),
                  DataCell(Text(
                    Formatters.qtyWithUnit(d.remainingQty, d.baseUnit),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: d.isSettled ? AppColors.primary : AppColors.danger,
                    ),
                  )),
                  DataCell(Text(d.statusLabel)),
                ]);
              }).toList(),
            ),
          ),
        );
    }
  }

  Widget _emptyPreview(String msg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(msg, style: const TextStyle(color: AppColors.textSecondary)),
        ),
      ),
    );
  }
}

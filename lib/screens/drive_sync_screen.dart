import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/drive_sync_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';

/// Pantalla dedicada de Sincronización con Google Drive accesible para TODOS los roles
/// (Ayudante de Almacén, Jefe de Almacén y Super Admin).
/// Permite:
/// 1) Sincronizar todos los movimientos, stock, deudas y fotos con Google Drive.
/// 2) Guardar reportes PDF y Excel (.xlsx) directamente en Google Drive.
/// 3) Restaurar desde Google Drive (reservado a Super Admin).
class DriveSyncScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;

  const DriveSyncScreen({super.key, this.onDataChanged});

  @override
  State<DriveSyncScreen> createState() => _DriveSyncScreenState();
}

class _DriveSyncScreenState extends State<DriveSyncScreen> {
  DriveSyncStatus _status = const DriveSyncStatus();
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    DriveAutoSyncController.instance.statusRevision.addListener(_onAutoSyncChanged);
    _loadStatus();
  }

  @override
  void dispose() {
    DriveAutoSyncController.instance.statusRevision.removeListener(_onAutoSyncChanged);
    super.dispose();
  }

  void _onAutoSyncChanged() {
    if (mounted) _loadStatus();
  }

  Future<void> _loadStatus() async {
    final s = await DriveSyncService.getStatus();
    if (mounted) {
      setState(() {
        _status = s;
        _loading = false;
      });
    }
  }

  Future<void> _syncMovements({bool forceNewFile = false}) async {
    setState(() => _busy = true);
    try {
      final res = forceNewFile
          ? await DriveSyncService.saveNewAndLinkToDrive(
              includePhotos: _status.includePhotos,
            )
          : await DriveSyncService.syncNow(
              includePhotos: _status.includePhotos,
            );
      await _loadStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor:
                res.completed ? AppColors.primary : AppColors.textSecondary,
            content: Text(res.message),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al sincronizar con Google Drive: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveQuickReportToDrive({
    required ReportType type,
    required bool asPdf,
  }) async {
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      final monthEnd = DateTime(now.year, now.month + 1, 0);
      final startIso = Formatters.dateIso(monthStart);
      final endIso = Formatters.dateIso(monthEnd);
      final periodLabel =
          'Del ${Formatters.dateDisplay(startIso)} al ${Formatters.dateDisplay(endIso)}';
      final stamp = DateFormat('yyyyMMdd_HHmm').format(now);

      late final String fileName;
      late final String mimeType;
      late final dynamic bytes;

      final currentUser = AuthService.instance.currentUser;
      final generatedBy = currentUser != null
          ? '${currentUser.fullName} (${currentUser.role.label})'
          : null;

      if (asPdf) {
        mimeType = 'application/pdf';
        switch (type) {
          case ReportType.kardex:
            final movs = await DatabaseHelper.instance.getMovements(
              startDate: startIso,
              endDate: endIso,
              ascending: true,
            );
            bytes = await ReportService.buildKardexPdf(
              movements: movs,
              periodLabel: periodLabel,
              filtersSummary: 'Mes actual completo',
            );
            fileName = 'Kardex_AgroAlmacen_$stamp.pdf';
            break;
          case ReportType.stock:
            final prods = await DatabaseHelper.instance.getProducts();
            bytes = await ReportService.buildStockPdf(
              products: prods,
              filtersSummary: 'Catálogo completo',
              generatedBy: generatedBy,
            );
            fileName = 'Stock_Actual_AgroAlmacen_$stamp.pdf';
            break;
          case ReportType.debts:
            final debts = await DatabaseHelper.instance.getDebts(onlyActive: true);
            bytes = await ReportService.buildDebtsPdf(
              debts: debts,
              periodLabel: 'Deudas activas al ${Formatters.dateDisplay(Formatters.dateIso(now))}',
              filtersSummary: 'Pendientes activas',
            );
            fileName = 'Deudas_AgroAlmacen_$stamp.pdf';
            break;
        }
      } else {
        mimeType =
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
        switch (type) {
          case ReportType.kardex:
            final movs = await DatabaseHelper.instance.getMovements(
              startDate: startIso,
              endDate: endIso,
              ascending: true,
            );
            bytes = ReportService.buildKardexExcel(
              movements: movs,
              periodLabel: periodLabel,
            );
            fileName = 'Kardex_AgroAlmacen_$stamp.xlsx';
            break;
          case ReportType.stock:
            final prods = await DatabaseHelper.instance.getProducts();
            bytes = ReportService.buildStockExcel(
              products: prods,
              generatedBy: generatedBy,
            );
            fileName = 'Stock_Actual_AgroAlmacen_$stamp.xlsx';
            break;
          case ReportType.debts:
            final debts = await DatabaseHelper.instance.getDebts(onlyActive: true);
            bytes = ReportService.buildDebtsExcel(
              debts: debts,
              periodLabel: 'Deudas activas',
            );
            fileName = 'Deudas_AgroAlmacen_$stamp.xlsx';
            break;
        }
      }

      final res = await DriveSyncService.saveBinaryReportToDrive(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al guardar reporte en Drive: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromDrive() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar desde Google Drive'),
        content: const Text(
          'Esta acción reemplazará todos los datos locales con el archivo de respaldo seleccionado en Google Drive. ¿Desea continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, restaurar'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _busy = true);
    try {
      final res = await DriveSyncService.restoreFromDrive(
        useLinkedUri: _status.isLinked,
      );
      if (res.completed && mounted) {
        await _loadStatus();
        widget.onDataChanged?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text(res.message),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al restaurar: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canRestore =
        AuthService.instance.currentUser?.role.canRestoreBackup ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Google Drive y Respaldo'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_busy) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                ],
                // 1. Sincronización de movimientos, stock, deudas y fotos
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: AppColors.info.withValues(alpha: 0.4)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.infoContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.add_to_drive_rounded,
                                color: AppColors.info,
                                size: 26,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Sincronizar Movimientos y Datos',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Guarda tu Kardex, stock, deudas y fotos en Google Drive',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    _status.isLinked
                                        ? Icons.cloud_done_rounded
                                        : Icons.cloud_queue_rounded,
                                    size: 18,
                                    color: _status.isLinked
                                        ? AppColors.primary
                                        : AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _status.isLinked
                                          ? 'Archivo vinculado: ${_status.linkedFileName}'
                                          : 'Aún no hay archivo vinculado en Google Drive',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Última sincronización: ${_status.lastSyncDisplay}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _status.nextSyncHint,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _status.isAutoSyncActive
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_status.lastAutoSyncError != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.warningContainer,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.warning),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.warning_amber_rounded,
                                      size: 18,
                                      color: AppColors.warning,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _status.lastAutoSyncError!,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF92400E),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _syncMovements(forceNewFile: true),
                                    icon: const Icon(Icons.link_rounded, size: 16),
                                    label: const Text('Re-vincular Google Drive'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        // Sincronización automática configurable
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                          decoration: BoxDecoration(
                            color: AppColors.primaryContainer.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                value: _status.autoSyncEnabled,
                                onChanged: _busy
                                    ? null
                                    : (v) async {
                                        await DriveSyncService.setAutoSyncEnabled(v);
                                        await _loadStatus();
                                      },
                                title: const Text(
                                  'Sincronización automática',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  _status.isLinked
                                      ? (_status.autoSyncEnabled
                                          ? 'Después de la 1ra vinculación, respalda automáticamente.'
                                          : 'Pausada — solo sincronizará cuando toques el botón.')
                                      : 'Se activará automáticamente al vincular Drive por primera vez.',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                              if (_status.autoSyncEnabled) ...[
                                const SizedBox(height: 4),
                                const Text(
                                  '¿Cada cuánto tiempo sincronizar?',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: DriveSyncStatus.intervalOptionsMinutes
                                      .map((mins) {
                                    final selected =
                                        _status.autoSyncIntervalMinutes == mins;
                                    return ChoiceChip(
                                      label: Text(
                                        DriveSyncStatus.formatInterval(mins),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      selected: selected,
                                      onSelected: _busy
                                          ? null
                                          : (_) async {
                                              await DriveSyncService
                                                  .setAutoSyncIntervalMinutes(mins);
                                              await _loadStatus();
                                            },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _status.includePhotos,
                          onChanged: _busy
                              ? null
                              : (v) async {
                                  await DriveSyncService.setIncludePhotos(v);
                                  await _loadStatus();
                                },
                          title: const Text(
                            'Incluir fotos de productos, guías y facturas',
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.info,
                            ),
                            onPressed: _busy ? null : () => _syncMovements(),
                            icon: const Icon(Icons.cloud_sync_rounded),
                            label: Text(
                              _status.isLinked
                                  ? 'Sincronizar ahora con Google Drive'
                                  : 'Vincular y Guardar en Google Drive (1ra vez)',
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _syncMovements(forceNewFile: true),
                            icon: const Icon(Icons.create_new_folder_outlined),
                            label: const Text('Guardar nueva copia en Google Drive'),
                          ),
                        ),
                        if (_status.isLinked)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      await DriveSyncService.unlinkDrive();
                                      await _loadStatus();
                                    },
                              icon: const Icon(Icons.link_off_rounded, size: 16),
                              label: const Text('Desvincular archivo'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 2. Guardar reportes PDF / Excel directamente en Google Drive
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.folder_shared_outlined,
                                color: AppColors.primary, size: 24),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Guardar Reportes en Google Drive',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Guarda directamente tus reportes en tu carpeta de Google Drive (también puedes filtrar por fechas exactas en la pestaña Reportes).',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _reportDriveRow(
                          title: 'Kardex (Mes actual)',
                          onPdf: () => _saveQuickReportToDrive(
                            type: ReportType.kardex,
                            asPdf: true,
                          ),
                          onExcel: () => _saveQuickReportToDrive(
                            type: ReportType.kardex,
                            asPdf: false,
                          ),
                        ),
                        const Divider(height: 16),
                        _reportDriveRow(
                          title: 'Stock Actual Completo',
                          onPdf: () => _saveQuickReportToDrive(
                            type: ReportType.stock,
                            asPdf: true,
                          ),
                          onExcel: () => _saveQuickReportToDrive(
                            type: ReportType.stock,
                            asPdf: false,
                          ),
                        ),
                        const Divider(height: 16),
                        _reportDriveRow(
                          title: 'Deudas Pendientes',
                          onPdf: () => _saveQuickReportToDrive(
                            type: ReportType.debts,
                            asPdf: true,
                          ),
                          onExcel: () => _saveQuickReportToDrive(
                            type: ReportType.debts,
                            asPdf: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 3. Compartir respaldo local / Restaurar (Super Admin)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Otras opciones de respaldo',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    try {
                                      await BackupService.exportAndShareBackup(
                                        includePhotos: _status.includePhotos,
                                      );
                                    } finally {
                                      if (mounted) setState(() => _busy = false);
                                    }
                                  },
                            icon: const Icon(Icons.share_outlined),
                            label: const Text('Compartir respaldo (.json) por WhatsApp / Correo'),
                          ),
                        ),
                        if (canRestore) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _restoreFromDrive,
                              icon: const Icon(Icons.cloud_download_outlined),
                              label: const Text('Restaurar datos desde Google Drive'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _reportDriveRow({
    required String title,
    required VoidCallback onPdf,
    required VoidCallback onExcel,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
          ),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFC62828),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: _busy ? null : onPdf,
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
          label: const Text('PDF'),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: _busy ? null : onExcel,
          icon: const Icon(Icons.table_chart_rounded, size: 16),
          label: const Text('Excel'),
        ),
      ],
    );
  }
}

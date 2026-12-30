import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/drive_sync_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../widgets/product_avatar.dart';
import 'general_notes_screen.dart';
import 'guides_control_screen.dart';
import 'initial_stock_screen.dart';
import 'manager_stats_screen.dart';
import 'movement_form_screen.dart';
import 'product_detail_screen.dart';
import 'weight_calculator_screen.dart';

class DashboardScreen extends StatefulWidget {
  final int refreshToken;
  final VoidCallback onDataChanged;
  final ValueChanged<int> onNavigateTab;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onOpenDriveSync;

  const DashboardScreen({
    super.key,
    required this.refreshToken,
    required this.onDataChanged,
    required this.onNavigateTab,
    this.onOpenUsers,
    this.onOpenDriveSync,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _searchCtrl = TextEditingController();
  DashboardSummary? _summary;
  List<KardexMovement> _recentMovements = [];
  List<KardexMovement> _incompleteEntries = [];
  List<WarehouseDebt> _activeDebts = [];
  List<MovementEditLog> _unreadAudits = [];
  List<Product> _searchResults = [];
  int _pendingInitialStockCount = 0;
  DriveSyncStatus _driveStatus = const DriveSyncStatus();
  UpdateInfo? _availableUpdate;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    DriveAutoSyncController.instance.statusRevision.addListener(_refreshDriveStatus);
    _load();
    _checkUpdatesSilently();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  @override
  void dispose() {
    DriveAutoSyncController.instance.statusRevision.removeListener(_refreshDriveStatus);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshDriveStatus() async {
    final s = await DriveSyncService.getStatus();
    if (mounted) setState(() => _driveStatus = s);
  }

  Future<void> _checkUpdatesSilently() async {
    final info = await UpdateService.checkForUpdate();
    if (mounted && info != null) {
      setState(() => _availableUpdate = info);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final summary = await DatabaseHelper.instance.getDashboardSummary();
    final recent = await DatabaseHelper.instance.getMovements(limit: 6);
    final incompleteEntries =
        await DatabaseHelper.instance.getIncompleteSignatureEntries();
    final debts = await DatabaseHelper.instance.getDebts(onlyActive: true);
    final unreadAudits =
        (AuthService.instance.currentUser?.role.canSetInitialStock ?? false)
            ? await DatabaseHelper.instance.getUnreadAuditLogs()
            : <MovementEditLog>[];
    final allProducts = await DatabaseHelper.instance.getProducts();
    final driveStatus = await DriveSyncService.getStatus();
    final pendingInitial = allProducts.where((p) => !p.initialStockSet).length;
    if (mounted) {
      setState(() {
        _summary = summary;
        _recentMovements = recent;
        _incompleteEntries = incompleteEntries;
        _activeDebts = debts;
        _unreadAudits = unreadAudits;
        _pendingInitialStockCount = pendingInitial;
        _driveStatus = driveStatus;
        _loading = false;
      });
    }
  }

  Future<void> _onSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    final res = await DatabaseHelper.instance.getProducts(searchQuery: query);
    if (mounted) {
      setState(() => _searchResults = res.take(5).toList());
    }
  }

  Future<void> _openMovement(String type) async {
    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(builder: (_) => MovementFormScreen(initialType: type)),
    );
    if (res != null) {
      await _load();
      widget.onDataChanged();
      if (res == 'open_debts') {
        widget.onNavigateTab(3);
      }
    }
  }

  Future<void> _openInitialStock() async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const InitialStockScreen()),
    );
    if (updated == true) {
      await _load();
      widget.onDataChanged();
    }
  }

  Future<void> _openWeightCalculator() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const WeightCalculatorScreen()),
    );
    await _load();
    widget.onDataChanged();
  }

  Future<void> _openGuidesControl() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GuidesControlScreen(
          onDataChanged: () {
            _load();
            widget.onDataChanged();
          },
          onOpenDebts: () => widget.onNavigateTab(3),
        ),
      ),
    );
    await _load();
    widget.onDataChanged();
  }

  Future<void> _openGeneralNotes() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const GeneralNotesScreen()),
    );
    await _load();
    widget.onDataChanged();
  }

  Future<void> _openManagerStats({int initialTab = 0}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagerStatsScreen(initialTab: initialTab),
      ),
    );
    await _load();
    widget.onDataChanged();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final user = AuthService.instance.currentUser;

    if (_loading || summary == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final canRegister = user?.role.canRegisterMovements ?? false;
    final canSetInitial = user?.role.canSetInitialStock ?? false;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Banner automático de actualización disponible (sin pérdida de datos)
          if (_availableUpdate != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.infoContainer,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.info.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.system_update_rounded, color: AppColors.info),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nueva versión v${_availableUpdate!.latestVersion} disponible',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: AppColors.info,
                          ),
                        ),
                        const Text(
                          'Actualiza sin perder tus datos guardados.',
                          style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.info,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () =>
                        UpdateService.showUpdateDialog(context, _availableUpdate!),
                    child: const Text('Actualizar'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Franja de usuario conectado, rol y botón directo de Cerrar sesión (visible para todos los roles)
          if (user != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_rounded,
                      color: AppColors.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Rol: ${user.role.label}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenUsers != null)
                    IconButton(
                      tooltip: 'Gestión de Usuarios',
                      icon: const Icon(Icons.group_add_outlined,
                          color: AppColors.primary, size: 22),
                      onPressed: widget.onOpenUsers,
                    ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => AuthService.instance.logout(),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Salir'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Alerta inmediata para Jefe / Super Admin cuando el ayudante editó o eliminó un movimiento
          if (canSetInitial && _unreadAudits.isNotEmpty) ...[
            Builder(
              builder: (_) {
                final latest = _unreadAudits.first;
                final verb = latest.isDeletion ? 'eliminó' : 'modificó';
                final kind =
                    latest.movementType == 'ingreso' ? 'un ingreso' : 'una salida';
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _openManagerStats(initialTab: 1),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active_rounded,
                          color: AppColors.danger,
                          size: 26,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _unreadAudits.length == 1
                                    ? 'Aviso de control: 1 cambio sin revisar'
                                    : 'Aviso de control: ${_unreadAudits.length} cambios sin revisar',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: AppColors.danger,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${latest.editedByUser} $verb $kind de ${latest.productName} (${Formatters.dateTimeDisplay(latest.editedAt)}). Toca para revisar.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.danger,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
          ],

          // Acceso directo de Stock Inicial único y Estadísticas/Control (Jefe de Almacén y Super Admin)
          if (canSetInitial) ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pendingInitialStockCount > 0
                      ? AppColors.primary
                      : AppColors.secondary,
                  minimumSize: const Size(0, 50),
                ),
                onPressed: _openInitialStock,
                icon: const Icon(Icons.scale_rounded, size: 22),
                label: Text(
                  _pendingInitialStockCount > 0
                      ? 'Cargar Stock Inicial (única vez) • $_pendingInitialStockCount pend.'
                      : 'Stock Inicial Completado (Ver inventario)',
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: AppColors.infoContainer,
                  foregroundColor: AppColors.info,
                ),
                onPressed: () => _openManagerStats(),
                icon: Badge(
                  isLabelVisible: _unreadAudits.isNotEmpty,
                  backgroundColor: AppColors.danger,
                  label: Text('${_unreadAudits.length}'),
                  child: const Icon(Icons.analytics_outlined, size: 22),
                ),
                label: const Text(
                  'Estadísticas (Semana/Mes) y Control de Cambios',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Accesos directos de operación diaria (Ayudante de Almacén y Super Admin)
          // Salida primero y más notoria por ser la operación más frecuente en almacén
          if (canRegister) ...[
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFB71C1C),
                      minimumSize: const Size(0, 58),
                      elevation: 3,
                    ),
                    onPressed: () => _openMovement('salida'),
                    icon: const Icon(Icons.outbox_rounded, size: 24),
                    label: const Text(
                      '- SALIDA',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      minimumSize: const Size(0, 58),
                    ),
                    onPressed: () => _openMovement('ingreso'),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                    label: const Text('+ Ingreso'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],

          // Herramientas operativas rápidas: Calculadora de Pesaje + Control de Guías + Notas + Drive
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    backgroundColor: Colors.white,
                  ),
                  onPressed: _openWeightCalculator,
                  icon: const Icon(Icons.calculate_outlined, size: 20),
                  label: const Text(
                    'Calcular Peso',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    backgroundColor: Colors.white,
                    foregroundColor: summary.incompleteEntrySignaturesCount > 0
                        ? AppColors.warning
                        : AppColors.primary,
                  ),
                  onPressed: _openGuidesControl,
                  icon: Badge(
                    isLabelVisible: summary.incompleteEntrySignaturesCount > 0,
                    backgroundColor: AppColors.warning,
                    label: Text('${summary.incompleteEntrySignaturesCount}'),
                    child: const Icon(Icons.fact_check_outlined, size: 20),
                  ),
                  label: const Text(
                    'Guías y Firmas',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.warning,
                  ),
                  onPressed: _openGeneralNotes,
                  icon: const Icon(Icons.sticky_note_2_outlined, size: 19),
                  label: const Text(
                    'Notas Generales',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (widget.onOpenDriveSync != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      backgroundColor: Colors.white,
                      foregroundColor: _driveStatus.lastAutoSyncError != null
                          ? AppColors.warning
                          : (_driveStatus.isAutoSyncActive
                              ? AppColors.primary
                              : AppColors.info),
                    ),
                    onPressed: widget.onOpenDriveSync,
                    icon: Icon(
                      _driveStatus.lastAutoSyncError != null
                          ? Icons.cloud_off_rounded
                          : (_driveStatus.isAutoSyncActive
                              ? Icons.cloud_done_rounded
                              : Icons.add_to_drive_rounded),
                      size: 19,
                    ),
                    label: Text(
                      _driveStatus.lastAutoSyncError != null
                          ? 'Drive • Revisar'
                          : (_driveStatus.isAutoSyncActive
                              ? 'Drive (${_driveStatus.intervalLabel})'
                              : 'Google Drive'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // Buscador rápido de productos
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Consulta rápida de stock (ej: Urea, Vitaris)...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearch('');
                      },
                    )
                  : null,
            ),
            onChanged: _onSearch,
          ),
          if (_searchResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: _searchResults.map((p) {
                  return ListTile(
                    leading: ProductAvatar(product: p, size: 40),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(p.presentationSummary),
                    trailing: Text(
                      Formatters.qtyWithUnit(p.currentStock, p.baseUnit),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.currentStock > 0 ? AppColors.primary : AppColors.danger,
                      ),
                    ),
                    onTap: () async {
                      final res = await Navigator.push<Object?>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ProductDetailScreen(productId: p.id!),
                        ),
                      );
                      if (res != null) {
                        await _load();
                        widget.onDataChanged();
                        if (res == 'open_debts') widget.onNavigateTab(3);
                      }
                    },
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Tarjetas de resumen rápido (2x2)
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              _summaryCard(
                title: 'Total Productos',
                value: '${summary.totalProducts}',
                subtitle: 'Catálogo activo',
                icon: Icons.inventory_2_rounded,
                color: AppColors.primary,
                bgColor: AppColors.primaryContainer,
                onTap: () => widget.onNavigateTab(1),
              ),
              _summaryCard(
                title: 'Guías Recibidas',
                value: '${summary.receivedGuidesCount}',
                subtitle: summary.incompleteEntrySignaturesCount > 0
                    ? '${summary.incompleteEntrySignaturesCount} con firmas pend. (${summary.totalMissingEntrySteps})'
                    : 'Todas completas 3/3',
                icon: Icons.receipt_long_rounded,
                color: summary.incompleteEntrySignaturesCount > 0
                    ? AppColors.warning
                    : AppColors.info,
                bgColor: summary.incompleteEntrySignaturesCount > 0
                    ? AppColors.warningContainer
                    : AppColors.infoContainer,
                onTap: _openGuidesControl,
              ),
              _summaryCard(
                title: 'Movimientos Hoy',
                value: '${summary.todayMovements}',
                subtitle: summary.lowStockCount > 0
                    ? '${summary.lowStockCount} con stock bajo'
                    : 'Ingresos y salidas',
                icon: Icons.swap_vert_rounded,
                color: AppColors.info,
                bgColor: AppColors.infoContainer,
                onTap: () => widget.onNavigateTab(2),
              ),
              _summaryCard(
                title: 'Deudas Pendientes',
                value: '${summary.activeDebtCount}',
                subtitle: summary.activeDebtCount == 0
                    ? 'Sin pendientes'
                    : '${Formatters.qtyWithUnit(summary.activeDebtKg, 'kg')} / ${Formatters.qtyWithUnit(summary.activeDebtLiters, 'L')}',
                icon: Icons.assignment_late_rounded,
                color: AppColors.danger,
                bgColor: AppColors.dangerContainer,
                onTap: () => widget.onNavigateTab(3),
              ),
            ],
          ),

          // Notificaciones de Firmas / Entregas Pendientes en Ingresos
          if (_incompleteEntries.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Notificaciones de Firmas (${_incompleteEntries.length})',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
                TextButton(
                  onPressed: _openGuidesControl,
                  child: const Text('Completar'),
                ),
              ],
            ),
            ..._incompleteEntries.take(3).map((m) {
              final ref = m.hasVoucherNumber
                  ? 'Guía ${m.voucherNumber}'
                  : 'Ingreso #${m.id}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: AppColors.warning.withValues(alpha: 0.55),
                    ),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.warningContainer,
                      child: Text(
                        '${m.completedEntryStepsCount}/3',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                    title: Text(
                      '$ref • ${m.productName}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      m.pendingEntryNotificationText,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _openGuidesControl,
                  ),
                ),
              );
            }),
          ],

          // Alerta destacada de Deudas Pendientes
          if (_activeDebts.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Alertas de Deuda Pendiente',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.danger,
                  ),
                ),
                TextButton(
                  onPressed: () => widget.onNavigateTab(3),
                  child: const Text('Ver todas'),
                ),
              ],
            ),
            ..._activeDebts.take(3).map((d) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                  ),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.dangerContainer,
                      child: Icon(Icons.pending_actions_rounded, color: AppColors.danger),
                    ),
                    title: Text(
                      '${d.productName} • Debe ${Formatters.qtyWithUnit(d.remainingQty, d.baseUnit)}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    subtitle: Text(
                      'Guía ${d.voucherNumber} • ${d.requesterName} • ${d.destinationName}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.onNavigateTab(3),
                  ),
                ),
              );
            }),
          ],

          // Últimos movimientos registrados
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Últimos Movimientos',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              TextButton(
                onPressed: () => widget.onNavigateTab(2),
                child: const Text('Ver Kardex'),
              ),
            ],
          ),
          if (_recentMovements.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: const [
                    Icon(Icons.agriculture_rounded, size: 40, color: AppColors.primary),
                    SizedBox(height: 8),
                    Text(
                      '¡Almacén listo para operar!',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Los 30 productos, cultivos y fundos ya están precargados. Registre su stock inicial o sus ingresos y salidas arriba.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._recentMovements.map((m) {
              final accent = m.isEntry ? AppColors.primary : AppColors.danger;
              final dtText = m.effectiveTimeDisplay.isNotEmpty
                  ? '${Formatters.dateDisplay(m.date)} ${m.effectiveTimeDisplay}'
                  : Formatters.dateDisplay(m.date);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: m.isEntry
                          ? AppColors.primaryContainer
                          : AppColors.dangerContainer,
                      child: Icon(
                        m.isEntry
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_upward_rounded,
                        color: accent,
                      ),
                    ),
                    title: Text(
                      m.productName,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      '$dtText • ${m.partnerName} • ${m.originDestination}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          m.isEntry
                              ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}'
                              : '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                        Text(
                          'Saldo: ${Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 17, color: color),
                  ),
                ],
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/app_user.dart';
import '../models/master_models.dart';
import '../services/auth_service.dart';
import '../services/drive_sync_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'catalog_screen.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'drive_sync_screen.dart';
import 'general_notes_screen.dart';
import 'guides_control_screen.dart';
import 'kardex_screen.dart';
import 'manager_stats_screen.dart';
import 'reports_screen.dart';
import 'settings_masters_screen.dart';
import 'users_management_screen.dart';
import 'weight_calculator_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  int _refreshToken = 0;
  int _activeDebtCount = 0;
  int _incompleteEntriesCount = 0;
  int _unreadAuditCount = 0;
  int _totalAlertsCount = 0;

  static const _titles = [
    'AgroAlmacén Pro',
    'Catálogo de Productos',
    'Movimientos (Kardex)',
    'Pendientes / Deudas',
    'Reportes y Exportación',
  ];

  AppUser get _user => AuthService.instance.currentUser!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshBadge();
    DriveAutoSyncController.instance.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DriveAutoSyncController.instance.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      DriveAutoSyncController.instance.onAppResumed();
    }
  }

  Future<void> _refreshBadge() async {
    final summary = await DatabaseHelper.instance.getDashboardSummary();
    if (mounted) {
      final isBoss = _user.role.canSetInitialStock;
      setState(() {
        _activeDebtCount = summary.activeDebtCount;
        _incompleteEntriesCount = summary.incompleteEntrySignaturesCount;
        _unreadAuditCount = isBoss ? summary.unreadAuditCount : 0;
        _totalAlertsCount = summary.totalAlertsForRole(isBoss: isBoss);
      });
    }
  }

  void _triggerGlobalRefresh() {
    setState(() => _refreshToken++);
    _refreshBadge();
    DriveAutoSyncController.instance.notifyLocalDataChanged();
  }

  void _navigateToTab(int index) {
    setState(() => _currentIndex = index);
    _refreshBadge();
  }

  Future<void> _openSettings({int initialTabIndex = 0}) async {
    if (!_user.role.canManageMasters) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsMastersScreen(
          onDataChanged: _triggerGlobalRefresh,
          initialTabIndex: initialTabIndex,
        ),
      ),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _openUsers() async {
    if (!_user.role.canManageUsers) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const UsersManagementScreen()),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _openCalculator() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const WeightCalculatorScreen()),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _openGuidesControl() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GuidesControlScreen(
          onDataChanged: _triggerGlobalRefresh,
          onOpenDebts: () => _navigateToTab(3),
        ),
      ),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _showNotificationsCenter() async {
    final isBoss = _user.role.canSetInitialStock;
    final unreadAudits = isBoss
        ? await DatabaseHelper.instance.getUnreadAuditLogs()
        : <MovementEditLog>[];
    final incompleteEntries =
        await DatabaseHelper.instance.getIncompleteSignatureEntries();
    final pendingExits = await DatabaseHelper.instance.getMovements(
      movementType: 'salida',
      dispatchStatusFilter: 'pendiente',
    );
    final openDebts = await DatabaseHelper.instance.getDebts(onlyActive: true);
    final lowStock =
        await DatabaseHelper.instance.getProducts(onlyLowStock: true);
    if (!mounted) return;

    final hasAny = unreadAudits.isNotEmpty ||
        incompleteEntries.isNotEmpty ||
        pendingExits.isNotEmpty ||
        openDebts.isNotEmpty ||
        lowStock.isNotEmpty;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.notifications_active_rounded,
                        color: AppColors.primary, size: 24),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Notificaciones de Almacén',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (hasAny)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.warningContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${unreadAudits.length + incompleteEntries.length + pendingExits.length + openDebts.length + lowStock.length} pendiente(s)',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                  ],
                ),
                const Divider(height: 18),
                if (!hasAny)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.check_circle_outline_rounded,
                              size: 46, color: AppColors.primary),
                          SizedBox(height: 8),
                          Text(
                            '¡Todo al día!',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'No tienes alertas, firmas pendientes, salidas sin despachar ni deudas abiertas.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  if (unreadAudits.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Modificaciones / Eliminaciones (${unreadAudits.length})',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await DatabaseHelper.instance.markAllAuditLogsSeen();
                            if (ctx.mounted) Navigator.pop(ctx);
                            _triggerGlobalRefresh();
                          },
                          child: const Text('Marcar vistas'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ...unreadAudits.take(8).map((log) {
                      final isDel = log.isDeletion;
                      final actionLabel = isDel ? 'ELIMINÓ' : 'MODIFICÓ';
                      final typeLabel =
                          log.movementType == 'ingreso' ? 'Ingreso' : 'Salida';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: (isDel ? AppColors.danger : AppColors.info)
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            backgroundColor: isDel
                                ? AppColors.dangerContainer
                                : AppColors.infoContainer,
                            child: Icon(
                              isDel
                                  ? Icons.delete_forever_outlined
                                  : Icons.edit_note_rounded,
                              color: isDel ? AppColors.danger : AppColors.info,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            '$actionLabel $typeLabel • ${log.productName}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: isDel
                                  ? AppColors.danger
                                  : AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${log.editedByUser} • ${Formatters.dateTimeDisplay(log.editedAt)}\n${log.changesSummary}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            Navigator.pop(ctx);
                            _openManagerStats(initialTab: 1);
                          },
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                  ],
                  if (incompleteEntries.isNotEmpty) ...[
                    Text(
                      'Firmas / Entregas pendientes en ingresos (${incompleteEntries.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warning,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...incompleteEntries.map((m) {
                      final ref = m.hasVoucherNumber
                          ? 'Guía ${m.voucherNumber}'
                          : 'Ingreso #${m.id}';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: AppColors.warning.withValues(alpha: 0.5),
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            backgroundColor: AppColors.warningContainer,
                            child: Text(
                              '${m.completedEntryStepsCount}/3',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                          title: Text(
                            '$ref • ${m.productName}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 13.5),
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
                          onTap: () {
                            Navigator.pop(ctx);
                            _openGuidesControl();
                          },
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                  ],
                  if (pendingExits.isNotEmpty) ...[
                    Text(
                      'Salidas pendientes de despacho (${pendingExits.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.info,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...pendingExits.take(5).map((m) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            dense: true,
                            leading: const CircleAvatar(
                              backgroundColor: AppColors.infoContainer,
                              child: Icon(Icons.local_shipping_outlined,
                                  color: AppColors.info, size: 18),
                            ),
                            title: Text(
                              '${m.productName} (-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              '${m.partnerName} • ${m.originDestination}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              Navigator.pop(ctx);
                              _openGuidesControl();
                            },
                          ),
                        )),
                    const SizedBox(height: 10),
                  ],
                  if (openDebts.isNotEmpty) ...[
                    Text(
                      'Deudas pendientes de entrega (${openDebts.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...openDebts.take(5).map((d) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            dense: true,
                            leading: const CircleAvatar(
                              backgroundColor: AppColors.dangerContainer,
                              child: Icon(Icons.pending_actions_rounded,
                                  color: AppColors.danger, size: 18),
                            ),
                            title: Text(
                              '${d.productName} • Debe ${Formatters.qtyWithUnit(d.remainingQty, d.baseUnit)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              '${d.requesterName} • ${d.destinationName}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              Navigator.pop(ctx);
                              _navigateToTab(3);
                            },
                          ),
                        )),
                    const SizedBox(height: 10),
                  ],
                  if (lowStock.isNotEmpty) ...[
                    Text(
                      'Productos con stock bajo (${lowStock.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warning,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...lowStock.take(5).map((p) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            dense: true,
                            leading: const CircleAvatar(
                              backgroundColor: AppColors.warningContainer,
                              child: Icon(Icons.inventory_2_outlined,
                                  color: AppColors.warning, size: 18),
                            ),
                            title: Text(
                              p.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              'Stock: ${Formatters.qtyWithUnit(p.currentStock, p.baseUnit)} (Mín.: ${Formatters.qtyWithUnit(p.minStock, p.baseUnit)})',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              Navigator.pop(ctx);
                              _navigateToTab(1);
                            },
                          ),
                        )),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showChangePinDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorMsg;

    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Cambiar mi PIN'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'PIN actual *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Nuevo PIN (mín. 4 caracteres) *',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirmar nuevo PIN *'),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  errorMsg!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (newCtrl.text.trim() != confirmCtrl.text.trim()) {
                  setLocal(() => errorMsg = 'Los nuevos PIN no coinciden.');
                  return;
                }
                try {
                  await DatabaseHelper.instance.changeOwnPin(
                    userId: _user.id!,
                    currentPin: currentCtrl.text,
                    newPin: newCtrl.text,
                  );
                  await AuthService.instance.refreshCurrentUser();
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  setLocal(() {
                    errorMsg = e
                        .toString()
                        .replaceFirst('Invalid argument(s): ', '')
                        .replaceFirst('Bad state: ', '');
                  });
                }
              },
              child: const Text('Actualizar PIN'),
            ),
          ],
        ),
      ),
    );

    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();

    if (changed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.primary,
          content: Text('PIN actualizado correctamente.'),
        ),
      );
    }
  }

  void _showAccountSheet() {
    final user = _user;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primaryContainer,
                    child: Icon(
                      user.role.isSuperAdmin
                          ? Icons.admin_panel_settings_rounded
                          : (user.role.isWarehouseManager
                              ? Icons.manage_accounts_rounded
                              : Icons.inventory_rounded),
                      color: AppColors.primary,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '@${user.username} • ${user.role.label}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  user.role.permissionsSummary,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calculate_outlined, color: AppColors.primary),
                title: const Text('Calculadora de Pesaje'),
                subtitle: const Text(
                  'Calcula sacos, sobrantes y tara antes de despachar',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openCalculator();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.fact_check_outlined, color: AppColors.primary),
                title: const Text('Control de Guías y Despachos'),
                subtitle: Text(
                  _incompleteEntriesCount > 0
                      ? '$_incompleteEntriesCount ingreso(s) con firmas/entrega pendiente(s)'
                      : 'Firmas, fotos y estado de salidas',
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openGuidesControl();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sticky_note_2_outlined,
                    color: AppColors.warning),
                title: const Text('Notas Generales'),
                subtitle: const Text(
                  'Anotaciones libres del almacén con fecha y hora',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openGeneralNotes();
                },
              ),
              if (user.role.canSetInitialStock)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.analytics_outlined,
                      color: AppColors.info),
                  title: const Text('Estadísticas y Control de Ediciones'),
                  subtitle: const Text(
                    'Resumen semanal/mensual y auditoría de correcciones',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openManagerStats();
                  },
                ),
              if (user.role.canManageUsers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.group_outlined, color: AppColors.primary),
                  title: const Text('Gestión de Usuarios'),
                  subtitle: Text(
                    user.role.isSuperAdmin
                        ? 'Administrar todos los roles'
                        : 'Crear y gestionar Ayudantes de Almacén',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openUsers();
                  },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_to_drive_rounded, color: AppColors.info),
                title: const Text('Sincronizar con Google Drive'),
                subtitle: const Text(
                  'Guardar movimientos, fotos y reportes PDF/Excel',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          DriveSyncScreen(onDataChanged: _triggerGlobalRefresh),
                    ),
                  );
                },
              ),
              if (user.role.canManageMasters)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.settings_outlined, color: AppColors.primary),
                  title: const Text('Ajustes y Maestros'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openSettings();
                  },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_reset_rounded, color: AppColors.info),
                title: const Text('Cambiar mi PIN'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showChangePinDialog();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.system_update_rounded, color: AppColors.primary),
                title: const Text('Buscar actualizaciones'),
                subtitle: const Text(
                  'Actualiza la app sin perder tus datos',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final messenger = ScaffoldMessenger.of(context);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Buscando actualizaciones...')),
                  );
                  final info = await UpdateService.checkForUpdate();
                  if (!mounted) return;
                  if (info != null) {
                    await UpdateService.showUpdateDialog(context, info);
                  } else {
                    final v = await UpdateService.getInstalledVersion();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: AppColors.primary,
                        content: Text('Ya tienes la última versión instalada (v$v).'),
                      ),
                    );
                  }
                },
              ),
              const Divider(),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                  ),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await AuthService.instance.logout();
                  },
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Cerrar sesión / Cambiar de usuario'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDriveSync() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DriveSyncScreen(onDataChanged: _triggerGlobalRefresh),
      ),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _openGeneralNotes() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const GeneralNotesScreen()),
    );
    _triggerGlobalRefresh();
  }

  Future<void> _openManagerStats({int initialTab = 0}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagerStatsScreen(initialTab: initialTab),
      ),
    );
    _triggerGlobalRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;

    final pages = [
      DashboardScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
        onNavigateTab: _navigateToTab,
        onOpenUsers: user.role.canManageUsers ? _openUsers : null,
        onOpenDriveSync: _openDriveSync,
      ),
      CatalogScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
        onOpenDebtsTab: () => _navigateToTab(3),
      ),
      KardexScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
        onOpenDebtsTab: () => _navigateToTab(3),
      ),
      DebtsScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
      ),
      ReportsScreen(refreshToken: _refreshToken),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (_currentIndex == 0) ...[
              const Icon(Icons.eco_rounded, size: 24),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                _titles[_currentIndex],
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notificaciones y pendientes',
            icon: Badge(
              isLabelVisible: _totalAlertsCount > 0,
              backgroundColor: AppColors.danger,
              label: Text('$_totalAlertsCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: _showNotificationsCenter,
          ),
          if (user.role.canSetInitialStock)
            IconButton(
              tooltip: 'Estadísticas y Control de Cambios',
              icon: Badge(
                isLabelVisible: _unreadAuditCount > 0,
                backgroundColor: AppColors.danger,
                label: Text('$_unreadAuditCount'),
                child: const Icon(Icons.analytics_outlined),
              ),
              onPressed: () => _openManagerStats(
                initialTab: _unreadAuditCount > 0 ? 1 : 0,
              ),
            ),
          IconButton(
            tooltip: 'Notas Generales',
            icon: const Icon(Icons.sticky_note_2_outlined),
            onPressed: _openGeneralNotes,
          ),
          IconButton(
            tooltip: 'Control de Guías y Despachos',
            icon: Badge(
              isLabelVisible: _incompleteEntriesCount > 0,
              backgroundColor: AppColors.warning,
              label: Text('$_incompleteEntriesCount'),
              child: const Icon(Icons.fact_check_outlined),
            ),
            onPressed: _openGuidesControl,
          ),
          if (user.role.canManageMasters)
            IconButton(
              tooltip: 'Ajustes, Maestros y Google Drive',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => _openSettings(),
            ),
          IconButton(
            tooltip: 'Mi cuenta (${user.role.label})',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: _showAccountSheet,
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _navigateToTab,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Inicio',
          ),
          const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2_rounded),
            label: 'Catálogo',
          ),
          const NavigationDestination(
            icon: Icon(Icons.swap_vert_rounded),
            selectedIcon: Icon(Icons.swap_vert_circle_rounded),
            label: 'Kardex',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _activeDebtCount > 0,
              backgroundColor: AppColors.danger,
              label: Text('$_activeDebtCount'),
              child: const Icon(Icons.pending_actions_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _activeDebtCount > 0,
              backgroundColor: AppColors.danger,
              label: Text('$_activeDebtCount'),
              child: const Icon(Icons.pending_actions_rounded),
            ),
            label: 'Deudas',
          ),
          const NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Reportes',
          ),
        ],
      ),
    );
  }
}

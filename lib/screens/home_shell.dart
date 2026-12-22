import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../services/drive_sync_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'catalog_screen.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'guides_control_screen.dart';
import 'kardex_screen.dart';
import 'reports_screen.dart';
import 'settings_masters_screen.dart';
import 'users_management_screen.dart';
import 'weight_calculator_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;
  int _refreshToken = 0;
  int _activeDebtCount = 0;
  int _unsignedGuidesCount = 0;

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
    _refreshBadge();
  }

  Future<void> _refreshBadge() async {
    final summary = await DatabaseHelper.instance.getDashboardSummary();
    if (mounted) {
      setState(() {
        _activeDebtCount = summary.activeDebtCount;
        _unsignedGuidesCount = summary.unsignedGuidesCount;
      });
    }
  }

  void _triggerGlobalRefresh() {
    setState(() => _refreshToken++);
    _refreshBadge();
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
                  _unsignedGuidesCount > 0
                      ? '$_unsignedGuidesCount guía(s) pendiente(s) de firma'
                      : 'Firmas, fotos y estado de salidas',
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openGuidesControl();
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
                  'Respaldo en la nube con fotos y datos',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (user.role.canManageMasters) {
                    _openSettings(initialTabIndex: 3);
                  } else {
                    final messenger = ScaffoldMessenger.of(context);
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Preparando respaldo para Google Drive...'),
                      ),
                    );
                    try {
                      final res = await DriveSyncService.syncNow();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: res.completed
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          content: Text(res.message),
                        ),
                      );
                    } catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: AppColors.danger,
                          content: Text('Error al sincronizar con Drive: $e'),
                        ),
                      );
                    }
                  }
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

  @override
  Widget build(BuildContext context) {
    final user = _user;

    final pages = [
      DashboardScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
        onNavigateTab: _navigateToTab,
        onOpenUsers: user.role.canManageUsers ? _openUsers : null,
        onOpenDriveSync: user.role.canManageMasters
            ? () => _openSettings(initialTabIndex: 3)
            : null,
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
            tooltip: 'Calculadora de Pesaje',
            icon: const Icon(Icons.calculate_outlined),
            onPressed: _openCalculator,
          ),
          IconButton(
            tooltip: 'Control de Guías y Despachos',
            icon: Badge(
              isLabelVisible: _unsignedGuidesCount > 0,
              backgroundColor: AppColors.warning,
              label: Text('$_unsignedGuidesCount'),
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

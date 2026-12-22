import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../theme/app_theme.dart';
import 'catalog_screen.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'kardex_screen.dart';
import 'reports_screen.dart';
import 'settings_masters_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;
  int _refreshToken = 0;
  int _activeDebtCount = 0;

  static const _titles = [
    'AgroAlmacén Pro',
    'Catálogo de Productos',
    'Movimientos (Kardex)',
    'Pendientes / Deudas',
    'Reportes y Exportación',
  ];

  @override
  void initState() {
    super.initState();
    _refreshBadge();
  }

  Future<void> _refreshBadge() async {
    final summary = await DatabaseHelper.instance.getDashboardSummary();
    if (mounted) {
      setState(() => _activeDebtCount = summary.activeDebtCount);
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

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsMastersScreen(onDataChanged: _triggerGlobalRefresh),
      ),
    );
    _triggerGlobalRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(
        refreshToken: _refreshToken,
        onDataChanged: _triggerGlobalRefresh,
        onNavigateTab: _navigateToTab,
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
            tooltip: 'Ajustes, Maestros y Respaldo',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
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

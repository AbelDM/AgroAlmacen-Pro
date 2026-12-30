import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/master_models.dart';
import '../theme/app_theme.dart';

enum _StatsPeriod { thisWeek, lastWeek, thisMonth, lastMonth }

/// Panel de Estadísticas Semanales/Mensuales y Control de Ediciones
/// diseñado para el Jefe de Almacén y Super Admin.
class ManagerStatsScreen extends StatefulWidget {
  final int initialTab;

  const ManagerStatsScreen({super.key, this.initialTab = 0});

  @override
  State<ManagerStatsScreen> createState() => _ManagerStatsScreenState();
}

class _ManagerStatsScreenState extends State<ManagerStatsScreen> {
  final _db = DatabaseHelper.instance;
  final _auditSearchCtrl = TextEditingController();

  _StatsPeriod _period = _StatsPeriod.thisWeek;
  bool _loadingStats = true;
  bool _loadingLogs = true;

  PeriodStats? _stats;
  List<MovementEditLog> _editLogs = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _auditSearchCtrl.dispose();
    super.dispose();
  }

  ({DateTime start, DateTime end, String label}) _resolvePeriodRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case _StatsPeriod.thisWeek:
        final monday = today.subtract(Duration(days: today.weekday - 1));
        final sunday = monday.add(const Duration(days: 6));
        return (start: monday, end: sunday, label: 'Esta Semana');
      case _StatsPeriod.lastWeek:
        final thisMonday = today.subtract(Duration(days: today.weekday - 1));
        final prevMonday = thisMonday.subtract(const Duration(days: 7));
        final prevSunday = thisMonday.subtract(const Duration(days: 1));
        return (start: prevMonday, end: prevSunday, label: 'Semana Anterior');
      case _StatsPeriod.thisMonth:
        final first = DateTime(today.year, today.month, 1);
        final last = DateTime(today.year, today.month + 1, 0);
        return (start: first, end: last, label: 'Este Mes');
      case _StatsPeriod.lastMonth:
        final first = DateTime(today.year, today.month - 1, 1);
        final last = DateTime(today.year, today.month, 0);
        return (start: first, end: last, label: 'Mes Anterior');
    }
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadStats(), _loadEditLogs()]);
    if (widget.initialTab == 1) {
      await _db.markAllAuditLogsSeen();
    }
  }

  Future<void> _loadStats() async {
    setState(() => _loadingStats = true);
    final range = _resolvePeriodRange();
    final result = await _db.getPeriodStats(
      startDate: Formatters.dateIso(range.start),
      endDate: Formatters.dateIso(range.end),
    );
    if (!mounted) return;
    setState(() {
      _stats = result;
      _loadingStats = false;
    });
  }

  Future<void> _loadEditLogs() async {
    setState(() => _loadingLogs = true);
    final logs = await _db.getMovementEditLogs(
      searchQuery: _auditSearchCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _editLogs = logs;
      _loadingLogs = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _editLogs.where((l) => !l.seenByManager).length;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      child: Builder(
        builder: (tabCtx) {
          final tabCtrl = DefaultTabController.of(tabCtx);
          tabCtrl.addListener(() {
            if (!tabCtrl.indexIsChanging && tabCtrl.index == 1) {
              _db.markAllAuditLogsSeen();
            }
          });
          return Scaffold(
            appBar: AppBar(
              title: const Text('Estadísticas y Control'),
              bottom: TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: Colors.white,
                tabs: [
                  const Tab(
                    icon: Icon(Icons.bar_chart_rounded, size: 20),
                    text: 'Estadísticas',
                  ),
                  Tab(
                    icon: Badge(
                      isLabelVisible: unreadCount > 0,
                      backgroundColor: AppColors.danger,
                      label: Text('$unreadCount'),
                      child: const Icon(Icons.history_edu_outlined, size: 20),
                    ),
                    text: 'Control Cambios',
                  ),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _buildStatsTab(),
                _buildAuditTab(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildStatsTab() {
    final range = _resolvePeriodRange();
    final stats = _stats;

    return RefreshIndicator(
      onRefresh: _loadStats,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Esta Semana'),
                selected: _period == _StatsPeriod.thisWeek,
                onSelected: (_) {
                  setState(() => _period = _StatsPeriod.thisWeek);
                  _loadStats();
                },
              ),
              ChoiceChip(
                label: const Text('Semana Anterior'),
                selected: _period == _StatsPeriod.lastWeek,
                onSelected: (_) {
                  setState(() => _period = _StatsPeriod.lastWeek);
                  _loadStats();
                },
              ),
              ChoiceChip(
                label: const Text('Este Mes'),
                selected: _period == _StatsPeriod.thisMonth,
                onSelected: (_) {
                  setState(() => _period = _StatsPeriod.thisMonth);
                  _loadStats();
                },
              ),
              ChoiceChip(
                label: const Text('Mes Anterior'),
                selected: _period == _StatsPeriod.lastMonth,
                onSelected: (_) {
                  setState(() => _period = _StatsPeriod.lastMonth);
                  _loadStats();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Período: ${Formatters.dateDisplay(Formatters.dateIso(range.start))} al ${Formatters.dateDisplay(Formatters.dateIso(range.end))}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          if (_loadingStats || stats == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
              children: [
                _kpiCard(
                  title: 'Salidas (${stats.exitsCount})',
                  value: _formatKgL(stats.totalExitsKg, stats.totalExitsLiters),
                  subtitle: '${stats.distinctProductsExited} producto(s) distintos',
                  icon: Icons.call_made_rounded,
                  color: AppColors.danger,
                  bg: AppColors.dangerContainer,
                ),
                _kpiCard(
                  title: 'Ingresos (${stats.entriesCount})',
                  value:
                      _formatKgL(stats.totalEntriesKg, stats.totalEntriesLiters),
                  subtitle:
                      '${stats.distinctProductsEntered} producto(s) distintos',
                  icon: Icons.call_received_rounded,
                  color: AppColors.primary,
                  bg: AppColors.primaryContainer,
                ),
                _kpiCard(
                  title: 'Total Movimientos',
                  value: '${stats.entriesCount + stats.exitsCount}',
                  subtitle:
                      '${stats.exitsCount} salidas · ${stats.entriesCount} ingresos',
                  icon: Icons.swap_vert_rounded,
                  color: AppColors.info,
                  bg: AppColors.infoContainer,
                ),
                _kpiCard(
                  title: 'Ediciones en Período',
                  value: '${stats.editsCount}',
                  subtitle: stats.editsCount == 0
                      ? 'Sin correcciones'
                      : 'Ver pestaña Control Ediciones',
                  icon: Icons.edit_note_rounded,
                  color: AppColors.warning,
                  bg: AppColors.warningContainer,
                ),
              ],
            ),
            const SizedBox(height: 18),
            _buildProductRankingCard(
              title: 'Productos que más salieron',
              icon: Icons.trending_down_rounded,
              accent: AppColors.danger,
              items: stats.topExitedProducts,
              emptyMessage: 'No se registraron salidas en este período.',
            ),
            const SizedBox(height: 14),
            _buildProductRankingCard(
              title: 'Productos que más ingresaron',
              icon: Icons.trending_up_rounded,
              accent: AppColors.primary,
              items: stats.topEnteredProducts,
              emptyMessage: 'No se registraron ingresos en este período.',
            ),
            const SizedBox(height: 14),
            _buildGroupBreakdownCard(
              title: 'Salidas por Fundo / Destino',
              icon: Icons.location_on_outlined,
              items: stats.exitsByLocation,
              emptyMessage: 'Sin salidas por fundo en este período.',
            ),
            const SizedBox(height: 14),
            _buildGroupBreakdownCard(
              title: 'Salidas por Cultivo',
              icon: Icons.eco_outlined,
              items: stats.exitsByCrop,
              emptyMessage: 'Sin salidas por cultivo en este período.',
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bg,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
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
    );
  }

  Widget _buildProductRankingCard({
    required String title,
    required IconData icon,
    required Color accent,
    required List<ProductFlowStat> items,
    required String emptyMessage,
  }) {
    final topMax = items.isEmpty ? 1.0 : items.first.totalBaseQty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (items.isNotEmpty)
                  Text(
                    '${items.length} prod.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const Divider(height: 18),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  emptyMessage,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else
              ...items.take(10).toList().asMap().entries.map((entry) {
                final idx = entry.key + 1;
                final item = entry.value;
                final ratio = topMax > 0
                    ? (item.totalBaseQty / topMax).clamp(0.05, 1.0)
                    : 0.0;
                final breakdown = Formatters.packagesBreakdown(
                  totalBaseQty: item.totalBaseQty,
                  unitWeightInBase: item.unitWeightInBase,
                  presentation: item.presentation,
                  baseUnit: item.baseUnit,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$idx',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.productName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          Text(
                            Formatters.qtyWithUnit(
                              item.totalBaseQty,
                              item.baseUnit,
                            ),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 7,
                          backgroundColor: AppColors.border,
                          valueColor: AlwaysStoppedAnimation<Color>(accent),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$breakdown · ${item.movementsCount} mov.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupBreakdownCard({
    required String title,
    required IconData icon,
    required List<GroupFlowStat> items,
    required String emptyMessage,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  emptyMessage,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else
              ...items.map(
                (g) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              g.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              '${g.movementsCount} despacho(s)',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _formatKgL(g.totalKg, g.totalLiters),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuditTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: TextField(
            controller: _auditSearchCtrl,
            onChanged: (_) => _loadEditLogs(),
            decoration: InputDecoration(
              hintText: 'Buscar por producto, usuario o cambio...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _auditSearchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _auditSearchCtrl.clear();
                        _loadEditLogs();
                      },
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: _loadingLogs
              ? const Center(child: CircularProgressIndicator())
              : _editLogs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 62,
                              color: AppColors.textSecondary
                                  .withValues(alpha: 0.45),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Sin ediciones registradas',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Cada vez que el Ayudante de Almacén u otro usuario edite una salida o ingreso, quedará registrado aquí con fecha, hora exacta y detalle del cambio.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadEditLogs,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                        itemCount: _editLogs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _buildEditLogCard(_editLogs[i]),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildEditLogCard(MovementEditLog log) {
    final isEntry = log.movementType == 'ingreso';
    final isDel = log.isDeletion;
    final badgeColor =
        isDel ? AppColors.danger : (isEntry ? AppColors.primary : AppColors.info);
    final badgeBg = isDel
        ? AppColors.dangerContainer
        : (isEntry ? AppColors.primaryContainer : AppColors.infoContainer);
    final badgeText = isDel
        ? (isEntry ? 'INGRESO ELIMINADO' : 'SALIDA ELIMINADA')
        : (isEntry ? 'INGRESO EDITADO' : 'SALIDA EDITADA');

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: !log.seenByManager
              ? badgeColor.withValues(alpha: 0.6)
              : AppColors.border,
          width: !log.seenByManager ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: badgeColor,
                    ),
                  ),
                ),
                if (!log.seenByManager) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.danger,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'NUEVO',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                const Icon(
                  Icons.schedule,
                  size: 13,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  Formatters.dateTimeDisplay(log.editedAt),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              log.productName,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  isDel ? Icons.delete_outline : Icons.person_outline,
                  size: 14,
                  color: isDel ? AppColors.danger : AppColors.info,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${isDel ? 'Eliminado por' : 'Editado por'}: ${log.editedByUser}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isDel ? AppColors.danger : AppColors.info,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                log.changesSummary,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatKgL(double kg, double liters) {
    final parts = <String>[];
    if (kg > 1e-6) parts.add('${Formatters.number(kg)} kg');
    if (liters > 1e-6) parts.add('${Formatters.number(liters)} L');
    if (parts.isEmpty) return '0 kg';
    return parts.join(' + ');
  }
}

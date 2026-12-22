import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/movement.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import 'movement_form_screen.dart';

class KardexScreen extends StatefulWidget {
  final int refreshToken;
  final VoidCallback onDataChanged;
  final VoidCallback onOpenDebtsTab;

  const KardexScreen({
    super.key,
    required this.refreshToken,
    required this.onDataChanged,
    required this.onOpenDebtsTab,
  });

  @override
  State<KardexScreen> createState() => _KardexScreenState();
}

class _KardexScreenState extends State<KardexScreen> {
  final _searchCtrl = TextEditingController();
  String _typeFilter = 'todos'; // 'todos' | 'ingreso' | 'salida'
  List<KardexMovement> _movements = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant KardexScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getMovements(
      movementType: _typeFilter == 'todos' ? null : _typeFilter,
      searchQuery: _searchCtrl.text,
    );
    if (mounted) {
      setState(() {
        _movements = list;
        _loading = false;
      });
    }
  }

  Future<void> _openForm(String type) async {
    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(builder: (_) => MovementFormScreen(initialType: type)),
    );
    if (res != null) {
      await _load();
      widget.onDataChanged();
      if (res == 'open_debts') {
        widget.onOpenDebtsTab();
      }
    }
  }

  Future<void> _confirmDelete(KardexMovement mov) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar movimiento'),
        content: Text(
          '¿Eliminar el movimiento de ${mov.productName} (Guía ${mov.voucherNumber})?\n\n'
          'El saldo del producto se recalculará automáticamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true && mov.id != null) {
      try {
        await DatabaseHelper.instance.deleteMovement(
          mov.id!,
          actor: AuthService.instance.currentUser,
        );
        await _load();
        widget.onDataChanged();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.danger,
              content: Text(e.toString().replaceFirst('Bad state: ', '')),
            ),
          );
        }
      }
    }
  }

  void _showDetails(KardexMovement m) {
    final user = AuthService.instance.currentUser;
    final canDelete = (user?.role.canDeleteMovements ?? false) &&
        (!m.isInitialStock || (user?.role.isSuperAdmin ?? false));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.productName,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (canDelete)
                    IconButton(
                      tooltip: 'Eliminar movimiento',
                      icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmDelete(m);
                      },
                    ),
                ],
              ),
              const Divider(),
              _detailRow('Tipo:', m.typeLabel),
              _detailRow('Fecha:', Formatters.dateDisplay(m.date)),
              _detailRow('Nro. Comprobante / Guía:', m.voucherNumber),
              _detailRow('Proveedor / Solicitante:', m.partnerName),
              if (m.isInitialStock)
                _detailRow(
                  'Stock inicial:',
                  '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}',
                )
              else if (m.isEntry)
                _detailRow(
                  'Ingreso:',
                  '${Formatters.packages(m.entryPackages ?? 0, m.productPresentation)} (+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)})',
                )
              else
                _detailRow(
                  'Salida despachada:',
                  '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}'
                      '${m.exitInputQty != null && m.exitInputUnit != null && m.exitInputUnit != m.productBaseUnit ? ' (${Formatters.qtyWithUnit(m.exitInputQty!, m.exitInputUnit!)})' : ''}',
                ),
              if (m.hadShortage)
                _detailRow(
                  'Faltante (Deuda):',
                  Formatters.qtyWithUnit(m.shortageQty, m.productBaseUnit),
                ),
              _detailRow(
                'Saldo posterior:',
                Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit),
              ),
              _detailRow('Cultivo:', m.cropName),
              _detailRow('Origen / Destino:', m.originDestination),
              if (m.createdByUser != null && m.createdByUser!.isNotEmpty)
                _detailRow('Registrado por:', m.createdByUser!),
              if (m.notes != null && m.notes!.isNotEmpty)
                _detailRow('Observaciones:', m.notes!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 155,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRegister =
        AuthService.instance.currentUser?.role.canRegisterMovements ?? false;

    return Column(
      children: [
        if (canRegister)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _openForm('ingreso'),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('+ Ingreso'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFB71C1C),
                    ),
                    onPressed: () => _openForm('salida'),
                    icon: const Icon(Icons.remove_rounded),
                    label: const Text('- Salida'),
                  ),
                ),
              ],
            ),
          )
        else
          const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar por producto, guía, solicitante o fundo...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        _load();
                      },
                    )
                  : null,
            ),
            onChanged: (_) => _load(),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'todos', label: Text('Todos')),
              ButtonSegment(value: 'ingreso', label: Text('Ingresos')),
              ButtonSegment(value: 'salida', label: Text('Salidas')),
            ],
            selected: {_typeFilter},
            onSelectionChanged: (sel) {
              setState(() => _typeFilter = sel.first);
              _load();
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _movements.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'No hay movimientos registrados todavía.\nUse "+ Ingreso" o "- Salida" para comenzar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _movements.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final m = _movements[i];
                          final accent =
                              m.isEntry ? AppColors.primary : AppColors.danger;
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _showDetails(m),
                              child: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          m.isEntry
                                              ? Icons.south_west_rounded
                                              : Icons.north_east_rounded,
                                          size: 18,
                                          color: accent,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            m.productName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          m.isEntry
                                              ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}'
                                              : '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '${Formatters.dateDisplay(m.date)} • Guía: ${m.voucherNumber}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                        Text(
                                          'Saldo: ${Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${m.partnerName} • ${m.cropName} • ${m.originDestination}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    if (m.hadShortage)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Pendiente generado: ${Formatters.qtyWithUnit(m.shortageQty, m.productBaseUnit)}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}

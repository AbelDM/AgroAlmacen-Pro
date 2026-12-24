import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

class DebtsScreen extends StatefulWidget {
  final int refreshToken;
  final VoidCallback onDataChanged;

  const DebtsScreen({
    super.key,
    required this.refreshToken,
    required this.onDataChanged,
  });

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  bool _onlyActive = true;
  List<WarehouseDebt> _debts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DebtsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getDebts(onlyActive: _onlyActive);
    if (mounted) {
      setState(() {
        _debts = list;
        _loading = false;
      });
    }
  }

  Future<void> _showSettleSheet(WarehouseDebt debt) async {
    final maxAllowed = debt.maxSettleableNow;
    if (maxAllowed <= 1e-6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          content: Text(
            'No hay stock disponible de ${debt.productName}. Registre primero un Ingreso.',
          ),
        ),
      );
      return;
    }

    final qtyCtrl = TextEditingController(text: Formatters.number(maxAllowed));
    final voucherCtrl = TextEditingController(
      text: debt.voucherNumber.trim().isNotEmpty ? '${debt.voucherNumber}-REG' : '',
    );
    final notesCtrl = TextEditingController();
    DateTime settleDate = DateTime.now();

    final settled = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Saldar deuda: ${debt.productName}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Solicitante: ${debt.requesterName} • ${debt.cropName} • ${debt.destinationName}',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Pendiente por entregar', style: TextStyle(fontSize: 12)),
                          Text(
                            Formatters.qtyWithUnit(debt.remainingQty, debt.baseUnit),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text('Stock disponible hoy', style: TextStyle(fontSize: 12)),
                          Text(
                            Formatters.qtyWithUnit(debt.productCurrentStock, debt.baseUnit),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Cantidad a entregar ahora (${debt.baseUnit}) *',
                    suffixText: debt.baseUnit,
                    helperText:
                        'Máximo regularizable ahora: ${Formatters.qtyWithUnit(maxAllowed, debt.baseUnit)}',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: voucherCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nro. Comprobante / Guía',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: settleDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                            locale: const Locale('es'),
                          );
                          if (picked != null) {
                            setLocal(() => settleDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Fecha'),
                          child: Text(
                            Formatters.dateDisplay(Formatters.dateIso(settleDate)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Observación (opcional)',
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final parsed =
                          double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
                      if (parsed == null || parsed <= 0 || parsed > maxAllowed + 1e-6) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Ingrese una cantidad entre 0 y ${Formatters.qtyWithUnit(maxAllowed, debt.baseUnit)}.',
                            ),
                          ),
                        );
                        return;
                      }
                      try {
                        final currentUser = AuthService.instance.currentUser;
                        final actorLabel = currentUser != null
                            ? '${currentUser.fullName} (${currentUser.role.label})'
                            : null;
                        await DatabaseHelper.instance.settleDebt(
                          debtId: debt.id!,
                          settleBaseQty: parsed,
                          date: Formatters.dateIso(settleDate),
                          voucherNumber: voucherCtrl.text.trim().isEmpty
                              ? debt.voucherNumber
                              : voucherCtrl.text.trim(),
                          notes: notesCtrl.text,
                          createdByUser: actorLabel,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('Error: $e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.check_circle_rounded),
                    label: Text(
                      maxAllowed >= debt.remainingQty - 1e-6
                          ? 'Confirmar Entrega y Saldar'
                          : 'Confirmar Entrega Parcial',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    qtyCtrl.dispose();
    voucherCtrl.dispose();
    notesCtrl.dispose();

    if (settled == true) {
      await _load();
      widget.onDataChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Deuda regularizada y movimiento registrado en el Kardex.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _debts.where((d) => !d.isSettled).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Pendientes'),
                      icon: Icon(Icons.pending_actions_rounded),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Todas / Historial'),
                      icon: Icon(Icons.history_rounded),
                    ),
                  ],
                  selected: {_onlyActive},
                  onSelectionChanged: (sel) {
                    setState(() => _onlyActive = sel.first);
                    _load();
                  },
                ),
              ),
            ],
          ),
        ),
        if (_onlyActive && activeCount > 0)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.dangerContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.assignment_late_outlined, color: AppColors.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$activeCount entrega(s) pendiente(s) por regularizar en almacén.',
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _debts.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              size: 64,
                              color: AppColors.primary.withValues(alpha: 0.4),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _onlyActive
                                  ? 'Sin deudas pendientes'
                                  : 'No hay historial de deudas',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Cuando una salida supere el stock disponible, el faltante aparecerá automáticamente aquí.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: _debts.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _buildDebtCard(_debts[i]),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildDebtCard(WarehouseDebt debt) {
    final canSettle = !debt.isSettled && debt.productCurrentStock > 1e-6;
    final statusColor = debt.isSettled
        ? AppColors.primary
        : (debt.isPartial ? AppColors.warning : AppColors.danger);
    final statusBg = debt.isSettled
        ? AppColors.primaryContainer
        : (debt.isPartial ? AppColors.warningContainer : AppColors.dangerContainer);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    debt.productName,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    debt.statusLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _miniMetric(
                    'Pendiente',
                    Formatters.qtyWithUnit(debt.remainingQty, debt.baseUnit),
                    debt.isSettled ? AppColors.primary : AppColors.danger,
                  ),
                ),
                Expanded(
                  child: _miniMetric(
                    'Faltante orig.',
                    Formatters.qtyWithUnit(debt.originalQty, debt.baseUnit),
                    AppColors.textPrimary,
                  ),
                ),
                Expanded(
                  child: _miniMetric(
                    'Stock actual',
                    Formatters.qtyWithUnit(debt.productCurrentStock, debt.baseUnit),
                    debt.productCurrentStock > 0 ? AppColors.primary : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _tag(Icons.calendar_today_outlined, Formatters.dateDisplay(debt.date)),
                if (debt.voucherNumber.trim().isNotEmpty)
                  _tag(Icons.receipt_long_outlined, 'Guía: ${debt.voucherNumber}'),
                _tag(Icons.person_outline, debt.requesterName),
                _tag(Icons.grass_rounded, debt.cropName),
                _tag(Icons.location_on_outlined, debt.destinationName),
              ],
            ),
            if (!debt.isSettled &&
                (AuthService.instance.currentUser?.role.canSettleDebts ?? false)) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: canSettle ? AppColors.primary : Colors.grey.shade400,
                  ),
                  onPressed: () => _showSettleSheet(debt),
                  icon: const Icon(Icons.task_alt_rounded, size: 20),
                  label: Text(
                    canSettle
                        ? 'Saldar / Entregar (${Formatters.qtyWithUnit(debt.maxSettleableNow, debt.baseUnit)} disp.)'
                        : 'Esperando reposición de stock',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniMetric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        Text(
          value,
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: color),
        ),
      ],
    );
  }

  Widget _tag(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppColors.textSecondary),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
      ],
    );
  }
}

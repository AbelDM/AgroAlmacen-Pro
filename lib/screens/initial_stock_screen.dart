import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import '../widgets/product_avatar.dart';

/// Pantalla dedicada para que el Jefe de Almacén (o Super Admin) registre
/// por ÚNICA VEZ el stock inicial de cada producto indicando el peso/volumen total.
/// El sistema calcula automáticamente cuántos sacos/bidones completos y sobrantes quedan.
class InitialStockScreen extends StatefulWidget {
  const InitialStockScreen({super.key});

  @override
  State<InitialStockScreen> createState() => _InitialStockScreenState();
}

class _InitialStockScreenState extends State<InitialStockScreen> {
  final _searchCtrl = TextEditingController();
  bool _showOnlyPending = true;
  List<Product> _allProducts = [];
  bool _loading = true;
  bool _anyChanged = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getProducts();
    if (mounted) {
      setState(() {
        _allProducts = list;
        _loading = false;
      });
    }
  }

  Future<void> _openInitialStockDialog(Product product) async {
    final actor = AuthService.instance.currentUser;
    if (actor == null || !actor.role.canSetInitialStock) return;
    if (product.initialStockSet) return;

    final qtyCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String selectedUnit = product.baseUnit;
    DateTime selectedDate = DateTime.now();
    String? errorMsg;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final rawVal = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
          double? baseQty;
          if (rawVal != null && rawVal >= 0) {
            try {
              baseQty = rawVal == 0
                  ? 0.0
                  : UnitConverter.toBaseUnit(
                      inputQuantity: rawVal,
                      inputUnit: selectedUnit,
                      productBaseUnit: product.baseUnit,
                    );
            } catch (_) {
              baseQty = null;
            }
          }

          final int fullPkgs = (baseQty != null && product.unitWeightInBase > 0 && baseQty > 1e-6)
              ? (baseQty + 1e-7) ~/ product.unitWeightInBase
              : 0;
          final double remRaw = (baseQty != null && product.unitWeightInBase > 0)
              ? (baseQty - fullPkgs * product.unitWeightInBase)
              : 0.0;
          final double rem = remRaw < 1e-4 ? 0.0 : UnitConverter.roundQty(remRaw);
          final breakdown = baseQty != null
              ? Formatters.packagesBreakdown(
                  totalBaseQty: baseQty,
                  unitWeightInBase: product.unitWeightInBase,
                  presentation: product.presentation,
                  baseUnit: product.baseUnit,
                )
              : null;

          return Padding(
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
                  Row(
                    children: [
                      ProductAvatar(product: product, size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${product.category} • ${product.presentationSummary}',
                              style: const TextStyle(
                                fontSize: 12.5,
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
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warningContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline_rounded,
                            color: AppColors.warning, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Registro único: ingrese el peso/volumen total actual. A partir de aquí, el Ayudante de Almacén registrará ingresos y salidas.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: qtyCtrl,
                          autofocus: true,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: product.baseUnit == 'L'
                                ? 'Volumen total actual *'
                                : 'Peso total actual *',
                            hintText: 'Ej: 175',
                            prefixIcon: const Icon(Icons.scale_rounded),
                          ),
                          onChanged: (_) => setLocal(() => errorMsg = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedUnit,
                          decoration: const InputDecoration(labelText: 'Unidad'),
                          items: UnitConverter.allowedExitUnits(product.baseUnit)
                              .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setLocal(() => selectedUnit = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  if (baseQty != null && breakdown != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primary),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CÁLCULO AUTOMÁTICO DE ENVASES',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            breakdown,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Total en almacén: ${Formatters.qtyWithUnit(baseQty, product.baseUnit)}  •  Completos: $fullPkgs ${product.presentation.toLowerCase()}(s)  •  Sobrante: ${Formatters.qtyWithUnit(rem, product.baseUnit)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: selectedDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                        locale: const Locale('es'),
                      );
                      if (picked != null) {
                        setLocal(() => selectedDate = picked);
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Fecha de inventario inicial',
                        prefixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                      ),
                      child: Text(
                        Formatters.dateDisplay(Formatters.dateIso(selectedDate)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Observación (opcional)',
                      hintText: 'Ej: Conteo físico inicial de almacén',
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final parsed =
                            double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
                        if (parsed == null || parsed < 0) {
                          setLocal(() => errorMsg = 'Ingrese un peso/volumen válido (>= 0).');
                          return;
                        }
                        try {
                          await DatabaseHelper.instance.setInitialStock(
                            actor: actor,
                            productId: product.id!,
                            inputQuantity: parsed,
                            inputUnit: selectedUnit,
                            date: Formatters.dateIso(selectedDate),
                            notes: notesCtrl.text,
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          setLocal(() {
                            errorMsg = e
                                .toString()
                                .replaceFirst('Bad state: ', '')
                                .replaceFirst('Invalid argument(s): ', '');
                          });
                        }
                      },
                      icon: const Icon(Icons.lock_clock_rounded),
                      label: const Text('Guardar Stock Inicial (Única vez)'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    qtyCtrl.dispose();
    notesCtrl.dispose();

    if (saved == true) {
      _anyChanged = true;
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Stock inicial de ${product.name} registrado correctamente.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final completedCount = _allProducts.where((p) => p.initialStockSet).length;
    final totalCount = _allProducts.length;
    final query = _searchCtrl.text.trim();

    final visibleProducts = _allProducts.where((p) {
      if (_showOnlyPending && p.initialStockSet) return false;
      if (!_showOnlyPending && !p.initialStockSet) return false;
      if (query.isNotEmpty && !Formatters.matchesQuery(p.name, query)) {
        return false;
      }
      return true;
    }).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _anyChanged);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock Inicial (Única vez)'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // Progreso de carga inicial
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Progreso de Inventario Inicial',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            Text(
                              '$completedCount / $totalCount',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: totalCount == 0 ? 0 : completedCount / totalCount,
                            minHeight: 8,
                            backgroundColor: Colors.white,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Ingrese el peso total por producto una única vez. El sistema calcula sacos/bidones completos y sobrantes.',
                          style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Buscar producto...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: true,
                          label: Text('Pendientes (${totalCount - completedCount})'),
                          icon: const Icon(Icons.pending_outlined, size: 18),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text('Registrados ($completedCount)'),
                          icon: const Icon(Icons.check_circle_outline, size: 18),
                        ),
                      ],
                      selected: {_showOnlyPending},
                      onSelectionChanged: (sel) =>
                          setState(() => _showOnlyPending = sel.first),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: visibleProducts.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _showOnlyPending
                                    ? '¡Todos los productos ya tienen su stock inicial registrado!'
                                    : 'Aún no se ha registrado el stock inicial de ningún producto.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.textSecondary),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: visibleProducts.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final p = visibleProducts[i];
                              return Card(
                                child: ListTile(
                                  leading: ProductAvatar(product: p, size: 46),
                                  title: Text(
                                    p.name,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  subtitle: p.initialStockSet
                                      ? Text(
                                          'Inicial: ${Formatters.qtyWithUnit(p.initialStockQty ?? 0, p.baseUnit)} • Actual: ${p.stockBreakdownLabel}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        )
                                      : Text(p.presentationSummary),
                                  trailing: p.initialStockSet
                                      ? const Icon(
                                          Icons.verified_rounded,
                                          color: AppColors.primary,
                                        )
                                      : FilledButton(
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                          ),
                                          onPressed: () => _openInitialStockDialog(p),
                                          child: const Text('Ingresar'),
                                        ),
                                  onTap: p.initialStockSet
                                      ? null
                                      : () => _openInitialStockDialog(p),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

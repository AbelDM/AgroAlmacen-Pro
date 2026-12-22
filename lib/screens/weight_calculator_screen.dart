import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import '../widgets/product_avatar.dart';
import 'movement_form_screen.dart';

class WeightCalculationResult {
  final Product product;
  final double netBaseQty;
  final String baseUnit;

  const WeightCalculationResult({
    required this.product,
    required this.netBaseQty,
    required this.baseUnit,
  });
}

class _ScaleReadingItem {
  final String label;
  final double grossBaseQty;
  final double tareBaseQty;

  const _ScaleReadingItem({
    required this.label,
    required this.grossBaseQty,
    required this.tareBaseQty,
  });

  double get netBaseQty => UnitConverter.roundQty(
        (grossBaseQty - tareBaseQty).clamp(0.0, double.infinity),
      );
}

/// Herramienta de Calculadora de Pesaje por producto previa al despacho.
/// Permite:
/// 1) Calcular cuántas presentaciones cerradas y cuánto suelto pesar (con tara opcional).
/// 2) Acumular varios pesajes en balanza (bruto - tara) + sacos/bidones cerrados.
/// 3) Enviar el peso calculado directamente a una Salida.
class WeightCalculatorScreen extends StatefulWidget {
  final Product? initialProduct;
  final bool returnResultOnUse;

  const WeightCalculatorScreen({
    super.key,
    this.initialProduct,
    this.returnResultOnUse = false,
  });

  @override
  State<WeightCalculatorScreen> createState() => _WeightCalculatorScreenState();
}

class _WeightCalculatorScreenState extends State<WeightCalculatorScreen> {
  final _targetQtyCtrl = TextEditingController();
  final _tareCtrl = TextEditingController();
  final _batchGrossCtrl = TextEditingController();
  final _batchTareCtrl = TextEditingController();

  List<Product> _products = [];
  Product? _selectedProduct;
  String _mode = 'desglose'; // 'desglose' | 'acumulador'
  String _inputUnit = 'kg';
  String _tareUnit = 'kg';
  String _batchUnit = 'kg';
  int _closedPackagesCount = 0;
  final List<_ScaleReadingItem> _readings = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.initialProduct;
    if (_selectedProduct != null) {
      _syncUnitsForProduct(_selectedProduct!);
    }
    _targetQtyCtrl.addListener(_refreshUi);
    _tareCtrl.addListener(_refreshUi);
    _loadProducts();
  }

  @override
  void dispose() {
    _targetQtyCtrl.removeListener(_refreshUi);
    _tareCtrl.removeListener(_refreshUi);
    _targetQtyCtrl.dispose();
    _tareCtrl.dispose();
    _batchGrossCtrl.dispose();
    _batchTareCtrl.dispose();
    super.dispose();
  }

  void _refreshUi() => setState(() {});

  void _syncUnitsForProduct(Product p) {
    _inputUnit = p.baseUnit;
    _tareUnit = p.baseUnit == 'L' ? 'L' : 'kg';
    _batchUnit = p.baseUnit;
  }

  Future<void> _loadProducts() async {
    final products = await DatabaseHelper.instance.getProducts();
    Product? matched = _selectedProduct;
    if (matched != null) {
      matched = products.where((p) => p.id == matched!.id).firstOrNull;
    } else if (products.isNotEmpty) {
      matched = products.first;
    }

    if (mounted) {
      setState(() {
        _products = products;
        _selectedProduct = matched;
        if (matched != null) {
          _syncUnitsForProduct(matched);
        }
        _loading = false;
      });
    }
  }

  Future<void> _openProductPicker() async {
    String query = '';
    final picked = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final filtered = _products.where((p) {
            if (query.trim().isEmpty) return true;
            final q = query.trim().toLowerCase();
            return p.name.toLowerCase().contains(q) ||
                p.category.toLowerCase().contains(q);
          }).toList();

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Buscar producto para pesar...',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (v) => setLocal(() => query = v),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = filtered[i];
                      return Card(
                        child: ListTile(
                          leading: ProductAvatar(
                            product: p,
                            size: 44,
                            enableZoomOnTap: false,
                          ),
                          title: Text(
                            p.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(p.presentationSummary),
                          trailing: Text(
                            Formatters.qtyWithUnit(p.currentStock, p.baseUnit),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: p.currentStock > 0
                                  ? AppColors.primary
                                  : AppColors.danger,
                            ),
                          ),
                          onTap: () => Navigator.pop(ctx, p),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (picked != null) {
      setState(() {
        _selectedProduct = picked;
        _syncUnitsForProduct(picked);
        _closedPackagesCount = 0;
        _readings.clear();
      });
    }
  }

  double _parsePositive(String text) {
    final v = double.tryParse(text.trim().replaceAll(',', '.'));
    if (v == null || v <= 0) return 0.0;
    return v;
  }

  double get _desgloseTargetBase {
    final prod = _selectedProduct;
    if (prod == null) return 0.0;
    final raw = _parsePositive(_targetQtyCtrl.text);
    if (raw <= 0) return 0.0;
    try {
      return UnitConverter.toBaseUnit(
        inputQuantity: raw,
        inputUnit: _inputUnit,
        productBaseUnit: prod.baseUnit,
      );
    } catch (_) {
      return 0.0;
    }
  }

  double get _desgloseTareBase {
    final prod = _selectedProduct;
    if (prod == null) return 0.0;
    final raw = _parsePositive(_tareCtrl.text);
    if (raw <= 0) return 0.0;
    try {
      return UnitConverter.toBaseUnit(
        inputQuantity: raw,
        inputUnit: _tareUnit,
        productBaseUnit: prod.baseUnit,
      );
    } catch (_) {
      return 0.0;
    }
  }

  double get _accumulatedBaseQty {
    final prod = _selectedProduct;
    if (prod == null) return 0.0;
    final fromClosed = UnitConverter.packagesToBase(
      packageCount: _closedPackagesCount.toDouble(),
      unitWeightInBase: prod.unitWeightInBase,
    );
    final fromReadings = _readings.fold(0.0, (s, r) => s + r.netBaseQty);
    return UnitConverter.roundQty(fromClosed + fromReadings);
  }

  void _addScaleReading() {
    final prod = _selectedProduct;
    if (prod == null) return;
    final grossInput = _parsePositive(_batchGrossCtrl.text);
    if (grossInput <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingrese el peso leído en la balanza.')),
      );
      return;
    }
    final tareInput = _parsePositive(_batchTareCtrl.text);

    final grossBase = UnitConverter.toBaseUnit(
      inputQuantity: grossInput,
      inputUnit: _batchUnit,
      productBaseUnit: prod.baseUnit,
    );
    final tareBase = tareInput > 0
        ? UnitConverter.toBaseUnit(
            inputQuantity: tareInput,
            inputUnit: _batchUnit,
            productBaseUnit: prod.baseUnit,
          )
        : 0.0;

    if (tareBase >= grossBase) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.danger,
          content: Text('La tara no puede ser mayor o igual al peso bruto.'),
        ),
      );
      return;
    }

    setState(() {
      _readings.add(
        _ScaleReadingItem(
          label: 'Pesaje #${_readings.length + 1}',
          grossBaseQty: grossBase,
          tareBaseQty: tareBase,
        ),
      );
      _batchGrossCtrl.clear();
    });
  }

  Future<void> _useCalculatedWeight(double netBaseQty) async {
    final prod = _selectedProduct;
    if (prod == null || netBaseQty <= 0) return;

    if (widget.returnResultOnUse) {
      Navigator.pop(
        context,
        WeightCalculationResult(
          product: prod,
          netBaseQty: netBaseQty,
          baseUnit: prod.baseUnit,
        ),
      );
      return;
    }

    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => MovementFormScreen(
          initialType: 'salida',
          initialProduct: prod,
          initialExitQuantity: netBaseQty,
          initialExitUnit: prod.baseUnit,
        ),
      ),
    );
    if (res != null && mounted) {
      await _loadProducts();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Salida registrada correctamente.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final prod = _selectedProduct;
    final canRegister =
        AuthService.instance.currentUser?.role.canRegisterMovements ?? false;

    final activeTotalBase =
        _mode == 'desglose' ? _desgloseTargetBase : _accumulatedBaseQty;
    final subUnit = prod?.baseUnit == 'L' ? 'mL' : 'g';

    final breakdown = prod != null
        ? UnitConverter.calculateWeighing(
            targetBaseQty: activeTotalBase,
            unitWeightInBase: prod.unitWeightInBase,
            currentStockBase: prod.currentStock,
            tareBaseQty: _mode == 'desglose' ? _desgloseTareBase : 0.0,
          )
        : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculadora de Pesaje'),
        actions: [
          IconButton(
            tooltip: 'Limpiar cálculo',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(() {
                _targetQtyCtrl.clear();
                _tareCtrl.clear();
                _batchGrossCtrl.clear();
                _batchTareCtrl.clear();
                _closedPackagesCount = 0;
                _readings.clear();
              });
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Selector de producto
                InkWell(
                  onTap: _openProductPicker,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.primary, width: 1.5),
                    ),
                    child: prod == null
                        ? const Text('Toque para seleccionar un producto')
                        : Row(
                            children: [
                              ProductAvatar(product: prod, size: 50),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      prod.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      'Presentación: ${prod.presentationSummary}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    Text(
                                      'Stock actual: ${Formatters.qtyWithUnit(prod.currentStock, prod.baseUnit)} (${prod.stockBreakdownLabel})',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: prod.currentStock > 0
                                            ? AppColors.primary
                                            : AppColors.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.swap_horiz_rounded,
                                  color: AppColors.primary),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 14),

                // Selector de modo
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'desglose',
                      label: Text('Desglose de Pedido'),
                      icon: Icon(Icons.scale_rounded),
                    ),
                    ButtonSegment(
                      value: 'acumulador',
                      label: Text('Sumar Pesajes'),
                      icon: Icon(Icons.add_chart_rounded),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (sel) => setState(() => _mode = sel.first),
                ),
                const SizedBox(height: 16),

                if (prod != null && _mode == 'desglose') ...[
                  // Entradas del modo Desglose
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '¿Cuánto necesita despachar?',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _targetQtyCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: InputDecoration(
                                    labelText: 'Peso / volumen solicitado',
                                    hintText: prod.baseUnit == 'L'
                                        ? 'Ej: 35, 500'
                                        : 'Ej: 135.5, 750',
                                    prefixIcon: const Icon(Icons.scale_outlined),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 1,
                                child: DropdownButtonFormField<String>(
                                  initialValue:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                              .contains(_inputUnit)
                                          ? _inputUnit
                                          : prod.baseUnit,
                                  decoration:
                                      const InputDecoration(labelText: 'Unidad'),
                                  items:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                          .map((u) => DropdownMenuItem(
                                              value: u, child: Text(u)))
                                          .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _inputUnit = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          // Atajos rápidos según presentación del producto
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              0.25,
                              0.5,
                              1.0,
                              2.0,
                              5.0,
                            ].map((mult) {
                              final qty = UnitConverter.roundQty(
                                prod.unitWeightInBase * mult,
                              );
                              final label = mult < 1
                                  ? '${(mult * 100).round()}% (${Formatters.qtyWithUnit(qty, prod.baseUnit)})'
                                  : '${mult.toInt()} ${prod.presentation.toLowerCase()}${mult > 1 ? 's' : ''} (${Formatters.qtyWithUnit(qty, prod.baseUnit)})';
                              return ActionChip(
                                label: Text(label, style: const TextStyle(fontSize: 12)),
                                onPressed: () {
                                  setState(() {
                                    _inputUnit = prod.baseUnit;
                                    _targetQtyCtrl.text = Formatters.number(qty);
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _tareCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Tara de balde/envase (opcional)',
                                    hintText: 'Ej: 1.2 o 350',
                                    prefixIcon: Icon(Icons.shopping_bag_outlined),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 1,
                                child: DropdownButtonFormField<String>(
                                  initialValue:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                              .contains(_tareUnit)
                                          ? _tareUnit
                                          : prod.baseUnit,
                                  decoration:
                                      const InputDecoration(labelText: 'Unidad'),
                                  items:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                          .map((u) => DropdownMenuItem(
                                              value: u, child: Text(u)))
                                          .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _tareUnit = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else if (prod != null) ...[
                  // Modo Acumulador de pesajes en balanza
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '1. ${prod.presentation}s cerrados (${prod.presentationSummary})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              IconButton.filledTonal(
                                onPressed: _closedPackagesCount > 0
                                    ? () => setState(() => _closedPackagesCount--)
                                    : null,
                                icon: const Icon(Icons.remove_rounded),
                              ),
                              Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      '$_closedPackagesCount ${prod.presentation.toLowerCase()}(s)',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    Text(
                                      Formatters.qtyWithUnit(
                                        UnitConverter.packagesToBase(
                                          packageCount:
                                              _closedPackagesCount.toDouble(),
                                          unitWeightInBase: prod.unitWeightInBase,
                                        ),
                                        prod.baseUnit,
                                      ),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton.filled(
                                onPressed: () =>
                                    setState(() => _closedPackagesCount++),
                                icon: const Icon(Icons.add_rounded),
                              ),
                            ],
                          ),
                          const Divider(height: 24),
                          const Text(
                            '2. Agregar pesaje suelto en balanza',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _batchGrossCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Peso bruto',
                                    hintText: 'Ej: 14.5',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _batchTareCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Tara (opc.)',
                                    hintText: 'Ej: 0.8',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 82,
                                child: DropdownButtonFormField<String>(
                                  initialValue:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                              .contains(_batchUnit)
                                          ? _batchUnit
                                          : prod.baseUnit,
                                  decoration:
                                      const InputDecoration(labelText: 'Unid.'),
                                  items:
                                      UnitConverter.allowedExitUnits(prod.baseUnit)
                                          .map((u) => DropdownMenuItem(
                                              value: u, child: Text(u)))
                                          .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _batchUnit = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _addScaleReading,
                              icon: const Icon(Icons.add_circle_outline_rounded),
                              label: const Text('Sumar pesaje a la lista'),
                            ),
                          ),
                          if (_readings.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            ..._readings.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final item = entry.value;
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.primaryContainer,
                                  child: Text(
                                    '${idx + 1}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  'Neto: ${Formatters.qtyWithUnit(item.netBaseQty, prod.baseUnit)}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: item.tareBaseQty > 0
                                    ? Text(
                                        'Bruto ${Formatters.qtyWithUnit(item.grossBaseQty, prod.baseUnit)} − Tara ${Formatters.qtyWithUnit(item.tareBaseQty, prod.baseUnit)}',
                                        style: const TextStyle(fontSize: 12),
                                      )
                                    : null,
                                trailing: IconButton(
                                  icon: const Icon(Icons.close_rounded,
                                      size: 18, color: AppColors.danger),
                                  onPressed: () =>
                                      setState(() => _readings.removeAt(idx)),
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],

                // Tarjeta de Resultado de Pesaje
                if (prod != null && breakdown != null && breakdown.targetBaseQty > 0) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: breakdown.isShortage
                        ? AppColors.dangerContainer.withValues(alpha: 0.45)
                        : AppColors.primaryContainer.withValues(alpha: 0.55),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: breakdown.isShortage
                            ? AppColors.danger
                            : AppColors.primary,
                        width: 1.5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.fact_check_rounded,
                                color: breakdown.isShortage
                                    ? AppColors.danger
                                    : AppColors.primary,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Guía de Pesaje para Despacho',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          _resultRow(
                            'Peso / Volumen neto total:',
                            '${Formatters.qtyWithUnit(breakdown.targetBaseQty, prod.baseUnit)} (${Formatters.qtyWithUnit(UnitConverter.roundQty(breakdown.targetBaseQty * 1000), subUnit)})',
                            highlight: true,
                          ),
                          _resultRow(
                            '${prod.presentation}s cerrados a entregar:',
                            '${breakdown.fullPackages} (${Formatters.qtyWithUnit(breakdown.fullPackagesBaseQty, prod.baseUnit)})',
                          ),
                          _resultRow(
                            'Suelto a pesar en balanza:',
                            breakdown.looseBaseQty > 0
                                ? '${Formatters.qtyWithUnit(breakdown.looseBaseQty, prod.baseUnit)} (${Formatters.qtyWithUnit(breakdown.looseSubUnitQty, subUnit)})'
                                : 'Ninguno (entrega exacta)',
                            valueColor: breakdown.looseBaseQty > 0
                                ? AppColors.info
                                : AppColors.primary,
                          ),
                          if (breakdown.tareBaseQty > 0 &&
                              breakdown.looseBaseQty > 0)
                            _resultRow(
                              'Lectura BRUTA en balanza (+ tara):',
                              Formatters.qtyWithUnit(
                                breakdown.looseGrossWithTare,
                                prod.baseUnit,
                              ),
                              valueColor: AppColors.warning,
                              highlight: true,
                            ),
                          _resultRow(
                            'Equivalente en presentaciones:',
                            Formatters.packages(
                              breakdown.equivalentPackages,
                              prod.presentation,
                            ),
                          ),
                          const Divider(height: 18),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  breakdown.isShortage
                                      ? Icons.warning_amber_rounded
                                      : Icons.check_circle_rounded,
                                  color: breakdown.isShortage
                                      ? AppColors.danger
                                      : AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    breakdown.isShortage
                                        ? 'Stock insuficiente: hay ${Formatters.qtyWithUnit(prod.currentStock, prod.baseUnit)}. Faltante estimado: ${Formatters.qtyWithUnit(breakdown.shortageBaseQty, prod.baseUnit)} (generará deuda).'
                                        : 'Stock suficiente. Saldo restante tras despacho: ${Formatters.qtyWithUnit(breakdown.remainingStockAfter, prod.baseUnit)} (${Formatters.packagesBreakdown(totalBaseQty: breakdown.remainingStockAfter, unitWeightInBase: prod.unitWeightInBase, presentation: prod.presentation, baseUnit: prod.baseUnit)}).',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: breakdown.isShortage
                                          ? AppColors.danger
                                          : AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.returnResultOnUse || canRegister) ...[
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFB71C1C),
                                ),
                                onPressed: () =>
                                    _useCalculatedWeight(breakdown.targetBaseQty),
                                icon: const Icon(Icons.outbox_rounded),
                                label: Text(
                                  widget.returnResultOnUse
                                      ? 'Usar ${Formatters.qtyWithUnit(breakdown.targetBaseQty, prod.baseUnit)} en esta Salida'
                                      : 'Registrar Salida con ${Formatters.qtyWithUnit(breakdown.targetBaseQty, prod.baseUnit)}',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _resultRow(
    String label,
    String value, {
    Color? valueColor,
    bool highlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: highlight ? 14.5 : 13.5,
                fontWeight: highlight ? FontWeight.w800 : FontWeight.w700,
                color: valueColor ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

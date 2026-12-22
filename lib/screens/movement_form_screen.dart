import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/image_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';
import '../widgets/product_avatar.dart';
import 'weight_calculator_screen.dart';

/// Formulario rápido de registro de Ingreso o Salida de almacén.
/// - Ingresos: se digitan en presentaciones (sacos, bolsas, cajas, bidones) y se convierten en vivo a kg/L.
///   Permite tomar foto de la guía o factura del proveedor y marcar si fue firmada.
/// - Salidas: se digitan en peso/volumen total (kg, g, L, mL) con acceso a la Calculadora de Pesaje.
///   Permite tomar foto del documento de solicitud, marcar despacho exitoso y alerta/registra Deuda si falta stock.
class MovementFormScreen extends StatefulWidget {
  final String initialType; // 'ingreso' | 'salida'
  final Product? initialProduct;
  final double? initialExitQuantity;
  final String? initialExitUnit;

  const MovementFormScreen({
    super.key,
    required this.initialType,
    this.initialProduct,
    this.initialExitQuantity,
    this.initialExitUnit,
  });

  @override
  State<MovementFormScreen> createState() => _MovementFormScreenState();
}

class _MovementFormScreenState extends State<MovementFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _voucherCtrl = TextEditingController();
  final _partnerCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  late String _movementType;
  DateTime _selectedDate = DateTime.now();
  Product? _selectedProduct;
  String _exitUnit = 'kg';
  String _selectedCrop = 'Cebolla';
  String _selectedLocation = 'Fundo Cayma';

  // Documentación física, firma y estado de despacho
  String? _documentPhotoPath;
  String _entryDocType = 'guia_proveedor'; // 'guia_proveedor' | 'factura_proveedor'
  bool _isSigned = false;
  bool _markDispatched = true;

  List<Product> _products = [];
  List<Partner> _partners = [];
  List<CropItem> _crops = [];
  List<FarmLocation> _locations = [];
  List<WarehouseDebt> _productOpenDebts = [];

  bool _loading = true;
  bool _saving = false;

  bool get _isEntry => _movementType == 'ingreso';

  @override
  void initState() {
    super.initState();
    _movementType = widget.initialType;
    _selectedProduct = widget.initialProduct;
    if (_selectedProduct != null) {
      _exitUnit = widget.initialExitUnit ?? _selectedProduct!.baseUnit;
    } else if (widget.initialExitUnit != null) {
      _exitUnit = widget.initialExitUnit!;
    }
    if (widget.initialExitQuantity != null && widget.initialExitQuantity! > 0) {
      _qtyCtrl.text = Formatters.number(widget.initialExitQuantity!);
    }
    _qtyCtrl.addListener(_onQuantityChanged);
    _loadReferenceData();
  }

  @override
  void dispose() {
    _qtyCtrl.removeListener(_onQuantityChanged);
    _voucherCtrl.dispose();
    _partnerCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _onQuantityChanged() {
    setState(() {});
  }

  Future<void> _loadReferenceData() async {
    final products = await DatabaseHelper.instance.getProducts();
    final partners = await DatabaseHelper.instance.getPartners();
    final crops = await DatabaseHelper.instance.getCrops();
    final locations = await DatabaseHelper.instance.getLocations();

    Product? matchedProduct = _selectedProduct;
    if (matchedProduct != null) {
      matchedProduct = products
          .where((p) => p.id == matchedProduct!.id)
          .firstOrNull;
    }

    List<WarehouseDebt> openDebts = [];
    if (matchedProduct?.id != null) {
      openDebts = await DatabaseHelper.instance.getDebts(
        onlyActive: true,
        productId: matchedProduct!.id,
      );
    }

    if (mounted) {
      setState(() {
        _products = products;
        _partners = partners;
        _crops = crops;
        _locations = locations;
        _selectedProduct = matchedProduct;
        _productOpenDebts = openDebts;
        if (_selectedProduct != null &&
            !UnitConverter.allowedExitUnits(_selectedProduct!.baseUnit)
                .contains(_exitUnit)) {
          _exitUnit = _selectedProduct!.baseUnit;
        }
        if (crops.isNotEmpty && !crops.any((c) => c.name == _selectedCrop)) {
          _selectedCrop = crops.first.name;
        }
        if (locations.isNotEmpty &&
            !locations.any((l) => l.name == _selectedLocation)) {
          _selectedLocation = locations.first.name;
        }
        _loading = false;
      });
    }
  }

  Future<void> _selectProduct(Product p) async {
    final openDebts = await DatabaseHelper.instance.getDebts(
      onlyActive: true,
      productId: p.id,
    );
    if (mounted) {
      setState(() {
        _selectedProduct = p;
        _exitUnit = p.baseUnit;
        _productOpenDebts = openDebts;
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
            return p.name.toLowerCase().contains(query.trim().toLowerCase()) ||
                p.category.toLowerCase().contains(query.trim().toLowerCase());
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
                      hintText: 'Buscar fertilizante o agroquímico...',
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
                          leading: ProductAvatar(product: p, size: 44),
                          title: Text(
                            p.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(p.presentationSummary),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                Formatters.qtyWithUnit(p.currentStock, p.baseUnit),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p.currentStock <= 0
                                      ? AppColors.danger
                                      : AppColors.primary,
                                ),
                              ),
                              if (p.hasDebt)
                                Text(
                                  'Deuda: ${Formatters.qtyWithUnit(p.activeDebtQty, p.baseUnit)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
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
      await _selectProduct(picked);
    }
  }

  Future<void> _openWeightCalculator() async {
    final result = await Navigator.push<WeightCalculationResult>(
      context,
      MaterialPageRoute(
        builder: (_) => WeightCalculatorScreen(
          initialProduct: _selectedProduct,
          returnResultOnUse: true,
        ),
      ),
    );
    if (result != null && mounted) {
      await _selectProduct(result.product);
      if (mounted) {
        setState(() {
          _exitUnit = result.baseUnit;
          _qtyCtrl.text = Formatters.number(result.netBaseQty);
        });
      }
    }
  }

  Future<void> _pickDocumentPhoto(ImageSource source) async {
    try {
      final path = await ImageService.pickAndSaveDocumentImage(
        source,
        prefix: _isEntry ? 'guia_prov' : 'solicitud',
      );
      if (path != null && mounted) {
        setState(() => _documentPhotoPath = path);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo capturar la foto: $e')),
      );
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      locale: const Locale('es'),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  double? get _parsedQty {
    final raw = _qtyCtrl.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final val = double.tryParse(raw);
    if (val == null || val <= 0) return null;
    return val;
  }

  /// Cantidad calculada en unidad base (kg o L) para vista previa en vivo.
  double? get _computedBaseQty {
    final prod = _selectedProduct;
    final qty = _parsedQty;
    if (prod == null || qty == null) return null;
    if (_isEntry) {
      return UnitConverter.packagesToBase(
        packageCount: qty,
        unitWeightInBase: prod.unitWeightInBase,
      );
    } else {
      try {
        return UnitConverter.toBaseUnit(
          inputQuantity: qty,
          inputUnit: _exitUnit,
          productBaseUnit: prod.baseUnit,
        );
      } catch (_) {
        return null;
      }
    }
  }

  double get _totalProductDebt => _productOpenDebts.fold(
        0.0,
        (sum, d) => sum + d.remainingQty,
      );

  Future<void> _submit() async {
    if (_selectedProduct == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seleccione un producto primero.')),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final prod = _selectedProduct!;
    final qty = _parsedQty!;
    final baseQty = _computedBaseQty!;
    final dateIso = Formatters.dateIso(_selectedDate);
    final voucher = _voucherCtrl.text.trim().isEmpty
        ? 'S/N'
        : _voucherCtrl.text.trim();
    final partner = _partnerCtrl.text.trim();

    // Si es salida y hay stock insuficiente, mostrar diálogo claro de confirmación con cálculo de deuda
    if (!_isEntry && baseQty > prod.currentStock + 1e-6) {
      final available = prod.currentStock > 0 ? prod.currentStock : 0.0;
      final shortage = UnitConverter.roundQty(baseQty - available);

      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded,
              color: AppColors.danger, size: 42),
          title: const Text('Stock insuficiente'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No hay suficiente stock de ${prod.name} para cubrir la salida solicitada:',
              ),
              const SizedBox(height: 12),
              _infoRow('Solicitado:', Formatters.qtyWithUnit(baseQty, prod.baseUnit)),
              _infoRow(
                'Disponible a despachar:',
                Formatters.qtyWithUnit(available, prod.baseUnit),
                valueColor: AppColors.primary,
              ),
              _infoRow(
                'Faltante (Deuda almacén):',
                Formatters.qtyWithUnit(shortage, prod.baseUnit),
                valueColor: AppColors.danger,
              ),
              const SizedBox(height: 12),
              const Text(
                'El saldo físico quedará en 0 y el faltante se guardará en "Pendientes / Deudas" asociado a esta guía y solicitante.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Despachar y registrar deuda'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _saving = true);
    try {
      // Guardar automáticamente el solicitante/proveedor si es nuevo para futuros autocompletados
      if (!_partners.any(
        (p) => p.name.toLowerCase() == partner.toLowerCase(),
      )) {
        await DatabaseHelper.instance.savePartner(
          Partner(
            name: partner,
            role: _isEntry ? 'Proveedor' : 'Solicitante',
          ),
        );
      }

      final currentUser = AuthService.instance.currentUser;
      final actorLabel = currentUser != null
          ? '${currentUser.fullName} (${currentUser.role.label})'
          : null;

      if (_isEntry) {
        final result = await DatabaseHelper.instance.recordEntry(
          productId: prod.id!,
          date: dateIso,
          voucherNumber: voucher,
          partnerName: partner,
          packagesCount: qty,
          cropName: _selectedCrop,
          originDestination: _selectedLocation,
          notes: _notesCtrl.text,
          createdByUser: actorLabel,
          documentPhotoPath: _documentPhotoPath,
          documentType: _entryDocType,
          isSigned: _isSigned,
        );

        if (!mounted) return;

        // Si este producto tiene deudas pendientes, notificar y ofrecer ir a regularizar
        if (result.hasOpenDebts) {
          final goToDebts = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.notifications_active_rounded,
                  color: AppColors.warning, size: 42),
              title: const Text('Ingreso registrado • Deuda pendiente'),
              content: Text(
                'Se sumaron +${Formatters.qtyWithUnit(baseQty, prod.baseUnit)} a ${prod.name}.\n\n'
                'Este producto tiene ${Formatters.qtyWithUnit(result.activeProductDebtTotal, prod.baseUnit)} '
                'pendientes de entrega (${result.activeProductDebtCount} registro(s)).\n\n'
                '¿Desea ir ahora a la sección de Deudas para saldar o regularizar?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Más tarde'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Ir a Saldar Deudas'),
                ),
              ],
            ),
          );
          if (mounted) {
            Navigator.pop(context, goToDebts == true ? 'open_debts' : true);
          }
          return;
        }

        Navigator.pop(context, true);
      } else {
        await DatabaseHelper.instance.recordExit(
          productId: prod.id!,
          date: dateIso,
          voucherNumber: voucher,
          partnerName: partner,
          inputQuantity: qty,
          inputUnit: _exitUnit,
          cropName: _selectedCrop,
          originDestination: _selectedLocation,
          notes: _notesCtrl.text,
          createdByUser: actorLabel,
          allowPartialAndDebt: true,
          documentPhotoPath: _documentPhotoPath,
          documentType: 'solicitud_despacho',
          isSigned: _isSigned,
          markDispatched: _markDispatched,
        );

        if (mounted) {
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _infoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13.5)),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prod = _selectedProduct;
    final baseQty = _computedBaseQty;
    final bool isShortage = !_isEntry &&
        prod != null &&
        baseQty != null &&
        baseQty > prod.currentStock + 1e-6;
    final double shortageQty = isShortage
        ? UnitConverter.roundQty(baseQty - (prod.currentStock > 0 ? prod.currentStock : 0))
        : 0.0;
    final hasDocPhoto =
        _documentPhotoPath != null && File(_documentPhotoPath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEntry ? 'Registrar Ingreso' : 'Registrar Salida'),
        backgroundColor: _isEntry ? AppColors.primary : const Color(0xFFB71C1C),
        actions: [
          if (!_isEntry)
            IconButton(
              tooltip: 'Calculadora de pesaje',
              icon: const Icon(Icons.calculate_outlined),
              onPressed: _openWeightCalculator,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Selector de Tipo de Movimiento
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'ingreso',
                        label: Text('INGRESO (+)'),
                        icon: Icon(Icons.arrow_downward_rounded),
                      ),
                      ButtonSegment(
                        value: 'salida',
                        label: Text('SALIDA (-)'),
                        icon: Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                    selected: {_movementType},
                    onSelectionChanged: (sel) {
                      setState(() {
                        _movementType = sel.first;
                        _qtyCtrl.clear();
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  // Selector de Producto
                  InkWell(
                    onTap: _openProductPicker,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: prod == null ? AppColors.warning : AppColors.primary,
                          width: 1.5,
                        ),
                      ),
                      child: prod == null
                          ? Row(
                              children: const [
                                Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Tocar para elegir producto *',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded),
                              ],
                            )
                          : Row(
                              children: [
                                ProductAvatar(product: prod, size: 48),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        prod.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      Text(
                                        '${prod.presentationSummary} • Stock actual: ${Formatters.qtyWithUnit(prod.currentStock, prod.baseUnit)} (${prod.stockBreakdownLabel})',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.swap_horiz_rounded, color: AppColors.primary),
                              ],
                            ),
                    ),
                  ),

                  // Aviso si el producto tiene deudas pendientes
                  if (prod != null && _productOpenDebts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warningContainer,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.warning),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Este producto tiene ${Formatters.qtyWithUnit(_totalProductDebt, prod.baseUnit)} pendientes de entrega (${_productOpenDebts.length} deuda(s)).',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // Fecha y Nro. de Comprobante (Guía / Factura)
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Fecha *',
                              prefixIcon: Icon(Icons.calendar_today_rounded, size: 20),
                            ),
                            child: Text(
                              Formatters.dateDisplay(Formatters.dateIso(_selectedDate)),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _voucherCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: _isEntry
                                ? 'Nro. Guía / Factura *'
                                : 'Nro. Comprobante / Guía *',
                            hintText: _isEntry ? 'Ej: GR-00124 / F001' : 'Ej: G-00124',
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Requerido';
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Proveedor / Solicitante con autocompletado y chips rápidos
                  Autocomplete<Partner>(
                    displayStringForOption: (p) => p.name,
                    optionsBuilder: (textEditingValue) {
                      final q = textEditingValue.text.trim().toLowerCase();
                      if (q.isEmpty) return _partners;
                      return _partners.where(
                        (p) => p.name.toLowerCase().contains(q),
                      );
                    },
                    onSelected: (partner) {
                      _partnerCtrl.text = partner.name;
                      if (partner.defaultCrop != null &&
                          _crops.any((c) => c.name == partner.defaultCrop)) {
                        setState(() => _selectedCrop = partner.defaultCrop!);
                      }
                    },
                    fieldViewBuilder: (ctx, textCtrl, focusNode, onFieldSubmitted) {
                      if (textCtrl.text != _partnerCtrl.text &&
                          _partnerCtrl.text.isNotEmpty) {
                        textCtrl.text = _partnerCtrl.text;
                      }
                      return TextFormField(
                        controller: textCtrl,
                        focusNode: focusNode,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: _isEntry
                              ? 'Proveedor / Quien entrega *'
                              : 'Solicitante (Ingeniero) *',
                          hintText: _isEntry
                              ? 'Ej: Proveedor o Ing. Mariela'
                              : 'Ej: Ing. Mariela, Ing. Noni Nony',
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                        ),
                        onChanged: (v) => _partnerCtrl.text = v,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Ingrese proveedor o solicitante';
                          }
                          return null;
                        },
                      );
                    },
                  ),
                  if (_partners.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: _partners.take(6).map((partner) {
                        return ActionChip(
                          avatar: Icon(
                            partner.role == 'Proveedor'
                                ? Icons.local_shipping_outlined
                                : Icons.engineering_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          label: Text(partner.name),
                          onPressed: () {
                            setState(() {
                              _partnerCtrl.text = partner.name;
                              if (partner.defaultCrop != null &&
                                  _crops.any((c) => c.name == partner.defaultCrop)) {
                                _selectedCrop = partner.defaultCrop!;
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // CANTIDAD: Doble unidad (Ingreso en presentaciones vs Salida en peso/volumen)
                  if (_isEntry) ...[
                    TextFormField(
                      controller: _qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: prod != null
                            ? 'Cantidad de ${prod.presentation}s que ingresan *'
                            : 'Cantidad de sacos / bolsas / bidones *',
                        hintText: 'Ej: 4',
                        prefixIcon: const Icon(Icons.add_box_outlined),
                        suffixText: prod != null ? '${prod.presentation}(s)' : '',
                      ),
                      validator: (v) {
                        final parsed = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                        if (parsed == null || parsed <= 0) {
                          return 'Ingrese una cantidad mayor a 0';
                        }
                        return null;
                      },
                    ),
                  ] else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _qtyCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Peso / Volumen de salida *',
                              hintText: 'Ej: 15, 500, 2.5',
                              prefixIcon: Icon(Icons.scale_outlined),
                            ),
                            validator: (v) {
                              final parsed =
                                  double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                              if (parsed == null || parsed <= 0) {
                                return 'Mayor a 0';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: DropdownButtonFormField<String>(
                            initialValue: prod != null &&
                                    UnitConverter.allowedExitUnits(prod.baseUnit)
                                        .contains(_exitUnit)
                                ? _exitUnit
                                : (prod?.baseUnit ?? 'kg'),
                            decoration: const InputDecoration(labelText: 'Unidad'),
                            items: UnitConverter.allowedExitUnits(prod?.baseUnit ?? 'kg')
                                .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _exitUnit = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: _openWeightCalculator,
                        icon: const Icon(Icons.calculate_outlined, size: 18),
                        label: const Text('Calcular peso previo al despacho'),
                      ),
                    ),
                  ],

                  // Vista previa en vivo del cálculo de conversión y nuevo saldo
                  if (prod != null && baseQty != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isShortage
                            ? AppColors.dangerContainer
                            : AppColors.primaryContainer.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isShortage ? AppColors.danger : AppColors.primary,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_isEntry) ...[
                            Text(
                              'Equivale a: +${Formatters.qtyWithUnit(baseQty, prod.baseUnit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Saldo resultante: ${Formatters.qtyWithUnit(prod.currentStock + baseQty, prod.baseUnit)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ] else if (!isShortage) ...[
                            Text(
                              'Descuento en Kardex: -${Formatters.qtyWithUnit(baseQty, prod.baseUnit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Saldo restante: ${Formatters.qtyWithUnit(prod.currentStock - baseQty, prod.baseUnit)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ] else ...[
                            Row(
                              children: const [
                                Icon(Icons.warning_amber_rounded,
                                    color: AppColors.danger, size: 20),
                                SizedBox(width: 6),
                                Text(
                                  'Stock insuficiente — Se generará Deuda',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Disponible: ${Formatters.qtyWithUnit(prod.currentStock, prod.baseUnit)}  •  Faltante: ${Formatters.qtyWithUnit(shortageQty, prod.baseUnit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                                color: AppColors.danger,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // Cultivo y Origen/Destino (Fundo)
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _crops.any((c) => c.name == _selectedCrop)
                              ? _selectedCrop
                              : (_crops.isNotEmpty ? _crops.first.name : null),
                          decoration: const InputDecoration(
                            labelText: 'Cultivo *',
                            prefixIcon: Icon(Icons.grass_rounded, size: 20),
                          ),
                          items: _crops
                              .map((c) => DropdownMenuItem(
                                    value: c.name,
                                    child: Text(c.name),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedCrop = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _locations.any((l) => l.name == _selectedLocation)
                              ? _selectedLocation
                              : (_locations.isNotEmpty ? _locations.first.name : null),
                          decoration: const InputDecoration(
                            labelText: 'Origen / Destino *',
                            prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                          ),
                          items: _locations
                              .map((l) => DropdownMenuItem(
                                    value: l.name,
                                    child: Text(l.name),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedLocation = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // DOCUMENTO FÍSICO (FOTO DE GUÍA / FACTURA / SOLICITUD) + FIRMA + DESPACHO
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _isEntry
                                    ? Icons.receipt_long_rounded
                                    : Icons.description_outlined,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isEntry
                                      ? 'Foto de Guía o Factura del Proveedor'
                                      : 'Foto del Documento de Solicitud',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_isEntry) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text('Guía de Remisión'),
                                  selected: _entryDocType == 'guia_proveedor',
                                  onSelected: (_) => setState(
                                    () => _entryDocType = 'guia_proveedor',
                                  ),
                                ),
                                ChoiceChip(
                                  label: const Text('Factura'),
                                  selected: _entryDocType == 'factura_proveedor',
                                  onSelected: (_) => setState(
                                    () => _entryDocType = 'factura_proveedor',
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 10),
                          if (hasDocPhoto) ...[
                            GestureDetector(
                              onTap: () => ImageViewerScreen.show(
                                context,
                                imagePath: _documentPhotoPath!,
                                title: _isEntry
                                    ? (_entryDocType == 'factura_proveedor'
                                        ? 'Factura del proveedor'
                                        : 'Guía del proveedor')
                                    : 'Documento de solicitud',
                                subtitle: _voucherCtrl.text.trim().isNotEmpty
                                    ? 'Comprobante: ${_voucherCtrl.text.trim()}'
                                    : null,
                              ),
                              child: Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.file(
                                      File(_documentPhotoPath!),
                                      width: double.infinity,
                                      height: 165,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  Positioned(
                                    right: 8,
                                    bottom: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.zoom_in_rounded,
                                              color: Colors.white, size: 16),
                                          SizedBox(width: 4),
                                          Text(
                                            'Tocar para ampliar',
                                            style: TextStyle(
                                                color: Colors.white, fontSize: 11.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _pickDocumentPhoto(ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt_rounded, size: 18),
                                  label: Text(hasDocPhoto ? 'Otra foto' : 'Tomar foto'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _pickDocumentPhoto(ImageSource.gallery),
                                  icon: const Icon(Icons.photo_library_outlined,
                                      size: 18),
                                  label: const Text('Galería'),
                                ),
                              ),
                              if (hasDocPhoto) ...[
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Quitar foto',
                                  icon: const Icon(Icons.delete_outline,
                                      color: AppColors.danger),
                                  onPressed: () =>
                                      setState(() => _documentPhotoPath = null),
                                ),
                              ],
                            ],
                          ),
                          const Divider(height: 20),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: _isSigned,
                            onChanged: (v) => setState(() => _isSigned = v),
                            title: Text(
                              _isEntry
                                  ? 'Guía / factura firmada por almacenero'
                                  : 'Solicitud / guía firmada',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _isSigned
                                  ? 'Quedará registrada como FIRMADA.'
                                  : 'Quedará pendiente de firma (podrá firmarla luego en Control de Guías).',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (!_isEntry && !isShortage)
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              value: _markDispatched,
                              onChanged: (v) =>
                                  setState(() => _markDispatched = v),
                              title: const Text(
                                'Marcar salida como despachada con éxito',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                _markDispatched
                                    ? 'Se registrará como DESPACHADA CON ÉXITO.'
                                    : 'Se guardará como PENDIENTE DE DESPACHO hasta confirmar entrega.',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Observaciones
                  TextFormField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Observaciones (opcional)',
                      hintText: 'Ej: Entrega parcial, compra urgente...',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isEntry
                            ? AppColors.primary
                            : (isShortage ? AppColors.danger : const Color(0xFFB71C1C)),
                      ),
                      onPressed: _saving ? null : _submit,
                      icon: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(_isEntry
                              ? Icons.check_circle_outline_rounded
                              : Icons.outbox_rounded),
                      label: Text(
                        _isEntry
                            ? 'Guardar Ingreso'
                            : (isShortage
                                ? 'Despachar Disponible y Registrar Deuda'
                                : 'Guardar Salida'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
    );
  }
}

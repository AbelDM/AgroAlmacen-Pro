import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/image_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';
import '../widgets/product_avatar.dart';
import 'weight_calculator_screen.dart';

/// Formulario rápido de registro y edición de Salida o Ingreso de almacén.
/// - Salidas (operación principal): acepta presentaciones enteras (sacos, bolsas, bidones, cajas)
///   o peso/volumen (kg, g, L, mL) con Calculadora de Pesaje. Sin Nro. Comprobante (envío interno a fundos).
///   Permite foto del documento de solicitud, marcar despacho exitoso y alerta/registra Deuda si falta stock.
/// - Ingresos: se digitan en presentaciones y permiten subir foto de Guía, foto de Factura, o ambas.
/// - Guarda y permite ajustar la hora exacta de ingreso o salida, y editar movimientos ya registrados.
class MovementFormScreen extends StatefulWidget {
  final String initialType; // 'salida' | 'ingreso'
  final Product? initialProduct;
  final double? initialExitQuantity;
  final String? initialExitUnit;
  final KardexMovement? existingMovement;

  const MovementFormScreen({
    super.key,
    required this.initialType,
    this.initialProduct,
    this.initialExitQuantity,
    this.initialExitUnit,
    this.existingMovement,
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
  TimeOfDay _selectedTime = TimeOfDay.now();
  Product? _selectedProduct;
  String _exitUnit = 'kg';
  String _selectedCrop = 'Cebolla';
  String _selectedLocation = 'Fundo Cayma';

  // Documentación física:
  // En Ingresos: _documentPhotoPath = Guía de Remisión, _invoicePhotoPath = Factura (1 o ambas).
  // En Salidas:  _documentPhotoPath = Documento de Solicitud.
  String? _documentPhotoPath;
  String? _invoicePhotoPath;
  bool _isSigned = false;
  bool _companySigned = false;
  bool _deliveredToBoss = false;
  bool _markDispatched = true;

  List<Product> _products = [];
  List<Partner> _partners = [];
  List<CropItem> _crops = [];
  List<FarmLocation> _locations = [];
  List<WarehouseDebt> _productOpenDebts = [];

  bool _loading = true;
  bool _saving = false;

  bool get _isEditing => widget.existingMovement != null;
  bool get _isEntry => _movementType == 'ingreso';

  String get _formattedTime =>
      '${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}';

  static TimeOfDay _parseTimeOfDay(String? rawTime, String? fallbackIso) {
    if (rawTime != null && rawTime.contains(':')) {
      final parts = rawTime.trim().split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
          return TimeOfDay(hour: h, minute: m);
        }
      }
    }
    if (fallbackIso != null && fallbackIso.isNotEmpty) {
      try {
        final dt = DateTime.parse(fallbackIso).toLocal();
        return TimeOfDay(hour: dt.hour, minute: dt.minute);
      } catch (_) {}
    }
    return TimeOfDay.now();
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existingMovement;
    if (existing != null) {
      _movementType = existing.isSupplierEntry ? 'ingreso' : 'salida';
      _selectedDate = DateTime.tryParse(existing.date) ?? DateTime.now();
      _selectedTime =
          _parseTimeOfDay(existing.movementTime, existing.createdAt);
      _voucherCtrl.text = existing.hasVoucherNumber ? existing.voucherNumber : '';
      _partnerCtrl.text = existing.partnerName;
      _selectedCrop = existing.cropName;
      _selectedLocation = existing.originDestination;
      _notesCtrl.text = existing.notes ?? '';
      _documentPhotoPath = existing.documentPhotoPath;
      _invoicePhotoPath = existing.invoicePhotoPath;
      _isSigned = existing.isSigned;
      _companySigned = existing.companySigned;
      _deliveredToBoss = existing.deliveredToBoss;
      _markDispatched = existing.effectiveDispatchStatus != 'pendiente';
      if (existing.isSupplierEntry) {
        final pkgs = existing.entryPackages ?? 0;
        if (pkgs > 0) _qtyCtrl.text = Formatters.number(pkgs);
      } else {
        final q = existing.exitInputQty ??
            existing.requestedBaseQty ??
            existing.exitBaseQty;
        if (q > 0) _qtyCtrl.text = Formatters.number(q);
        _exitUnit = existing.exitInputUnit ?? existing.productBaseUnit;
      }
    } else {
      _movementType = widget.initialType;
      _selectedProduct = widget.initialProduct;
      if (_selectedProduct != null) {
        _exitUnit = widget.initialExitUnit ?? _selectedProduct!.presentation;
      } else if (widget.initialExitUnit != null) {
        _exitUnit = widget.initialExitUnit!;
      }
      if (widget.initialExitQuantity != null &&
          widget.initialExitQuantity! > 0) {
        _qtyCtrl.text = Formatters.number(widget.initialExitQuantity!);
      }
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

  List<String> _exitUnitsFor(Product? p) {
    if (p == null) return const ['Saco', 'kg', 'g'];
    return UnitConverter.allowedExitUnitsWithPresentation(
      p.baseUnit,
      p.presentation,
    );
  }

  Future<void> _loadReferenceData() async {
    final products = await DatabaseHelper.instance.getProducts();
    final partners = await DatabaseHelper.instance.getPartners();
    final crops = await DatabaseHelper.instance.getCrops();
    final locations = await DatabaseHelper.instance.getLocations();

    Product? matchedProduct = _selectedProduct;
    final targetProdId = widget.existingMovement?.productId ?? matchedProduct?.id;
    if (targetProdId != null) {
      matchedProduct =
          products.where((p) => p.id == targetProdId).firstOrNull;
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
        if (_selectedProduct != null) {
          final allowed = _exitUnitsFor(_selectedProduct);
          if (!allowed.contains(_exitUnit)) {
            _exitUnit = widget.initialExitUnit != null &&
                    allowed.contains(widget.initialExitUnit)
                ? widget.initialExitUnit!
                : _selectedProduct!.presentation;
          }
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

  Future<void> _selectProduct(Product p, {String? preferredExitUnit}) async {
    final openDebts = await DatabaseHelper.instance.getDebts(
      onlyActive: true,
      productId: p.id,
    );
    if (mounted) {
      final allowed = _exitUnitsFor(p);
      setState(() {
        _selectedProduct = p;
        if (preferredExitUnit != null && allowed.contains(preferredExitUnit)) {
          _exitUnit = preferredExitUnit;
        } else {
          // Si estaba usando presentaciones enteras, cambiar a la presentación de este producto
          if (UnitConverter.isPresentationUnit(_exitUnit)) {
            _exitUnit = p.presentation;
          } else if (!allowed.contains(_exitUnit)) {
            _exitUnit = p.presentation;
          }
        }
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
            return Formatters.matchesQuery(p.name, query) ||
                Formatters.matchesQuery(p.category, query);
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
      await _selectProduct(result.product, preferredExitUnit: result.baseUnit);
      if (mounted) {
        setState(() {
          _exitUnit = result.baseUnit;
          _qtyCtrl.text = Formatters.number(result.netBaseQty);
        });
      }
    }
  }

  Future<void> _pickPhoto({
    required ImageSource source,
    required bool isInvoiceSlot,
  }) async {
    try {
      final prefix = isInvoiceSlot
          ? 'factura_prov'
          : (_isEntry ? 'guia_prov' : 'solicitud');
      final path = await ImageService.pickAndSaveDocumentImage(
        source,
        prefix: prefix,
      );
      if (path != null && mounted) {
        setState(() {
          if (isInvoiceSlot) {
            _invoicePhotoPath = path;
          } else {
            _documentPhotoPath = path;
          }
        });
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

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null) {
      setState(() => _selectedTime = picked);
    }
  }

  /// Stock disponible real antes de aplicar esta salida (si estamos editando una
  /// salida del mismo producto, sumamos de vuelta su cantidad anterior).
  double _effectiveAvailableStock(Product prod) {
    final existing = widget.existingMovement;
    double base = prod.currentStock;
    if (existing != null && existing.productId == prod.id) {
      if (existing.isExit) {
        base += existing.exitBaseQty;
      } else if (existing.isSupplierEntry) {
        base -= existing.entryBaseQty;
      }
    }
    return base > 0 ? UnitConverter.roundQty(base) : 0.0;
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
          unitWeightInBase: prod.unitWeightInBase,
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

  void _showEntryProgressNotification(KardexMovement saved, {required bool edited}) {
    if (!mounted || !saved.isSupplierEntry) return;
    final prefix = edited ? 'Ingreso actualizado' : 'Ingreso guardado';
    if (saved.missingEntryStepsCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          duration: const Duration(seconds: 5),
          content: Text(
            '$prefix (${saved.completedEntryStepsCount}/3) • ${saved.pendingEntryNotificationText}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.primary,
          content: Text(
            '$prefix • ¡Completo (3/3): firmado para proveedor, empresa y entregado al Jefe!',
          ),
        ),
      );
    }
  }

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
    final timeHm = _formattedTime;
    final voucher = _isEntry
        ? (_voucherCtrl.text.trim().isEmpty ? 'S/N' : _voucherCtrl.text.trim())
        : '';
    final partner = _partnerCtrl.text.trim();
    final availableForExit = _effectiveAvailableStock(prod);

    // Si es salida y hay stock insuficiente, mostrar diálogo claro de confirmación con cálculo de deuda
    if (!_isEntry && baseQty > availableForExit + 1e-6) {
      final available = availableForExit;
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
                'El saldo físico quedará en 0 y el faltante se guardará en "Pendientes / Deudas" asociado al solicitante y fundo.',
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

      if (_isEditing) {
        final result = await DatabaseHelper.instance.updateMovement(
          movementId: widget.existingMovement!.id!,
          productId: prod.id!,
          date: dateIso,
          movementTime: timeHm,
          voucherNumber: voucher,
          partnerName: partner,
          quantity: qty,
          exitInputUnit: _isEntry ? null : _exitUnit,
          cropName: _isEntry ? '' : _selectedCrop,
          originDestination: _isEntry ? 'Empresa' : _selectedLocation,
          notes: _notesCtrl.text,
          updatedByUser: actorLabel,
          documentPhotoPath: _documentPhotoPath,
          invoicePhotoPath: _isEntry ? _invoicePhotoPath : null,
          isSigned: _isEntry ? _isSigned : false,
          companySigned: _isEntry ? _companySigned : null,
          deliveredToBoss: _isEntry ? _deliveredToBoss : null,
          markDispatched: _isEntry ? null : _markDispatched,
        );
        if (!mounted) return;
        if (_isEntry) {
          _showEntryProgressNotification(result.movement, edited: true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.primary,
              content: Text(
                'Salida actualizada (${Formatters.dateDisplay(dateIso)} • $timeHm). Saldo recalculado.',
              ),
            ),
          );
        }
        Navigator.pop(context, true);
        return;
      }

      if (_isEntry) {
        final result = await DatabaseHelper.instance.recordEntry(
          productId: prod.id!,
          date: dateIso,
          movementTime: timeHm,
          voucherNumber: voucher,
          partnerName: partner,
          packagesCount: qty,
          cropName: '',
          originDestination: 'Empresa',
          notes: _notesCtrl.text,
          createdByUser: actorLabel,
          documentPhotoPath: _documentPhotoPath,
          invoicePhotoPath: _invoicePhotoPath,
          isSigned: _isSigned,
          companySigned: _companySigned,
          deliveredToBoss: _deliveredToBoss,
        );

        if (!mounted) return;
        _showEntryProgressNotification(result.movement, edited: false);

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
          movementTime: timeHm,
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.primary,
              content: Text(
                'Salida registrada (${Formatters.dateDisplay(dateIso)} • $timeHm).',
              ),
            ),
          );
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

  Widget _buildPhotoSlot({
    required String title,
    required String subtitle,
    required String? photoPath,
    required bool isInvoiceSlot,
  }) {
    final hasPhoto = photoPath != null && File(photoPath).existsSync();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasPhoto ? AppColors.primary.withValues(alpha: 0.5) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                hasPhoto ? Icons.check_circle_rounded : Icons.photo_camera_outlined,
                size: 18,
                color: hasPhoto ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasPhoto)
                IconButton(
                  tooltip: 'Quitar foto',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline,
                      size: 20, color: AppColors.danger),
                  onPressed: () => setState(() {
                    if (isInvoiceSlot) {
                      _invoicePhotoPath = null;
                    } else {
                      _documentPhotoPath = null;
                    }
                  }),
                ),
            ],
          ),
          if (hasPhoto) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => ImageViewerScreen.show(
                context,
                imagePath: photoPath,
                title: title,
                subtitle: _isEntry && _voucherCtrl.text.trim().isNotEmpty
                    ? 'Comprobante: ${_voucherCtrl.text.trim()}'
                    : null,
              ),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(photoPath),
                      width: double.infinity,
                      height: 145,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.zoom_in_rounded,
                              color: Colors.white, size: 15),
                          SizedBox(width: 4),
                          Text(
                            'Tocar para ampliar',
                            style: TextStyle(color: Colors.white, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _pickPhoto(
                    source: ImageSource.camera,
                    isInvoiceSlot: isInvoiceSlot,
                  ),
                  icon: const Icon(Icons.camera_alt_rounded, size: 17),
                  label: Text(hasPhoto ? 'Cambiar foto' : 'Tomar foto'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _pickPhoto(
                    source: ImageSource.gallery,
                    isInvoiceSlot: isInvoiceSlot,
                  ),
                  icon: const Icon(Icons.photo_library_outlined, size: 17),
                  label: const Text('Galería'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prod = _selectedProduct;
    final baseQty = _computedBaseQty;
    final effectiveStock = prod != null ? _effectiveAvailableStock(prod) : 0.0;
    final bool isShortage = !_isEntry &&
        prod != null &&
        baseQty != null &&
        baseQty > effectiveStock + 1e-6;
    final double shortageQty =
        isShortage ? UnitConverter.roundQty(baseQty - effectiveStock) : 0.0;
    final exitUnits = _exitUnitsFor(prod);
    final activeExitUnit =
        exitUnits.contains(_exitUnit) ? _exitUnit : exitUnits.first;
    final isExitByPresentation =
        !_isEntry && UnitConverter.isPresentationUnit(activeExitUnit);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? (_isEntry ? 'Editar Ingreso' : 'Editar Salida')
              : (_isEntry ? 'Registrar Ingreso' : 'Registrar Salida'),
        ),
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
                  if (_isEditing)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.infoContainer,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.info.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.edit_note_rounded,
                              color: AppColors.info, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Editando ${_isEntry ? 'Ingreso' : 'Salida'} • Al guardar, el stock y el saldo del Kardex se recalcularán automáticamente.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.info,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    // Selector de Tipo de Movimiento: SALIDA primero (más usada) y luego INGRESO
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'salida',
                          label: Text('SALIDA (-)'),
                          icon: Icon(Icons.arrow_upward_rounded),
                        ),
                        ButtonSegment(
                          value: 'ingreso',
                          label: Text('INGRESO (+)'),
                          icon: Icon(Icons.arrow_downward_rounded),
                        ),
                      ],
                      selected: {_movementType},
                      onSelectionChanged: (sel) {
                        setState(() {
                          _movementType = sel.first;
                          _qtyCtrl.clear();
                          if (_movementType == 'salida') {
                            _invoicePhotoPath = null;
                          }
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

                  // Fecha y Hora exacta de ingreso o salida
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: _isEntry
                                  ? 'Fecha de ingreso *'
                                  : 'Fecha de salida *',
                              prefixIcon: const Icon(
                                Icons.calendar_today_rounded,
                                size: 20,
                              ),
                            ),
                            child: Text(
                              Formatters.dateDisplay(
                                Formatters.dateIso(_selectedDate),
                              ),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: InkWell(
                          onTap: _pickTime,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Hora *',
                              prefixIcon: Icon(
                                Icons.schedule_rounded,
                                size: 20,
                              ),
                            ),
                            child: Text(
                              _formattedTime,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isEntry) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _voucherCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Nro. Guía / Factura *',
                        hintText: 'Ej: GR-00124 / F001',
                        prefixIcon: Icon(Icons.receipt_long_outlined, size: 20),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Requerido';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 16),

                  // Proveedor / Solicitante con autocompletado y chips rápidos
                  Autocomplete<Partner>(
                    displayStringForOption: (p) => p.name,
                    optionsBuilder: (textEditingValue) {
                      final q = textEditingValue.text.trim();
                      if (q.isEmpty) return _partners;
                      return _partners.where(
                        (p) => Formatters.matchesQuery(p.name, q),
                      );
                    },
                    onSelected: (partner) {
                      setState(() {
                        _partnerCtrl.text = partner.name;
                        if (partner.defaultCrop != null &&
                            _crops.any((c) => c.name == partner.defaultCrop)) {
                          _selectedCrop = partner.defaultCrop!;
                        }
                        if (partner.defaultLocation != null &&
                            _locations
                                .any((l) => l.name == partner.defaultLocation)) {
                          _selectedLocation = partner.defaultLocation!;
                        }
                      });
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
                        final linkedParts = <String>[
                          if (partner.defaultCrop != null &&
                              partner.defaultCrop!.isNotEmpty)
                            partner.defaultCrop!,
                          if (partner.defaultLocation != null &&
                              partner.defaultLocation!.isNotEmpty)
                            partner.defaultLocation!,
                        ];
                        final chipLabel = linkedParts.isEmpty
                            ? partner.name
                            : '${partner.name} (${linkedParts.join(' · ')})';
                        return ActionChip(
                          avatar: Icon(
                            partner.role == 'Proveedor'
                                ? Icons.local_shipping_outlined
                                : Icons.engineering_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          label: Text(
                            chipLabel,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          onPressed: () {
                            setState(() {
                              _partnerCtrl.text = partner.name;
                              if (partner.defaultCrop != null &&
                                  _crops.any((c) => c.name == partner.defaultCrop)) {
                                _selectedCrop = partner.defaultCrop!;
                              }
                              if (partner.defaultLocation != null &&
                                  _locations.any(
                                      (l) => l.name == partner.defaultLocation)) {
                                _selectedLocation = partner.defaultLocation!;
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // CANTIDAD:
                  // - Ingresos: en presentaciones (sacos, bolsas, cajas, bidones).
                  // - Salidas: en presentaciones enteras (sacos/bolsas/bidones/cajas) O peso/volumen (kg, g, L, mL).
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
                    // Selector rápido en 1 toque: Presentaciones enteras vs Peso/Volumen
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: exitUnits.map((unit) {
                        final isPres = UnitConverter.isPresentationUnit(unit);
                        final label = isPres && prod != null
                            ? '${prod.presentation}s (${Formatters.qtyWithUnit(prod.unitWeight, prod.presentationUnit)})'
                            : 'En $unit';
                        return ChoiceChip(
                          avatar: Icon(
                            isPres ? Icons.inventory_2_outlined : Icons.scale_outlined,
                            size: 16,
                          ),
                          label: Text(label),
                          selected: activeExitUnit == unit,
                          onSelected: (_) => setState(() => _exitUnit = unit),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _qtyCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: isExitByPresentation
                                  ? 'Cantidad de ${activeExitUnit}s que salen *'
                                  : 'Peso / Volumen de salida *',
                              hintText: isExitByPresentation
                                  ? 'Ej: 1, 2, 5'
                                  : 'Ej: 15, 500, 2.5',
                              prefixIcon: Icon(
                                isExitByPresentation
                                    ? Icons.all_inbox_outlined
                                    : Icons.scale_outlined,
                              ),
                              suffixText: isExitByPresentation
                                  ? '$activeExitUnit(s)'
                                  : activeExitUnit,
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
                            initialValue: activeExitUnit,
                            decoration: const InputDecoration(labelText: 'Unidad'),
                            items: exitUnits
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
                              'Saldo resultante: ${Formatters.qtyWithUnit(effectiveStock + baseQty, prod.baseUnit)} (${Formatters.packagesBreakdown(totalBaseQty: effectiveStock + baseQty, unitWeightInBase: prod.unitWeightInBase, presentation: prod.presentation, baseUnit: prod.baseUnit)})',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ] else if (!isShortage) ...[
                            Text(
                              isExitByPresentation
                                  ? 'Descuento en Kardex: -${Formatters.qtyWithUnit(baseQty, prod.baseUnit)} (${Formatters.packages(_parsedQty!, prod.presentation)})'
                                  : 'Descuento en Kardex: -${Formatters.qtyWithUnit(baseQty, prod.baseUnit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Saldo restante: ${Formatters.qtyWithUnit(effectiveStock - baseQty, prod.baseUnit)} (${Formatters.packagesBreakdown(totalBaseQty: effectiveStock - baseQty, unitWeightInBase: prod.unitWeightInBase, presentation: prod.presentation, baseUnit: prod.baseUnit)})',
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
                              'Solicitado: ${Formatters.qtyWithUnit(baseQty, prod.baseUnit)}  •  Disponible: ${Formatters.qtyWithUnit(effectiveStock, prod.baseUnit)}  •  Faltante: ${Formatters.qtyWithUnit(shortageQty, prod.baseUnit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: AppColors.danger,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // Cultivo y Origen/Destino (Fundo) — solo aplica para Salidas (los ingresos van directo a la empresa)
                  if (!_isEntry) ...[
                    const SizedBox(height: 16),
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
                  ],
                  const SizedBox(height: 16),

                  // DOCUMENTOS FÍSICOS (Ingresos: Guía y/o Factura — 1 o ambas; Salidas: Solicitud)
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
                                      ? 'Fotos del Proveedor (Guía y/o Factura)'
                                      : 'Foto del Documento de Solicitud',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _isEntry
                                ? 'Puede subir solo la Guía, solo la Factura, o ambas fotos.'
                                : 'Tome foto de la solicitud física que le entregaron para respaldo.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_isEntry) ...[
                            _buildPhotoSlot(
                              title: '1. Foto de Guía de Remisión',
                              subtitle: 'Opcional — guía entregada por el proveedor',
                              photoPath: _documentPhotoPath,
                              isInvoiceSlot: false,
                            ),
                            const SizedBox(height: 10),
                            _buildPhotoSlot(
                              title: '2. Foto de Factura',
                              subtitle: 'Opcional — factura del proveedor',
                              photoPath: _invoicePhotoPath,
                              isInvoiceSlot: true,
                            ),
                          ] else ...[
                            _buildPhotoSlot(
                              title: 'Foto de Solicitud de Productos',
                              subtitle: 'Opcional — documento físico recibido',
                              photoPath: _documentPhotoPath,
                              isInvoiceSlot: false,
                            ),
                          ],
                          const Divider(height: 20),
                          if (_isEntry) ...[
                            Builder(
                              builder: (_) {
                                final cu = AuthService.instance.currentUser;
                                final signerText = cu != null
                                    ? '${cu.fullName} (${cu.role.label})'
                                    : 'Usuario actual';
                                final isBossRole = cu != null &&
                                    (cu.role.isWarehouseManager ||
                                        cu.role.isSuperAdmin);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryContainer
                                            .withValues(alpha: 0.55),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.badge_outlined,
                                            size: 18,
                                            color: AppColors.primary,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Firmas registradas a nombre de: $signerText',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      value: _isSigned,
                                      onChanged: (v) =>
                                          setState(() => _isSigned = v),
                                      title: const Text(
                                        '1. Firmado para el proveedor',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        _isSigned
                                            ? 'Firmado al recibir la mercadería del proveedor.'
                                            : 'Pendiente — podrás firmarlo luego en Control de Guías.',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      value: _companySigned,
                                      onChanged: (v) =>
                                          setState(() => _companySigned = v),
                                      title: const Text(
                                        '2. Firmado para la empresa',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        _companySigned
                                            ? 'Copia interna firmada para la empresa.'
                                            : 'Pendiente de firma interna para la empresa.',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      value: _deliveredToBoss,
                                      onChanged: (v) =>
                                          setState(() => _deliveredToBoss = v),
                                      title: Text(
                                        isBossRole
                                            ? '3. Recibido firmado por Jefe de Almacén'
                                            : '3. Entregado firmado al Jefe de Almacén',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        _deliveredToBoss
                                            ? (isBossRole
                                                ? 'Confirmado como recibido por Jefatura.'
                                                : 'Marcado como entregado firmado al Jefe.')
                                            : 'Pendiente de entregar al Jefe (puedes marcarlo luego).',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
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
                          : Icon(_isEditing
                              ? Icons.save_rounded
                              : (_isEntry
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.outbox_rounded)),
                      label: Text(
                        _isEditing
                            ? 'Guardar Cambios'
                            : (_isEntry
                                ? 'Guardar Ingreso'
                                : (isShortage
                                    ? 'Despachar Disponible y Registrar Deuda'
                                    : 'Guardar Salida')),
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

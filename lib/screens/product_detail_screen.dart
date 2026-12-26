import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/debt.dart';
import '../models/movement.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';
import '../widgets/product_avatar.dart';
import 'initial_stock_screen.dart';
import 'movement_form_screen.dart';
import 'product_form_screen.dart';
import 'weight_calculator_screen.dart';

class ProductDetailScreen extends StatefulWidget {
  final int productId;

  const ProductDetailScreen({super.key, required this.productId});

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  Product? _product;
  List<KardexMovement> _movements = [];
  List<WarehouseDebt> _openDebts = [];
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final product = await DatabaseHelper.instance.getProductById(widget.productId);
    final movements = await DatabaseHelper.instance.getMovements(
      productId: widget.productId,
    );
    final debts = await DatabaseHelper.instance.getDebts(
      onlyActive: true,
      productId: widget.productId,
    );
    if (mounted) {
      setState(() {
        _product = product;
        _movements = movements;
        _openDebts = debts;
        _loading = false;
      });
    }
  }

  Future<void> _openMovement(String type) async {
    if (_product == null) return;
    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => MovementFormScreen(
          initialType: type,
          initialProduct: _product,
        ),
      ),
    );
    if (res != null) {
      _changed = true;
      await _load();
      if (res == 'open_debts' && mounted) {
        Navigator.pop(context, 'open_debts');
      }
    }
  }

  Future<void> _editMovement(KardexMovement m) async {
    if (m.id == null || m.isInitialStock) return;
    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => MovementFormScreen(
          initialType: m.movementType,
          existingMovement: m,
        ),
      ),
    );
    if (res != null) {
      _changed = true;
      await _load();
    }
  }

  Future<void> _editProduct() async {
    if (_product == null) return;
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: _product)),
    );
    if (updated == true) {
      _changed = true;
      await _load();
    }
  }

  Future<void> _openWeightCalculator() async {
    if (_product == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WeightCalculatorScreen(initialProduct: _product),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final prod = _product;
    final canManageProducts =
        AuthService.instance.currentUser?.role.canManageProducts ?? false;
    final validPhotos = prod == null
        ? const <String>[]
        : prod.allPhotoPaths
            .where((p) => p.isNotEmpty && File(p).existsSync())
            .toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(prod?.name ?? 'Detalle del Producto'),
          actions: [
            if (prod != null)
              IconButton(
                tooltip: 'Calculadora de pesaje',
                icon: const Icon(Icons.calculate_outlined),
                onPressed: _openWeightCalculator,
              ),
            if (prod != null && canManageProducts)
              IconButton(
                tooltip: 'Editar producto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _editProduct,
              ),
          ],
        ),
        body: _loading || prod == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Tarjeta principal del producto
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                ProductAvatar(product: prod, size: 68),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        prod.name,
                                        style: const TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${prod.category} • ${prod.presentationSummary}',
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      if (prod.minStock > 0)
                                        Text(
                                          'Alerta stock mín.: ${Formatters.qtyWithUnit(prod.minStock, prod.baseUnit)}',
                                          style: const TextStyle(
                                            color: AppColors.warning,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (validPhotos.length > 1) ...[
                              const SizedBox(height: 12),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Presentaciones / Fotos (${validPhotos.length}) — toque para ampliar:',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 68,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: validPhotos.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (_, idx) => GestureDetector(
                                    onTap: () => ImageViewerScreen.showGallery(
                                      context,
                                      imagePaths: validPhotos,
                                      initialIndex: idx,
                                      title: prod.name,
                                      subtitle:
                                          '${prod.category} • ${prod.presentationSummary}',
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.file(
                                        File(validPhotos[idx]),
                                        width: 68,
                                        height: 68,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const Divider(height: 24),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'SALDO FÍSICO ACTUAL',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        Formatters.qtyWithUnit(
                                          prod.currentStock,
                                          prod.baseUnit,
                                        ),
                                        style: TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w800,
                                          color: prod.currentStock <= 0
                                              ? AppColors.danger
                                              : AppColors.primary,
                                        ),
                                      ),
                                      Text(
                                        prod.stockBreakdownLabel,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (prod.initialStockSet)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text(
                                            'Stock inicial registrado: ${Formatters.qtyWithUnit(prod.initialStockQty ?? 0, prod.baseUnit)}',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (prod.hasDebt)
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.dangerContainer,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        const Text(
                                          'DEUDA PENDIENTE',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                        Text(
                                          Formatters.qtyWithUnit(
                                            prod.activeDebtQty,
                                            prod.baseUnit,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                        Text(
                                          '${_openDebts.length} guía(s)',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            if (AuthService.instance.currentUser?.role
                                    .canSetInitialStock ??
                                false) ...[
                              const SizedBox(height: 14),
                              if (!prod.initialStockSet)
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: () async {
                                      final updated = await Navigator.push<bool>(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const InitialStockScreen(),
                                        ),
                                      );
                                      if (updated == true) {
                                        _changed = true;
                                        await _load();
                                      }
                                    },
                                    icon: const Icon(Icons.scale_rounded),
                                    label: const Text(
                                      'Cargar Stock Inicial (por peso total - única vez)',
                                    ),
                                  ),
                                )
                              else
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.verified_rounded,
                                          size: 18, color: AppColors.primary),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Stock inicial registrado (registro único completado).',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                            if (AuthService.instance.currentUser?.role
                                    .canRegisterMovements ??
                                false) ...[
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFB71C1C),
                                      ),
                                      onPressed: () => _openMovement('salida'),
                                      icon: const Icon(Icons.outbox_rounded),
                                      label: const Text('- SALIDA'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 2,
                                    child: ElevatedButton.icon(
                                      onPressed: () => _openMovement('ingreso'),
                                      icon: const Icon(Icons.add_rounded),
                                      label: const Text('+ Ingreso'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Historial Kardex del producto
                    Text(
                      'Kardex del Producto (${_movements.length})',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    if (_movements.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'Aún no hay movimientos registrados para ${prod.name}.',
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                      )
                    else
                      ..._movements.map((m) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _buildMovementTile(m),
                          )),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildMovementTile(KardexMovement m) {
    final isEntry = m.isEntry;
    final accent = m.isInitialStock
        ? AppColors.info
        : (isEntry ? AppColors.primary : AppColors.danger);
    final canEdit = (AuthService.instance.currentUser?.role.canEditMovements ??
            false) &&
        !m.isInitialStock &&
        m.id != null;
    final dateTimeLabel = m.effectiveTimeDisplay.isNotEmpty
        ? '${Formatters.dateDisplay(m.date)} • ${m.effectiveTimeDisplay}'
        : Formatters.dateDisplay(m.date);

    final subtitleLeft = isEntry && m.entryPackages != null
        ? '(${Formatters.packages(m.entryPackages!, m.productPresentation)})${m.hasVoucherNumber ? ' • Guía: ${m.voucherNumber}' : ''}'
        : (m.hasVoucherNumber
            ? 'Guía: ${m.voucherNumber}'
            : (m.exitInputQty != null &&
                    m.exitInputUnit != null &&
                    m.exitInputUnit != m.productBaseUnit
                ? '(${Formatters.qtyWithUnit(m.exitInputQty!, m.exitInputUnit!)})'
                : 'Despacho a ${m.originDestination}'));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: m.isInitialStock
                        ? AppColors.infoContainer
                        : (isEntry
                            ? AppColors.primaryContainer
                            : AppColors.dangerContainer),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    m.typeLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dateTimeLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  isEntry
                      ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}'
                      : '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: accent,
                  ),
                ),
                if (canEdit)
                  IconButton(
                    tooltip: 'Editar movimiento',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined,
                        size: 18, color: AppColors.info),
                    onPressed: () => _editMovement(m),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    subtitleLeft,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Saldo: ${Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${m.partnerName} • ${m.cropName} • ${m.originDestination}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            if (m.isSupplierEntry && m.missingEntryStepsCount > 0) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warningContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '⚠ ${m.completedEntryStepsCount}/3 • ${m.pendingEntryNotificationText}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
            if (m.notes != null && m.notes!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                m.notes!,
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: m.hadShortage ? AppColors.danger : AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

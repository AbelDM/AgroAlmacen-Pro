import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../database/database_helper.dart';
import '../models/product.dart';
import '../services/image_service.dart';
import '../services/unit_converter.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';

class ProductFormScreen extends StatefulWidget {
  final Product? product;

  const ProductFormScreen({super.key, this.product});

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _minStockCtrl;

  String _category = 'Fertilizante';
  String _presentation = 'Saco';
  String _presentationUnit = 'kg';
  final List<String> _photos = [];
  bool _saving = false;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _weightCtrl = TextEditingController(
      text: p != null ? Formatters.number(p.unitWeight) : '',
    );
    _minStockCtrl = TextEditingController(
      text: p != null && p.minStock > 0 ? Formatters.number(p.minStock) : '',
    );
    if (p != null) {
      _category = p.category;
      _presentation = p.presentation;
      _presentationUnit = p.presentationUnit;
      _photos.addAll(p.allPhotoPaths);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _weightCtrl.dispose();
    _minStockCtrl.dispose();
    super.dispose();
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      final path = await ImageService.pickAndSaveProductImage(source);
      if (path != null && mounted) {
        setState(() {
          if (!_photos.contains(path)) {
            _photos.add(path);
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cargar la foto: $e')),
      );
    }
  }

  void _showPhotoItemOptions(int index) {
    final path = _photos[index];
    final exists = File(path).existsSync();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (exists)
              ListTile(
                leading: const Icon(Icons.zoom_in_rounded, color: AppColors.info),
                title: const Text('Ver imagen ampliada'),
                onTap: () {
                  Navigator.pop(ctx);
                  ImageViewerScreen.showGallery(
                    context,
                    imagePaths: _photos,
                    initialIndex: index,
                    title: _nameCtrl.text.trim().isEmpty
                        ? 'Fotos del producto'
                        : _nameCtrl.text.trim(),
                    subtitle: '$_category • $_presentation',
                  );
                },
              ),
            if (index > 0)
              ListTile(
                leading: const Icon(Icons.star_rounded, color: AppColors.warning),
                title: const Text('Usar como foto principal'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    final selected = _photos.removeAt(index);
                    _photos.insert(0, selected);
                  });
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
              title: const Text('Quitar esta foto',
                  style: TextStyle(color: AppColors.danger)),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _photos.removeAt(index));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final weight = double.parse(_weightCtrl.text.trim().replaceAll(',', '.'));
      final minStockText = _minStockCtrl.text.trim().replaceAll(',', '.');
      final minStock = minStockText.isEmpty ? 0.0 : double.parse(minStockText);
      final baseUnit = UnitConverter.baseUnitFor(_presentationUnit);
      final now = DateTime.now().toIso8601String();
      final primaryPhoto = _photos.isNotEmpty ? _photos.first : null;
      final extraPhotos = _photos.length > 1 ? _photos.sublist(1) : const <String>[];

      if (_isEditing) {
        final updated = widget.product!.copyWith(
          name: _nameCtrl.text.trim(),
          category: _category,
          presentation: _presentation,
          unitWeight: weight,
          presentationUnit: _presentationUnit,
          baseUnit: baseUnit,
          photoPath: primaryPhoto,
          clearPhoto: primaryPhoto == null,
          extraPhotoPaths: extraPhotos,
          minStock: minStock,
          updatedAt: now,
        );
        await DatabaseHelper.instance.updateProduct(updated);
      } else {
        final created = Product(
          name: _nameCtrl.text.trim(),
          category: _category,
          presentation: _presentation,
          unitWeight: weight,
          presentationUnit: _presentationUnit,
          baseUnit: baseUnit,
          photoPath: primaryPhoto,
          extraPhotoPaths: extraPhotos,
          minStock: minStock,
          currentStock: 0,
          createdAt: now,
          updatedAt: now,
        );
        await DatabaseHelper.instance.insertProduct(created);
      }

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al guardar producto: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseUnit = UnitConverter.baseUnitFor(_presentationUnit);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Editar Producto' : 'Nuevo Producto'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Galería de múltiples fotos (varias presentaciones / diseños de proveedores)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.photo_library_outlined,
                            color: AppColors.primary, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Fotos del producto (${_photos.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Puedes subir varias fotos si el saco, bolsa o bidón cambia de diseño según el proveedor.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (_photos.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 108,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _photos.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (_, idx) {
                            final path = _photos[idx];
                            final exists = File(path).existsSync();
                            return GestureDetector(
                              onTap: () => _showPhotoItemOptions(idx),
                              child: Stack(
                                children: [
                                  Container(
                                    width: 100,
                                    height: 100,
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryContainer,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: idx == 0
                                            ? AppColors.primary
                                            : AppColors.border,
                                        width: idx == 0 ? 2 : 1,
                                      ),
                                    ),
                                    child: exists
                                        ? ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            child: Image.file(
                                              File(path),
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.broken_image_outlined,
                                            color: AppColors.textSecondary,
                                          ),
                                  ),
                                  if (idx == 0)
                                    Positioned(
                                      left: 4,
                                      bottom: 12,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Principal',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    right: 2,
                                    top: 2,
                                    child: InkWell(
                                      onTap: () =>
                                          setState(() => _photos.removeAt(idx)),
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: const BoxDecoration(
                                          color: Colors.black54,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _addPhoto(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt_rounded, size: 18),
                            label: Text(
                              _photos.isEmpty ? 'Tomar foto' : 'Otra foto',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _addPhoto(ImageSource.gallery),
                            icon: const Icon(Icons.add_photo_alternate_outlined,
                                size: 18),
                            label: const Text('De galería'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nombre del producto *',
                hintText: 'Ej: Urea, Azufertil, Vitaris...',
                prefixIcon: Icon(Icons.inventory_2_outlined),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'Ingrese el nombre del producto';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),

            // Categoría
            const Text(
              'Categoría *',
              style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'Fertilizante',
                  label: Text('Fertilizante'),
                  icon: Icon(Icons.eco_rounded),
                ),
                ButtonSegment(
                  value: 'Agroquímico',
                  label: Text('Agroquímico'),
                  icon: Icon(Icons.science_rounded),
                ),
              ],
              selected: {_category},
              onSelectionChanged: (sel) {
                setState(() {
                  _category = sel.first;
                  if (!_isEditing) {
                    if (_category == 'Agroquímico') {
                      _presentation = 'Bidón';
                      _presentationUnit = 'L';
                    } else {
                      _presentation = 'Saco';
                      _presentationUnit = 'kg';
                    }
                  }
                });
              },
            ),
            const SizedBox(height: 16),

            // Presentación
            DropdownButtonFormField<String>(
              initialValue: _presentation,
              decoration: const InputDecoration(
                labelText: 'Presentación *',
                prefixIcon: Icon(Icons.all_inbox_outlined),
              ),
              items: UnitConverter.presentations
                  .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _presentation = v);
              },
            ),
            const SizedBox(height: 16),

            // Peso / Volumen + Unidad
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Contenido por unidad *',
                      hintText: 'Ej: 25, 50, 12.5, 20',
                      prefixIcon: Icon(Icons.scale_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Requerido';
                      }
                      final parsed = double.tryParse(v.trim().replaceAll(',', '.'));
                      if (parsed == null || parsed <= 0) {
                        return 'Mayor a 0';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 1,
                  child: DropdownButtonFormField<String>(
                    initialValue: _presentationUnit,
                    decoration: const InputDecoration(
                      labelText: 'Unidad *',
                    ),
                    items: UnitConverter.presentationUnits
                        .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _presentationUnit = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'El saldo del Kardex se controlará automáticamente en $baseUnit.',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.primary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Stock mínimo de alerta
            TextFormField(
              controller: _minStockCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Stock mínimo de alerta en $baseUnit (opcional)',
                hintText: 'Ej: 50 (0 = sin alerta)',
                prefixIcon: const Icon(Icons.notifications_active_outlined),
                suffixText: baseUnit,
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final parsed = double.tryParse(v.trim().replaceAll(',', '.'));
                if (parsed == null || parsed < 0) {
                  return 'Ingrese un número válido (>= 0)';
                }
                return null;
              },
            ),
            const SizedBox(height: 28),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(_isEditing ? 'Guardar Cambios' : 'Registrar Producto'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

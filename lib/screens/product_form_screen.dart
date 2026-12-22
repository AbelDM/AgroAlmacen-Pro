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
  String? _photoPath;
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
      _photoPath = p.photoPath;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _weightCtrl.dispose();
    _minStockCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final path = await ImageService.pickAndSaveProductImage(source);
      if (path != null && mounted) {
        setState(() => _photoPath = path);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cargar la foto: $e')),
      );
    }
  }

  void _showPhotoOptions() {
    final hasPhoto = _photoPath != null && File(_photoPath!).existsSync();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.zoom_in_rounded, color: AppColors.info),
                title: const Text('Ver imagen ampliada'),
                onTap: () {
                  Navigator.pop(ctx);
                  ImageViewerScreen.show(
                    context,
                    imagePath: _photoPath!,
                    title: _nameCtrl.text.trim().isEmpty
                        ? 'Foto del producto'
                        : _nameCtrl.text.trim(),
                    subtitle: '$_category • $_presentation',
                  );
                },
              ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: AppColors.primary),
              title: const Text('Tomar foto con cámara'),
              onTap: () {
                Navigator.pop(ctx);
                _pickPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
              title: const Text('Elegir de la galería'),
              onTap: () {
                Navigator.pop(ctx);
                _pickPhoto(ImageSource.gallery);
              },
            ),
            if (_photoPath != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                title: const Text('Quitar foto', style: TextStyle(color: AppColors.danger)),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _photoPath = null);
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

      if (_isEditing) {
        final updated = widget.product!.copyWith(
          name: _nameCtrl.text.trim(),
          category: _category,
          presentation: _presentation,
          unitWeight: weight,
          presentationUnit: _presentationUnit,
          baseUnit: baseUnit,
          photoPath: _photoPath,
          clearPhoto: _photoPath == null,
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
          photoPath: _photoPath,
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
    final hasPhoto = _photoPath != null && File(_photoPath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Editar Producto' : 'Nuevo Producto'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Selector de foto
            Center(
              child: GestureDetector(
                onTap: _showPhotoOptions,
                child: Column(
                  children: [
                    Container(
                      width: 116,
                      height: 116,
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3), width: 1.5),
                      ),
                      child: hasPhoto
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Image.file(
                                File(_photoPath!),
                                fit: BoxFit.cover,
                              ),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Icon(Icons.add_a_photo_rounded,
                                    size: 36, color: AppColors.primary),
                                SizedBox(height: 6),
                                Text(
                                  'Agregar foto',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _showPhotoOptions,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: Text(hasPhoto ? 'Cambiar foto' : 'Foto del producto (opcional)'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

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

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/master_models.dart';
import '../models/movement.dart';
import '../services/auth_service.dart';
import '../services/image_service.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';

/// Centro de Control de Guías, Firmas, Fotos de Documentos y Estado de Despachos.
/// Soporta doble foto en Ingresos (Guía de Remisión y/o Factura del Proveedor)
/// y foto de solicitud en Salidas (sin requerir Nro. Comprobante en salidas a fundos).
class GuidesControlScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  final VoidCallback? onOpenDebts;

  const GuidesControlScreen({
    super.key,
    this.onDataChanged,
    this.onOpenDebts,
  });

  @override
  State<GuidesControlScreen> createState() => _GuidesControlScreenState();
}

class _GuidesControlScreenState extends State<GuidesControlScreen> {
  final _searchCtrl = TextEditingController();
  GuidesSummary? _summary;
  List<KardexMovement> _items = [];
  String _filter = 'todos';
  bool _loading = true;

  String? get _actorLabel {
    final u = AuthService.instance.currentUser;
    return u != null ? '${u.fullName} (${u.role.label})' : null;
  }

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
    final summary = await DatabaseHelper.instance.getGuidesSummary();

    String? movType;
    bool? isSigned;
    String? dispatchStatus;
    bool onlyWithPhoto = false;

    switch (_filter) {
      case 'guias_recibidas':
        movType = 'ingreso';
        break;
      case 'sin_firmar':
        isSigned = false;
        break;
      case 'firmadas':
        isSigned = true;
        break;
      case 'salidas':
        movType = 'salida';
        break;
      case 'pendientes_despacho':
        movType = 'salida';
        dispatchStatus = 'pendiente';
        break;
      case 'con_deuda':
        movType = 'salida';
        dispatchStatus = 'con_deuda';
        break;
      case 'con_foto':
        onlyWithPhoto = true;
        break;
    }

    final list = await DatabaseHelper.instance.getMovements(
      movementType: movType,
      includeInitialStockInEntries: false,
      isSignedFilter: isSigned,
      dispatchStatusFilter: dispatchStatus,
      onlyWithPhoto: onlyWithPhoto,
      searchQuery: _searchCtrl.text,
    );

    final filteredList = list.where((m) => !m.isInitialStock).toList();

    if (mounted) {
      setState(() {
        _summary = summary;
        _items = filteredList;
        _loading = false;
      });
    }
  }

  Future<void> _toggleSignature(KardexMovement m) async {
    if (m.id == null) return;
    final nextSigned = !m.isSigned;
    await DatabaseHelper.instance.updateMovementSignature(
      movementId: m.id!,
      isSigned: nextSigned,
      actorLabel: _actorLabel,
    );
    await _load();
    widget.onDataChanged?.call();
    if (mounted) {
      final ref = m.hasVoucherNumber ? 'Guía ${m.voucherNumber}' : m.productName;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: nextSigned ? AppColors.primary : AppColors.warning,
          content: Text(
            nextSigned
                ? '$ref marcada como FIRMADA.'
                : '$ref marcada como SIN FIRMAR.',
          ),
        ),
      );
    }
  }

  Future<void> _toggleDispatchStatus(KardexMovement m) async {
    if (m.id == null || !m.isExit) return;

    if (m.isDispatchWithDebt) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.danger,
          content: Text(
            'Esta salida tiene una deuda activa de ${Formatters.qtyWithUnit(m.linkedDebtRemainingQty, m.productBaseUnit)}. Regularícela en la pestaña Deudas.',
          ),
          action: widget.onOpenDebts != null
              ? SnackBarAction(
                  label: 'Ver Deudas',
                  textColor: Colors.white,
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpenDebts?.call();
                  },
                )
              : null,
        ),
      );
      return;
    }

    final nextStatus =
        m.effectiveDispatchStatus == 'despachado' ? 'pendiente' : 'despachado';
    try {
      await DatabaseHelper.instance.updateMovementDispatchStatus(
        movementId: m.id!,
        status: nextStatus,
        actorLabel: _actorLabel,
      );
      await _load();
      widget.onDataChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor:
                nextStatus == 'despachado' ? AppColors.primary : AppColors.info,
            content: Text(
              nextStatus == 'despachado'
                  ? 'Salida de ${m.productName} marcada como DESPACHADA CON ÉXITO.'
                  : 'Salida de ${m.productName} marcada como PENDIENTE DE DESPACHO.',
            ),
          ),
        );
      }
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

  Future<void> _attachOrViewPhoto(
    KardexMovement m, {
    required bool isInvoice,
  }) async {
    if (m.id == null) return;
    final path = isInvoice ? m.invoicePhotoPath : m.documentPhotoPath;
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
    final label = isInvoice
        ? 'Factura del proveedor'
        : (m.isSupplierEntry ? 'Guía de Remisión' : 'Documento de solicitud');

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasFile)
              ListTile(
                leading: const Icon(Icons.zoom_in_rounded, color: AppColors.info),
                title: Text('Ver $label ampliada'),
                onTap: () {
                  Navigator.pop(ctx);
                  ImageViewerScreen.show(
                    context,
                    imagePath: path,
                    title: '$label${m.hasVoucherNumber ? ' • ${m.voucherNumber}' : ''}',
                    subtitle: '${m.productName} • ${Formatters.dateDisplay(m.date)}',
                  );
                },
              ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: AppColors.primary),
              title: Text(hasFile ? 'Tomar nueva foto ($label)' : 'Tomar foto ($label)'),
              onTap: () async {
                Navigator.pop(ctx);
                await _savePhotoForMovement(
                  m,
                  ImageSource.camera,
                  isInvoice: isInvoice,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: AppColors.primary),
              title: Text('Elegir $label de galería'),
              onTap: () async {
                Navigator.pop(ctx);
                await _savePhotoForMovement(
                  m,
                  ImageSource.gallery,
                  isInvoice: isInvoice,
                );
              },
            ),
            if (hasFile)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text('Quitar foto de $label',
                    style: const TextStyle(color: AppColors.danger)),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (isInvoice) {
                    await DatabaseHelper.instance.updateMovementInvoicePhoto(
                      movementId: m.id!,
                      invoicePhotoPath: null,
                    );
                  } else {
                    await DatabaseHelper.instance.updateMovementDocumentPhoto(
                      movementId: m.id!,
                      photoPath: null,
                    );
                  }
                  await _load();
                  widget.onDataChanged?.call();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _savePhotoForMovement(
    KardexMovement m,
    ImageSource source, {
    required bool isInvoice,
  }) async {
    try {
      final path = await ImageService.pickAndSaveDocumentImage(
        source,
        prefix: isInvoice
            ? 'factura_prov'
            : (m.isSupplierEntry ? 'guia_prov' : 'solicitud'),
      );
      if (path != null && m.id != null) {
        if (isInvoice) {
          await DatabaseHelper.instance.updateMovementInvoicePhoto(
            movementId: m.id!,
            invoicePhotoPath: path,
          );
        } else {
          await DatabaseHelper.instance.updateMovementDocumentPhoto(
            movementId: m.id!,
            photoPath: path,
          );
        }
        await _load();
        widget.onDataChanged?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar la foto: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Control de Guías y Despachos'),
      ),
      body: Column(
        children: [
          if (s != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: _miniStat(
                      title: 'Guías Recibidas',
                      value: '${s.totalReceivedGuides}',
                      detail:
                          '${s.signedReceivedGuides} firmadas • ${s.unsignedReceivedGuides} sin firmar',
                      color: s.unsignedReceivedGuides > 0
                          ? AppColors.warning
                          : AppColors.primary,
                      icon: Icons.receipt_long_rounded,
                      onTap: () {
                        setState(() => _filter = 'guias_recibidas');
                        _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _miniStat(
                      title: 'Salidas / Despachos',
                      value: '${s.totalExitRequests}',
                      detail:
                          '${s.dispatchedExits} OK • ${s.exitsWithDebt} con deuda',
                      color: s.exitsWithDebt > 0
                          ? AppColors.danger
                          : AppColors.primary,
                      icon: Icons.local_shipping_outlined,
                      onTap: () {
                        setState(() => _filter = 'salidas');
                        _load();
                      },
                    ),
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar por guía, producto, proveedor o solicitante...',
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

          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _filterChip('todos', 'Todos'),
                _filterChip('guias_recibidas', 'Guías recibidas'),
                _filterChip('sin_firmar', 'Sin firmar'),
                _filterChip('firmadas', 'Firmadas'),
                _filterChip('salidas', 'Salidas'),
                _filterChip('pendientes_despacho', 'Por despachar'),
                _filterChip('con_deuda', 'Con deuda'),
                _filterChip('con_foto', 'Con foto'),
              ],
            ),
          ),
          const SizedBox(height: 6),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(28),
                          child: Text(
                            'No hay guías ni despachos que coincidan con este filtro.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => _buildGuideCard(_items[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String value, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == value,
        onSelected: (_) {
          setState(() => _filter = value);
          _load();
        },
      ),
    );
  }

  Widget _miniStat({
    required String title,
    required String value,
    required String detail,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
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
              const SizedBox(height: 4),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                detail,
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
      ),
    );
  }

  Widget _photoThumb(String path, String title, String subtitle) {
    return GestureDetector(
      onTap: () => ImageViewerScreen.show(
        context,
        imagePath: path,
        title: title,
        subtitle: subtitle,
      ),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(path),
              width: 56,
              height: 56,
              fit: BoxFit.cover,
            ),
          ),
          Positioned(
            right: 2,
            bottom: 2,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Icon(Icons.zoom_in_rounded,
                  size: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideCard(KardexMovement m) {
    final hasGuidePhoto = m.documentPhotoPath != null &&
        m.documentPhotoPath!.isNotEmpty &&
        File(m.documentPhotoPath!).existsSync();
    final hasInvoicePhoto = m.invoicePhotoPath != null &&
        m.invoicePhotoPath!.isNotEmpty &&
        File(m.invoicePhotoPath!).existsSync();
    final isEntry = m.isSupplierEntry;
    final headerTitle = m.hasVoucherNumber
        ? 'Guía ${m.voucherNumber}'
        : (isEntry ? 'Ingreso sin Nro.' : 'Salida → ${m.originDestination}');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasGuidePhoto || hasInvoicePhoto)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasGuidePhoto)
                        _photoThumb(
                          m.documentPhotoPath!,
                          isEntry ? 'Guía de Remisión' : 'Documento de Solicitud',
                          '${m.productName} • ${Formatters.dateDisplay(m.date)}',
                        ),
                      if (hasGuidePhoto && hasInvoicePhoto)
                        const SizedBox(width: 6),
                      if (hasInvoicePhoto)
                        _photoThumb(
                          m.invoicePhotoPath!,
                          'Factura del Proveedor',
                          '${m.productName} • ${Formatters.dateDisplay(m.date)}',
                        ),
                    ],
                  )
                else
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: isEntry
                          ? AppColors.primaryContainer
                          : AppColors.dangerContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isEntry
                          ? Icons.receipt_long_rounded
                          : Icons.description_outlined,
                      color: isEntry ? AppColors.primary : AppColors.danger,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              headerTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            Formatters.dateDisplay(m.date),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${m.productName} • ${isEntry ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}' : '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}'}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                      Text(
                        '${m.documentTypeLabel} • ${m.partnerName}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Insignias de estado (Firma + Despacho/Deuda + Fotos)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _statusBadge(
                  label: m.isSigned ? 'Firmada ✓' : 'Sin firmar',
                  color: m.isSigned ? AppColors.primary : AppColors.warning,
                  bgColor: m.isSigned
                      ? AppColors.primaryContainer
                      : AppColors.warningContainer,
                  icon: m.isSigned
                      ? Icons.draw_rounded
                      : Icons.pending_outlined,
                ),
                if (m.isExit)
                  _statusBadge(
                    label: m.isDispatchWithDebt
                        ? 'Con deuda (${Formatters.qtyWithUnit(m.linkedDebtRemainingQty > 0 ? m.linkedDebtRemainingQty : m.shortageQty, m.productBaseUnit)})'
                        : m.dispatchStatusLabel,
                    color: m.isDispatchWithDebt
                        ? AppColors.danger
                        : (m.isDispatchedSuccessfully
                            ? AppColors.primary
                            : AppColors.info),
                    bgColor: m.isDispatchWithDebt
                        ? AppColors.dangerContainer
                        : (m.isDispatchedSuccessfully
                            ? AppColors.primaryContainer
                            : AppColors.infoContainer),
                    icon: m.isDispatchWithDebt
                        ? Icons.warning_amber_rounded
                        : (m.isDispatchedSuccessfully
                            ? Icons.check_circle_rounded
                            : Icons.schedule_rounded),
                  ),
                if (hasGuidePhoto)
                  _statusBadge(
                    label: isEntry ? 'Foto Guía' : 'Foto Solicitud',
                    color: AppColors.info,
                    bgColor: AppColors.infoContainer,
                    icon: Icons.photo_camera_outlined,
                  ),
                if (hasInvoicePhoto)
                  _statusBadge(
                    label: 'Foto Factura',
                    color: AppColors.info,
                    bgColor: AppColors.infoContainer,
                    icon: Icons.receipt_outlined,
                  ),
              ],
            ),
            const Divider(height: 18),
            // Acciones rápidas en 1 toque
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor:
                        m.isSigned ? AppColors.primary : AppColors.warning,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _toggleSignature(m),
                  icon: Icon(
                    m.isSigned ? Icons.check_circle_rounded : Icons.draw_rounded,
                    size: 16,
                  ),
                  label: Text(m.isSigned ? 'Firmada' : 'Marcar firmada'),
                ),
                if (m.isExit)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: m.isDispatchWithDebt
                          ? AppColors.danger
                          : (m.isDispatchedSuccessfully
                              ? AppColors.primary
                              : AppColors.info),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _toggleDispatchStatus(m),
                    icon: Icon(
                      m.isDispatchWithDebt
                          ? Icons.assignment_late_outlined
                          : (m.isDispatchedSuccessfully
                              ? Icons.verified_rounded
                              : Icons.local_shipping_outlined),
                      size: 16,
                    ),
                    label: Text(
                      m.isDispatchWithDebt
                          ? 'Tiene deuda'
                          : (m.isDispatchedSuccessfully
                              ? 'Despachado ✓'
                              : 'Marcar despachado'),
                    ),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _attachOrViewPhoto(m, isInvoice: false),
                  icon: Icon(
                    hasGuidePhoto
                        ? Icons.image_outlined
                        : Icons.add_a_photo_outlined,
                    size: 16,
                  ),
                  label: Text(
                    isEntry
                        ? (hasGuidePhoto ? 'Guía ✓' : 'Foto Guía')
                        : (hasGuidePhoto ? 'Ver / Cambiar foto' : 'Tomar foto'),
                  ),
                ),
                if (isEntry)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _attachOrViewPhoto(m, isInvoice: true),
                    icon: Icon(
                      hasInvoicePhoto
                          ? Icons.receipt_rounded
                          : Icons.receipt_long_outlined,
                      size: 16,
                    ),
                    label: Text(hasInvoicePhoto ? 'Factura ✓' : 'Foto Factura'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge({
    required String label,
    required Color color,
    required Color bgColor,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

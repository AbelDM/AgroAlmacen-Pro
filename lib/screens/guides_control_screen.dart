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
import 'movement_form_screen.dart';

/// Centro de Control de Guías, Firmas, Fotos de Documentos y Estado de Despachos.
/// Soporta doble foto en Ingresos (Guía de Remisión y/o Factura del Proveedor),
/// doble firma + entrega al Jefe con hora exacta y notificaciones de pasos faltantes,
/// edición de movimientos y foto de solicitud en Salidas.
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

  bool get _isBossRole {
    final u = AuthService.instance.currentUser;
    return u != null && (u.role.isWarehouseManager || u.role.isSuperAdmin);
  }

  /// True exclusivamente para el Jefe de Almacén (quien solo valida recepción
  /// conforme y no firma los pasos del ayudante).
  bool get _isManagerOnly {
    final u = AuthService.instance.currentUser;
    return u != null && u.role.isWarehouseManager;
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
    bool? companySigned;
    bool? deliveredToBoss;
    String? dispatchStatus;
    bool onlyWithPhoto = false;

    switch (_filter) {
      case 'guias_recibidas':
        movType = 'ingreso';
        break;
      case 'sin_firmar':
        movType = 'ingreso';
        isSigned = false;
        break;
      case 'sin_firma_empresa':
        movType = 'ingreso';
        companySigned = false;
        break;
      case 'por_entregar_jefe':
        movType = 'ingreso';
        deliveredToBoss = false;
        break;
      case 'completas':
        movType = 'ingreso';
        isSigned = true;
        companySigned = true;
        deliveredToBoss = true;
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
      companySignedFilter: companySigned,
      deliveredToBossFilter: deliveredToBoss,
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
      await _load();
      widget.onDataChanged?.call();
    }
  }

  Future<void> _showEntryStepFeedback(
    int movementId, {
    required String actionText,
  }) async {
    final refreshed = await DatabaseHelper.instance.getMovements(
      movementType: 'ingreso',
      includeInitialStockInEntries: false,
    );
    final updated = refreshed.where((x) => x.id == movementId).firstOrNull;
    if (!mounted || updated == null) return;

    final nowHm =
        '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';

    if (updated.missingEntryStepsCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          duration: const Duration(seconds: 5),
          content: Text(
            '$actionText ($nowHm) • ${updated.completedEntryStepsCount}/3 • ${updated.pendingEntryNotificationText}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.primary,
          content: Text(
            '$actionText ($nowHm) • ¡Ingreso completo (3/3)!',
          ),
        ),
      );
    }
  }

  Future<void> _toggleSignature(KardexMovement m) async {
    if (m.id == null || _isManagerOnly) return;
    final nextSigned = !m.isSigned;
    await DatabaseHelper.instance.updateMovementSignature(
      movementId: m.id!,
      isSigned: nextSigned,
      actorLabel: _actorLabel,
    );
    await _load();
    widget.onDataChanged?.call();
    if (!mounted) return;
    if (m.isSupplierEntry) {
      await _showEntryStepFeedback(
        m.id!,
        actionText: nextSigned
            ? 'Firma 1 (Proveedor) registrada'
            : 'Firma 1 (Proveedor) quitada',
      );
    }
  }

  Future<void> _toggleCompanySignature(KardexMovement m) async {
    if (m.id == null || !m.isSupplierEntry || _isManagerOnly) return;
    final nextSigned = !m.companySigned;
    await DatabaseHelper.instance.updateMovementCompanySignature(
      movementId: m.id!,
      companySigned: nextSigned,
      actorLabel: _actorLabel,
    );
    await _load();
    widget.onDataChanged?.call();
    await _showEntryStepFeedback(
      m.id!,
      actionText: nextSigned
          ? 'Firma 2 (Empresa) registrada'
          : 'Firma 2 (Empresa) quitada',
    );
  }

  Future<void> _toggleBossDelivery(KardexMovement m) async {
    if (m.id == null || !m.isSupplierEntry) return;
    final nextDelivered = !m.deliveredToBoss;
    if (_isManagerOnly &&
        nextDelivered &&
        (!m.isSigned || !m.companySigned)) {
      final missing = <String>[
        if (!m.isSigned) 'Firma para el proveedor',
        if (!m.companySigned) 'Firma para la empresa',
      ].join(' y ');
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 38,
          ),
          title: const Text('Faltan firmas del Ayudante'),
          content: Text(
            'Esta guía aún tiene pendiente: $missing.\n\n¿Desea marcarla de todas formas como recibida conforme por el Jefe de Almacén?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar recibido'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    await DatabaseHelper.instance.updateMovementBossDelivery(
      movementId: m.id!,
      deliveredToBoss: nextDelivered,
      actorLabel: _actorLabel,
    );
    await _load();
    widget.onDataChanged?.call();
    await _showEntryStepFeedback(
      m.id!,
      actionText: nextDelivered
          ? (_isBossRole
              ? 'Recibido conforme confirmado por Jefe'
              : 'Entregado firmado al Jefe')
          : 'Recepción conforme desmarcada',
    );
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
                          'Prov: ${s.signedReceivedGuides} • Emp: ${s.companySignedGuides} • Jefe: ${s.deliveredToBossGuides}',
                      color: (s.unsignedReceivedGuides > 0 ||
                              s.pendingBossDeliveryGuides > 0)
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
                _filterChip('sin_firmar', 'Sin firmar Prov.'),
                _filterChip('sin_firma_empresa', 'Sin firmar Empresa'),
                _filterChip('por_entregar_jefe', 'Por entregar al Jefe'),
                _filterChip('completas', 'Completas ✓'),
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
                            m.effectiveTimeDisplay.isNotEmpty
                                ? '${Formatters.dateDisplay(m.date)} • ${m.effectiveTimeDisplay}'
                                : Formatters.dateDisplay(m.date),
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
            if (isEntry) ...[
              if (m.missingEntryStepsCount > 0) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.warningContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.notifications_active_rounded,
                          size: 16, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${m.completedEntryStepsCount}/3 completado • ${m.pendingEntryNotificationText}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _buildEntryWorkflowBox(m),
              if (hasGuidePhoto || hasInvoicePhoto) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (hasGuidePhoto)
                      _statusBadge(
                        label: 'Foto Guía',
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
              ],
            ] else ...[
              // Insignias de estado para Salidas (Despacho/Deuda + Foto; sin firma)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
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
                      label: 'Foto Solicitud',
                      color: AppColors.info,
                      bgColor: AppColors.infoContainer,
                      icon: Icons.photo_camera_outlined,
                    ),
                ],
              ),
            ],
            const Divider(height: 18),
            // Acciones rápidas en 1 toque
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (isEntry) ...[
                  if (_isManagerOnly)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: m.deliveredToBoss
                            ? AppColors.primary
                            : AppColors.info,
                        minimumSize: const Size(0, 38),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _toggleBossDelivery(m),
                      icon: Icon(
                        m.deliveredToBoss
                            ? Icons.verified_rounded
                            : Icons.assignment_turned_in_outlined,
                        size: 17,
                      ),
                      label: Text(
                        m.deliveredToBoss
                            ? 'Recibido conforme ✓'
                            : 'Confirmar recibido conforme (Jefe)',
                      ),
                    )
                  else ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            m.isSigned ? AppColors.primary : AppColors.warning,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _toggleSignature(m),
                      icon: Icon(
                        m.isSigned
                            ? Icons.check_circle_rounded
                            : Icons.draw_rounded,
                        size: 16,
                      ),
                      label: Text(m.isSigned ? '1. Prov. ✓' : '1. Firmar Prov.'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: m.companySigned
                            ? AppColors.primary
                            : AppColors.warning,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _toggleCompanySignature(m),
                      icon: Icon(
                        m.companySigned
                            ? Icons.verified_rounded
                            : Icons.business_outlined,
                        size: 16,
                      ),
                      label: Text(
                        m.companySigned ? '2. Empresa ✓' : '2. Firmar Empresa',
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: m.deliveredToBoss
                            ? AppColors.info
                            : AppColors.textPrimary,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _toggleBossDelivery(m),
                      icon: Icon(
                        m.deliveredToBoss
                            ? Icons.assignment_turned_in_rounded
                            : Icons.send_outlined,
                        size: 16,
                      ),
                      label: Text(
                        m.deliveredToBoss
                            ? '3. Jefe ✓'
                            : (_isBossRole
                                ? '3. Recibido (Jefe)'
                                : '3. Entregar al Jefe'),
                      ),
                    ),
                  ],
                ] else ...[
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
                ],
                if ((AuthService.instance.currentUser?.role.canEditMovements ??
                        false) &&
                    !m.isInitialStock)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _editMovement(m),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Editar'),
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

  Widget _buildEntryWorkflowBox(KardexMovement m) {
    final readOnlySteps12 = _isManagerOnly;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: m.isEntryWorkflowComplete
            ? AppColors.primaryContainer.withValues(alpha: 0.45)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: m.isEntryWorkflowComplete
              ? AppColors.primary.withValues(alpha: 0.4)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _workflowStepRow(
            stepTitle: readOnlySteps12
                ? '1. Firma proveedor (Ayudante)'
                : '1. Firma para el proveedor',
            done: m.isSigned,
            actor: m.signedBy,
            atIso: m.signedAt,
            pendingHint: readOnlySteps12
                ? 'Pendiente de firma por el ayudante'
                : 'Pendiente de firma al recibir',
            doneColor: AppColors.primary,
            onTap: readOnlySteps12 ? null : () => _toggleSignature(m),
          ),
          const Divider(height: 10),
          _workflowStepRow(
            stepTitle: readOnlySteps12
                ? '2. Firma empresa (Ayudante)'
                : '2. Firma para la empresa',
            done: m.companySigned,
            actor: m.companySignedBy,
            atIso: m.companySignedAt,
            pendingHint: readOnlySteps12
                ? 'Pendiente de firma interna por el ayudante'
                : 'Pendiente de firma interna',
            doneColor: AppColors.primary,
            onTap: readOnlySteps12 ? null : () => _toggleCompanySignature(m),
          ),
          const Divider(height: 10),
          _workflowStepRow(
            stepTitle: readOnlySteps12
                ? '3. Guía recibida conforme por el Jefe'
                : '3. Entregado firmado al Jefe de Almacén',
            done: m.deliveredToBoss,
            actor: m.deliveredToBossBy,
            atIso: m.deliveredToBossAt,
            pendingHint: readOnlySteps12
                ? 'Toque aquí para confirmar recibido conforme'
                : 'Pendiente de entregar firmado al Jefe',
            doneColor: AppColors.info,
            onTap: () => _toggleBossDelivery(m),
          ),
        ],
      ),
    );
  }

  Widget _workflowStepRow({
    required String stepTitle,
    required bool done,
    required String? actor,
    required String? atIso,
    required String pendingHint,
    required Color doneColor,
    required VoidCallback? onTap,
  }) {
    final detail = done
        ? '${actor ?? 'Registrado'}${atIso != null && atIso.isNotEmpty ? ' • ${Formatters.dateTimeDisplay(atIso)}' : ''}'
        : pendingHint;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
              size: 18,
              color: done ? doneColor : AppColors.warning,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stepTitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: done ? doneColor : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: done ? AppColors.textPrimary : AppColors.textSecondary,
                      fontWeight: done ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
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

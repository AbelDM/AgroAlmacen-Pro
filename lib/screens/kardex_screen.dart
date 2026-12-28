import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/movement.dart';
import '../services/auth_service.dart';
import '../services/image_service.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer_screen.dart';
import 'guides_control_screen.dart';
import 'movement_form_screen.dart';

class KardexScreen extends StatefulWidget {
  final int refreshToken;
  final VoidCallback onDataChanged;
  final VoidCallback onOpenDebtsTab;

  const KardexScreen({
    super.key,
    required this.refreshToken,
    required this.onDataChanged,
    required this.onOpenDebtsTab,
  });

  @override
  State<KardexScreen> createState() => _KardexScreenState();
}

class _KardexScreenState extends State<KardexScreen> {
  final _searchCtrl = TextEditingController();
  String _typeFilter = 'todos'; // 'todos' | 'ingreso' | 'salida'
  List<KardexMovement> _movements = [];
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
  void didUpdateWidget(covariant KardexScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getMovements(
      movementType: _typeFilter == 'todos' ? null : _typeFilter,
      searchQuery: _searchCtrl.text,
    );
    if (mounted) {
      setState(() {
        _movements = list;
        _loading = false;
      });
    }
  }

  Future<void> _openForm(String type) async {
    final res = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(builder: (_) => MovementFormScreen(initialType: type)),
    );
    if (res != null) {
      await _load();
      widget.onDataChanged();
      if (res == 'open_debts') {
        widget.onOpenDebtsTab();
      }
    }
  }

  Future<void> _openGuidesControl() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GuidesControlScreen(
          onDataChanged: () {
            _load();
            widget.onDataChanged();
          },
          onOpenDebts: widget.onOpenDebtsTab,
        ),
      ),
    );
    await _load();
    widget.onDataChanged();
  }

  Future<void> _confirmDelete(KardexMovement mov) async {
    final voucherLabel = mov.hasVoucherNumber ? ' (Guía ${mov.voucherNumber})' : '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar movimiento'),
        content: Text(
          '¿Eliminar el movimiento de ${mov.productName}$voucherLabel?\n\n'
          'El saldo del producto se recalculará automáticamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true && mov.id != null) {
      try {
        await DatabaseHelper.instance.deleteMovement(
          mov.id!,
          actor: AuthService.instance.currentUser,
        );
        await _load();
        widget.onDataChanged();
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
  }

  Future<void> _attachPhoto(
    KardexMovement m,
    ImageSource source, {
    bool isInvoice = false,
  }) async {
    if (m.id == null) return;
    try {
      final path = await ImageService.pickAndSaveDocumentImage(
        source,
        prefix: isInvoice
            ? 'factura_prov'
            : (m.isSupplierEntry ? 'guia_prov' : 'solicitud'),
      );
      if (path != null) {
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
        widget.onDataChanged();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar foto: $e')),
        );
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
      await _load();
      widget.onDataChanged();
    }
  }

  Future<void> _notifyEntryStepStatus(int movementId, String stepDoneLabel) async {
    final refreshed = await DatabaseHelper.instance.getMovements(
      movementType: 'ingreso',
      includeInitialStockInEntries: false,
    );
    final updated = refreshed.where((x) => x.id == movementId).firstOrNull;
    if (!mounted || updated == null) return;
    if (updated.missingEntryStepsCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          duration: const Duration(seconds: 4),
          content: Text(
            '$stepDoneLabel (${updated.completedEntryStepsCount}/3) • ${updated.pendingEntryNotificationText}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.primary,
          content: Text(
            '$stepDoneLabel • ¡Ingreso completo (3/3)!',
          ),
        ),
      );
    }
  }

  void _showDetails(KardexMovement m) {
    final user = AuthService.instance.currentUser;
    final canEdit =
        (user?.role.canEditMovements ?? false) && !m.isInitialStock && m.id != null;
    final canDelete = (user?.role.canDeleteMovements ?? false) &&
        (!m.isInitialStock || (user?.role.isSuperAdmin ?? false));
    final hasGuidePhoto = m.documentPhotoPath != null &&
        m.documentPhotoPath!.isNotEmpty &&
        File(m.documentPhotoPath!).existsSync();
    final hasInvoicePhoto = m.invoicePhotoPath != null &&
        m.invoicePhotoPath!.isNotEmpty &&
        File(m.invoicePhotoPath!).existsSync();
    final timeStr = m.effectiveTimeDisplay;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.productName,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'Editar movimiento',
                      icon: const Icon(Icons.edit_outlined, color: AppColors.info),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _editMovement(m);
                      },
                    ),
                  if (canDelete)
                    IconButton(
                      tooltip: 'Eliminar movimiento',
                      icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmDelete(m);
                      },
                    ),
                ],
              ),
              if (m.isSupplierEntry && m.missingEntryStepsCount > 0) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.warning),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.notifications_active_rounded,
                          size: 18, color: AppColors.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${m.completedEntryStepsCount}/3 completado • ${m.pendingEntryNotificationText}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Divider(),
              _detailRow('Tipo:', m.typeLabel),
              _detailRow(
                'Fecha y Hora:',
                timeStr.isNotEmpty
                    ? '${Formatters.dateDisplay(m.date)} • $timeStr'
                    : Formatters.dateDisplay(m.date),
              ),
              if (m.hasVoucherNumber)
                _detailRow('Nro. Comprobante / Guía:', m.voucherNumber),
              if (!m.isInitialStock)
                _detailRow('Documento:', m.documentTypeLabel),
              _detailRow('Proveedor / Solicitante:', m.partnerName),
              if (m.isInitialStock)
                _detailRow(
                  'Stock inicial:',
                  '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}',
                )
              else if (m.isEntry)
                _detailRow(
                  'Ingreso:',
                  '${Formatters.packages(m.entryPackages ?? 0, m.productPresentation)} (+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)})',
                )
              else
                _detailRow(
                  'Salida despachada:',
                  '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}'
                      '${m.exitInputQty != null && m.exitInputUnit != null && m.exitInputUnit != m.productBaseUnit ? ' (${Formatters.qtyWithUnit(m.exitInputQty!, m.exitInputUnit!)})' : ''}',
                ),
              if (m.hadShortage)
                _detailRow(
                  'Faltante (Deuda):',
                  Formatters.qtyWithUnit(m.shortageQty, m.productBaseUnit),
                ),
              if (m.isExit)
                _detailRow('Estado de despacho:', m.dispatchStatusLabel),
              if (m.isSupplierEntry) ...[
                _detailRow(
                  '1. Firma Proveedor:',
                  m.isSigned
                      ? 'Firmado${m.signedBy != null ? ' por ${m.signedBy}' : ''}${m.signedAt != null ? ' • ${Formatters.dateTimeDisplay(m.signedAt!)}' : ''}'
                      : 'Pendiente de firma',
                ),
                _detailRow(
                  '2. Firma Empresa:',
                  m.companySigned
                      ? 'Firmado${m.companySignedBy != null ? ' por ${m.companySignedBy}' : ''}${m.companySignedAt != null ? ' • ${Formatters.dateTimeDisplay(m.companySignedAt!)}' : ''}'
                      : 'Pendiente de firma',
                ),
                _detailRow(
                  '3. Entrega / Recepción Jefe:',
                  m.deliveredToBoss
                      ? 'Recibido conforme${m.deliveredToBossBy != null ? ' (${m.deliveredToBossBy})' : ''}${m.deliveredToBossAt != null ? ' • ${Formatters.dateTimeDisplay(m.deliveredToBossAt!)}' : ''}'
                      : 'Pendiente de confirmación del Jefe',
                ),
              ],
              _detailRow(
                'Saldo posterior:',
                Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit),
              ),
              _detailRow('Cultivo:', m.cropName),
              _detailRow('Origen / Destino:', m.originDestination),
              if (m.createdByUser != null && m.createdByUser!.isNotEmpty)
                _detailRow('Registrado por:', m.createdByUser!),
              if (m.wasEdited)
                _detailRow(
                  'Última edición:',
                  '${m.updatedByUser ?? 'Editado'} • ${Formatters.dateTimeDisplay(m.updatedAt!)}',
                ),
              if (m.notes != null && m.notes!.isNotEmpty)
                _detailRow('Observaciones:', m.notes!),

              // Fotos adjuntas ampliables (Guía/Solicitud y Factura si es ingreso)
              if (hasGuidePhoto) ...[
                const SizedBox(height: 12),
                Text(
                  m.isSupplierEntry
                      ? 'Foto de Guía de Remisión (toque para ampliar):'
                      : 'Foto de Solicitud (toque para ampliar):',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () {
                    Navigator.pop(ctx);
                    ImageViewerScreen.show(
                      context,
                      imagePath: m.documentPhotoPath!,
                      title: m.isSupplierEntry
                          ? 'Guía de Remisión${m.hasVoucherNumber ? ' • ${m.voucherNumber}' : ''}'
                          : 'Documento de Solicitud',
                      subtitle: '${m.productName} • ${Formatters.dateDisplay(m.date)}',
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(m.documentPhotoPath!),
                      width: double.infinity,
                      height: 160,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ],
              if (hasInvoicePhoto) ...[
                const SizedBox(height: 12),
                const Text(
                  'Foto de Factura del Proveedor (toque para ampliar):',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () {
                    Navigator.pop(ctx);
                    ImageViewerScreen.show(
                      context,
                      imagePath: m.invoicePhotoPath!,
                      title:
                          'Factura del Proveedor${m.hasVoucherNumber ? ' • ${m.voucherNumber}' : ''}',
                      subtitle: '${m.productName} • ${Formatters.dateDisplay(m.date)}',
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(m.invoicePhotoPath!),
                      width: double.infinity,
                      height: 160,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ],

              // Acciones operativas rápidas sobre editar/guía/factura/firmas/despacho
              if (!m.isInitialStock && m.id != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (canEdit)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _editMovement(m);
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Editar'),
                      ),
                    if (m.wasEdited &&
                        ((user?.role.isWarehouseManager ?? false) ||
                            (user?.role.isSuperAdmin ?? false)))
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showEditHistoryDialog(m);
                        },
                        icon: const Icon(Icons.history_edu_outlined, size: 18),
                        label: const Text('Ver historial de ediciones'),
                      ),
                    if (m.isSupplierEntry &&
                        !(user?.role.isWarehouseManager ?? false)) ...[
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await DatabaseHelper.instance.updateMovementSignature(
                            movementId: m.id!,
                            isSigned: !m.isSigned,
                            actorLabel: _actorLabel,
                          );
                          await _load();
                          widget.onDataChanged();
                          await _notifyEntryStepStatus(
                            m.id!,
                            !m.isSigned
                                ? 'Firma 1 (Proveedor) registrada'
                                : 'Firma 1 quitada',
                          );
                        },
                        icon: Icon(
                          m.isSigned
                              ? Icons.check_circle_rounded
                              : Icons.draw_rounded,
                          size: 18,
                        ),
                        label: Text(
                          m.isSigned ? '1. Prov. ✓' : '1. Firmar Prov.',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await DatabaseHelper.instance
                              .updateMovementCompanySignature(
                            movementId: m.id!,
                            companySigned: !m.companySigned,
                            actorLabel: _actorLabel,
                          );
                          await _load();
                          widget.onDataChanged();
                          await _notifyEntryStepStatus(
                            m.id!,
                            !m.companySigned
                                ? 'Firma 2 (Empresa) registrada'
                                : 'Firma 2 quitada',
                          );
                        },
                        icon: Icon(
                          m.companySigned
                              ? Icons.verified_rounded
                              : Icons.business_outlined,
                          size: 18,
                        ),
                        label: Text(
                          m.companySigned
                              ? '2. Empresa ✓'
                              : '2. Firmar Empresa',
                        ),
                      ),
                    ],
                    if (m.isSupplierEntry)
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await DatabaseHelper.instance
                              .updateMovementBossDelivery(
                            movementId: m.id!,
                            deliveredToBoss: !m.deliveredToBoss,
                            actorLabel: _actorLabel,
                          );
                          await _load();
                          widget.onDataChanged();
                          await _notifyEntryStepStatus(
                            m.id!,
                            !m.deliveredToBoss
                                ? ((user?.role.isWarehouseManager ?? false)
                                    ? 'Recibido conforme confirmado'
                                    : 'Entrega al Jefe registrada')
                                : 'Recepción conforme desmarcada',
                          );
                        },
                        icon: Icon(
                          m.deliveredToBoss
                              ? Icons.assignment_turned_in_rounded
                              : Icons.send_outlined,
                          size: 18,
                        ),
                        label: Text(
                          (user?.role.isWarehouseManager ?? false)
                              ? (m.deliveredToBoss
                                  ? 'Recibido conforme ✓'
                                  : 'Confirmar recibido conforme (Jefe)')
                              : (m.deliveredToBoss
                                  ? '3. Entregado al Jefe ✓'
                                  : ((user?.role.isSuperAdmin ?? false)
                                      ? '3. Confirmar recibido (Jefe)'
                                      : '3. Entregar al Jefe')),
                        ),
                      ),
                    if (m.isExit && !m.isDispatchWithDebt)
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final next = m.isDispatchedSuccessfully
                              ? 'pendiente'
                              : 'despachado';
                          await DatabaseHelper.instance.updateMovementDispatchStatus(
                            movementId: m.id!,
                            status: next,
                            actorLabel: _actorLabel,
                          );
                          await _load();
                          widget.onDataChanged();
                        },
                        icon: Icon(
                          m.isDispatchedSuccessfully
                              ? Icons.verified_rounded
                              : Icons.local_shipping_outlined,
                          size: 18,
                        ),
                        label: Text(
                          m.isDispatchedSuccessfully
                              ? 'Despachado ✓'
                              : 'Marcar despachado',
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _attachPhoto(m, ImageSource.camera, isInvoice: false);
                      },
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: Text(
                        m.isSupplierEntry
                            ? (hasGuidePhoto ? 'Cambiar Guía' : 'Foto Guía')
                            : (hasGuidePhoto ? 'Cambiar foto' : 'Foto Solicitud'),
                      ),
                    ),
                    if (m.isSupplierEntry)
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _attachPhoto(m, ImageSource.camera, isInvoice: true);
                        },
                        icon: const Icon(Icons.receipt_outlined, size: 18),
                        label: Text(
                          hasInvoicePhoto ? 'Cambiar Factura' : 'Foto Factura',
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEditHistoryDialog(KardexMovement m) async {
    if (m.id == null) return;
    final logs = await DatabaseHelper.instance.getMovementEditLogs(
      movementId: m.id!,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.history_edu_outlined, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Historial de ediciones (${logs.length})',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: logs.isEmpty
              ? const Text(
                  'No hay cambios detallados registrados para este movimiento.',
                  style: TextStyle(color: AppColors.textSecondary),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: logs.length,
                  separatorBuilder: (_, _) => const Divider(height: 14),
                  itemBuilder: (_, i) {
                    final l = logs[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Formatters.dateTimeDisplay(l.editedAt),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          'Por: ${l.editedByUser}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.info,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l.changesSummary,
                          style: const TextStyle(fontSize: 12.5, height: 1.35),
                        ),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 155,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRegister =
        AuthService.instance.currentUser?.role.canRegisterMovements ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              if (canRegister) ...[
                // SALIDA primero y más notoria, luego Ingreso
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFB71C1C),
                          minimumSize: const Size(0, 50),
                        ),
                        onPressed: () => _openForm('salida'),
                        icon: const Icon(Icons.outbox_rounded),
                        label: const Text(
                          '- SALIDA',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 50),
                        ),
                        onPressed: () => _openForm('ingreso'),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('+ Ingreso'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _openGuidesControl,
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Control de Guías, Firmas y Estado de Despachos'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar por producto, guía, solicitante o fundo...',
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
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'todos', label: Text('Todos')),
              ButtonSegment(value: 'salida', label: Text('Salidas')),
              ButtonSegment(value: 'ingreso', label: Text('Ingresos')),
            ],
            selected: {_typeFilter},
            onSelectionChanged: (sel) {
              setState(() => _typeFilter = sel.first);
              _load();
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _movements.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'No hay movimientos registrados todavía.\nUse "- SALIDA" o "+ Ingreso" para comenzar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _movements.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final m = _movements[i];
                          final accent = m.isInitialStock
                              ? AppColors.info
                              : (m.isEntry ? AppColors.primary : AppColors.danger);
                          final photoCount =
                              (m.documentPhotoPath != null &&
                                          m.documentPhotoPath!.isNotEmpty &&
                                          File(m.documentPhotoPath!).existsSync()
                                      ? 1
                                      : 0) +
                                  (m.invoicePhotoPath != null &&
                                          m.invoicePhotoPath!.isNotEmpty &&
                                          File(m.invoicePhotoPath!).existsSync()
                                      ? 1
                                      : 0);

                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _showDetails(m),
                              child: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          m.isEntry
                                              ? Icons.south_west_rounded
                                              : Icons.north_east_rounded,
                                          size: 18,
                                          color: accent,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            m.productName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          m.isEntry
                                              ? '+${Formatters.qtyWithUnit(m.entryBaseQty, m.productBaseUnit)}'
                                              : '-${Formatters.qtyWithUnit(m.exitBaseQty, m.productBaseUnit)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            () {
                                              final dtPart = m.effectiveTimeDisplay.isNotEmpty
                                                  ? '${Formatters.dateDisplay(m.date)} ${m.effectiveTimeDisplay}'
                                                  : Formatters.dateDisplay(m.date);
                                              if (m.hasVoucherNumber) {
                                                return '$dtPart • Guía: ${m.voucherNumber}';
                                              }
                                              if (m.isExit &&
                                                  m.exitInputQty != null &&
                                                  m.exitInputUnit != null &&
                                                  m.exitInputUnit != m.productBaseUnit) {
                                                return '$dtPart • ${Formatters.qtyWithUnit(m.exitInputQty!, m.exitInputUnit!)}';
                                              }
                                              return dtPart;
                                            }(),
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: AppColors.textSecondary,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Saldo: ${Formatters.qtyWithUnit(m.balanceAfter, m.productBaseUnit)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${m.partnerName} • ${m.cropName} • ${m.originDestination}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    if (!m.isInitialStock) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          if (m.isSupplierEntry) ...[
                                            if (m.missingEntryStepsCount > 0)
                                              _chip(
                                                m.missingEntryStepsCount == 1
                                                    ? '⚠ Falta 1 (${m.completedEntryStepsCount}/3)'
                                                    : '⚠ Faltan ${m.missingEntryStepsCount} (${m.completedEntryStepsCount}/3)',
                                                const Color(0xFF92400E),
                                                AppColors.warningContainer,
                                              )
                                            else
                                              _chip(
                                                '✓ Completo 3/3',
                                                AppColors.primary,
                                                AppColors.primaryContainer,
                                              ),
                                            _chip(
                                              m.isSigned ? 'Prov. ✓' : 'Prov. pend.',
                                              m.isSigned
                                                  ? AppColors.primary
                                                  : AppColors.warning,
                                              m.isSigned
                                                  ? AppColors.primaryContainer
                                                  : AppColors.warningContainer,
                                            ),
                                            _chip(
                                              m.companySigned
                                                  ? 'Empresa ✓'
                                                  : 'Empresa pend.',
                                              m.companySigned
                                                  ? AppColors.primary
                                                  : AppColors.warning,
                                              m.companySigned
                                                  ? AppColors.primaryContainer
                                                  : AppColors.warningContainer,
                                            ),
                                            _chip(
                                              m.deliveredToBoss
                                                  ? 'Jefe ✓'
                                                  : 'Entregar al Jefe',
                                              m.deliveredToBoss
                                                  ? AppColors.info
                                                  : AppColors.textSecondary,
                                              m.deliveredToBoss
                                                  ? AppColors.infoContainer
                                                  : AppColors.surface,
                                            ),
                                          ],
                                          if (m.isExit)
                                            _chip(
                                              m.isDispatchWithDebt
                                                  ? 'Con deuda'
                                                  : (m.isDispatchedSuccessfully
                                                      ? 'Despachado ✓'
                                                      : 'Por despachar'),
                                              m.isDispatchWithDebt
                                                  ? AppColors.danger
                                                  : (m.isDispatchedSuccessfully
                                                      ? AppColors.primary
                                                      : AppColors.info),
                                              m.isDispatchWithDebt
                                                  ? AppColors.dangerContainer
                                                  : (m.isDispatchedSuccessfully
                                                      ? AppColors.primaryContainer
                                                      : AppColors.infoContainer),
                                            ),
                                          if (photoCount > 0)
                                            _chip(
                                              photoCount == 2
                                                  ? '📷 2 fotos (Guía + Fact.)'
                                                  : '📷 Foto',
                                              AppColors.info,
                                              AppColors.infoContainer,
                                            ),
                                          if (m.wasEdited)
                                            _chip(
                                              'Editado',
                                              AppColors.info,
                                              AppColors.infoContainer,
                                            ),
                                        ],
                                      ),
                                      if (m.isSupplierEntry &&
                                          (m.signedBy != null ||
                                              m.companySignedBy != null))
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text(
                                            'Firmó: ${m.signedBy ?? m.companySignedBy}${m.signedAt != null ? ' • ${Formatters.dateTimeDisplay(m.signedAt!)}' : ''}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textSecondary,
                                              fontWeight: FontWeight.w500,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    if (m.hadShortage)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Pendiente generado: ${Formatters.qtyWithUnit(m.shortageQty, m.productBaseUnit)}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _chip(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

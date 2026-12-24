class KardexMovement {
  final int? id;
  final int productId;
  final String productName;
  final String productCategory;
  final String productPresentation;
  final String productBaseUnit;
  final String date; // YYYY-MM-DD
  final String voucherNumber; // Nro. comprobante / Nro. guía (opcional en salidas)
  final String partnerName; // Proveedor / Solicitante
  final String movementType; // 'ingreso' | 'salida' | 'stock_inicial'
  final double? entryPackages; // Cantidad de sacos/bolsas/cajas/bidones
  final double entryBaseQty; // En kg o L
  final double? exitInputQty; // Cantidad original digitada en salida
  final String? exitInputUnit; // 'kg' | 'g' | 'L' | 'mL' | 'Saco' | 'Bolsa' | 'Bidón' | 'Caja'
  final double exitBaseQty; // Salida real despachada en kg o L
  final double? requestedBaseQty; // Total solicitado cuando hubo entrega parcial
  final double balanceAfter; // Saldo histórico en kg o L
  final String cropName; // Cultivo
  final String originDestination; // Origen / Destino (Fundo)
  final String? notes;
  final int? debtId;
  final String? createdByUser;
  final String createdAt;

  // Documentación física, firmas y control de despacho (v4 + v5)
  final String? documentPhotoPath; // Foto de guía de remisión (ingreso) o solicitud (salida)
  final String? invoicePhotoPath; // Segunda foto opcional en ingresos: Factura del proveedor
  final String? documentType; // 'guia_proveedor' | 'factura_proveedor' | 'guia_y_factura' | 'solicitud_despacho'
  final String dispatchStatus; // 'despachado' | 'pendiente' | 'con_deuda'
  final String? dispatchedAt;
  final String? dispatchedBy;
  final bool isSigned; // Si el almacenero firmó la guía / documento
  final String? signedAt;
  final String? signedBy;

  // Campos calculados (JOIN con debts)
  final double linkedDebtRemainingQty;
  final String? linkedDebtStatus;

  const KardexMovement({
    this.id,
    required this.productId,
    this.productName = '',
    this.productCategory = '',
    this.productPresentation = '',
    this.productBaseUnit = 'kg',
    required this.date,
    required this.voucherNumber,
    required this.partnerName,
    required this.movementType,
    this.entryPackages,
    this.entryBaseQty = 0,
    this.exitInputQty,
    this.exitInputUnit,
    this.exitBaseQty = 0,
    this.requestedBaseQty,
    required this.balanceAfter,
    required this.cropName,
    required this.originDestination,
    this.notes,
    this.debtId,
    this.createdByUser,
    required this.createdAt,
    this.documentPhotoPath,
    this.invoicePhotoPath,
    this.documentType,
    this.dispatchStatus = 'despachado',
    this.dispatchedAt,
    this.dispatchedBy,
    this.isSigned = false,
    this.signedAt,
    this.signedBy,
    this.linkedDebtRemainingQty = 0,
    this.linkedDebtStatus,
  });

  bool get isInitialStock => movementType == 'stock_inicial';
  bool get isSupplierEntry => movementType == 'ingreso';
  bool get isEntry => movementType == 'ingreso' || movementType == 'stock_inicial';
  bool get isExit => movementType == 'salida';
  bool get hadShortage =>
      requestedBaseQty != null && (requestedBaseQty! - exitBaseQty) > 1e-6;
  double get shortageQty =>
      hadShortage ? (requestedBaseQty! - exitBaseQty) : 0.0;

  bool get hasVoucherNumber {
    final v = voucherNumber.trim();
    return v.isNotEmpty && v != '—' && v != '-' && v != 'S/N';
  }

  bool get hasOpenLinkedDebt =>
      linkedDebtRemainingQty > 1e-6 && linkedDebtStatus != 'saldado';

  /// Estado efectivo del despacho para salidas.
  /// Prioriza deuda abierta real si existe; en caso contrario usa `dispatchStatus`.
  String get effectiveDispatchStatus {
    if (!isExit) return 'recibido';
    if (hasOpenLinkedDebt || dispatchStatus == 'con_deuda') {
      return hasOpenLinkedDebt ? 'con_deuda' : dispatchStatus;
    }
    return dispatchStatus;
  }

  bool get isDispatchedSuccessfully =>
      isExit && effectiveDispatchStatus == 'despachado';
  bool get isDispatchPending => isExit && effectiveDispatchStatus == 'pendiente';
  bool get isDispatchWithDebt => isExit && effectiveDispatchStatus == 'con_deuda';

  bool get hasDocumentPhoto =>
      documentPhotoPath != null && documentPhotoPath!.trim().isNotEmpty;
  bool get hasInvoicePhoto =>
      invoicePhotoPath != null && invoicePhotoPath!.trim().isNotEmpty;
  bool get hasAnyDocumentPhoto => hasDocumentPhoto || hasInvoicePhoto;
  int get documentPhotosCount =>
      (hasDocumentPhoto ? 1 : 0) + (hasInvoicePhoto ? 1 : 0);

  String get typeLabel {
    switch (movementType) {
      case 'stock_inicial':
        return 'Stock Inicial';
      case 'ingreso':
        return 'Ingreso';
      default:
        return 'Salida';
    }
  }

  String get documentTypeLabel {
    if (hasDocumentPhoto && hasInvoicePhoto) return 'Guía y Factura';
    switch (documentType) {
      case 'guia_y_factura':
        return 'Guía y Factura';
      case 'factura_proveedor':
        return 'Factura de proveedor';
      case 'guia_proveedor':
        return 'Guía de proveedor';
      case 'solicitud_despacho':
        return 'Solicitud de despacho';
      default:
        return isSupplierEntry
            ? 'Guía / Factura proveedor'
            : (isExit ? 'Documento de solicitud' : 'Registro interno');
    }
  }

  String get dispatchStatusLabel {
    switch (effectiveDispatchStatus) {
      case 'despachado':
        return 'Despachado con éxito';
      case 'con_deuda':
        return 'Con deuda pendiente';
      case 'pendiente':
        return 'Pendiente de despacho';
      default:
        return 'Recibido en almacén';
    }
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'product_id': productId,
      'date': date,
      'voucher_number': voucherNumber,
      'partner_name': partnerName,
      'movement_type': movementType,
      'entry_packages': entryPackages,
      'entry_base_qty': entryBaseQty,
      'exit_input_qty': exitInputQty,
      'exit_input_unit': exitInputUnit,
      'exit_base_qty': exitBaseQty,
      'requested_base_qty': requestedBaseQty,
      'balance_after': balanceAfter,
      'crop_name': cropName,
      'origin_destination': originDestination,
      'notes': notes,
      'debt_id': debtId,
      'created_by_user': createdByUser,
      'created_at': createdAt,
      'document_photo_path': documentPhotoPath,
      'invoice_photo_path': invoicePhotoPath,
      'document_type': documentType,
      'dispatch_status': dispatchStatus,
      'dispatched_at': dispatchedAt,
      'dispatched_by': dispatchedBy,
      'is_signed': isSigned ? 1 : 0,
      'signed_at': signedAt,
      'signed_by': signedBy,
    };
  }

  factory KardexMovement.fromMap(Map<String, Object?> map) {
    return KardexMovement(
      id: map['id'] as int?,
      productId: map['product_id'] as int,
      productName: (map['product_name'] as String?) ?? '',
      productCategory: (map['product_category'] as String?) ?? '',
      productPresentation: (map['product_presentation'] as String?) ?? '',
      productBaseUnit: (map['product_base_unit'] as String?) ?? 'kg',
      date: map['date'] as String,
      voucherNumber: (map['voucher_number'] as String?) ?? '',
      partnerName: map['partner_name'] as String,
      movementType: map['movement_type'] as String,
      entryPackages: (map['entry_packages'] as num?)?.toDouble(),
      entryBaseQty: ((map['entry_base_qty'] as num?) ?? 0).toDouble(),
      exitInputQty: (map['exit_input_qty'] as num?)?.toDouble(),
      exitInputUnit: map['exit_input_unit'] as String?,
      exitBaseQty: ((map['exit_base_qty'] as num?) ?? 0).toDouble(),
      requestedBaseQty: (map['requested_base_qty'] as num?)?.toDouble(),
      balanceAfter: ((map['balance_after'] as num?) ?? 0).toDouble(),
      cropName: map['crop_name'] as String,
      originDestination: map['origin_destination'] as String,
      notes: map['notes'] as String?,
      debtId: map['debt_id'] as int?,
      createdByUser: map['created_by_user'] as String?,
      createdAt: map['created_at'] as String,
      documentPhotoPath: map['document_photo_path'] as String?,
      invoicePhotoPath: map['invoice_photo_path'] as String?,
      documentType: map['document_type'] as String?,
      dispatchStatus: (map['dispatch_status'] as String?) ?? 'despachado',
      dispatchedAt: map['dispatched_at'] as String?,
      dispatchedBy: map['dispatched_by'] as String?,
      isSigned: ((map['is_signed'] as num?) ?? 0).toInt() == 1,
      signedAt: map['signed_at'] as String?,
      signedBy: map['signed_by'] as String?,
      linkedDebtRemainingQty:
          ((map['linked_debt_remaining_qty'] as num?) ?? 0).toDouble(),
      linkedDebtStatus: map['linked_debt_status'] as String?,
    );
  }
}

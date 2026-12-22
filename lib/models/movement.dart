class KardexMovement {
  final int? id;
  final int productId;
  final String productName;
  final String productCategory;
  final String productPresentation;
  final String productBaseUnit;
  final String date; // YYYY-MM-DD
  final String voucherNumber; // Nro. comprobante / Nro. guía
  final String partnerName; // Proveedor / Solicitante
  final String movementType; // 'ingreso' | 'salida'
  final double? entryPackages; // Cantidad de sacos/bolsas/cajas/bidones
  final double entryBaseQty; // En kg o L
  final double? exitInputQty; // Cantidad original digitada en salida
  final String? exitInputUnit; // 'kg' | 'g' | 'L' | 'mL'
  final double exitBaseQty; // Salida real despachada en kg o L
  final double? requestedBaseQty; // Total solicitado cuando hubo entrega parcial
  final double balanceAfter; // Saldo histórico en kg o L
  final String cropName; // Cultivo
  final String originDestination; // Origen / Destino (Fundo)
  final String? notes;
  final int? debtId;
  final String? createdByUser;
  final String createdAt;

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
  });

  bool get isInitialStock => movementType == 'stock_inicial';
  bool get isEntry => movementType == 'ingreso' || movementType == 'stock_inicial';
  bool get isExit => movementType == 'salida';
  bool get hadShortage =>
      requestedBaseQty != null && (requestedBaseQty! - exitBaseQty) > 1e-6;
  double get shortageQty =>
      hadShortage ? (requestedBaseQty! - exitBaseQty) : 0.0;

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
      voucherNumber: map['voucher_number'] as String,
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
    );
  }
}

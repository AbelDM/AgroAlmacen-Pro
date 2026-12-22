class WarehouseDebt {
  final int? id;
  final int productId;
  final String productName;
  final String productCategory;
  final double productCurrentStock;
  final int? sourceMovementId;
  final String date; // YYYY-MM-DD
  final String voucherNumber;
  final String requesterName;
  final String cropName;
  final String destinationName;
  final double originalQty; // En baseUnit
  final double remainingQty; // En baseUnit
  final String baseUnit; // 'kg' | 'L'
  final String status; // 'pendiente' | 'parcial' | 'saldado'
  final String? notes;
  final String createdAt;
  final String updatedAt;

  const WarehouseDebt({
    this.id,
    required this.productId,
    this.productName = '',
    this.productCategory = '',
    this.productCurrentStock = 0,
    this.sourceMovementId,
    required this.date,
    required this.voucherNumber,
    required this.requesterName,
    required this.cropName,
    required this.destinationName,
    required this.originalQty,
    required this.remainingQty,
    required this.baseUnit,
    required this.status,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isSettled => status == 'saldado' || remainingQty <= 1e-6;
  bool get isPartial => status == 'parcial';
  bool get isPending => status == 'pendiente';
  double get deliveredQty => (originalQty - remainingQty).clamp(0, originalQty);

  /// Cantidad máxima que se puede regularizar hoy con el stock disponible.
  double get maxSettleableNow =>
      productCurrentStock < remainingQty ? productCurrentStock : remainingQty;

  String get statusLabel {
    switch (status) {
      case 'saldado':
        return 'Saldado';
      case 'parcial':
        return 'Parcial';
      default:
        return 'Pendiente';
    }
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'product_id': productId,
      'source_movement_id': sourceMovementId,
      'date': date,
      'voucher_number': voucherNumber,
      'requester_name': requesterName,
      'crop_name': cropName,
      'destination_name': destinationName,
      'original_qty': originalQty,
      'remaining_qty': remainingQty,
      'base_unit': baseUnit,
      'status': status,
      'notes': notes,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory WarehouseDebt.fromMap(Map<String, Object?> map) {
    return WarehouseDebt(
      id: map['id'] as int?,
      productId: map['product_id'] as int,
      productName: (map['product_name'] as String?) ?? '',
      productCategory: (map['product_category'] as String?) ?? '',
      productCurrentStock:
          ((map['product_current_stock'] as num?) ?? 0).toDouble(),
      sourceMovementId: map['source_movement_id'] as int?,
      date: map['date'] as String,
      voucherNumber: map['voucher_number'] as String,
      requesterName: map['requester_name'] as String,
      cropName: map['crop_name'] as String,
      destinationName: map['destination_name'] as String,
      originalQty: (map['original_qty'] as num).toDouble(),
      remainingQty: (map['remaining_qty'] as num).toDouble(),
      baseUnit: map['base_unit'] as String,
      status: map['status'] as String,
      notes: map['notes'] as String?,
      createdAt: map['created_at'] as String,
      updatedAt: map['updated_at'] as String,
    );
  }
}

import 'debt.dart';
import 'movement.dart';

class Partner {
  final int? id;
  final String name;
  final String role; // 'Solicitante' | 'Proveedor'
  final String? defaultCrop;

  const Partner({
    this.id,
    required this.name,
    this.role = 'Solicitante',
    this.defaultCrop,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'role': role,
        'default_crop': defaultCrop,
      };

  factory Partner.fromMap(Map<String, Object?> map) => Partner(
        id: map['id'] as int?,
        name: map['name'] as String,
        role: (map['role'] as String?) ?? 'Solicitante',
        defaultCrop: map['default_crop'] as String?,
      );
}

class CropItem {
  final int? id;
  final String name;

  const CropItem({this.id, required this.name});

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
      };

  factory CropItem.fromMap(Map<String, Object?> map) => CropItem(
        id: map['id'] as int?,
        name: map['name'] as String,
      );
}

class FarmLocation {
  final int? id;
  final String name;

  const FarmLocation({this.id, required this.name});

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
      };

  factory FarmLocation.fromMap(Map<String, Object?> map) => FarmLocation(
        id: map['id'] as int?,
        name: map['name'] as String,
      );
}

class MovementResult {
  final KardexMovement movement;
  final WarehouseDebt? createdDebt;
  final double activeProductDebtTotal;
  final int activeProductDebtCount;

  const MovementResult({
    required this.movement,
    this.createdDebt,
    this.activeProductDebtTotal = 0,
    this.activeProductDebtCount = 0,
  });

  bool get hasOpenDebts => activeProductDebtCount > 0 && activeProductDebtTotal > 1e-6;
}

class DashboardSummary {
  final int totalProducts;
  final int todayMovements;
  final int lowStockCount;
  final int activeDebtCount;
  final double activeDebtKg;
  final double activeDebtLiters;

  const DashboardSummary({
    required this.totalProducts,
    required this.todayMovements,
    required this.lowStockCount,
    required this.activeDebtCount,
    required this.activeDebtKg,
    required this.activeDebtLiters,
  });
}

class ReportFilters {
  final DateTime startDate;
  final DateTime endDate;
  final int? productId;
  final String? category;
  final String? cropName;
  final String? locationName;
  final String? partnerName;

  const ReportFilters({
    required this.startDate,
    required this.endDate,
    this.productId,
    this.category,
    this.cropName,
    this.locationName,
    this.partnerName,
  });
}

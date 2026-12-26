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

class GuidesSummary {
  final int totalReceivedGuides; // Ingresos de proveedor
  final int signedReceivedGuides; // Firma 1: Proveedor
  final int unsignedReceivedGuides;
  final int companySignedGuides; // Firma 2: Empresa
  final int deliveredToBossGuides; // Paso 3: Entregadas firmadas al Jefe
  final int pendingBossDeliveryGuides;
  final int totalExitRequests; // Salidas registradas
  final int dispatchedExits;
  final int pendingDispatchExits;
  final int exitsWithDebt;
  final int totalDocumentsWithPhoto;

  const GuidesSummary({
    required this.totalReceivedGuides,
    required this.signedReceivedGuides,
    required this.unsignedReceivedGuides,
    this.companySignedGuides = 0,
    this.deliveredToBossGuides = 0,
    this.pendingBossDeliveryGuides = 0,
    required this.totalExitRequests,
    required this.dispatchedExits,
    required this.pendingDispatchExits,
    required this.exitsWithDebt,
    required this.totalDocumentsWithPhoto,
  });
}

class DashboardSummary {
  final int totalProducts;
  final int todayMovements;
  final int lowStockCount;
  final int activeDebtCount;
  final double activeDebtKg;
  final double activeDebtLiters;
  final int receivedGuidesCount;
  final int unsignedGuidesCount;
  final int pendingDispatchCount;
  final int incompleteEntrySignaturesCount;
  final int totalMissingEntrySteps;

  const DashboardSummary({
    required this.totalProducts,
    required this.todayMovements,
    required this.lowStockCount,
    required this.activeDebtCount,
    required this.activeDebtKg,
    required this.activeDebtLiters,
    this.receivedGuidesCount = 0,
    this.unsignedGuidesCount = 0,
    this.pendingDispatchCount = 0,
    this.incompleteEntrySignaturesCount = 0,
    this.totalMissingEntrySteps = 0,
  });

  int get totalAlertsCount =>
      incompleteEntrySignaturesCount +
      activeDebtCount +
      pendingDispatchCount +
      lowStockCount;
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

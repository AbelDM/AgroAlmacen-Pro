import 'debt.dart';
import 'movement.dart';

class Partner {
  final int? id;
  final String name;
  final String role; // 'Solicitante' | 'Proveedor'
  final String? defaultCrop;
  final String? defaultLocation;

  const Partner({
    this.id,
    required this.name,
    this.role = 'Solicitante',
    this.defaultCrop,
    this.defaultLocation,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'role': role,
        'default_crop': defaultCrop,
        'default_location': defaultLocation,
      };

  factory Partner.fromMap(Map<String, Object?> map) => Partner(
        id: map['id'] as int?,
        name: map['name'] as String,
        role: (map['role'] as String?) ?? 'Solicitante',
        defaultCrop: map['default_crop'] as String?,
        defaultLocation: map['default_location'] as String?,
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
  final int deliveredToBossGuides; // Paso 3: Entregadas/Recibidas por Jefe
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
  final int unreadAuditCount;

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
    this.unreadAuditCount = 0,
  });

  int get totalAlertsCount =>
      incompleteEntrySignaturesCount +
      activeDebtCount +
      pendingDispatchCount +
      lowStockCount;

  int totalAlertsForRole({required bool isBoss}) =>
      totalAlertsCount + (isBoss ? unreadAuditCount : 0);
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

/// Anotación libre general del almacén con fecha, hora, autor y estado realizado.
class WarehouseNote {
  final int? id;
  final String? title;
  final String content;
  final int? createdByUserId;
  final String? createdByUser;
  final String createdAt;
  final String? updatedAt;
  final bool isCompleted;
  final String? completedAt;
  final String? completedBy;

  const WarehouseNote({
    this.id,
    this.title,
    required this.content,
    this.createdByUserId,
    this.createdByUser,
    required this.createdAt,
    this.updatedAt,
    this.isCompleted = false,
    this.completedAt,
    this.completedBy,
  });

  /// Solo el usuario que creó la nota puede editarla o eliminarla.
  bool canEditBy({int? userId, String? userLabel}) {
    if (createdByUserId != null) {
      return userId != null && userId == createdByUserId;
    }
    if (createdByUser == null || createdByUser!.trim().isEmpty) {
      return false;
    }
    if (userLabel == null || userLabel.trim().isEmpty) {
      return false;
    }
    return createdByUser!.trim().toLowerCase() == userLabel.trim().toLowerCase();
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'title': title,
        'content': content,
        'created_by_user_id': createdByUserId,
        'created_by_user': createdByUser,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'is_completed': isCompleted ? 1 : 0,
        'completed_at': completedAt,
        'completed_by': completedBy,
      };

  factory WarehouseNote.fromMap(Map<String, Object?> map) => WarehouseNote(
        id: map['id'] as int?,
        title: map['title'] as String?,
        content: map['content'] as String,
        createdByUserId: (map['created_by_user_id'] as num?)?.toInt(),
        createdByUser: map['created_by_user'] as String?,
        createdAt: map['created_at'] as String,
        updatedAt: map['updated_at'] as String?,
        isCompleted: ((map['is_completed'] as num?)?.toInt() ?? 0) == 1,
        completedAt: map['completed_at'] as String?,
        completedBy: map['completed_by'] as String?,
      );
}

/// Registro histórico de cada edición o eliminación realizada sobre un ingreso
/// o salida para notificación y control del Jefe de Almacén.
class MovementEditLog {
  final int? id;
  final int movementId;
  final int productId;
  final String productName;
  final String movementType; // 'ingreso' | 'salida'
  final String actionType; // 'editado' | 'eliminado'
  final String editedByUser;
  final String editedAt;
  final String changesSummary;
  final bool seenByManager;

  const MovementEditLog({
    this.id,
    required this.movementId,
    required this.productId,
    required this.productName,
    required this.movementType,
    this.actionType = 'editado',
    required this.editedByUser,
    required this.editedAt,
    required this.changesSummary,
    this.seenByManager = false,
  });

  bool get isDeletion => actionType == 'eliminado';

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'movement_id': movementId,
        'product_id': productId,
        'product_name': productName,
        'movement_type': movementType,
        'action_type': actionType,
        'edited_by_user': editedByUser,
        'edited_at': editedAt,
        'changes_summary': changesSummary,
        'seen_by_manager': seenByManager ? 1 : 0,
      };

  factory MovementEditLog.fromMap(Map<String, Object?> map) => MovementEditLog(
        id: map['id'] as int?,
        movementId: (map['movement_id'] as num).toInt(),
        productId: (map['product_id'] as num).toInt(),
        productName: (map['product_name'] as String?) ?? '',
        movementType: (map['movement_type'] as String?) ?? 'salida',
        actionType: (map['action_type'] as String?) ?? 'editado',
        editedByUser: (map['edited_by_user'] as String?) ?? 'Usuario',
        editedAt: map['edited_at'] as String,
        changesSummary: (map['changes_summary'] as String?) ?? '',
        seenByManager: ((map['seen_by_manager'] as num?)?.toInt() ?? 0) == 1,
      );
}

class ProductFlowStat {
  final int productId;
  final String productName;
  final String category;
  final String presentation;
  final double unitWeightInBase;
  final String baseUnit;
  final double totalBaseQty;
  final int movementsCount;

  const ProductFlowStat({
    required this.productId,
    required this.productName,
    required this.category,
    required this.presentation,
    required this.unitWeightInBase,
    required this.baseUnit,
    required this.totalBaseQty,
    required this.movementsCount,
  });
}

class GroupFlowStat {
  final String label;
  final double totalKg;
  final double totalLiters;
  final int movementsCount;

  const GroupFlowStat({
    required this.label,
    required this.totalKg,
    required this.totalLiters,
    required this.movementsCount,
  });
}

class PeriodStats {
  final int entriesCount;
  final int exitsCount;
  final double totalEntriesKg;
  final double totalEntriesLiters;
  final double totalExitsKg;
  final double totalExitsLiters;
  final int distinctProductsEntered;
  final int distinctProductsExited;
  final int editsCount;
  final List<ProductFlowStat> topExitedProducts;
  final List<ProductFlowStat> topEnteredProducts;
  final List<GroupFlowStat> exitsByLocation;
  final List<GroupFlowStat> exitsByCrop;

  const PeriodStats({
    required this.entriesCount,
    required this.exitsCount,
    required this.totalEntriesKg,
    required this.totalEntriesLiters,
    required this.totalExitsKg,
    required this.totalExitsLiters,
    required this.distinctProductsEntered,
    required this.distinctProductsExited,
    required this.editsCount,
    required this.topExitedProducts,
    required this.topEnteredProducts,
    required this.exitsByLocation,
    required this.exitsByCrop,
  });
}

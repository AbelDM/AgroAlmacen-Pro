import 'dart:convert';

import '../services/unit_converter.dart';
import '../theme/app_theme.dart';

class Product {
  final int? id;
  final String name;
  final String category; // 'Fertilizante' | 'Agroquímico'
  final String presentation; // 'Saco' | 'Bolsa' | 'Caja' | 'Bidón'
  final double unitWeight; // Valor en presentationUnit (ej: 50, 25, 12.5, 20)
  final String presentationUnit; // 'kg' | 'g' | 'L'
  final String baseUnit; // 'kg' | 'L'
  final String? photoPath; // Foto principal / portada
  final List<String> extraPhotoPaths; // Fotos adicionales (otros diseños/proveedores)
  final double minStock; // Umbral opcional en baseUnit
  final double currentStock; // Saldo físico actual en baseUnit
  final bool initialStockSet; // Si el Jefe ya registró el stock inicial (única vez)
  final double? initialStockQty; // Peso/volumen total inicial en baseUnit
  final String? initialStockAt; // Fecha/hora de carga inicial
  final String? initialStockBy; // Usuario que registró el stock inicial
  final double activeDebtQty; // Campo calculado (JOIN/agregado, no columna física)
  final String createdAt;
  final String updatedAt;

  const Product({
    this.id,
    required this.name,
    required this.category,
    required this.presentation,
    required this.unitWeight,
    required this.presentationUnit,
    required this.baseUnit,
    this.photoPath,
    this.extraPhotoPaths = const [],
    this.minStock = 0,
    this.currentStock = 0,
    this.initialStockSet = false,
    this.initialStockQty,
    this.initialStockAt,
    this.initialStockBy,
    this.activeDebtQty = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Todas las fotos registradas del producto (principal + presentaciones adicionales).
  List<String> get allPhotoPaths {
    final result = <String>[];
    if (photoPath != null && photoPath!.trim().isNotEmpty) {
      result.add(photoPath!.trim());
    }
    for (final p in extraPhotoPaths) {
      final clean = p.trim();
      if (clean.isNotEmpty && !result.contains(clean)) {
        result.add(clean);
      }
    }
    return result;
  }

  int get photosCount => allPhotoPaths.length;

  /// Peso o volumen de 1 presentación expresado en `baseUnit` (`kg` o `L`).
  double get unitWeightInBase =>
      UnitConverter.presentationToBaseWeight(unitWeight, presentationUnit);

  /// Equivalente aproximado del saldo actual en presentaciones (sacos, bolsas, bidones).
  double get equivalentPackages => UnitConverter.baseToPackages(
        baseQuantity: currentStock,
        unitWeightInBase: unitWeightInBase,
      );

  /// Número entero de envases completos (sacos/bolsas/cajas/bidones) disponibles.
  int get fullPackagesCount {
    if (unitWeightInBase <= 0 || currentStock <= 1e-6) return 0;
    return (currentStock + 1e-7) ~/ unitWeightInBase;
  }

  /// Sobrante exacto en `baseUnit` que no completa un envase entero.
  double get remainderBaseQty {
    if (unitWeightInBase <= 0 || currentStock <= 1e-6) return 0.0;
    final rem = currentStock - (fullPackagesCount * unitWeightInBase);
    return rem < 1e-4 ? 0.0 : UnitConverter.roundQty(rem);
  }

  /// Texto legible de envases completos + sobrante exacto (ej. "3 sacos + 25 kg").
  String get stockBreakdownLabel => Formatters.packagesBreakdown(
        totalBaseQty: currentStock,
        unitWeightInBase: unitWeightInBase,
        presentation: presentation,
        baseUnit: baseUnit,
      );

  /// Descripción compacta de presentación: ej. "Saco de 50 kg" o "Bidón de 20 L".
  String get presentationSummary {
    final w = (unitWeight - unitWeight.roundToDouble()).abs() < 1e-6
        ? unitWeight.round().toString()
        : unitWeight.toString();
    return '$presentation de $w $presentationUnit';
  }

  /// Indica si el producto tiene stock bajo (o agotado si tiene umbral definido).
  bool get isLowStock => minStock > 0 && currentStock <= minStock;

  bool get hasDebt => activeDebtQty > 1e-6;

  Product copyWith({
    int? id,
    String? name,
    String? category,
    String? presentation,
    double? unitWeight,
    String? presentationUnit,
    String? baseUnit,
    String? photoPath,
    bool clearPhoto = false,
    List<String>? extraPhotoPaths,
    double? minStock,
    double? currentStock,
    bool? initialStockSet,
    double? initialStockQty,
    String? initialStockAt,
    String? initialStockBy,
    double? activeDebtQty,
    String? createdAt,
    String? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      presentation: presentation ?? this.presentation,
      unitWeight: unitWeight ?? this.unitWeight,
      presentationUnit: presentationUnit ?? this.presentationUnit,
      baseUnit: baseUnit ?? this.baseUnit,
      photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
      extraPhotoPaths: extraPhotoPaths ?? this.extraPhotoPaths,
      minStock: minStock ?? this.minStock,
      currentStock: currentStock ?? this.currentStock,
      initialStockSet: initialStockSet ?? this.initialStockSet,
      initialStockQty: initialStockQty ?? this.initialStockQty,
      initialStockAt: initialStockAt ?? this.initialStockAt,
      initialStockBy: initialStockBy ?? this.initialStockBy,
      activeDebtQty: activeDebtQty ?? this.activeDebtQty,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static List<String> decodeExtraPhotos(Object? raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return const [];
    try {
      final decoded = jsonDecode(str);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Map<String, Object?> toMap() {
    final cleanedExtras = extraPhotoPaths
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != photoPath?.trim())
        .toList();
    return {
      if (id != null) 'id': id,
      'name': name,
      'category': category,
      'presentation': presentation,
      'unit_weight': unitWeight,
      'presentation_unit': presentationUnit,
      'base_unit': baseUnit,
      'photo_path': photoPath,
      'extra_photo_paths': cleanedExtras.isEmpty ? null : jsonEncode(cleanedExtras),
      'min_stock': minStock,
      'current_stock': UnitConverter.roundQty(currentStock),
      'initial_stock_set': initialStockSet ? 1 : 0,
      'initial_stock_qty': initialStockQty,
      'initial_stock_at': initialStockAt,
      'initial_stock_by': initialStockBy,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory Product.fromMap(Map<String, Object?> map) {
    return Product(
      id: map['id'] as int?,
      name: map['name'] as String,
      category: map['category'] as String,
      presentation: map['presentation'] as String,
      unitWeight: (map['unit_weight'] as num).toDouble(),
      presentationUnit: map['presentation_unit'] as String,
      baseUnit: map['base_unit'] as String,
      photoPath: map['photo_path'] as String?,
      extraPhotoPaths: decodeExtraPhotos(map['extra_photo_paths']),
      minStock: ((map['min_stock'] as num?) ?? 0).toDouble(),
      currentStock: ((map['current_stock'] as num?) ?? 0).toDouble(),
      initialStockSet: ((map['initial_stock_set'] as num?) ?? 0).toInt() == 1,
      initialStockQty: (map['initial_stock_qty'] as num?)?.toDouble(),
      initialStockAt: map['initial_stock_at'] as String?,
      initialStockBy: map['initial_stock_by'] as String?,
      activeDebtQty: ((map['active_debt_qty'] as num?) ?? 0).toDouble(),
      createdAt: map['created_at'] as String,
      updatedAt: map['updated_at'] as String,
    );
  }
}

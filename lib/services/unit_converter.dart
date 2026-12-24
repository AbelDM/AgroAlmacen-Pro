/// Utilidad de conversión de unidades para el Kardex agrícola.
///
/// Reglas de negocio:
/// - Productos sólidos usan unidad base `kg` (aceptan salidas en `kg` o `g`).
/// - Productos líquidos usan unidad base `L` (aceptan salidas en `L` o `mL`).
/// - Ingresos se registran en cantidad de presentaciones (sacos, bolsas, cajas, bidones)
///   y se multiplican por el peso/volumen unitario del producto.
class UnitConverter {
  static const List<String> categories = ['Fertilizante', 'Agroquímico'];
  static const List<String> presentations = ['Saco', 'Bolsa', 'Caja', 'Bidón'];
  static const List<String> presentationUnits = ['kg', 'g', 'L'];

  /// Determina la unidad base normalizada (`kg` o `L`) a partir de la unidad de presentación.
  static String baseUnitFor(String presentationUnit) {
    final u = presentationUnit.trim().toLowerCase();
    if (u == 'l' || u == 'lt' || u == 'litros' || u == 'ml') {
      return 'L';
    }
    return 'kg';
  }

  /// Convierte el peso/volumen de una presentación a la unidad base (`kg` o `L`).
  static double presentationToBaseWeight(double unitWeight, String presentationUnit) {
    final u = presentationUnit.trim().toLowerCase();
    if (u == 'g' || u == 'gr' || u == 'gramos') {
      return roundQty(unitWeight / 1000.0);
    }
    if (u == 'ml') {
      return roundQty(unitWeight / 1000.0);
    }
    return roundQty(unitWeight);
  }

  /// Unidades de salida permitidas según la unidad base del producto.
  static List<String> allowedExitUnits(String baseUnit) {
    if (baseUnit == 'L') {
      return const ['L', 'mL'];
    }
    return const ['kg', 'g'];
  }

  /// Unidades de salida incluyendo la presentación entera del producto (ej. Saco, Bolsa, Bidón, Caja).
  static List<String> allowedExitUnitsWithPresentation(
    String baseUnit,
    String presentation,
  ) {
    return [presentation, ...allowedExitUnits(baseUnit)];
  }

  /// Indica si la unidad seleccionada corresponde a una presentación entera (Saco, Bolsa, Caja, Bidón).
  static bool isPresentationUnit(String unit) {
    final u = unit.trim().toLowerCase();
    return u == 'saco' ||
        u == 'sacos' ||
        u == 'bolsa' ||
        u == 'bolsas' ||
        u == 'caja' ||
        u == 'cajas' ||
        u == 'bidón' ||
        u == 'bidon' ||
        u == 'bidones';
  }

  /// Convierte una cantidad ingresada en una salida (`kg`, `g`, `L`, `mL`, o presentación entera)
  /// a la unidad base del producto (`kg` o `L`).
  static double toBaseUnit({
    required double inputQuantity,
    required String inputUnit,
    required String productBaseUnit,
    double? unitWeightInBase,
  }) {
    if (isPresentationUnit(inputUnit)) {
      if (unitWeightInBase == null || unitWeightInBase <= 0) {
        throw ArgumentError(
          'Se requiere el peso/volumen unitario del producto para convertir "$inputUnit".',
        );
      }
      return packagesToBase(
        packageCount: inputQuantity,
        unitWeightInBase: unitWeightInBase,
      );
    }

    final u = inputUnit.trim().toLowerCase();
    if (productBaseUnit == 'kg') {
      if (u == 'g' || u == 'gr' || u == 'gramos') {
        return roundQty(inputQuantity / 1000.0);
      }
      if (u == 'kg' || u == 'kilos') {
        return roundQty(inputQuantity);
      }
      throw ArgumentError(
        'Unidad "$inputUnit" incompatible con producto en kg.',
      );
    } else if (productBaseUnit == 'L') {
      if (u == 'ml') {
        return roundQty(inputQuantity / 1000.0);
      }
      if (u == 'l' || u == 'lt' || u == 'litros') {
        return roundQty(inputQuantity);
      }
      throw ArgumentError(
        'Unidad "$inputUnit" incompatible con producto en L.',
      );
    }
    return roundQty(inputQuantity);
  }

  /// Calcula el total en unidad base de un ingreso dado el número de presentaciones.
  static double packagesToBase({
    required double packageCount,
    required double unitWeightInBase,
  }) {
    return roundQty(packageCount * unitWeightInBase);
  }

  /// Calcula el equivalente aproximado en presentaciones a partir del saldo en unidad base.
  static double baseToPackages({
    required double baseQuantity,
    required double unitWeightInBase,
  }) {
    if (unitWeightInBase <= 0) return 0;
    return (baseQuantity / unitWeightInBase);
  }

  /// Redondea a 4 decimales para evitar deriva de punto flotante (ej. 0.1 + 0.2).
  static double roundQty(double value) {
    final rounded = (value * 10000).roundToDouble() / 10000.0;
    return rounded.abs() < 1e-9 ? 0.0 : rounded;
  }

  /// Calcula el desglose de pesaje previo al despacho para un producto dado:
  /// - cuántas presentaciones cerradas (sacos/bidones/bolsas) entregar,
  /// - cuánto peso/volumen suelto pesar en balanza (en base y en subunidad g/mL),
  /// - peso bruto en balanza si hay tara del recipiente,
  /// - verificación contra stock actual y posible faltante.
  static WeightBreakdown calculateWeighing({
    required double targetBaseQty,
    required double unitWeightInBase,
    required double currentStockBase,
    double tareBaseQty = 0.0,
  }) {
    final safeTarget = targetBaseQty < 0 ? 0.0 : roundQty(targetBaseQty);
    final safeTare = tareBaseQty < 0 ? 0.0 : roundQty(tareBaseQty);
    final safeStock = currentStockBase < 0 ? 0.0 : roundQty(currentStockBase);

    int fullPackages = 0;
    double looseBaseQty = safeTarget;
    double equivalentPackages = 0.0;

    if (unitWeightInBase > 0 && safeTarget > 0) {
      equivalentPackages = roundQty(safeTarget / unitWeightInBase);
      fullPackages = ((safeTarget + 1e-9) / unitWeightInBase).floor();
      looseBaseQty = roundQty(safeTarget - (fullPackages * unitWeightInBase));
      if (looseBaseQty < 1e-6) looseBaseQty = 0.0;
    }

    final fullPackagesBaseQty = roundQty(fullPackages * unitWeightInBase);
    final looseGrossWithTare =
        looseBaseQty > 0 ? roundQty(looseBaseQty + safeTare) : 0.0;
    final totalGrossWithTare =
        safeTarget > 0 ? roundQty(safeTarget + safeTare) : 0.0;
    final isShortage = safeTarget > safeStock + 1e-6;
    final shortageBaseQty = isShortage ? roundQty(safeTarget - safeStock) : 0.0;
    final remainingStockAfter =
        isShortage ? 0.0 : roundQty(safeStock - safeTarget);

    return WeightBreakdown(
      targetBaseQty: safeTarget,
      fullPackages: fullPackages,
      fullPackagesBaseQty: fullPackagesBaseQty,
      looseBaseQty: looseBaseQty,
      looseSubUnitQty: roundQty(looseBaseQty * 1000.0),
      tareBaseQty: safeTare,
      looseGrossWithTare: looseGrossWithTare,
      totalGrossWithTare: totalGrossWithTare,
      equivalentPackages: equivalentPackages,
      isShortage: isShortage,
      shortageBaseQty: shortageBaseQty,
      remainingStockAfter: remainingStockAfter,
    );
  }
}

class WeightBreakdown {
  final double targetBaseQty;
  final int fullPackages;
  final double fullPackagesBaseQty;
  final double looseBaseQty;
  final double looseSubUnitQty; // g para kg, mL para L
  final double tareBaseQty;
  final double looseGrossWithTare;
  final double totalGrossWithTare;
  final double equivalentPackages;
  final bool isShortage;
  final double shortageBaseQty;
  final double remainingStockAfter;

  const WeightBreakdown({
    required this.targetBaseQty,
    required this.fullPackages,
    required this.fullPackagesBaseQty,
    required this.looseBaseQty,
    required this.looseSubUnitQty,
    required this.tareBaseQty,
    required this.looseGrossWithTare,
    required this.totalGrossWithTare,
    required this.equivalentPackages,
    required this.isShortage,
    required this.shortageBaseQty,
    required this.remainingStockAfter,
  });
}

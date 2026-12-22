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

  /// Convierte una cantidad ingresada en una salida (`kg`, `g`, `L`, `mL`)
  /// a la unidad base del producto (`kg` o `L`).
  static double toBaseUnit({
    required double inputQuantity,
    required String inputUnit,
    required String productBaseUnit,
  }) {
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
}

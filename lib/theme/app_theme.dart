import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

class AppColors {
  static const Color primary = Color(0xFF1B5E20); // Verde esmeralda oscuro
  static const Color primaryLight = Color(0xFF2E7D32);
  static const Color primaryContainer = Color(0xFFE8F5E9);
  static const Color secondary = Color(0xFF388E3C);
  static const Color surface = Color(0xFFF6F9F6);
  static const Color cardBg = Colors.white;

  // Estados y alertas
  static const Color warning = Color(0xFFD97706); // Ámbar alertas
  static const Color warningContainer = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFC62828); // Rojo deudas / stock crítico
  static const Color dangerContainer = Color(0xFFFFEBEE);
  static const Color info = Color(0xFF1565C0);
  static const Color infoContainer = Color(0xFFE3F2FD);

  static const Color textPrimary = Color(0xFF1A241B);
  static const Color textSecondary = Color(0xFF5A6B5C);
  static const Color border = Color(0xFFDCE5DD);
}

class AppTheme {
  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      primaryContainer: AppColors.primaryContainer,
      onPrimaryContainer: AppColors.primary,
      secondary: AppColors.secondary,
      error: AppColors.danger,
      surface: AppColors.surface,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.surface,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.danger),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          side: const BorderSide(color: AppColors.primary),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.primaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            );
          }
          return const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppColors.primary, size: 24);
          }
          return const IconThemeData(color: AppColors.textSecondary, size: 22);
        }),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
    );
  }
}

class Formatters {
  static String number(double value, {int maxDecimals = 3}) {
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    String s = value.toStringAsFixed(maxDecimals);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static String qtyWithUnit(double value, String unit) {
    return '${number(value)} $unit';
  }

  static String packages(double count, String presentation) {
    final formatted = number(count, maxDecimals: 2);
    final plural = _pluralizePresentation(presentation, count);
    return '$formatted $plural';
  }

  /// Calcula y formatea los envases completos + sobrante exacto en unidad base.
  /// Ej: 175 kg en sacos de 50 kg -> "3 sacos + 25 kg"
  /// Ej: 150 kg en sacos de 50 kg -> "3 sacos exactos"
  /// Ej: 12.5 kg en sacos de 50 kg -> "0 sacos + 12.5 kg"
  static String packagesBreakdown({
    required double totalBaseQty,
    required double unitWeightInBase,
    required String presentation,
    required String baseUnit,
  }) {
    if (unitWeightInBase <= 0 || totalBaseQty <= 1e-6) {
      return '0 ${_pluralizePresentation(presentation, 0)}';
    }
    final int full = (totalBaseQty + 1e-7) ~/ unitWeightInBase;
    final double rawRem = totalBaseQty - (full * unitWeightInBase);
    final double rem = rawRem < 1e-4 ? 0.0 : ((rawRem * 10000).roundToDouble() / 10000.0);
    final pkgText = '$full ${_pluralizePresentation(presentation, full.toDouble())}';
    if (rem <= 1e-6) {
      return '$pkgText exacto${full == 1 ? '' : 's'}';
    }
    return '$pkgText + ${qtyWithUnit(rem, baseUnit)}';
  }

  static String _pluralizePresentation(String presentation, double count) {
    final isOne = (count - 1.0).abs() < 1e-6;
    final lower = presentation.toLowerCase();
    if (isOne) return lower;
    if (lower == 'bidón' || lower == 'bidon') return 'bidones';
    if (lower.endsWith('s')) return lower;
    return '${lower}s';
  }

  static String dateIso(DateTime date) {
    return DateFormat('yyyy-MM-dd').format(date);
  }

  static String dateDisplay(String isoDate) {
    try {
      final dt = DateTime.parse(isoDate);
      return DateFormat('dd/MM/yyyy').format(dt);
    } catch (_) {
      return isoDate;
    }
  }

  static String dateTimeDisplay(String isoDateTime) {
    try {
      final dt = DateTime.parse(isoDateTime).toLocal();
      return DateFormat('dd/MM/yyyy HH:mm').format(dt);
    } catch (_) {
      return isoDateTime;
    }
  }

  /// Formato de fecha para nombres de archivos descargados en orden día-mes-año
  /// (ej. `30-12-2026_1147` o `30-12-2026_114725`).
  static String fileDateStamp(DateTime date, {bool includeSeconds = false}) {
    final pattern = includeSeconds ? 'dd-MM-yyyy_HHmmss' : 'dd-MM-yyyy_HHmm';
    return DateFormat(pattern).format(date);
  }

  /// Normaliza texto para búsquedas ignorando tildes/diacríticos y mayúsculas.
  /// Ej: "Ácido bórico" -> "acido borico", "Almácigo" -> "almacigo".
  static String normalizeSearch(String input) {
    final lower = input.trim().toLowerCase();
    if (lower.isEmpty) return '';
    final buf = StringBuffer();
    for (int i = 0; i < lower.length; i++) {
      final ch = lower[i];
      switch (ch) {
        case 'á':
        case 'à':
        case 'ä':
        case 'â':
        case 'ã':
          buf.write('a');
          break;
        case 'é':
        case 'è':
        case 'ë':
        case 'ê':
          buf.write('e');
          break;
        case 'í':
        case 'ì':
        case 'ï':
        case 'î':
          buf.write('i');
          break;
        case 'ó':
        case 'ò':
        case 'ö':
        case 'ô':
        case 'õ':
          buf.write('o');
          break;
        case 'ú':
        case 'ù':
        case 'ü':
        case 'û':
          buf.write('u');
          break;
        case 'ñ':
          buf.write('n');
          break;
        default:
          buf.write(ch);
      }
    }
    return buf.toString();
  }

  static bool matchesQuery(String source, String query) {
    final q = normalizeSearch(query);
    if (q.isEmpty) return true;
    return normalizeSearch(source).contains(q);
  }
}

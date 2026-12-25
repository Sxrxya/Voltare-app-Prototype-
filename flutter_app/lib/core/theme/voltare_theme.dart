import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

class VoltareColors {
  const VoltareColors._();

  static const Color maroon = Color(0xFF74182A);
  static const Color burgundy = Color(0xFF7D1128);
  static const Color maroonDark = Color(0xFF5A1120);
  static const Color maroonDeep = Color(0xFF540F1D);
  static const Color maroonHighlight = Color(0xFF881F33);
  static const Color maroonSoft = Color(0xFFF3E7E9);
  static const Color maroonHeroStart = Color(0xFFF4E4E7);
  static const Color maroonHeroEnd = Color(0xFFDFC5CE);

  static const Color cream = Color(0xFFF8F4F0);
  static const Color fieldFill = Color(0xFFFBF9F7);
  static const Color disabledFill = Color(0xFFF3EFEC);
  static const Color border = Color(0xFFE9E1DE);
  static const Color divider = Color(0xFFF0E8E5);

  static const Color ink = Color(0xFF1E181A);
  static const Color inkSecondary = Color(0xFF6D6063);
  static const Color inkMuted = Color(0xFF988A8D);

  static const Color success = Color(0xFF1E6B40);
  static const Color successBg = Color(0xFFE6F4EC);
  static const Color warning = Color(0xFF9A6300);
  static const Color warningBg = Color(0xFFFDF3DF);
  static const Color danger = Color(0xFFA61C2E);
  static const Color dangerBg = Color(0xFFFBE9EB);
  static const Color notifPinkDot = Color(0xFFFF6B7B);

  // VCI Evaluation Sheet tokens matching updated HTML prototype
  static const Color vciCardBg = Color(0xFFF9F5F1);
  static const Color vciCompositeBg = Color(0xFFF6F1EC);
  static const Color vciBorder = Color(0xFFEAE1DC);
  static const Color vciMutedText = Color(0xFF8E7F79);
  static const Color vciBarTrack = Color(0xFFECE5E0);
}

class VoltareTheme {
  const VoltareTheme._();

  @visibleForTesting
  static bool useSystemFontsForTest = false;

  static TextStyle brandSerif({
    double fontSize = 24,
    FontWeight fontWeight = FontWeight.w700,
    FontStyle fontStyle = FontStyle.normal,
    Color color = VoltareColors.maroon,
    double letterSpacing = 1.6,
  }) {
    if (useSystemFontsForTest) {
      return TextStyle(
        fontFamily: 'serif',
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontStyle: fontStyle,
        color: color,
        letterSpacing: letterSpacing,
      );
    }
    return GoogleFonts.cormorantGaramond(
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      color: color,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle bodySans({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color color = VoltareColors.ink,
    double? height,
    bool tabular = false,
  }) {
    if (useSystemFontsForTest) {
      return TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        height: height,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );
    }
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
  }

  static ThemeData buildTheme() {
    final baseText = useSystemFontsForTest
        ? ThemeData.light().textTheme
        : GoogleFonts.plusJakartaSansTextTheme();
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: VoltareColors.cream,
      colorScheme: const ColorScheme.light(
        primary: VoltareColors.maroon,
        onPrimary: Colors.white,
        secondary: VoltareColors.maroonDark,
        onSecondary: Colors.white,
        surface: Colors.white,
        onSurface: VoltareColors.ink,
        error: VoltareColors.danger,
        onError: Colors.white,
        outline: VoltareColors.border,
      ),
      textTheme: baseText.apply(
        bodyColor: VoltareColors.ink,
        displayColor: VoltareColors.ink,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: VoltareColors.maroon,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: bodySans(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: VoltareColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VoltareColors.fieldFill,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: bodySans(
          fontSize: 13,
          color: VoltareColors.inkMuted,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: VoltareColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: VoltareColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: VoltareColors.maroon, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: VoltareColors.maroon,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(44, 46),
          shape: const StadiumBorder(),
          textStyle: bodySans(
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: VoltareColors.maroon,
          side: const BorderSide(color: VoltareColors.border),
          minimumSize: const Size(44, 44),
          shape: const StadiumBorder(),
          textStyle: bodySans(
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: VoltareColors.divider,
        thickness: 1,
        space: 1,
      ),
    );
  }
}

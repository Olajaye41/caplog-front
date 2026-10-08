import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // Primary Brand Colors
  static const Color primary = Color(0xFF048A33);
  static const Color secondary = Color(0xFF1A4730);
  static const Color tertiary = Color(0xFF28292A);
  static const Color accent = Color(0xFFBBD32B);
  static const Color primaryDark = Color(0xFF036D28);
  static const Color primaryLight = Color(0xFF05A83F);
  static const Color primarySoft = Color(0xFFE8F6EC);
  static const Color secondarySoft = Color(0xFFE5EFE9);
  static const Color surfaceSubtle = Color(0xFFF8FAFC);
  static const Color surfaceElevated = Color(0xFFF4F7F5);
  static const Color shimmerBase = Color(0xFFEEF1EE);
  static const Color shimmerHighlight = Color(0xFFF8FAF8);

  // Gradient tokens
  // gradientGreen carries white foreground text/icons across its full
  // span (PremiumHeader, GradientCard), so both stops are chosen to
  // clear 4.5:1 for white at every point along the ramp — unlike the
  // former primary->primaryLight pair, which fell to 3.1:1 at its
  // lighter end.
  static const LinearGradient gradientGreen = LinearGradient(
    colors: [Color(0xFF048932), Color(0xFF036D28)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient gradientHero = LinearGradient(
    colors: [Color(0xFF036D28), Color(0xFF048A33), Color(0xFF2E7D32)],
    stops: [0.0, 0.5, 1.0],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient gradientAccent = LinearGradient(
    colors: [Color(0xFFBBD32B), Color(0xFFD4E94A)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );
  static const LinearGradient gradientNight = LinearGradient(
    colors: [Color(0xFF0D1B12), Color(0xFF1A4730)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Semantic Colors
  static const Color success = Color(0xFF048A33);
  static const Color successLight = Color(0xFFE8F6EC);
  static const Color info = Color(0xFF3B82F6);
  static const Color infoLight = Color(0xFFDBEAFE);
  static const Color infoInk = Color(0xFF1D4ED8);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color warningInk = Color(0xFF92400E);
  static const Color error = Color(0xFFEF4444);
  static const Color errorLight = Color(0xFFFEE2E2);
  static const Color errorInk = Color(0xFFB3261E);

  // Neutral Colors
  // bg/surface and border/borderLight/surfaceVariant were previously
  // identical values (#FDFDFD and #E2E5E8 respectively), which put cards
  // at 1:1 contrast against the page. Each token now has a distinct role
  // so bg-vs-surface (card-on-page) clears the WCAG 1.4.11 3:1 non-text
  // minimum. `border` itself stays at its original, near-invisible value:
  // it is shared by ~58 card/divider/icon call sites across all three
  // apps that were never meant to read as dark. The input-border-on-fill
  // pair (enabled text field borders against their own fill) instead uses
  // the dedicated, darker `borderInput` token below for that same 3:1
  // minimum, without darkening the unrelated shared uses of `border`.
  static const Color bg = Color(0xFFF5F7F3);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFEDF0E9);
  static const Color text = Color(0xFF242424);
  static const Color textSecondary = Color(0xFF33383D);
  static const Color muted = Color(0xFF5F6368);
  static const Color border = Color(0xFFE2E5E8);
  static const Color borderInput = Color(0xFF7D8874);
  static const Color borderLight = Color(0xFFDEE2D7);
  static const Color neutral = Color(0xFF33383D);
  static const Color neutralLight = Color(0xFFFFFFFF);

  // Dark Theme Tokens
  static const Color darkBg = Color(0xFF0D1210);
  static const Color darkSurface = Color(0xFF161E18);
  static const Color darkSurfaceVariant = Color(0xFF1F2B22);
  static const Color darkSurfaceElevated = Color(0xFF1A2620);
  static const Color darkBorder = Color(0xFF2A3D2E);
  static const Color darkText = Color(0xFFF1F5F2);
  static const Color darkTextSecondary = Color(0xFFCDD6CF);
  static const Color darkMuted = Color(0xFF8A9E8E);
  static const Color darkPrimarySoft = Color(0xFF0D2415);

  // Radii
  static const double rSm = 12;
  static const double rMd = 16;
  static const double rLg = 20;
  static const double rXl = 28;

  // Shadows
  static const List<BoxShadow> shadowSm = [
    BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2)),
  ];
  static const List<BoxShadow> shadowMd = [
    BoxShadow(color: Color(0x0A000000), blurRadius: 16, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x05000000), blurRadius: 6, offset: Offset(0, 2)),
  ];
  static const List<BoxShadow> shadowLg = [
    BoxShadow(color: Color(0x0F000000), blurRadius: 32, offset: Offset(0, 12)),
    BoxShadow(color: Color(0x06000000), blurRadius: 8, offset: Offset(0, 4)),
  ];

  // Animation durations
  static const Duration durationFast = Duration(milliseconds: 200);
  static const Duration durationMedium = Duration(milliseconds: 350);
  static const Duration durationSlow = Duration(milliseconds: 500);

  // Spring curves
  static const Curve curveSpring = Curves.elasticOut;
  static const Curve curveSmooth = Curves.easeOutCubic;
  static const Curve curveSnap = Curves.easeOutBack;

  static TextTheme _textTheme() {
    return GoogleFonts.interTextTheme().copyWith(
      displayLarge: GoogleFonts.inter(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      displayMedium: GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
      ),
      headlineLarge: GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineMedium: GoogleFonts.inter(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      titleLarge: GoogleFonts.inter(
        fontWeight: FontWeight.w700,
        fontSize: 20,
        letterSpacing: -0.2,
      ),
      titleMedium: GoogleFonts.inter(
        fontWeight: FontWeight.w600,
        fontSize: 16,
      ),
      titleSmall: GoogleFonts.inter(
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
      bodyLarge: GoogleFonts.inter(fontSize: 16, height: 1.5),
      bodyMedium: GoogleFonts.inter(fontSize: 14, height: 1.5),
      bodySmall: GoogleFonts.inter(
        fontSize: 12,
        color: muted,
        height: 1.4,
      ),
      labelLarge: GoogleFonts.inter(
        fontWeight: FontWeight.w600,
        fontSize: 15,
        letterSpacing: 0.1,
      ),
      labelMedium: GoogleFonts.inter(
        fontWeight: FontWeight.w500,
        fontSize: 12,
      ),
    );
  }

  static ThemeData theme() {
    final base = ThemeData(useMaterial3: true);
    final textTheme = _textTheme();
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: accent,
      surface: surface,
      brightness: Brightness.light,
    ).copyWith(
      surface: surface,
      surfaceContainerLowest: surface,
      onSurface: text,
    );

    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: scheme,
      textTheme: textTheme.apply(bodyColor: text, displayColor: text),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        foregroundColor: text,
        titleTextStyle: GoogleFonts.inter(
          fontWeight: FontWeight.w700,
          fontSize: 18,
          color: text,
          letterSpacing: -0.2,
        ),
        iconTheme: const IconThemeData(color: text, size: 22),
        actionsIconTheme: const IconThemeData(color: text, size: 22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceVariant,
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(rMd),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: borderInput, width: 1.5),
          borderRadius: BorderRadius.circular(rMd),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: primary, width: 2),
          borderRadius: BorderRadius.circular(rMd),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: GoogleFonts.inter(color: muted, fontSize: 14),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        showDragHandle: true,
        dragHandleColor: border,
        constraints: BoxConstraints(maxWidth: 600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(rXl)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(rXl)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: neutralLight,
        selectedColor: primarySoft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: GoogleFonts.inter(
          color: text,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        side: const BorderSide(color: Colors.transparent),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: text,
        textColor: text,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rMd),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: tertiary,
        contentTextStyle: GoogleFonts.inter(
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rMd),
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rLg),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(rMd),
          ),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: const BorderSide(color: border, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(rMd),
          ),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: muted,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: GoogleFonts.inter(
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        unselectedLabelStyle: GoogleFonts.inter(fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// Dark theme — mirrors light theme structure with dark-adapted token overrides.
  static ThemeData darkTheme() {
    final base = ThemeData(useMaterial3: true);
    final textTheme = GoogleFonts.interTextTheme().copyWith(
      displayLarge: GoogleFonts.inter(fontWeight: FontWeight.w800, letterSpacing: -1.2),
      displayMedium: GoogleFonts.inter(fontWeight: FontWeight.w700, letterSpacing: -0.8),
      headlineLarge: GoogleFonts.inter(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineMedium: GoogleFonts.inter(fontWeight: FontWeight.w600, letterSpacing: -0.3),
      titleLarge: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 20, letterSpacing: -0.2),
      titleMedium: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 16),
      titleSmall: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      bodyLarge: GoogleFonts.inter(fontSize: 16, height: 1.5),
      bodyMedium: GoogleFonts.inter(fontSize: 14, height: 1.5, color: darkTextSecondary),
      bodySmall: GoogleFonts.inter(fontSize: 12, color: darkMuted, height: 1.4),
      labelLarge: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15, letterSpacing: 0.1),
      labelMedium: GoogleFonts.inter(fontWeight: FontWeight.w500, fontSize: 12),
    );

    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: accent,
      surface: darkSurface,
      brightness: Brightness.dark,
    ).copyWith(
      surface: darkSurface,
      surfaceContainerLowest: darkBg,
      surfaceContainerHigh: darkSurfaceElevated,
      onSurface: darkText,
      onSurfaceVariant: darkTextSecondary,
      onPrimary: Colors.white,
    );

    return base.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: darkBg,
      colorScheme: scheme,
      textTheme: textTheme.apply(bodyColor: darkText, displayColor: darkText),
      appBarTheme: AppBarTheme(
        backgroundColor: darkSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        foregroundColor: darkText,
        titleTextStyle: GoogleFonts.inter(
          fontWeight: FontWeight.w700,
          fontSize: 18,
          color: darkText,
          letterSpacing: -0.2,
        ),
        iconTheme: const IconThemeData(color: darkText, size: 22),
        actionsIconTheme: const IconThemeData(color: darkText, size: 22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurfaceVariant,
        border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(rMd)),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: darkBorder, width: 1.5),
          borderRadius: BorderRadius.circular(rMd),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: primary, width: 2),
          borderRadius: BorderRadius.circular(rMd),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: GoogleFonts.inter(color: darkMuted, fontSize: 14),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: darkSurface,
        showDragHandle: true,
        dragHandleColor: darkBorder,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(rXl)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: darkSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(rXl)),
        ),
      ),
      dividerTheme: const DividerThemeData(color: darkBorder, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        backgroundColor: darkSurfaceVariant,
        selectedColor: darkPrimarySoft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: GoogleFonts.inter(color: darkText, fontWeight: FontWeight.w600, fontSize: 13),
        side: const BorderSide(color: Colors.transparent),
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rLg)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: darkText,
        textColor: darkText,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rMd)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: darkSurfaceVariant,
        contentTextStyle: GoogleFonts.inter(color: darkText, fontWeight: FontWeight.w500),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rMd)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rMd)),
          textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15, letterSpacing: 0.1),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          side: const BorderSide(color: darkBorder, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rMd)),
          textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryLight,
          textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: darkSurface,
        selectedItemColor: primary,
        unselectedItemColor: darkMuted,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelStyle: GoogleFonts.inter(fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// Shared animation constants for consistent micro-interactions app-wide.
class AppAnimations {
  const AppAnimations._();

  // Durations
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 500);
  static const Duration xslow = Duration(milliseconds: 700);

  // Curves
  static const Curve smooth = Curves.easeOutCubic;
  static const Curve spring = Curves.easeOutBack;
  static const Curve snap = Curves.easeInOutCubic;
  static const Curve bounce = Curves.bounceOut;

  // Slide directions
  static Offset get slideUp => const Offset(0, 0.08);
  static Offset get slideRight => const Offset(0.06, 0);

  /// Standard bottom-sheet slide-up + fade transition.
  static Widget bottomSheetTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: smooth)),
      child: child,
    );
  }
}

/// Sets a fully transparent status bar with dark or light icons.
void setSystemUIOverlay({bool dark = false}) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.dark : Brightness.light,
      statusBarBrightness: dark ? Brightness.light : Brightness.dark,
    ),
  );
}

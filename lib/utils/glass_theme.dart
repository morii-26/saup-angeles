import 'package:flutter/material.dart';

import '/enum/report_priority.dart';

/// Design tokens of the "Emergency Response Dashboard" glass design.
///
/// They are kept apart from [AppColors] on purpose: the dashboard chrome uses
/// the reference design's red (#C51D11), while the rest of the app (sign-in,
/// dialogs, tables) keeps [AppColors.brand]. Only the shell and the dashboard
/// home tab read these.
abstract final class GlassColors {
  // Brand / semantic (tailwind.config colors of the reference).
  static const Color themeRed = Color(0xFFC51D11);
  static const Color danger = Color(0xFFB42318);
  static const Color redTint = Color(0xFFFFBFBA); // lighterThemeColor
  static const Color lighterRed = Color(0xFFFFC8C8);
  static const Color lighterGreen = Color(0xFFCDFFC8);
  static const Color green = Color(0xFF0A7D00); // darkerGreen
  static const Color lighterBlue = Color(0xFFC8EEFF);
  static const Color lighterOrange = Color(0xFFFFD9C8); // lighterDeepOrange
  static const Color purple = Color(0xFFC869FF); // lighterPurple

  // Neutrals.
  static const Color page = Color(0xFFF2F2F2); // bgWhite
  static const Color pageDark = Color(0xFFE6E6E6); // bgWhiteDark
  static const Color cardBorder = Color(0xFFD6D2CF);
  static const Color textFull = Color(0xFF0D0D0D);
  static const Color textMuted = Color(0xFF4D4D4D);
  static const Color onDarkFull = Color(0xFFF2F2F2);
  static const Color onDarkMuted = Color(0xFFB3B3B3);

  // Navy surfaces (sidebar, header, dark cards).
  static const Color navy900 = Color(0xFF0A0F1D);
  static const Color navy800 = Color(0xFF0D1424);
  static const Color navyLine = Color(0xFF232A3B);

  // Glass fills: the alpha is what lets the page background show through.
  static const Color chromeFill = Color.fromRGBO(10, 16, 30, 0.92);
  static const Color darkCardFill = Color.fromRGBO(12, 20, 36, 0.80);
  static const Color lightCardFill = Color.fromRGBO(255, 255, 255, 0.65);
  static const Color lightCardFillStrong = Color.fromRGBO(255, 255, 255, 0.68);
  static const Color lightCardBorder = Color.fromRGBO(255, 255, 255, 0.70);
  static const Color darkCardBorder = Color.fromRGBO(255, 255, 255, 0.12);
}

/// Font families bundled in pubspec.yaml (assets/fonts). Plus Jakarta Sans is
/// the reference's body font, Chakra Petch its "mono" face for codes,
/// counters and small caps labels.
abstract final class GlassFonts {
  static const String sans = 'PlusJakartaSans';
  static const String mono = 'ChakraPetch';
}

/// The reference's type scale (Tailwind text-xs = 12 ... text-3xl = 30).
abstract final class GlassText {
  static const TextStyle _sans = TextStyle(fontFamily: GlassFonts.sans);
  static const TextStyle _mono = TextStyle(fontFamily: GlassFonts.mono);

  static TextStyle sans({
    double size = 12,
    FontWeight weight = FontWeight.w500,
    Color color = GlassColors.textFull,
    double? height,
    double? letterSpacing,
    FontStyle? style,
  }) =>
      _sans.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontStyle: style,
      );

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w600,
    Color color = GlassColors.textFull,
    double? height,
    double? letterSpacing,
  }) =>
      _mono.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );
}

/// Soft shadows used by the cards (Tailwind shadow-2xl / the inline shadows).
abstract final class GlassShadows {
  /// `0 10px 25px -5px rgba(0,0,0,.05)`: the KPI cards.
  static const List<BoxShadow> kpi = [
    BoxShadow(
      color: Color.fromRGBO(0, 0, 0, 0.05),
      blurRadius: 25,
      spreadRadius: -5,
      offset: Offset(0, 10),
    ),
  ];

  /// `0 10px 30px -5px rgba(0,0,0,.06)`: the light content cards.
  static const List<BoxShadow> light = [
    BoxShadow(
      color: Color.fromRGBO(0, 0, 0, 0.06),
      blurRadius: 30,
      spreadRadius: -5,
      offset: Offset(0, 10),
    ),
  ];

  /// Tailwind `shadow-2xl`: dark cards, sidebar and header.
  static const List<BoxShadow> dark = [
    BoxShadow(
      color: Color.fromRGBO(0, 0, 0, 0.25),
      blurRadius: 50,
      spreadRadius: -12,
      offset: Offset(0, 25),
    ),
  ];
}

/// Colours of one priority chip in the incidents table.
class GlassPriorityStyle {
  const GlassPriorityStyle({
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color border;
}

GlassPriorityStyle glassPriorityStyle(ReportPriorityEnum priority) {
  switch (priority) {
    case ReportPriorityEnum.critical:
      return const GlassPriorityStyle(
        label: 'Critical',
        foreground: GlassColors.danger,
        background: GlassColors.lighterRed,
        border: GlassColors.redTint,
      );
    case ReportPriorityEnum.high:
      return const GlassPriorityStyle(
        label: 'High',
        foreground: GlassColors.danger,
        background: GlassColors.lighterOrange,
        border: GlassColors.redTint,
      );
    case ReportPriorityEnum.medium:
      return const GlassPriorityStyle(
        label: 'Medium',
        foreground: GlassColors.textFull,
        background: GlassColors.lighterOrange,
        border: GlassColors.cardBorder,
      );
    case ReportPriorityEnum.low:
      return const GlassPriorityStyle(
        label: 'Low',
        foreground: GlassColors.textFull,
        background: GlassColors.lighterBlue,
        border: GlassColors.cardBorder,
      );
  }
}

/// Breakpoints on the width of the content area INSIDE the page padding (not
/// the window). The reference's two-column split (`xl:`) starts at a 1280px
/// window; minus the 256px sidebar and 2 x 32px padding that is 960px.
abstract final class GlassBreakpoints {
  static const double twoColumn = 940;

  /// From here the stacked side cards sit two per row.
  static const double sideCardsPair = 700;
}

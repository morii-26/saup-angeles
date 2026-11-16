import 'package:flutter/material.dart';

class AppColors {
  AppColors._(); // Prevent instantiation

  // Auth palette
  static const Color primary = Color(0xFF1A1A1A);
  static const Color background = Color(0xFFFAFAF8);

  // MEAS brand / dashboard
  static const Color brand = Color(0xFFE84E1B);
  static const Color dashBg = Color(0xFFF4F6F8);

  // Dashboard palette (Dispatcher + Super Admin). [dashboardBackground] is
  // the page behind every dashboard tab; [chrome] is the sidebar and the top
  // bar. [dashBg] above stays the light neutral used INSIDE cards, dialogs
  // and chips, so it is deliberately not changed.
  static const Color dashboardBackground = Color(0xFFDCD7C9);
  static const Color chrome = Color(0xFF3F4E4F);

  // Selected sidebar tab (white text and icon sit on top of it).
  static const Color navActive = Color(0xFF2C3639);

  // Text on [chrome]: white for titles, this soft grey-green for secondary
  // text (about 5.6:1 contrast on the slate).
  static const Color onChrome = Color(0xFFF2F2F2);
  static const Color onChromeMuted = Color(0xFFCBD2CF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color text1 = Color(0xFF111827);
  static const Color text2 = Color(0xFF6B7280);
  static const Color text3 = Color(0xFF9CA3AF);

  // Structure: slate / navy. Used for the sidebar and other primary chrome;
  // content areas stay light.
  static const Color navy = Color(0xFF0F172A);
  static const Color slate = Color(0xFF1E293B);
  static const Color slateLight = Color(0xFF334155);
  static const Color slateMuted = Color(0xFF94A3B8);

  // Subtle emergency accents. Used sparingly: badges, borders, active states.
  static const Color urgent = Color(0xFFE63946);
  static const Color urgentBg = Color(0xFFFDECEE);
  static const Color active = Color(0xFF2563EB);
  static const Color activeBg = Color(0xFFEAF1FE);

  // Tables
  static const Color tableHeaderBg = Color(0xFFF8FAFC);
  static const Color rowHover = Color(0xFFF1F5F9);
  static const Color rowStripe = Color(0xFFFAFBFC);

  // Semantic
  static const Color error = Color(0xFFB00020);
  static const Color success = Color(0xFF16A34A);
  static const Color successBg = Color(0xFFE8F6EE);
  static const Color warning = Color(0xFFD97706);
  static const Color warningBg = Color(0xFFFEF3E2);

  // Informational accent used in dashboard cards
  static const Color info = active;
  static const Color infoBg = activeBg;

  // Map / neutral tinted surface
  static const Color mapBg = Color(0xFFEEEFE8);

  // Incident priority
  static const Color priorityHigh = urgent;
  static const Color priorityMedium = warning;
  static const Color priorityLow = success;
  static const Color priorityCritical = Color(0xFF9F1239);

  // Priority background tints
  static const Color priorityHighBg = urgentBg;
  static const Color priorityMediumBg = warningBg;
  static const Color priorityLowBg = successBg;
  static const Color priorityCriticalBg = Color(0xFFFCE7EC);

  // Helpers
  static Color primaryWith(double opacity) => primary.withValues(alpha: opacity);
  static Color brandWith(double opacity) => brand.withValues(alpha: opacity);
}
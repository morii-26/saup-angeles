import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/utils/glass_theme.dart';

/// Marker that says "this subtree is the glass-styled Dispatcher Dashboard".
///
/// The glass design is rolled out to widgets that the Super Admin dashboard
/// also uses (tables, stat cards, pagination...). Those widgets ask
/// [isGlass]; only the Dispatcher shell installs this extension (see
/// [glassThemeData]), so without it they draw exactly what they always did.
@immutable
class GlassSurface extends ThemeExtension<GlassSurface> {
  const GlassSurface();

  @override
  GlassSurface copyWith() => this;

  @override
  GlassSurface lerp(GlassSurface? other, double t) => this;
}

/// True under the Dispatcher Dashboard's glass theme.
bool isGlass(BuildContext context) =>
    Theme.of(context).extension<GlassSurface>() != null;

/// The decoration of a white, bordered section card: frosted glass under the
/// glass theme, the original white card everywhere else.
///
/// Swap it in for
/// `BoxDecoration(color: Colors.white, borderRadius: ..., border: Border.all(color: AppColors.border))`.
/// [legacyColor] / [legacyBorder] keep the old look for the non-glass case when
/// a card used a different fill.
///
/// No backdrop blur on purpose: the page behind is a smooth gradient, so
/// blurring it changes nothing visible but costs a lot on long scrolling
/// pages. (The blurred [GlassCard] stays for the home tab's hero cards.)
BoxDecoration panelDecoration(
  BuildContext context, {
  double radius = 12,
  Color? legacyColor,
  Color? legacyBorder,
  Color? glassTint,
  Color? glassBorder,
}) {
  if (!isGlass(context)) {
    return BoxDecoration(
      color: legacyColor ?? Colors.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: legacyBorder ?? AppColors.border),
    );
  }

  return BoxDecoration(
    color: glassTint == null
        ? GlassColors.lightCardFillStrong
        : Color.alphaBlend(glassTint, GlassColors.lightCardFillStrong),
    // Glass cards are a little rounder than the old 12px ones.
    borderRadius: BorderRadius.circular(radius < 16 ? radius + 4 : radius),
    border: Border.all(color: glassBorder ?? GlassColors.lightCardBorder),
    boxShadow: GlassShadows.light,
  );
}

/// The whole design system as one [ThemeData]: wrapped around the Dispatcher
/// tabs, it restyles every plain Material button, text field, menu, chip,
/// segmented control, checkbox and so on that does not set its own style.
///
/// Dialogs opened from inside the tabs capture this theme from their caller,
/// so they pick it up too; the Super Admin dashboard never installs it.
ThemeData glassThemeData(ThemeData base) {
  const red = GlassColors.themeRed;
  const redDark = GlassColors.danger;

  final radius10 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );

  // No colour here: the button's foregroundColor paints its label.
  const label = TextStyle(
    fontFamily: GlassFonts.sans,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );

  // Filled (primary) buttons: emergency red, darker on hover, pressed in.
  final primary = ButtonStyle(
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shape: WidgetStatePropertyAll(radius10),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    textStyle: const WidgetStatePropertyAll(label),
    animationDuration: const Duration(milliseconds: 140),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return GlassColors.pageDark;
      if (states.contains(WidgetState.pressed)) return const Color(0xFF8E1A10);
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return redDark;
      }
      return red;
    }),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? GlassColors.textMuted.withValues(alpha: 0.6)
          : Colors.white,
    ),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );

  // Secondary buttons: frosted white with a hairline border.
  final outlined = ButtonStyle(
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shape: WidgetStatePropertyAll(radius10),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    ),
    textStyle: const WidgetStatePropertyAll(label),
    animationDuration: const Duration(milliseconds: 140),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return Colors.white.withValues(alpha: 0.35);
      }
      if (states.contains(WidgetState.pressed)) {
        return GlassColors.lighterRed.withValues(alpha: 0.55);
      }
      if (states.contains(WidgetState.hovered)) {
        return Colors.white.withValues(alpha: 0.95);
      }
      return Colors.white.withValues(alpha: 0.62);
    }),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? GlassColors.textMuted.withValues(alpha: 0.55)
          : GlassColors.textFull,
    ),
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return BorderSide(
          color: GlassColors.cardBorder.withValues(alpha: 0.5),
        );
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused) ||
          states.contains(WidgetState.pressed)) {
        return const BorderSide(color: GlassColors.redTint, width: 1.2);
      }
      return const BorderSide(color: GlassColors.cardBorder);
    }),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );

  // Text buttons: red label, faint red wash on hover.
  final text = ButtonStyle(
    shape: WidgetStatePropertyAll(radius10),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    ),
    textStyle: const WidgetStatePropertyAll(label),
    animationDuration: const Duration(milliseconds: 140),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? GlassColors.textMuted.withValues(alpha: 0.5)
          : red,
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return red.withValues(alpha: 0.14);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return red.withValues(alpha: 0.08);
      }
      return Colors.transparent;
    }),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );

  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: GlassColors.cardBorder),
  );

  final menuShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: const BorderSide(color: GlassColors.cardBorder),
  );

  final menuFill = Colors.white.withValues(alpha: 0.97);

  // Keep whatever extensions the app theme already has and add the marker.
  // (Built with toList()/add() on purpose: no generic list literal to spell.)
  final extensions = base.extensions.values.toList()
    ..add(const GlassSurface());

  return base.copyWith(
    extensions: extensions,
    colorScheme: base.colorScheme.copyWith(
      primary: red,
      onPrimary: Colors.white,
      primaryContainer: GlassColors.lighterRed,
      onPrimaryContainer: redDark,
    ),
    textTheme: base.textTheme.apply(fontFamily: GlassFonts.sans),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: GlassFonts.sans),
    hoverColor: red.withValues(alpha: 0.04),
    highlightColor: Colors.transparent,
    dividerColor: GlassColors.cardBorder.withValues(alpha: 0.7),
    dividerTheme: DividerThemeData(
      color: GlassColors.cardBorder.withValues(alpha: 0.7),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: primary),
    filledButtonTheme: FilledButtonThemeData(style: primary),
    outlinedButtonTheme: OutlinedButtonThemeData(style: outlined),
    textButtonTheme: TextButtonThemeData(style: text),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? Colors.black.withValues(alpha: 0.06)
              : Colors.transparent,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(radius10),
        textStyle: WidgetStatePropertyAll(label.copyWith(fontSize: 12.5)),
        side: const WidgetStatePropertyAll(
          BorderSide(color: GlassColors.cardBorder),
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GlassColors.lighterRed.withValues(alpha: 0.8);
          }
          return states.contains(WidgetState.hovered)
              ? Colors.white.withValues(alpha: 0.9)
              : Colors.white.withValues(alpha: 0.6);
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? redDark
              : GlassColors.textFull,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.75),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: GlassText.sans(
        size: 13,
        color: GlassColors.textMuted.withValues(alpha: 0.8),
      ),
      labelStyle: GlassText.sans(size: 13, color: GlassColors.textMuted),
      prefixIconColor: GlassColors.textMuted,
      suffixIconColor: GlassColors.textMuted,
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: inputBorder.copyWith(
        borderSide: BorderSide(
          color: GlassColors.cardBorder.withValues(alpha: 0.5),
        ),
      ),
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: red, width: 1.5),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: redDark),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: redDark, width: 1.5),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: GlassText.sans(size: 13, weight: FontWeight.w600),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(menuFill),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(menuShape),
        elevation: const WidgetStatePropertyAll(8),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(menuFill),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(menuShape),
        elevation: const WidgetStatePropertyAll(8),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: menuFill,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      elevation: 8,
      shape: menuShape,
      textStyle: GlassText.sans(size: 13, weight: FontWeight.w500),
    ),
    cardTheme: CardThemeData(
      color: GlassColors.lightCardFillStrong,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: GlassColors.lightCardBorder),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white.withValues(alpha: 0.7),
      selectedColor: GlassColors.lighterRed,
      side: const BorderSide(color: GlassColors.cardBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: GlassText.sans(size: 12, weight: FontWeight.w600),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: const BorderSide(color: GlassColors.textMuted, width: 1.2),
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? red : Colors.transparent,
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? red
            : GlassColors.textMuted,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? red
            : GlassColors.cardBorder,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: red),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: GlassColors.chromeFill,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: GlassText.sans(
        size: 12,
        weight: FontWeight.w500,
        color: Colors.white,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(Colors.black.withValues(alpha: 0.28)),
      radius: const Radius.circular(8),
    ),
  );
}

/// Header-row fill of the dashboard's tables: translucent grey on the glass
/// theme, the original pale grey elsewhere.
Color tableHeaderFill(BuildContext context) =>
    isGlass(context) ? const Color(0xB3E6E6E6) : AppColors.tableHeaderBg;

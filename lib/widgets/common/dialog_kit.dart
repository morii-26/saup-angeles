import 'dart:math' as math;

import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import 'app_dialog.dart';
import 'floating_window.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Dialog kit
//
// One look and one set of rules for every dialog in the Dispatcher and Super
// Admin dashboards:
//
//   * [AppDialogShell]  – the frame: header (title, reference number, status
//     badges, close X), scrolling body, footer buttons.
//   * [DialogSections] / [DialogSection] – body layout with thin dividers.
//   * [DialogField] / [DialogFieldGrid] – label-above-value pairs that wrap
//     instead of being cut off.
//   * [DialogCallout], [DialogStatusBadge] – banners and pills.
//   * [DialogButton] – large, clearly worded buttons.
//   * [showConfirmDialog] / [showNoticeDialog] – plain-language yes/no and
//     "got it" popups.
//
// Open dialogs with showAppDialog (app_dialog.dart), as before, so the dark
// scrim and the map-lock keep working.
// ─────────────────────────────────────────────────────────────────────────────

/// Inner padding of a dialog's header, body and footer.
const double kDialogPadding = 24;

const Divider _hairline = Divider(
  height: 1,
  thickness: 1,
  color: AppColors.border,
);

/// How wide a dialog should be. Each size is "a share of the browser width,
/// but never narrower than [minWidth] or wider than [maxWidth]", and always
/// leaves a 24px margin on small screens.
enum AppDialogSize {
  /// Yes/No questions and short notices.
  compact(0.40, 480, 380),

  /// Forms with a handful of fields.
  standard(0.55, 680, 480),

  /// Detail views and long forms. 65% of the screen, up to 850px.
  wide(0.65, 850, 560),

  /// Dialogs that hold a map next to a form.
  extraWide(0.85, 1100, 720),

  /// Two-column detail views: 75% of the screen, up to 950px.
  detail(0.75, 950, 720),

  /// The Report Details dialog, which holds the most content of any dialog:
  /// 85% of the screen, up to 1200px (it never exceeds the window minus a
  /// 24px margin on small screens).
  report(0.85, 1200, 720);

  const AppDialogSize(this.fraction, this.maxWidth, this.minWidth);

  final double fraction;
  final double maxWidth;
  final double minWidth;

  double resolve(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    final available = math.max(0.0, screen - 48);
    final lo = math.min(minWidth, available);
    final hi = math.min(maxWidth, available);

    return (screen * fraction).clamp(lo, hi).toDouble();
  }
}

/// The meaning of a banner, badge or confirm button. Drives its colour.
enum DialogTone { neutral, info, success, warning, danger }

extension DialogToneStyle on DialogTone {
  Color get color {
    switch (this) {
      case DialogTone.neutral:
        return AppColors.text2;
      case DialogTone.info:
        return AppColors.active;
      case DialogTone.success:
        return AppColors.success;
      case DialogTone.warning:
        return AppColors.warning;
      case DialogTone.danger:
        return AppColors.urgent;
    }
  }

  Color get background {
    switch (this) {
      case DialogTone.neutral:
        return AppColors.dashBg;
      case DialogTone.info:
        return AppColors.activeBg;
      case DialogTone.success:
        return AppColors.successBg;
      case DialogTone.warning:
        return AppColors.warningBg;
      case DialogTone.danger:
        return AppColors.urgentBg;
    }
  }

  IconData get icon {
    switch (this) {
      case DialogTone.neutral:
        return Icons.info_outline;
      case DialogTone.info:
        return Icons.info_outline;
      case DialogTone.success:
        return Icons.check_circle_outline;
      case DialogTone.warning:
        return Icons.warning_amber_rounded;
      case DialogTone.danger:
        return Icons.error_outline;
    }
  }

  /// Colour of the main action button for this tone.
  Color get buttonColor => this == DialogTone.neutral || this == DialogTone.info
      ? AppColors.brand
      : color;
}

// ─── Shell ──────────────────────────────────────────────────────────────────

/// The frame every dialog uses.
///
/// Header: [title] (wraps onto more lines instead of being cut off), an
/// optional [referenceNumber] chip, optional [badges] (status, priority…) and
/// the close "X" in a fixed slot at the top-right. The X is a separate cell
/// of the header row, so it never overlaps or wraps with the title.
///
/// Body: [child] inside a scroll view with [bodyPadding] (24px by default).
/// Footer: [actions], right-aligned, wrapping onto a second row on narrow
/// screens. Leave [actions] empty for no footer.
///
/// Set [closeEnabled] to false while a save is running so the dialog can't be
/// closed halfway through.
class AppDialogShell extends StatefulWidget {
  const AppDialogShell({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.referenceNumber,
    this.badges = const [],
    this.icon,
    this.iconColor,
    this.headerExtra,
    this.banner,
    this.actions = const [],
    this.size = AppDialogSize.wide,
    this.scrollBody = true,
    this.heightFraction,
    this.closeEnabled = true,
    this.onClose,
    this.bodyPadding = const EdgeInsets.all(kDialogPadding),
  });

  final String title;
  final Widget child;

  /// One muted line under the title, e.g. "Created 12 Mar 2026".
  final String? subtitle;

  /// Shown as "Ref. No. RPT-…" next to the badges. Selectable.
  final String? referenceNumber;

  /// Status / priority pills shown under the title. See [DialogStatusBadge].
  final List<Widget> badges;

  final IconData? icon;
  final Color? iconColor;

  /// Extra header content under the title row, e.g. the priority selector.
  final Widget? headerExtra;

  /// Full-width strip between the header and the body, e.g. the prank banner.
  final Widget? banner;

  /// Footer buttons, in reading order. The main action goes last.
  final List<Widget> actions;

  final AppDialogSize size;

  /// False when [child] manages its own scrolling or has a fixed height
  /// (for example a map).
  final bool scrollBody;

  /// When set (0 to 1), the dialog is that fraction of the window height (never
  /// taller than the window minus its margins) and the body fills the space
  /// between header and footer, instead of shrinking to its content. Used by
  /// the two-column report dialog so it keeps the same generous size whether
  /// a report has a lot to show or very little.
  final double? heightFraction;

  final bool closeEnabled;

  /// Defaults to popping the dialog with no result.
  final VoidCallback? onClose;

  final EdgeInsetsGeometry bodyPadding;

  @override
  State<AppDialogShell> createState() => _AppDialogShellState();
}

class _AppDialogShellState extends State<AppDialogShell> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _frameKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.size.resolve(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = screenHeight * 0.9;

    // Fixed height when asked for. The Dialog keeps a 24px margin all round.
    final fraction = widget.heightFraction;
    final fixedHeight = fraction == null
        ? null
        : math.min(screenHeight * fraction, math.max(0.0, screenHeight - 48));

    final Widget body = widget.scrollBody
        ? Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: widget.bodyPadding,
              child: widget.child,
            ),
          )
        : Padding(padding: widget.bodyPadding, child: widget.child);

    // Inside a floating window (Report Details, Track Responder) the shell
    // draws window chrome instead of a Dialog: the header becomes the drag
    // handle and the close X closes the window.
    final window = FloatingWindowScope.maybeOf(context);

    // A normal (modal) dialog is movable too: its header drags the dialog
    // (see DialogDragHost in app_dialog.dart). Each new dialog is a new
    // route, so it opens in front of the one behind it.
    final modalDrag = DialogDragScope.maybeOf(context);
    final void Function(Offset delta)? onDrag = window != null
        ? window.moveBy
        : modalDrag == null
            ? null
            : (delta) {
                final box = _frameKey.currentContext?.findRenderObject();

                if (box is RenderBox && box.hasSize) {
                  modalDrag.move(delta, box.size);
                }
              };

    final framed = SizedBox(
        key: _frameKey,
        width: width,
        height: fixedHeight,
        child: ConstrainedBox(
          constraints: fixedHeight == null
              ? BoxConstraints(maxHeight: maxHeight)
              : const BoxConstraints(),
          child: Column(
            mainAxisSize:
                fixedHeight == null ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DialogHeader(
                // On a fixed-height dialog the header's extra block (status
                // rows, progress bar) may take at most 30% of the height and
                // scrolls beyond that, so a short window still leaves room for
                // the body instead of squeezing it.
                maxExtraHeight: fixedHeight == null
                    ? null
                    : math.max(120.0, fixedHeight * 0.30),
                title: widget.title,
                subtitle: widget.subtitle,
                referenceNumber: widget.referenceNumber,
                badges: widget.badges,
                icon: widget.icon,
                iconColor: widget.iconColor,
                extra: widget.headerExtra,
                closeEnabled: widget.closeEnabled,
                onClose: widget.onClose ?? window?.close,
                onDrag: onDrag,
              ),
              _hairline,
              if (widget.banner != null) ...[
                widget.banner!,
                _hairline,
              ],
              if (fixedHeight == null)
                Flexible(child: body)
              else
                Expanded(child: body),
              if (widget.actions.isNotEmpty) ...[
                _hairline,
                Container(
                  color: AppColors.rowStripe,
                  padding: const EdgeInsets.symmetric(
                    horizontal: kDialogPadding,
                    vertical: 16,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: widget.actions,
                  ),
                ),
              ],
            ],
          ),
        ),
      );

    if (window != null) {
      return Material(
        color: Colors.white,
        elevation: window.isActive ? 18 : 4,
        shadowColor: Colors.black87,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: window.isActive ? AppColors.brand : AppColors.border,
            width: window.isActive ? 1.5 : 1,
          ),
        ),
        child: framed,
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: framed,
    );
  }
}

class _DialogHeader extends StatelessWidget {
  const _DialogHeader({
    required this.maxExtraHeight,
    required this.title,
    required this.subtitle,
    required this.referenceNumber,
    required this.badges,
    required this.icon,
    required this.iconColor,
    required this.extra,
    required this.closeEnabled,
    required this.onClose,
    this.onDrag,
  });

  /// Set inside a floating window or a dialog: dragging the header moves it.
  final void Function(Offset delta)? onDrag;

  final double? maxExtraHeight;
  final String title;
  final String? subtitle;
  final String? referenceNumber;
  final List<Widget> badges;
  final IconData? icon;
  final Color? iconColor;
  final Widget? extra;
  final bool closeEnabled;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final accent = iconColor ?? AppColors.brand;
    final hasMeta = (referenceNumber?.trim().isNotEmpty ?? false) ||
        badges.isNotEmpty;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        kDialogPadding,
        20,
        12,
        16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 22, color: accent),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          color: AppColors.text1,
                        ),
                      ),
                      if (subtitle != null && subtitle!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            subtitle!,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: AppColors.text2,
                            ),
                          ),
                        ),
                      if (hasMeta)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (referenceNumber?.trim().isNotEmpty ?? false)
                                _ReferenceChip(referenceNumber!),
                              ...badges,
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Fixed slot: the X always sits at the top-right corner.
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, size: 22),
                color: AppColors.text2,
                onPressed: closeEnabled
                    ? (onClose ?? () => closeDialogOrWindow(context))
                    : null,
              ),
            ],
          ),
          if (extra != null)
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 14),
              child: maxExtraHeight == null
                  ? extra
                  : _CappedScroll(maxHeight: maxExtraHeight!, child: extra!),
            ),
        ],
      ),
    );

    final drag = onDrag;
    if (drag == null) return header;

    // Floating window or dialog: drag the header to move it.
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => drag(details.delta),
        child: header,
      ),
    );
  }
}

/// Shows [child] at its natural height up to [maxHeight], then scrolls it
/// (with its own controller, so it never fights another scroll view).
class _CappedScroll extends StatefulWidget {
  const _CappedScroll({required this.maxHeight, required this.child});

  final double maxHeight;
  final Widget child;

  @override
  State<_CappedScroll> createState() => _CappedScrollState();
}

class _CappedScrollState extends State<_CappedScroll> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      child: Scrollbar(
        controller: _controller,
        child: SingleChildScrollView(
          controller: _controller,
          child: widget.child,
        ),
      ),
    );
  }
}

class _ReferenceChip extends StatelessWidget {
  const _ReferenceChip(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Ref. No.',
            style: TextStyle(fontSize: 12, color: AppColors.text2),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Body layout ────────────────────────────────────────────────────────────

/// Stacks [children] (usually [DialogSection]s) with a thin divider and
/// generous space between them.
class DialogSections extends StatelessWidget {
  const DialogSections({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: _hairline,
            ),
          children[i],
        ],
      ],
    );
  }
}

/// A titled block of the dialog body.
class DialogSection extends StatelessWidget {
  const DialogSection({
    super.key,
    required this.title,
    required this.child,
    this.description,
    this.icon,
    this.trailing,
  });

  final String title;
  final Widget child;

  /// One muted line that explains the section in plain words.
  final String? description;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: AppColors.text2),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                title,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ],
          ],
        ),
        if (description != null && description!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              description!,
              softWrap: true,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.text2,
              ),
            ),
          ),
        const SizedBox(height: 14),
        child,
      ],
    );
  }
}

/// A label sitting above its value. The value wraps over as many lines as it
/// needs, so long addresses, notes and IDs are never cut off.
///
/// Pass [valueWidget] for a badge or button instead of text. Blank values
/// show an em dash. Set [wide] to make the field take the full row inside a
/// [DialogFieldGrid].
class DialogField extends StatelessWidget {
  const DialogField({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.selectable = true,
    this.wide = false,
    this.emphasize = false,
  });

  final String label;
  final String? value;
  final Widget? valueWidget;
  final bool selectable;
  final bool wide;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final text = (value == null || value!.trim().isEmpty) ? '—' : value!;
    final style = TextStyle(
      fontSize: 14,
      height: 1.45,
      fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400,
      color: AppColors.text1,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          softWrap: true,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.text2,
          ),
        ),
        const SizedBox(height: 4),
        valueWidget ??
            (selectable
                ? SelectableText(text, style: style)
                : Text(text, softWrap: true, style: style)),
      ],
    );
  }
}

/// Lays [children] out in two columns when there is room and one column when
/// there isn't. A [DialogField] with `wide: true` always spans the full row.
class DialogFieldGrid extends StatelessWidget {
  const DialogFieldGrid({
    super.key,
    required this.children,
    this.minColumnWidth = 260,
    this.spacing = 24,
    this.runSpacing = 18,
  });

  final List<Widget> children;
  final double minColumnWidth;
  final double spacing;
  final double runSpacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final total = constraints.maxWidth;
        final columns = total.isFinite
            ? math.max(1, ((total + spacing) / (minColumnWidth + spacing)).floor())
            : 1;
        final columnWidth =
            total.isFinite ? (total - spacing * (columns - 1)) / columns : null;

        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: [
            for (final child in children)
              SizedBox(
                width: (child is DialogField && child.wide)
                    ? (total.isFinite ? total : null)
                    : columnWidth,
                child: child,
              ),
          ],
        );
      },
    );
  }
}

/// Long free text (description, reporter notes) in a soft box that wraps.
class DialogTextBlock extends StatelessWidget {
  const DialogTextBlock(this.text, {super.key, this.emptyText = '—'});

  final String text;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final shown = text.trim().isEmpty ? emptyText : text;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: SelectableText(
        shown,
        style: const TextStyle(
          fontSize: 14,
          height: 1.5,
          color: AppColors.text1,
        ),
      ),
    );
  }
}

// ─── Banners and badges ─────────────────────────────────────────────────────

/// A coloured message box: warnings, "what will happen", errors.
class DialogCallout extends StatelessWidget {
  const DialogCallout({
    super.key,
    required this.message,
    this.title,
    this.tone = DialogTone.info,
    this.icon,
    this.trailing,
  });

  final String message;
  final String? title;
  final DialogTone tone;
  final IconData? icon;

  /// Optional action on the right, e.g. a button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tone.color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? tone.icon, size: 20, color: tone.color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      title!,
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tone.color,
                      ),
                    ),
                  ),
                Text(
                  message,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: AppColors.text1,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// A small rounded pill for a status or priority.
class DialogStatusBadge extends StatelessWidget {
  const DialogStatusBadge({
    super.key,
    required this.label,
    this.tone = DialogTone.neutral,
    this.icon,
    this.color,
    this.backgroundColor,
  });

  final String label;
  final DialogTone tone;
  final IconData? icon;

  /// Override the tone colours (e.g. priority colours from
  /// report_priority_style.dart).
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? tone.color;
    final bg = backgroundColor ?? tone.background;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Buttons ────────────────────────────────────────────────────────────────

enum DialogButtonKind { primary, secondary, quiet }

/// A large (44px tall) button for dialog footers.
///
/// * default / [DialogButton.primary]: the main action, filled.
/// * [DialogButton.secondary]: an outlined side action.
/// * [DialogButton.quiet]: plain text, for "Cancel" and "Close".
///
/// [tone] recolours a primary or secondary button (danger = red,
/// warning = amber). While [busy] the button is disabled and shows a spinner,
/// and [busyLabel] (e.g. "Saving…") replaces the label.
class DialogButton extends StatelessWidget {
  const DialogButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.tone = DialogTone.neutral,
  }) : kind = DialogButtonKind.primary;

  const DialogButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.tone = DialogTone.neutral,
  }) : kind = DialogButtonKind.secondary;

  const DialogButton.quiet({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.tone = DialogTone.neutral,
  }) : kind = DialogButtonKind.quiet;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final String? busyLabel;
  final DialogTone tone;
  final DialogButtonKind kind;

  static const _padding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
  static const _minSize = Size(0, 44);
  static const _textStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
    final accent = tone.buttonColor;
    final text = Text(
      busy && busyLabel != null ? busyLabel! : label,
      textAlign: TextAlign.center,
    );

    Widget? leading;
    if (busy) {
      leading = SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: kind == DialogButtonKind.primary ? Colors.white : accent,
        ),
      );
    } else if (icon != null) {
      leading = Icon(icon, size: 18);
    }

    final VoidCallback? handler = enabled ? onPressed : null;

    switch (kind) {
      case DialogButtonKind.primary:
        final style = ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: accent.withValues(alpha: 0.5),
          disabledForegroundColor: Colors.white,
          elevation: 0,
          padding: _padding,
          minimumSize: _minSize,
          textStyle: _textStyle,
          shape: shape,
        );
        return leading == null
            ? ElevatedButton(onPressed: handler, style: style, child: text)
            : ElevatedButton.icon(
                onPressed: handler,
                style: style,
                icon: leading,
                label: text,
              );

      case DialogButtonKind.secondary:
        final fg = tone == DialogTone.neutral ? AppColors.text1 : accent;
        final style = OutlinedButton.styleFrom(
          foregroundColor: fg,
          side: BorderSide(
            color: tone == DialogTone.neutral ? AppColors.border : accent,
          ),
          padding: _padding,
          minimumSize: _minSize,
          textStyle: _textStyle,
          shape: shape,
        );
        return leading == null
            ? OutlinedButton(onPressed: handler, style: style, child: text)
            : OutlinedButton.icon(
                onPressed: handler,
                style: style,
                icon: leading,
                label: text,
              );

      case DialogButtonKind.quiet:
        final style = TextButton.styleFrom(
          foregroundColor: tone == DialogTone.neutral ? AppColors.text2 : accent,
          padding: _padding,
          minimumSize: _minSize,
          textStyle: _textStyle,
          shape: shape,
        );
        return leading == null
            ? TextButton(onPressed: handler, style: style, child: text)
            : TextButton.icon(
                onPressed: handler,
                style: style,
                icon: leading,
                label: text,
              );
    }
  }
}

// ─── Ready-made popups ──────────────────────────────────────────────────────

/// A plain-language yes/no question. Resolves to `true` only when the person
/// presses the confirm button; closing with the X, "[cancelLabel]" or the
/// backdrop all resolve to `false`.
///
/// Word [confirmLabel] as the thing that will happen ("Yes, Mark as Prank",
/// "Delete Dispatcher"), never "OK" or "Yes".
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Yes, Continue',
  String cancelLabel = 'No, Go Back',
  DialogTone tone = DialogTone.neutral,
  IconData? icon,
  Widget? extra,
  bool barrierDismissible = true,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => AppDialogShell(
      title: title,
      size: AppDialogSize.compact,
      icon: icon ?? tone.icon,
      iconColor: tone == DialogTone.neutral ? AppColors.brand : tone.color,
      onClose: () => Navigator.of(dialogContext).pop(false),
      actions: [
        DialogButton.quiet(
          label: cancelLabel,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        DialogButton(
          label: confirmLabel,
          tone: tone,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            softWrap: true,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: AppColors.text1,
            ),
          ),
          if (extra != null) ...[
            const SizedBox(height: 16),
            extra,
          ],
        ],
      ),
    ),
  );

  return result ?? false;
}

/// A one-button message ("Got It"). Resolves when it is closed.
Future<void> showNoticeDialog(
  BuildContext context, {
  required String title,
  required String message,
  String closeLabel = 'Got It',
  DialogTone tone = DialogTone.info,
  IconData? icon,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (dialogContext) => AppDialogShell(
      title: title,
      size: AppDialogSize.compact,
      icon: icon ?? tone.icon,
      iconColor: tone.color,
      actions: [
        DialogButton(
          label: closeLabel,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
      ],
      child: Text(
        message,
        softWrap: true,
        style: const TextStyle(
          fontSize: 14.5,
          height: 1.5,
          color: AppColors.text1,
        ),
      ),
    ),
  );
}

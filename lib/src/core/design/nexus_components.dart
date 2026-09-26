import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../widgets/pressable.dart';
import 'nexus_tokens.dart';

/// NEXUS components — built only from nexus_tokens.dart.
///
/// Named by structure, not by the screen they first appeared on: an
/// [NxNotice] is the allergy warning AND the delivery receipt AND anything
/// else that is "a coloured block that says something about this item".
///
///   NxCard          white floating container, optionally tappable/selected
///   NxInset         grey well inside a card
///   NxIconTile      tinted square/circle holding one icon
///   NxButton        primary (ink) · tonal (tinted) · danger — one height
///   NxIconButton    a square button that is only an icon
///   NxChip          a status in a pill
///   NxBadge         a small solid count ("2×")
///   NxNotice        tinted block with icon, title, text
///   NxSectionHeader title (count) ········ action
///   NxEmptyState    icon, title, message, optional action
///   NxSheet         bottom-sheet scaffold: handle, title, subtitle, body
///   NxGroup/NxRow   iOS-style settings list
///   NxTextField     filled field with a leading icon
///   NxEnter/NxCountUp/NxPulse  the motion primitives

// ── Containers ──────────────────────────────────────────────────────────────

class NxCard extends StatelessWidget {
  const NxCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.selected = false,
    this.color,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  /// Draws an ink outline — for a card that is also a filter or a choice.
  final bool selected;

  /// Overrides the white surface (e.g. brand, for a card that needs you).
  /// A coloured card drops its shadow: colour already lifts it.
  final Color? color;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final box = AnimatedContainer(
      duration: NxMotion.fast,
      margin: margin,
      padding: padding ?? EdgeInsets.all(NxSpace.md),
      decoration: BoxDecoration(
        color: color ?? NxColor.surface,
        borderRadius: NxRadius.lgAll,
        border: Border.all(
          color: selected ? NxColor.ink : Colors.transparent,
          width: 2,
        ),
        boxShadow: color == null ? NxShadow.card : NxShadow.none,
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Pressable(scale: 0.98, onTap: onTap, child: box);
  }
}

class NxInset extends StatelessWidget {
  const NxInset({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? EdgeInsets.all(NxSpace.sm),
    decoration: BoxDecoration(
      color: NxColor.inset,
      borderRadius: NxRadius.mdAll,
    ),
    child: child,
  );
}

/// One icon on a tinted ground. [onFill] is for a tile sitting on a brand
/// or ink card, where a tint of the icon colour would disappear.
class NxIconTile extends StatelessWidget {
  const NxIconTile(
    this.icon, {
    super.key,
    this.color = NxColor.brandInk,
    this.circle = false,
    this.onFill = false,
    this.size,
  });

  final IconData icon;
  final Color color;
  final bool circle;
  final bool onFill;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final s = size ?? 10.5.w;
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        color: onFill
            ? Colors.white.withValues(alpha: 0.35)
            : NxColor.tint(color),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : NxRadius.mdAll,
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: NxIconSize.md,
        color: onFill ? NxColor.onBrand : color,
      ),
    );
  }
}

// ── Actions ─────────────────────────────────────────────────────────────────

enum NxButtonKind {
  /// Solid ink. The one thing to do on this card/sheet. White on ink 19:1.
  primary,

  /// Tinted ground, coloured label. A second option beside a primary.
  tonal,

  /// Solid red. Only for the irreversible.
  danger,

  /// The orange gradient, white label, a glow beneath. The ONE action a
  /// screen exists for (accept the order, save the dish) — never two on a
  /// screen, or neither is the one.
  brand,
}

/// One height for every button in the app: 13w (≈51pt), above the 44pt
/// minimum touch target with room for a thumb that is holding a pan.
class NxButton extends StatelessWidget {
  const NxButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = NxButtonKind.primary,
    this.color,
    this.loading = false,
    this.expand = true,
    this.haptic = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final NxButtonKind kind;

  /// Tonal only: the colour of label and tint. Defaults to brandInk.
  final Color? color;
  final bool loading;
  final bool expand;
  final bool haptic;

  static double get height => 13.w;

  @override
  Widget build(BuildContext context) {
    final tone = color ?? NxColor.brandInk;
    final (Color bg, Color fg) = switch (kind) {
      NxButtonKind.primary => (NxColor.ink, NxColor.onInk),
      NxButtonKind.danger => (NxColor.bad, NxColor.onInk),
      NxButtonKind.tonal => (NxColor.tint(tone), tone),
      NxButtonKind.brand => (NxColor.brandInk, NxColor.onInk),
    };
    final isBrand = kind == NxButtonKind.brand;
    final disabled = onPressed == null || loading;

    final content = loading
        ? SizedBox.square(
            dimension: 5.w,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: NxIconSize.sm, color: fg),
                SizedBox(width: NxSpace.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.heading.copyWith(color: fg),
                ),
              ),
            ],
          );

    return Pressable(
      onTap: disabled
          ? null
          : () {
              if (haptic) HapticFeedback.lightImpact();
              onPressed!();
            },
      child: AnimatedOpacity(
        duration: NxMotion.fast,
        opacity: onPressed == null ? 0.45 : 1,
        child: Container(
          height: height,
          width: expand ? double.infinity : null,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.xl),
          decoration: BoxDecoration(
            color: isBrand ? null : bg,
            gradient: isBrand ? NxGradient.brand : null,
            borderRadius: NxRadius.mdAll,
            boxShadow: isBrand && onPressed != null
                ? NxShadow.brand
                : NxShadow.none,
          ),
          // Only when filling the width. A Container with an alignment grows
          // to its constraints — which is how the "shrink-wrapped" empty-state
          // button came out full width.
          alignment: expand ? Alignment.center : null,
          child: content,
        ),
      ),
    );
  }
}

class NxIconButton extends StatelessWidget {
  const NxIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.color = NxColor.ink,
    this.tinted = false,
    this.circle = false,
    this.size,
    this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final Color color;

  /// Tinted ground in [color]; otherwise a white floating button.
  final bool tinted;
  final bool circle;
  final double? size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final s = size ?? NxButton.height;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            color: tinted ? NxColor.tint(color) : NxColor.surface,
            shape: circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: circle ? null : NxRadius.mdAll,
            boxShadow: tinted ? NxShadow.none : NxShadow.card,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: NxIconSize.md, color: color),
        ),
      ),
    );
  }
}

// ── Labels ──────────────────────────────────────────────────────────────────

class NxChip extends StatelessWidget {
  const NxChip(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: NxSpace.sm,
      vertical: NxSpace.xxs,
    ),
    decoration: BoxDecoration(
      color: NxColor.tint(color),
      borderRadius: NxRadius.pillAll,
    ),
    child: Text(
      label,
      style: NxType.caption.copyWith(fontWeight: NxType.strong, color: color),
    ),
  );
}

class NxBadge extends StatelessWidget {
  const NxBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minWidth: 8.w),
    padding: EdgeInsets.symmetric(
      horizontal: NxSpace.xs * 0.75,
      vertical: NxSpace.xxs * 0.75,
    ),
    decoration: BoxDecoration(color: NxColor.ink, borderRadius: NxRadius.smAll),
    alignment: Alignment.center,
    child: Text(
      text,
      style: NxType.caption.copyWith(
        fontWeight: NxType.strong,
        color: NxColor.onInk,
        height: 1.2,
      ),
    ),
  );
}

/// A coloured block that says something about the item it sits in.
/// [urgent] adds an outline — for the things that must not be skimmed past.
class NxNotice extends StatelessWidget {
  const NxNotice({
    super.key,
    required this.color,
    required this.icon,
    required this.text,
    this.title,
    this.detail,
    this.urgent = false,
  });

  final Color color;
  final IconData icon;
  final String? title;
  final String text;

  /// Quoted beneath, in ink — someone else's words.
  final String? detail;
  final bool urgent;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(NxSpace.sm),
    decoration: BoxDecoration(
      color: NxColor.tint(color),
      borderRadius: NxRadius.mdAll,
      border: urgent
          ? Border.all(color: NxColor.edge(color), width: 1.4)
          : null,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: NxIconSize.md, color: color),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                Text(
                  title!,
                  style: NxType.caption.copyWith(
                    fontWeight: NxType.strong,
                    color: color,
                  ),
                ),
              Text(
                text,
                style: NxType.body.copyWith(
                  fontWeight: NxType.strong,
                  color: title == null ? color : NxColor.ink,
                ),
              ),
              if (detail != null && detail!.trim().isNotEmpty) ...[
                SizedBox(height: NxSpace.xxs),
                Text(
                  '«$detail»',
                  style: NxType.body.copyWith(fontWeight: NxType.emphasis),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class NxSectionHeader extends StatelessWidget {
  const NxSectionHeader(
    this.title, {
    super.key,
    this.count,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(title, style: NxType.heading),
      if (count != null) ...[
        SizedBox(width: NxSpace.xs),
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: NxSpace.xs,
            vertical: NxSpace.xxs * 0.5,
          ),
          decoration: BoxDecoration(
            color: NxColor.ink.withValues(alpha: 0.06),
            borderRadius: NxRadius.pillAll,
          ),
          child: Text(
            '$count',
            style: NxType.caption.copyWith(
              fontWeight: NxType.strong,
              color: NxColor.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
      const Spacer(),
      if (actionLabel != null && onAction != null)
        Pressable(
          onTap: onAction,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: NxSpace.xs),
            child: Text(
              actionLabel!,
              style: NxType.body.copyWith(
                fontWeight: NxType.strong,
                color: NxColor.brandInk,
              ),
            ),
          ),
        ),
    ],
  );
}

/// Never a dead end: if there is something to do about the emptiness, pass
/// [actionLabel]/[onAction] and the button is right there.
class NxEmptyState extends StatelessWidget {
  const NxEmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.accent = false,
  });

  final IconData icon;
  final String? title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// Brand-coloured icon — for an empty state that is a call to act, not
  /// just a report.
  final bool accent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: NxSpace.xl, vertical: NxSpace.xxl),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A medallion, not a giant glyph. The old 46sp icon in brand orange
        // was the loudest thing on an empty screen — louder than the words
        // that say what to do.
        Container(
          width: 22.w,
          height: 22.w,
          decoration: BoxDecoration(
            color: NxColor.surface,
            shape: BoxShape.circle,
            boxShadow: NxShadow.card,
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: NxIconSize.lg,
            color: accent ? NxColor.brandInk : NxColor.muted,
          ),
        ),
        SizedBox(height: NxSpace.lg),
        if (title != null) ...[
          Text(title!, textAlign: TextAlign.center, style: NxType.title),
          SizedBox(height: NxSpace.xs),
        ],
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 70.w),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: NxType.body.copyWith(color: NxColor.muted),
          ),
        ),
        if (actionLabel != null && onAction != null) ...[
          SizedBox(height: NxSpace.xl),
          NxButton(
            label: actionLabel!,
            icon: actionIcon,
            onPressed: onAction,
            kind: NxButtonKind.brand,
            expand: false,
          ),
        ],
      ],
    ),
  );
}

// ── Sheets & lists ──────────────────────────────────────────────────────────

/// Opens [NxSheet]-built content the same way everywhere: scroll-controlled
/// (so the keyboard can push it up) on a transparent route.
Future<T?> showNxSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: builder,
    );

class NxSheet extends StatelessWidget {
  const NxSheet({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.grounded = false,
    this.scrollable = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Grey ground instead of white — for a sheet made of [NxGroup]s, so the
  /// white groups stand off it the way cards stand off a page.
  final bool grounded;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 12.w,
            height: 1.2.w,
            decoration: BoxDecoration(
              color: NxColor.line,
              borderRadius: NxRadius.pillAll,
            ),
          ),
        ),
        SizedBox(height: NxSpace.lg),
        Text(title, style: NxType.display),
        if (subtitle != null) ...[
          SizedBox(height: NxSpace.xxs),
          Text(subtitle!, style: NxType.body.copyWith(color: NxColor.muted)),
        ],
        SizedBox(height: NxSpace.lg),
        ...children,
      ],
    );
    return Padding(
      // Lifts the sheet above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          NxSpace.lg,
          NxSpace.sm,
          NxSpace.lg,
          NxSpace.lg,
        ),
        decoration: BoxDecoration(
          color: grounded ? NxColor.ground : NxColor.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NxRadius.sheet),
          ),
        ),
        child: SafeArea(
          top: false,
          child: scrollable ? SingleChildScrollView(child: body) : body,
        ),
      ),
    );
  }
}

class NxGroup extends StatelessWidget {
  const NxGroup(this.rows, {super.key});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(bottom: NxSpace.sm),
    decoration: BoxDecoration(
      color: NxColor.surface,
      borderRadius: NxRadius.lgAll,
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0)
            // Hairline, inset to the text so the icons read as one column.
            Divider(
              height: 1,
              thickness: 1,
              indent: NxSpace.md + NxIconSize.md + NxSpace.md,
              endIndent: NxSpace.md,
              color: NxColor.ground,
            ),
          r,
        ],
      ],
    ),
  );
}

class NxRow extends StatelessWidget {
  const NxRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final String? value;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = danger ? NxColor.bad : NxColor.brandInk;
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: NxSpace.md,
          vertical: NxSpace.md,
        ),
        child: Row(
          children: [
            // A plain line icon. The tinted square behind every icon was the
            // single most "generated" thing on the settings sheet: seven
            // identical orange tiles saying nothing the words did not.
            Icon(icon, size: NxIconSize.md, color: c),
            SizedBox(width: NxSpace.md),
            Expanded(
              child: Text(
                label,
                style: NxType.body.copyWith(
                  fontWeight: NxType.emphasis,
                  color: danger ? NxColor.bad : NxColor.ink,
                ),
              ),
            ),
            if (value != null)
              Text(value!, style: NxType.body.copyWith(color: NxColor.muted)),
            SizedBox(width: NxSpace.xxs),
            Icon(
              Icons.chevron_right_rounded,
              size: NxIconSize.md,
              color: NxColor.faint,
            ),
          ],
        ),
      ),
    );
  }
}

class NxTextField extends StatelessWidget {
  const NxTextField({
    super.key,
    required this.controller,
    this.label,
    this.icon,
    this.lines = 1,
    this.maxLength,
    this.keyboard,
    this.formatters,
  });

  final List<TextInputFormatter>? formatters;
  final TextEditingController controller;
  final String? label;
  final IconData? icon;
  final int lines;
  final int? maxLength;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    maxLines: lines,
    maxLength: maxLength,
    keyboardType: keyboard,
    inputFormatters: formatters,
    style: NxType.body,
    decoration: InputDecoration(
      labelText: label,
      labelStyle: NxType.body.copyWith(color: NxColor.muted),
      prefixIcon: icon == null
          ? null
          : Icon(icon, size: NxIconSize.sm, color: NxColor.brandInk),
      filled: true,
      fillColor: NxColor.inset,
      counterText: '',
      border: OutlineInputBorder(
        borderRadius: NxRadius.mdAll,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: NxRadius.mdAll,
        borderSide: const BorderSide(color: NxColor.ink, width: 1.4),
      ),
    ),
  );
}

// ── Choice & toggles ────────────────────────────────────────────────────────

/// One option in a single-choice set. Selected = a warm tint with an orange
/// outline and label; the rest are plain outlines.
class NxChoice extends StatelessWidget {
  const NxChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () {
      HapticFeedback.selectionClick();
      onTap();
    },
    child: AnimatedContainer(
      duration: NxMotion.fast,
      padding: EdgeInsets.symmetric(
        horizontal: NxSpace.md,
        vertical: NxSpace.xs + 1,
      ),
      decoration: BoxDecoration(
        color: selected ? NxColor.tint(NxColor.brand) : NxColor.surface,
        borderRadius: NxRadius.pillAll,
        border: Border.all(
          color: selected ? NxColor.brandInk : NxColor.line,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Text(
        label,
        style: NxType.body.copyWith(
          fontWeight: selected ? NxType.strong : NxType.emphasis,
          color: selected ? NxColor.brandInk : NxColor.ink,
          height: 1.2,
        ),
      ),
    ),
  );
}

class NxSwitchRow extends StatelessWidget {
  const NxSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => NxInset(
    padding: EdgeInsets.symmetric(horizontal: NxSpace.md, vertical: NxSpace.xs),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: NxType.body.copyWith(fontWeight: NxType.emphasis),
              ),
              if (hint != null) Text(hint!, style: NxType.caption),
            ],
          ),
        ),
        Switch.adaptive(
          value: value,
          onChanged: onChanged,
          activeTrackColor: NxColor.good,
        ),
      ],
    ),
  );
}

/// The screen's one floating action: the brand gradient, with the "+" in a
/// white disc so the shape of the action reads before its label.
class NxFab extends StatelessWidget {
  const NxFab({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Icons.add_rounded,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () {
      HapticFeedback.lightImpact();
      onTap();
    },
    child: Container(
      height: NxButton.height,
      padding: EdgeInsetsDirectional.fromSTEB(
        NxSpace.xs,
        0,
        NxSpace.lg,
        0,
      ),
      decoration: BoxDecoration(
        gradient: NxGradient.brand,
        borderRadius: NxRadius.pillAll,
        boxShadow: NxShadow.brand,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9.5.w,
            height: 9.5.w,
            decoration: const BoxDecoration(
              color: NxColor.surface,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: NxIconSize.md, color: NxColor.brandInk),
          ),
          SizedBox(width: NxSpace.sm),
          Text(label, style: NxType.heading.copyWith(color: NxColor.onInk)),
        ],
      ),
    ),
  );
}

// ── Lines ───────────────────────────────────────────────────────────────────

/// A perforation — the tear line on a kitchen ticket. Separates what was
/// ordered from what it costs.
class NxDashedLine extends StatelessWidget {
  const NxDashedLine({super.key, this.color = NxColor.line});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    width: double.infinity,
    child: CustomPaint(painter: _DashPainter(color)),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dash = 5.0, gap = 4.0;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// A drop zone: a dashed rounded outline around an empty slot ("add a
/// photo"). Solid borders say "field"; a dashed one says "put something here".
class NxDropZone extends StatelessWidget {
  const NxDropZone({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _DashedRRectPainter(NxRadius.lg),
    child: Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: NxColor.inset,
        borderRadius: NxRadius.lgAll,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(0.75);
    final path = Path()..addRRect(rrect);
    final p = Paint()
      ..color = NxColor.faint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        canvas.drawPath(m.extractPath(d, d + 6), p);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) => old.radius != radius;
}

// ── Motion ──────────────────────────────────────────────────────────────────

/// A live dot: solid centre, a ring that swells and fades behind it. The
/// "something is waiting" signal on the pass — small enough not to nag, and
/// still whenever the system asks for reduced motion.
class NxLiveDot extends StatefulWidget {
  const NxLiveDot({super.key, this.color = NxColor.brand, this.active = true});

  final Color color;
  final bool active;

  @override
  State<NxLiveDot> createState() => _NxLiveDotState();
}

class _NxLiveDotState extends State<NxLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  bool get _run =>
      widget.active && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NxLiveDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_run && !_c.isAnimating) {
      _c.repeat();
    } else if (!_run && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = NxSpace.xs;
    return SizedBox.square(
      dimension: d * 2.4,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            if (_c.isAnimating)
              Container(
                width: d * (1 + 1.4 * _c.value),
                height: d * (1 + 1.4 * _c.value),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(
                    alpha: 0.45 * (1 - _c.value),
                  ),
                ),
              ),
            Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fades and slides a child up the first time it is built. With a stable key
/// it animates once per element — a stream rebuilding the list does not set
/// everything bouncing. [index] staggers the first screenful (capped at 5).
class NxEnter extends StatelessWidget {
  const NxEnter({super.key, required this.child, this.index = 0});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: NxMotion.slow + Duration(milliseconds: index.clamp(0, 5) * 70),
    curve: NxMotion.enter,
    builder: (_, t, c) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, (1 - t) * 24), child: c),
    ),
    child: child,
  );
}

/// Counts to its value, and from the old value to a new one (2 → 3 ticks by
/// one rather than restarting from zero).
class NxCountUp extends StatelessWidget {
  const NxCountUp(this.value, {super.key, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: NxMotion.count,
    curve: NxMotion.enter,
    builder: (_, v, _) => Text('${v.round()}', style: style ?? NxType.figure),
  );
}

/// A slow, small breath while [active]; fully stopped otherwise, so an idle
/// screen burns no frames. Respects the system "reduce motion" setting.
class NxPulse extends StatefulWidget {
  const NxPulse({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<NxPulse> createState() => _NxPulseState();
}

class _NxPulseState extends State<NxPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: NxMotion.breathe,
  );
  late final Animation<double> _scale = Tween(
    begin: 1.0,
    end: 1.035,
  ).animate(CurvedAnimation(parent: _c, curve: NxMotion.standard));

  bool get _shouldRun =>
      widget.active && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NxPulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_shouldRun && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!_shouldRun && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

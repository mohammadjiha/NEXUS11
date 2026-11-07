part of '../nexus_components.dart';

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

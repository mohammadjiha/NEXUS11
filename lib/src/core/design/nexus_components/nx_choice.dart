part of '../nexus_components.dart';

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

part of '../ai_coach_chat_screen.dart';

/// Three indigo dots rising in turn while the coach writes.
/// Shows a reply word by word instead of all at once.
///
/// The model answers in one piece (the Cloud Function returns the whole
/// text), so the wait itself can't get shorter. What changes is that the
/// player starts reading the first line right away instead of facing a wall
/// of text, which is most of what streaming buys. Capped at ~2.5 s however
/// long the reply, and skipped entirely when the phone asks for reduced
/// motion. A tap shows the rest at once.
class _RevealText extends StatefulWidget {
  const _RevealText({
    required this.text,
    required this.builder,
    required this.onDone,
    this.onGrow,
  });

  final String text;
  final Widget Function(String) builder;
  final VoidCallback onDone;

  /// Called whenever more words appear.
  final VoidCallback? onGrow;

  @override
  State<_RevealText> createState() => _RevealTextState();
}

class _RevealTextState extends State<_RevealText>
    with SingleTickerProviderStateMixin {
  /// Each word with the space after it, so joining a prefix keeps the
  /// original spacing and line breaks.
  late final List<String> _words = RegExp(
    r'\S+\s*|\s+',
  ).allMatches(widget.text).map((m) => m.group(0)!).toList();

  late final AnimationController _c =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: (_words.length * 35).clamp(300, 2500)),
      )
      ..addListener(() {
        final n = (_words.length * _c.value).ceil();
        if (n != _shown) {
          _shown = n;
          widget.onGrow?.call();
        }
      })
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      });

  int _shown = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      // After this frame: completing fires onDone, which calls setState on
      // the chat screen, and that may not happen mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _c.value = 1;
      });
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _c.value = 1,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final n = MediaQuery.disableAnimationsOf(context)
              ? _words.length
              : (_words.length * _c.value).ceil();
          return widget.builder(_words.take(n).join());
        },
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.size});

  final double size;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: widget.size * 0.7),
            Builder(builder: (context) {
              // Each dot peaks a third of a beat after the one before.
              final t = still ? 0.0 : ((_c.value - i * 0.18) % 1.0);
              final lift = t < 0.4 ? (t < 0.2 ? t / 0.2 : (0.4 - t) / 0.2) : 0.0;
              return Transform.translate(
                offset: Offset(0, -lift * widget.size * 0.6),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: Hp.orange.withValues(alpha: 0.35 + 0.65 * lift),
                    shape: BoxShape.circle,
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

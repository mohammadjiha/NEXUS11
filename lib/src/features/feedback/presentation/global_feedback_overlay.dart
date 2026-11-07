import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/store_review_service.dart';
import '../../auth/data/auth_repository.dart';

/// Wraps the whole app so a small support/feedback button floats on top of
/// EVERY screen once the user is signed in. The button is DRAGGABLE — press
/// and move it anywhere like a mouse; a clean tap (no movement) opens the
/// feedback page. Position is remembered. Hidden on login/onboarding. Also
/// fires the time-gated store-review prompt the first time it mounts.
class GlobalFeedbackOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const GlobalFeedbackOverlay({super.key, required this.child});

  @override
  ConsumerState<GlobalFeedbackOverlay> createState() =>
      _GlobalFeedbackOverlayState();
}

class _GlobalFeedbackOverlayState
    extends ConsumerState<GlobalFeedbackOverlay> {
  static const double _size = 44;
  // Master switch for the floating support bubble (moved into Settings).
  static const bool _showBubble = false;
  static const _kPosXKey = 'feedback_fab_x_v3';
  static const _kPosYKey = 'feedback_fab_y_v3';

  bool _reviewChecked = false;
  // ValueNotifier so dragging rebuilds ONLY the bubble — the old setState
  // rebuilt the whole app (widget.child) on every pointer move, which made the
  // drag feel heavy and lag behind the finger.
  final ValueNotifier<Offset?> _pos = ValueNotifier<Offset?>(null);
  bool _initialized = false;
  double _dragDistance = 0;

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final size = MediaQuery.of(context).size;
      // Default: right edge, lowered near the bottom but still kept clear of
      // the nav bar (see the cap in _loadSavedPosition).
      _pos.value = Offset(size.width - _size - 8, size.height - 200);
      _loadSavedPosition();
    }
  }

  Future<void> _loadSavedPosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final x = prefs.getDouble(_kPosXKey);
      final y = prefs.getDouble(_kPosYKey);
      if (x != null && y != null && mounted) {
        // Cap the remembered Y so an old low position can never sit over the
        // bottom CTA + nav band (keeps the bubble clear of sticky buttons).
        final size = MediaQuery.of(context).size;
        final maxSafeY = (size.height - 160).clamp(0.0, 99999.0);
        _pos.value = Offset(x, y.clamp(0.0, maxSafeY));
      }
    } catch (e) {
      logIgnoredError(e, 'global_feedback_overlay.loadSavedPosition');
    }
  }

  Future<void> _savePosition(Offset p) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kPosXKey, p.dx);
      await prefs.setDouble(_kPosYKey, p.dy);
    } catch (e) {
      logIgnoredError(e, 'global_feedback_overlay.savePosition');
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authStateProvider).asData?.value != null;

    if (signedIn && !_reviewChecked) {
      _reviewChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        StoreReviewService.maybePrompt();
      });
    }

    return Stack(
      children: [
        widget.child,
        // Floating support bubble disabled — feedback is now reachable from
        // Settings → "Feedback & Support". Flip _showBubble to re-enable.
        if (signedIn && _showBubble)
          // Only this builder rebuilds while dragging (not widget.child), so the
          // bubble tracks the finger smoothly with no whole-app rebuild lag.
          ValueListenableBuilder<Offset?>(
            valueListenable: _pos,
            builder: (context, value, _) {
              final size = MediaQuery.of(context).size;
              final maxX = (size.width - _size).clamp(0.0, 99999.0);
              final maxY = (size.height - _size).clamp(0.0, 99999.0);
              final pos = value ?? Offset(maxX - 8, size.height - 200);
              final clamped = Offset(
                pos.dx.clamp(0.0, maxX),
                pos.dy.clamp(0.0, maxY),
              );
              return Positioned(
                left: clamped.dx,
                top: clamped.dy,
                // Listener uses RAW pointer events: Flutter routes every move/up
                // of a pointer to the widget hit at pointer-DOWN, so the bubble
                // follows the finger anywhere with no gesture-arena competition
                // against scrollables or the app's tap handlers.
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _dragDistance = 0,
                  onPointerMove: (e) {
                    _dragDistance += e.delta.distance;
                    _pos.value = Offset(
                      (clamped.dx + e.delta.dx).clamp(0.0, maxX),
                      (clamped.dy + e.delta.dy).clamp(0.0, maxY),
                    );
                  },
                  onPointerUp: (_) {
                    if (_dragDistance < 8) {
                      // Treated as a tap → open support.
                      appRouter.push('/feedback');
                    } else if (_pos.value != null) {
                      _savePosition(_pos.value!);
                    }
                  },
                  child: const _SupportBubble(),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _SupportBubble extends StatelessWidget {
  const _SupportBubble();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Hp.ink,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: const AppGlyph(
          PhosphorIconsDuotone.headset,
          color: Colors.white,
        ),
      ),
    );
  }
}

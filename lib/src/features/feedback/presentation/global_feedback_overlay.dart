import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/store_review_service.dart';
import '../../auth/data/auth_repository.dart';

/// Wraps the whole app so a small support/feedback button floats on top of
/// EVERY screen (player, coach, admin, super-admin) once the user is signed
/// in. The button is DRAGGABLE — the user can move it anywhere on screen and
/// its position is remembered. Tapping (without dragging) opens the feedback
/// page. Hidden on login/onboarding (no authenticated user). Also fires the
/// time-gated store-review prompt the first time it mounts while signed in.
class GlobalFeedbackOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const GlobalFeedbackOverlay({super.key, required this.child});

  @override
  ConsumerState<GlobalFeedbackOverlay> createState() =>
      _GlobalFeedbackOverlayState();
}

class _GlobalFeedbackOverlayState
    extends ConsumerState<GlobalFeedbackOverlay> {
  bool _reviewChecked = false;

  static const double _size = 44;
  static const _kPosXKey = 'feedback_fab_x';
  static const _kPosYKey = 'feedback_fab_y';

  // Top-left of the bubble, in logical pixels. null → not placed yet (defaults
  // to bottom-right on first layout).
  Offset? _pos;
  bool _dragged = false;

  @override
  void initState() {
    super.initState();
    _loadSavedPosition();
  }

  Future<void> _loadSavedPosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final x = prefs.getDouble(_kPosXKey);
      final y = prefs.getDouble(_kPosYKey);
      if (x != null && y != null && mounted) {
        setState(() => _pos = Offset(x, y));
      }
    } catch (_) {}
  }

  Future<void> _savePosition(Offset p) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kPosXKey, p.dx);
      await prefs.setDouble(_kPosYKey, p.dy);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authStateProvider).asData?.value != null;

    // Once signed in, fire the (self-throttling) store-review prompt once.
    if (signedIn && !_reviewChecked) {
      _reviewChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        StoreReviewService.maybePrompt();
      });
    }

    return Stack(
      children: [
        widget.child,
        if (signedIn)
          LayoutBuilder(
            builder: (context, constraints) {
              final maxX = constraints.maxWidth - _size;
              final maxY = constraints.maxHeight - _size;
              // Default position: bottom-right, above the nav bar.
              final pos = _pos ??
                  Offset(
                    (maxX - 12).clamp(0.0, maxX),
                    (maxY - 90).clamp(0.0, maxY),
                  );
              final clamped = Offset(
                pos.dx.clamp(0.0, maxX < 0 ? 0.0 : maxX),
                pos.dy.clamp(0.0, maxY < 0 ? 0.0 : maxY),
              );
              return Positioned(
                left: clamped.dx,
                top: clamped.dy,
                child: GestureDetector(
                  onPanStart: (_) => _dragged = false,
                  onPanUpdate: (d) {
                    _dragged = true;
                    setState(() {
                      _pos = Offset(
                        (clamped.dx + d.delta.dx).clamp(0.0, maxX),
                        (clamped.dy + d.delta.dy).clamp(0.0, maxY),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    if (_pos != null) _savePosition(_pos!);
                  },
                  onTap: () {
                    // Ignore the tap that ends a drag.
                    if (_dragged) {
                      _dragged = false;
                      return;
                    }
                    appRouter.push('/feedback');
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
          color: const Color(0xFF1C1C1E),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: const Icon(
          Icons.support_agent_rounded,
          color: Colors.white,
          size: 22,
        ),
      ),
    );
  }
}

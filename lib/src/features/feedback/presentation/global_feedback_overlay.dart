import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/store_review_service.dart';
import '../../auth/data/auth_repository.dart';

/// Wraps the whole app so a small support/feedback button floats on top of
/// EVERY screen (player, coach, admin, super-admin) once the user is signed
/// in. Hidden on login/onboarding (no authenticated user). Also fires the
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
          Positioned(
            // Bottom-right, just above the bottom navigation bar so it sits out
            // of the way of page content instead of floating over the middle.
            bottom: 70,
            right: 12,
            child: SafeArea(
              child: Material(
                color: Colors.transparent,
                child: _SupportBubble(
                  // The overlay lives ABOVE the router's Navigator (it wraps
                  // the router output in MaterialApp.router's builder), so
                  // there's no Navigator in this context to push onto — that's
                  // why tapping did nothing. Navigate via the global router.
                  onTap: () => appRouter.push('/feedback'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SupportBubble extends StatelessWidget {
  final VoidCallback onTap;
  const _SupportBubble({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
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

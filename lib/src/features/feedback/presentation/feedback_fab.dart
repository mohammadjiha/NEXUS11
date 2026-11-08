import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';

import '../../../core/design/app_glyph.dart';
import 'feedback_screen.dart';

/// Small floating action button that opens the app-wide feedback / support
/// form. Dropped into the player, coach, admin and super-admin shells so it's
/// reachable from every screen. Kept visually light (mini FAB) so it doesn't
/// collide with each shell's own primary actions.
class FeedbackFab extends StatelessWidget {
  const FeedbackFab({super.key});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'feedback_fab',
      mini: true,
      backgroundColor: Hp.ink,
      foregroundColor: Colors.white,
      elevation: 3,
      tooltip: 'fb_title_tooltip',
      onPressed: () => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(builder: (_) => const FeedbackScreen()),
      ),
      child: const AppGlyph(PhosphorIconsDuotone.headset),
    );
  }
}

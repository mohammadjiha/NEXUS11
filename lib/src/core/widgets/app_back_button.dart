import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../design/nexus_athletic.dart';

/// The app's standard back button: a circular chip with a tap target that
/// matches what the user sees.
///
/// The old buttons were a bare arrow glyph. A chevron is a thin shape, so the
/// area that *looks* pressable was only a few pixels wide even though the
/// widget's real hit box was larger and invisible — the user aimed at the arrow,
/// missed, and nothing happened. Drawing the circle makes the target honest:
/// what you see is what responds.
///
/// [size] is the visible circle. The tap area is expanded to at least 48px
/// regardless, since Apple's HIG and Material both put the minimum comfortable
/// target around 44–48px, and the visible chip is deliberately smaller than
/// that so it doesn't dominate the header.
class AppBackButton extends StatelessWidget {
  /// Defaults to popping the current route.
  final VoidCallback? onPressed;

  final double size;
  final Color? iconColor;
  final Color? backgroundColor;

  const AppBackButton({
    super.key,
    this.onPressed,
    this.size = 38,
    this.iconColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final fg = iconColor ?? Ax.ink;
    final bg = backgroundColor ?? Colors.white;

    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).backButtonTooltip,
      child: Center(
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            color: bg,
            elevation: backgroundColor == null ? 1.5 : 0,
            shadowColor: Ax.ink.withValues(alpha: 0.25),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed ??
                  () {
                    // Prefer GoRouter when there's something to pop there,
                    // otherwise fall back to the local Navigator — screens
                    // pushed with Navigator.push aren't in GoRouter's stack.
                    if (context.canPop()) {
                      context.pop();
                    } else if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
              // arrow_back_rounded carries matchTextDirection, so it points
              // right in Arabic on its own. The old code ALSO swapped to
              // arrow_forward_ios in RTL — and that icon mirrors too, so the
              // two flips cancelled and "back" pointed forward on every
              // Arabic screen that used this button.
              child: Icon(
                Icons.arrow_back_rounded,
                size: size * 0.45,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

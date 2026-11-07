import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../widgets/pressable.dart';
import 'nexus_tokens.dart';

part 'nexus_components/nx_card.dart';
part 'nexus_components/nx_choice.dart';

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

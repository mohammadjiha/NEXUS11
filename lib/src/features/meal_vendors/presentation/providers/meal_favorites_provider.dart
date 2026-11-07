import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';

/// The dishes this player hearted — users/{uid}.favoriteMeals, a list of
/// vendorProducts ids.
///
/// On the user document rather than in a subcollection: it is a short list
/// of ids, read by one screen of one person, and the market already watches
/// nothing else of theirs. Written with arrayUnion / arrayRemove only, so two
/// phones hearting at once cannot overwrite each other, and never through
/// UserModel.toMap() — a staff member saving a player's profile must not be
/// able to wipe it.
final mealFavoritesProvider = StreamProvider.autoDispose<Set<String>>((ref) {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return Stream.value(const <String>{});
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .map(
        (d) => ((d.data()?['favoriteMeals'] as List?) ?? const [])
            .map((e) => '$e')
            .toSet(),
      );
});

Future<void> setMealFavorite(String productId, bool on) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null || productId.isEmpty) return;
  await FirebaseFirestore.instance.collection('users').doc(uid).update({
    'favoriteMeals': on
        ? FieldValue.arrayUnion([productId])
        : FieldValue.arrayRemove([productId]),
  });
}

/// A heart for one dish. [onImage] gives it its own dark disc, for sitting on
/// a photo; otherwise it is a plain icon.
class MealFavoriteHeart extends ConsumerWidget {
  const MealFavoriteHeart({
    super.key,
    required this.productId,
    this.onImage = false,
    this.size,
  });

  final String productId;
  final bool onImage;
  final double? size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(mealFavoritesProvider).asData?.value.contains(productId) ?? false;
    final icon = Icon(
      on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      size: size ?? 16.sp,
      color: on ? Ax.danger : (onImage ? Colors.white : Ax.muted),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        setMealFavorite(productId, !on);
      },
      child: onImage
          ? Container(
              padding: EdgeInsets.all(1.4.w),
              decoration: BoxDecoration(
                color: on ? Colors.white : Ax.ink.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: icon,
            )
          : Padding(padding: EdgeInsets.all(1.w), child: icon),
    );
  }
}

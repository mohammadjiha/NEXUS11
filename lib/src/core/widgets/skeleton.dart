import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

/// Grey blocks in the shape of the content that is coming, instead of a
/// spinner in the middle of an empty screen.
///
/// WHY NOT A SPINNER
/// ─────────────────
/// A spinner says "wait" and nothing else: not how long, not what for, not
/// where on the page anything will appear. The screen arrives all at once
/// and everything moves. A skeleton says "a card goes here, with a title
/// this wide" — so when the data lands nothing jumps, and the wait reads as
/// the page loading rather than the app being stuck.
///
/// WHY NOT THE shimmer PACKAGE
/// ───────────────────────────
/// It is one AnimationController and a gradient. A dependency for that means
/// another package in the lockfile, another thing to keep current, and
/// another author's idea of the right colours. This is forty lines and uses
/// the palette the rest of the app already uses.
class Skeleton extends StatefulWidget {
  /// A line of text. [w] is a FRACTION of the available width, because a
  /// skeleton line should be roughly as long as the text it stands in for —
  /// a full-width block where a short title goes reads as a different layout.
  const Skeleton.line({super.key, double w = 1, double h = 12})
      : width = w,
        height = h,
        radius = 6,
        _fractional = true;

  /// A card, a thumbnail, an avatar. [width] is absolute.
  const Skeleton.box({
    super.key,
    required this.width,
    required this.height,
    this.radius = 14,
  }) : _fractional = false;

  final double width;
  final double height;
  final double radius;

  /// Whether [width] is a fraction of the parent or a real measurement.
  ///
  /// Carried explicitly rather than inferred from the radius. Inferring it
  /// meant a box that happened to want a 6pt corner would silently start
  /// treating its width as a percentage — a field being read as a flag it
  /// was never meant to be.
  final bool _fractional;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // A line does not know how wide its column is, so it takes a share of
        // whatever it is given; hard-coding one would make the skeleton stop
        // matching the layout the moment the layout changed. Unbounded width
        // has no share to take, so it falls back to something sane rather
        // than throwing.
        final w = widget._fractional
            ? (constraints.maxWidth.isFinite
                ? constraints.maxWidth * widget.width
                : 40.w)
            : widget.width;
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            // A band of lighter grey travelling across a darker one. Kept
            // narrow and low-contrast: this is meant to read as "not ready
            // yet", not to compete with the content that replaces it.
            final t = _c.value;
            return Container(
              width: w,
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                gradient: LinearGradient(
                  begin: Alignment(-1 - 2 * (1 - t), 0),
                  end: Alignment(1 - 2 * (1 - t) + 1, 0),
                  colors: const [
                    Color(0xFFEDEDF0),
                    Color(0xFFF7F7F9),
                    Color(0xFFEDEDF0),
                  ],
                  stops: const [0.35, 0.5, 0.65],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// A placeholder shaped like one workout card: icon, two lines of text.
///
/// Lives here rather than in the screen so every list that shows workout
/// cards waits the same way. A loading state that differs per screen is a
/// second layout to keep in step with the first.
class SkeletonWorkoutCard extends StatelessWidget {
  const SkeletonWorkoutCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Row(
        children: [
          Skeleton.box(width: 11.w, height: 11.w, radius: 3.4.w),
          SizedBox(width: 3.4.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Not full width: a title that fills the row is a paragraph,
                // and the eye reads the difference.
                const Skeleton.line(w: 0.55, h: 14),
                SizedBox(height: 1.h),
                const Skeleton.line(w: 0.34, h: 11),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [n] workout cards, for a list that has not arrived.
class SkeletonWorkoutList extends StatelessWidget {
  const SkeletonWorkoutList({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(count, (_) => const SkeletonWorkoutCard()),
    );
  }
}

/// One row of a plain list: a round avatar and two lines.
///
/// Covers most of the app's waiting — player lists, message lists, order
/// lists, notification lists. A circle where a face or an icon goes, a title
/// and a subtitle. Anything more specific per screen is a second layout to
/// keep in step with the first, for a state that lasts a second.
class SkeletonListTile extends StatelessWidget {
  const SkeletonListTile({super.key, this.dense = false});

  /// A tighter row, for lists whose real rows are tight.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final d = dense ? 9.w : 11.w;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 0.9.h : 1.2.h),
      child: Row(
        children: [
          Skeleton.box(width: d, height: d, radius: d / 2),
          SizedBox(width: 3.4.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Skeleton.line(w: 0.5, h: 13),
                SizedBox(height: 0.9.h),
                const Skeleton.line(w: 0.3, h: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A screen's worth of list rows, centred in whatever space it is given.
///
/// The drop-in for `Center(child: CircularProgressIndicator())` on a list
/// screen: same place in the tree, same single expression, but it holds the
/// space the list will need instead of a dot in the middle of nothing.
class SkeletonListPage extends StatelessWidget {
  const SkeletonListPage({super.key, this.count = 6, this.padding});

  final int count;
  final EdgeInsetsGeometry? padding;

  /// WHY THIS MEASURES ITS PARENT INSTEAD OF TRUSTING IT
  /// ───────────────────────────────────────────────────
  /// A vertical ListView placed where height is unbounded — a Column inside a
  /// SingleChildScrollView, which is how profile_screen builds its body —
  /// throws "Vertical viewport was given unbounded height". The throw does not
  /// stay local: every ancestor up to the Scaffold then fails to lay out, so
  /// the screen paints nothing AND cannot be tapped ("Cannot hit test a render
  /// box with no size"). Roughly thirty exceptions a frame, for as long as the
  /// data is loading.
  ///
  /// `shrinkWrap: true` fixes that case and would be wrong as a blanket
  /// default: in a BOUNDED parent it sizes to its children instead of filling
  /// the space, and since the physics below never scroll, a count taller than
  /// the viewport would overflow with no way to reach the bottom.
  ///
  /// A constructor flag would put the choice on the caller — and there are
  /// ~57 call sites, so that is 57 chances to get it wrong and one more
  /// blank screen each time somebody wraps a loading view in a scroll view
  /// later. The constraints already carry the answer, so this asks them.
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        shrinkWrap: !constraints.hasBoundedHeight,
        // Never scrollable: this stands in for content that has not loaded, and
        // a skeleton that scrolls invites the player to pull on a list that is
        // not there yet.
        physics: const NeverScrollableScrollPhysics(),
        padding:
            padding ?? EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
        itemCount: count,
        itemBuilder: (_, _) => const SkeletonListTile(),
      ),
    );
  }
}

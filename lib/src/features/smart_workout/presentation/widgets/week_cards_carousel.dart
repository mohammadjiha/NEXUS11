import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';

/// The week's workouts as cards side by side, swiped through, with a dot
/// per card under them. The next card peeks in at the edge, which is what
/// says there is more to swipe to.
///
/// A row rather than a PageView: a PageView needs a fixed height, and the
/// cards differ (a done card has no exercise list). IntrinsicHeight gives
/// them all the tallest one's height so the row reads as one set.
class WeekCardsCarousel extends StatefulWidget {
  const WeekCardsCarousel({
    super.key,
    required this.cards,
    required this.cardWidth,
    this.gap = 12,
  });

  final List<Widget> cards;
  final double cardWidth;
  final double gap;

  @override
  State<WeekCardsCarousel> createState() => _WeekCardsCarouselState();
}

class _WeekCardsCarouselState extends State<WeekCardsCarousel> {
  final _controller = ScrollController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final step = widget.cardWidth + widget.gap;
      final p = (_controller.offset / step).round();
      final page = p.clamp(0, widget.cards.length - 1);
      if (page != _page) setState(() => _page = page);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.cards.length;
    return Column(
      children: [
        SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          // Room for the cards' shadow, which a scroll view would clip.
          padding: EdgeInsets.fromLTRB(4.4.w, 0.6.h, 4.4.w, 1.6.h),
          physics: const BouncingScrollPhysics(),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < n; i++) ...[
                  SizedBox(width: widget.cardWidth, child: widget.cards[i]),
                  if (i < n - 1) SizedBox(width: widget.gap),
                ],
              ],
            ),
          ),
        ),
        if (n > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < n; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == _page ? 4.6.w : 1.6.w,
                  height: 1.6.w,
                  margin: EdgeInsets.symmetric(horizontal: 0.8.w),
                  decoration: BoxDecoration(
                    color: i == _page ? Ax.orange : Ax.faint,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

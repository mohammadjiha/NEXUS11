import 'package:flutter/widgets.dart';

/// A header that stays put while the page scrolls beneath it.
///
/// The header takes the height it needs (unbounded, so a Column header does
/// not stretch to the whole screen). The body starts [overlap] above the
/// header's bottom edge — pass the header's corner radius, so content slides
/// under the rounded corners instead of being cut off on a straight line —
/// and give the scrollable at least that much top padding. The header is
/// painted last, so its shadow falls on the cards scrolling under it.
class PinnedHeader extends StatelessWidget {
  const PinnedHeader({
    super.key,
    required this.header,
    required this.body,
    this.overlap = 0,
  });

  final Widget header;
  final Widget body;
  final double overlap;

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _PinnedHeaderDelegate(overlap),
      children: [
        LayoutId(id: _PinnedHeaderDelegate.body, child: body),
        LayoutId(id: _PinnedHeaderDelegate.header, child: header),
      ],
    );
  }
}

class _PinnedHeaderDelegate extends MultiChildLayoutDelegate {
  _PinnedHeaderDelegate(this.overlap);

  static const header = 'header';
  static const body = 'body';

  final double overlap;

  @override
  void performLayout(Size size) {
    final headerHeight = layoutChild(
      header,
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    ).height;
    final top = (headerHeight - overlap).clamp(0.0, size.height).toDouble();
    layoutChild(
      body,
      BoxConstraints.tight(Size(size.width, size.height - top)),
    );
    positionChild(body, Offset(0, top));
    positionChild(header, Offset.zero);
  }

  @override
  bool shouldRelayout(_PinnedHeaderDelegate oldDelegate) =>
      oldDelegate.overlap != overlap;
}

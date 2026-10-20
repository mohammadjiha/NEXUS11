import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';

/// Plain vertical bars with the value over each and its label under it —
/// enough for "this month against the last ones" without a chart package.
class SaBarChart extends StatelessWidget {
  const SaBarChart({
    super.key,
    required this.values,
    required this.labels,
    this.valueText,
    this.color = Ax.orange,
    this.height,
  });

  final List<double> values;
  final List<String> labels;
  final String Function(double)? valueText;
  final Color color;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final maxV = values.isEmpty ? 0.0 : values.reduce(math.max);
    final h = height ?? 16.h;
    return SizedBox(
      height: h + 6.h,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 1.w),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        valueText?.call(values[i]) ?? values[i].toStringAsFixed(0),
                        style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink),
                      ),
                    ),
                    SizedBox(height: 0.4.h),
                    Container(
                      height: maxV <= 0 ? 2 : math.max(2, h * values[i] / maxV),
                      decoration: BoxDecoration(
                        color: i == values.length - 1
                            ? color
                            : color.withValues(alpha: 0.45),
                        borderRadius:
                            BorderRadius.vertical(top: Radius.circular(1.5.w)),
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      i < labels.length ? labels[i] : '',
                      maxLines: 1,
                      style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A horizontal "funnel" of counts, each bar as wide as its share of the
/// first.
class SaFunnel extends StatelessWidget {
  const SaFunnel({super.key, required this.rows});

  /// (label, count, colour)
  final List<(String, int, Color)> rows;

  @override
  Widget build(BuildContext context) {
    final top = rows.isEmpty ? 0 : rows.map((r) => r.$2).reduce(math.max);
    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: EdgeInsets.only(bottom: 0.8.h),
            child: Row(children: [
              SizedBox(
                width: 26.w,
                child: Text(r.$1,
                    style: TextStyle(fontSize: 13.5.sp, color: Ax.ink)),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) => Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      height: 2.6.h,
                      width: top <= 0
                          ? 2
                          : math.max(2, c.maxWidth * r.$2 / top),
                      decoration: BoxDecoration(
                        color: r.$3,
                        borderRadius: BorderRadius.circular(1.5.w),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Text('${r.$2}',
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink)),
            ]),
          ),
      ],
    );
  }
}

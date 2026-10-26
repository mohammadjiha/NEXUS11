import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/app_tour/tour_spotlight.dart';
import 'package:sizer/sizer.dart';

void main() {
  testWidgets('only the lit button takes the tap', (t) async {
    L.code = 'ar';
    final key = GlobalKey();
    var lit = 0, other = 0, skipped = 0;
    await t.pumpWidget(Sizer(
      builder: (_, _, _) => MaterialApp(
        home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
            Column(children: [
              TextButton(onPressed: () => other++, child: const Text('other')),
              const SizedBox(height: 300),
              TextButton(key: key, onPressed: () => lit++, child: const Text('lit')),
            ]),
            Positioned.fill(
              child: TourSpotlight(
                target: key,
                title: 'اضغط',
                body: 'هون',
                onSkip: () => skipped++,
              ),
            ),
          ]),
        ),
      ),
    ));
    await t.pump();
    await t.pump();
    await t.tap(find.text('other'), warnIfMissed: false);
    await t.tap(find.text('lit'));
    await t.tap(find.text('تخطّي الجولة'));
    expect((lit, other, skipped), (1, 0, 1));
  });

  testWidgets('a step with its own button holds the target too', (t) async {
    L.code = 'ar';
    final key = GlobalKey();
    var lit = 0, go = 0;
    await t.pumpWidget(Sizer(
      builder: (_, _, _) => MaterialApp(
        home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
            Center(child: TextButton(key: key, onPressed: () => lit++, child: const Text('lit'))),
            Positioned.fill(
              child: TourSpotlight(
                target: key,
                title: 'تمام',
                body: 'هيك',
                targetTappable: false,
                action: FilledButton(onPressed: () => go++, child: const Text('كمّل')),
              ),
            ),
          ]),
        ),
      ),
    ));
    await t.pump();
    await t.pump();
    await t.tap(find.text('lit'), warnIfMissed: false);
    await t.tap(find.text('كمّل'));
    expect((lit, go), (0, 1));
  });

  testWidgets('a target that is not on screen still gets its card', (t) async {
    L.code = 'ar';
    var skipped = 0, opened = 0;
    await t.pumpWidget(Sizer(
      builder: (_, _, _) => MaterialApp(
        home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
            Positioned.fill(
              child: TourSpotlight(
                // Never laid out: a tab the bar doesn't draw right now.
                target: GlobalKey(),
                title: 'اضغط',
                body: 'هون',
                onSkip: () => skipped++,
                lostAction: TextButton(
                    onPressed: () => opened++, child: const Text('افتحها')),
              ),
            ),
          ]),
        ),
      ),
    ));
    await t.pump();
    // Not at once: a tab that is opening is given its moment.
    expect(find.text('اضغط'), findsNothing);
    await t.pump(kTourTargetGrace);
    await t.pump();
    await t.tap(find.text('افتحها'));
    await t.tap(find.text('تخطّي الجولة'));
    expect((opened, skipped), (1, 1));
  });
}

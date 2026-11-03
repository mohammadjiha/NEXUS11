import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';

/// One day's body snapshot, written by BodyMetricsNotifier._saveData.
class MetricDay {
  const MetricDay({
    required this.date,
    required this.weight,
    required this.bmi,
  });

  final DateTime date;
  final double weight;
  final double bmi;

  /// WHO categories. Returned as a plain enum so the UI picks the colour and
  /// the wording; this file has no opinion about either.
  BmiBand get band {
    if (bmi <= 0) return BmiBand.unknown;
    if (bmi < 18.5) return BmiBand.under;
    if (bmi < 25) return BmiBand.normal;
    return BmiBand.over;
  }
}

enum BmiBand { unknown, under, normal, over }

/// The player's dated body snapshots, oldest first.
///
/// Reads the dated documents inside users/{uid}/metrics — the ones whose id is
/// a yyyy-MM-dd date. body_composition lives in the same collection and is
/// filtered out here by that id shape, which is also why the write side uses
/// dates as ids: it keeps history inside a subcollection firestore.rules
/// already covers.
///
/// This history only starts from the release that introduced the write, so an
/// existing player sees an empty calendar until their next weigh-in. The screen
/// says so rather than rendering a blank grid that looks broken.
final metricHistoryProvider = StreamProvider<List<MetricDay>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null || uid.isEmpty) return Stream.value(const []);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('metrics')
      // Bounded: a year of daily entries is far more than any chart shows, and
      // an unbounded subcollection read is exactly the kind of query that gets
      // expensive quietly.
      .limit(400)
      .snapshots()
      .map((snap) {
        final days = <MetricDay>[];
        for (final doc in snap.docs) {
          final date = DateTime.tryParse(doc.id);
          // Skips body_composition and anything else that isn't a date.
          if (date == null) continue;

          final data = doc.data();
          final weight = (data['weight'] as num?)?.toDouble() ?? 0;
          if (weight <= 0) continue;

          days.add(
            MetricDay(
              date: date,
              weight: weight,
              bmi: (data['bmi'] as num?)?.toDouble() ?? 0,
            ),
          );
        }
        days.sort((a, b) => a.date.compareTo(b.date));
        return days;
      });
});

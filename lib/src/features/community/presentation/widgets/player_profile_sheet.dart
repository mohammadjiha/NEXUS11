import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../../profile/data/avatar_catalog.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';

/// One gym member, as another gym member may see them.
///
/// WHY A SHEET AND NOT A SCREEN
/// ────────────────────────────
/// You arrive from a ranked list and you are going straight back to it. A
/// screen means a back button, a full transition and a lost scroll position,
/// for a question a glance answers. The sheet slides over the list, and the
/// list is still exactly where it was when it closes.
///
/// WHY IT LOOKS LIKE THE PROFILE SCREEN
/// ────────────────────────────────────
/// Every measurement here is lifted from profile_screen.dart: the squircle
/// avatar frame at 34% radius riding high over the header, the name at w900
/// with -0.8 letter-spacing, and the four-across stat row with 1px hairlines
/// and 5.h fill dividers. A player should recognise what they are looking at
/// without learning a second layout: this is a profile with fewer things on
/// it, not a different kind of page.
///
/// Three deliberate departures. There is no dark cover panel — the header
/// band is see-through, so the leaderboard you tapped stays visible behind
/// the profile you opened from it. There are no tabs, because every tab but
/// one would open on nothing. And every
/// type size runs one step above the profile screen's — the sheet is read at
/// a glance and then dismissed, so it is set to be legible without being
/// studied. That last one is the only place the two screens disagree: if
/// profile_screen is ever brought up to match, these sizes are what to copy.
///
/// WHAT IS NOT HERE
/// ────────────────
/// Weight, body fat, height, age, phone, email, subscription. Not hidden —
/// ABSENT. This reads publicProfiles, a document that holds a name, a picture
/// and some numbers and nothing else, so there is nothing sensitive in it to
/// leak. A hidden field becomes a visible one with a single wrong line; a
/// field that was never written cannot.
class PlayerProfileSheet extends ConsumerWidget {
  const PlayerProfileSheet({super.key, required this.uid, this.rank});

  final String uid;

  /// Their position in the list this was opened from, when there is one.
  ///
  /// Passed in rather than computed: the sheet reads one document, and working
  /// a rank out here would mean reading the whole gym back — the exact query
  /// this collection exists to avoid.
  final int? rank;

  static Future<void> show(BuildContext context, String uid, {int? rank}) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PlayerProfileSheet(uid: uid, rank: rank),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(_publicProfileProvider(uid));

    // Transparent, not white: the header band shows straight through to the
    // leaderboard, which it can only do if nothing opaque is painted behind
    // it first. Every state supplies its own background instead.
    return Container(
      constraints: BoxConstraints(maxHeight: 82.h),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      clipBehavior: Clip.antiAlias,
      child: snap.when(
        data: (data) =>
            data == null ? _onWhite(_gone()) : _body(context, data),
        loading: () => _onWhite(_loading()),
        error: (_, _) => _onWhite(_gone()),
      ),
    );
  }

  Widget _onWhite(Widget child) =>
      Container(width: double.infinity, color: Colors.white, child: child);

  // ── States ────────────────────────────────────────────────────────────────

  Widget _loading() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _grabber(onInk: false),
          SizedBox(height: 2.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            child: const SkeletonListTile(),
          ),
          SizedBox(height: 5.h),
        ],
      );

  /// A profile that is not there.
  ///
  /// A member who left the gym keeps their place in somebody's already-open
  /// list until it refreshes, so this is reachable by an ordinary tap — not a
  /// failure, and not worth a failure's tone.
  Widget _gone() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _grabber(onInk: false),
          SizedBox(height: 3.h),
          AppGlyph(PhosphorIconsDuotone.userMinus,
              size: 30.sp, color: Hp.line),
          SizedBox(height: 1.5.h),
          Text(
            L.t('This member is no longer in your gym',
                'هذا العضو ما عاد بناديك'),
            style: TextStyle(fontSize: 16.sp, color: Hp.muted),
          ),
          SizedBox(height: 6.h),
        ],
      );

  Widget _grabber({required bool onInk}) => Padding(
        padding: EdgeInsets.only(top: 1.2.h, bottom: 0.4.h),
        child: Center(
          child: Container(
            width: 10.w,
            height: 0.5.h,
            decoration: BoxDecoration(
              color: onInk ? Colors.white54 : Hp.line,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
      );

  // ── Body ──────────────────────────────────────────────────────────────────

  Widget _body(BuildContext context, Map<String, dynamic> d) {
    final name = (d['name'] as String? ?? '').trim();
    final records = _records(d['personalRecords']);
    final since = _joined(d);

    final head = Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The avatar rides high, a little over half of it up in the
                // clear band — profile_screen's proportion, kept even though
                // there is no longer a panel to straddle. The band's height
                // is what makes the room; the translate is paint-only, so
                // raising it further without that height would carry it off
                // the top of the sheet.
                //
                // It clears the grabber without needing to: the grabber is
                // centred and the avatar is at the start edge, so they never
                // share horizontal space.
                Transform.translate(
                  offset: Offset(0, -5.8.h),
                  child: _avatarFrame(name, d),
                ),
                // Follows the avatar up by 1.h — not the full 1.3.h — so the
                // gap under the picture grows slightly instead of the name
                // chasing it and closing up.
                Transform.translate(
                  offset: Offset(0, -4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 21, not the 24 it was: a long name is the common case
                      // here, not the exception — this list is full of triple
                      // Arabic names. Two lines and an ellipsis are still the
                      // backstop, but at 24 the backstop was doing the work,
                      // and a name that ends in "…" is a name got wrong.
                      Text(
                        name.isEmpty ? L.t('Player', 'لاعب') : name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Hp.display.copyWith(fontSize: 19.sp),
                      ),
                      if (since != null) ...[
                        SizedBox(height: 0.2.h),
                        Text(
                          L.t('Member since $since', 'عضو منذ $since'),
                          style: Hp.body.copyWith(color: Hp.muted),
                        ),
                      ],
                      if (rank != null) ...[
                        SizedBox(height: 1.2.h),
                        _chip(
                          L.t('Rank $rank', 'المركز $rank'),
                          Hp.orangeBg,
                          Hp.orangeText,
                        ),
                      ],
                      // «رفيق تمرين نشط» — set by the buddy functions only
                      // when both buddies chose to show it. No name, no count.
                      if (d['buddyBadge'] == true) ...[
                        SizedBox(height: 1.2.h),
                        _chip(
                          L.t('Active workout buddy', 'رفيق تمرين نشط'),
                          Hp.goodBg,
                          Hp.goodText,
                        ),
                      ],
                      SizedBox(height: 1.6.h),
                    ],
                  ),
                ),
              ],
            ),
          );

    // Stat row — profile_screen's, four across with hairline rules.
    final stats = Transform.translate(
            offset: Offset(0, -4.h),
            // An inset panel, not a band ruled edge to edge: the two
            // full-width hairlines cut the sheet in half.
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 4.8.w),
              padding: EdgeInsets.symmetric(vertical: NxSpace.xxs),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: NxRadius.lgAll,
              ),
              child: Row(
                children: [
                  _stat('${d['totalWorkouts'] ?? 0}',
                      L.t('Workouts', 'تمارين')),
                  _divider(),
                  _stat('${d['currentStreak'] ?? 0}', L.t('Streak', 'تتابع')),
                  _divider(),
                  // Trophies are the app's orange (the cup icons, the +11
                  // cup screen) — green here said "success", not "cups".
                  _stat('${d['trophies'] ?? 0}', L.t('Cups', 'كؤوس'),
                      valColor: Hp.orangeText),
                  _divider(),
                  _stat('${d['strengthPoints'] ?? 0}', L.t('Strength', 'قوة')),
                ],
              ),
            ),
          );

    final prs = Transform.translate(
            offset: Offset(0, -4.h),
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.8.w, 2.4.h, 4.8.w, 4.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Personal records', 'الأرقام القياسية'),
                    style: Hp.title,
                  ),
                  SizedBox(height: 1.4.h),
                  if (records.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(NxSpace.md),
                      decoration: BoxDecoration(
                        color: Hp.fill,
                        borderRadius: NxRadius.lgAll,
                      ),
                      child: Row(
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.barbell,
                            size: NxIconSize.sm,
                            color: Hp.faint,
                          ),
                          SizedBox(width: NxSpace.xs),
                          Text(
                            L.t('No lifts logged yet', 'ما سجّل أرقام بعد'),
                            style: Hp.body.copyWith(color: Hp.muted),
                          ),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < records.length; i++)
                      _recordRow(records[i], isLast: i == records.length - 1),
                ],
              ),
            ),
          );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _clearHeader(),
          // Everything below the header carries its own white ground — the
          // sheet itself paints nothing. Its top edge IS the header's bottom
          // edge, so the avatar, translated up out of this box, hangs over
          // the see-through band instead of being buried by it.
          Container(
            width: double.infinity,
            // Rounded top: the white used to begin with a hard straight edge
            // across the leaderboard, the one square corner on the sheet.
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(NxRadius.sheet),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [head, stats, prs],
            ),
          ),
        ],
      ),
    );
  }

  /// The header band — nothing at all, now. Clear through to the leaderboard.
  ///
  /// It still occupies its full height: the avatar is translated up INTO this
  /// band, and the band's bottom edge is where the white below begins. Take
  /// the height away and the avatar has nothing to straddle.
  ///
  /// No colour, no blur, no clip. The rounded bottom corners went with the
  /// panel — a corner radius on something invisible rounds nothing.
  Widget _clearHeader() => SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.only(bottom: 5.5.h),
          child: _grabber(onInk: true),
        ),
      );

  // ── Pieces ────────────────────────────────────────────────────────────────

  /// The squircle avatar frame from profile_screen, without the edit badge or
  /// the presence dot — neither belongs on somebody else's profile.
  ///
  /// The orange is a filled shape with the picture inset on top, not a
  /// `Border.all`: a border paints inside the box, so a picture stacked over
  /// it would cover it.
  Widget _avatarFrame(String name, Map<String, dynamic> d) {
    final frame = 22.w;
    final inset = 1.1.w;
    final inner = frame - inset * 2;

    return Container(
      width: frame,
      height: frame,
      alignment: Alignment.center,
      // White frame with a navy shadow — the same as your own profile
      // now. Orange is for things you press, and this is not one.
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(frame * 0.34),
        boxShadow: Hp.heroShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(frame * 0.34 - inset),
        child: SizedBox(
          width: inner,
          height: inner,
          child: UserAvatar(
            // Square: the ClipRRect above supplies the shape, and a circle
            // inside it would clip twice and shrink again.
            size: inner,
            shape: BoxShape.rectangle,
            photoUrl: d['photoUrl'] as String?,
            avatarId: d['avatarId'] as String?,
            initials: name.isEmpty
                ? ''
                : String.fromCharCode(name.runes.first).toUpperCase(),
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, Color bg, Color fg) => Container(
        padding: EdgeInsets.symmetric(
          horizontal: NxSpace.sm,
          vertical: NxSpace.xxs,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          text,
          style: NxType.body.copyWith(fontWeight: NxType.strong, color: fg),
        ),
      );

  Widget _stat(String val, String lbl, {Color? valColor}) => Expanded(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 1.5.h, horizontal: 1.w),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  val,
                  style: Hp.title.copyWith(color: valColor ?? Hp.ink),
                ),
              ),
              SizedBox(height: 0.3.h),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  lbl,
                  style: Hp.caption,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _divider() =>
      Container(width: 1, height: 8.w, color: Hp.line);

  Widget _recordRow(MapEntry<String, double> r, {required bool isLast}) {
    final kg = r.value % 1 == 0 ? r.value.toInt().toString() : '${r.value}';
    return Container(
      padding: EdgeInsets.symmetric(vertical: 1.2.h),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: Hp.line, width: 0.5),
              ),
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.barbell,
                size: 16.sp, color: Hp.orangeText),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              // Stored raw, shown clean: every library name carries a
              // " Video Exercise Guide" tail, and this is a person's record,
              // not a catalogue entry.
              cleanExerciseName(r.key),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
                color: Hp.ink,
              ),
            ),
          ),
          SizedBox(width: 2.w),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: kg,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
                TextSpan(
                  text: ' ${L.t('kg', 'كغم')}',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Data ──────────────────────────────────────────────────────────────────

  /// personalRecords, heaviest first.
  ///
  /// syncPublicProfile already caps the map at five and sorts it, but a
  /// Firestore map has no order once it is read back — so it is sorted again
  /// here rather than trusting the shape it arrived in.
  static List<MapEntry<String, double>> _records(dynamic raw) {
    if (raw is! Map) return const [];
    final out = <MapEntry<String, double>>[];
    raw.forEach((k, v) {
      final n = v is num ? v.toDouble() : double.tryParse('$v');
      if (n != null && n > 0) out.add(MapEntry('$k', n));
    });
    out.sort((a, b) => b.value.compareTo(a.value));
    return out;
  }

  /// Month and year, in the app's language.
  ///
  /// Spelled out here rather than handed to `DateFormat('MMM yyyy', 'ar')`
  /// to keep the Levantine month names, which intl's `ar` symbols don't use.
  static const _monthsEn = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _monthsAr = [
    'كانون الثاني', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران',
    'تموز', 'آب', 'أيلول', 'تشرين الأول', 'تشرين الثاني', 'كانون الأول',
  ];

  String? _joined(Map<String, dynamic> d) {
    final v = d['joinedAt'];
    final dt = v is Timestamp
        ? v.toDate()
        : (v is String ? DateTime.tryParse(v) : null);
    if (dt == null) return null;
    final m = (L.isAr ? _monthsAr : _monthsEn)[dt.month - 1];
    return '$m ${dt.year}';
  }
}

/// One public profile, by uid.
///
/// autoDispose: a sheet is opened, read once and closed, and a listener per
/// player tapped would outlive every one of them.
final _publicProfileProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, uid) {
  return FirebaseFirestore.instance
      .collection('publicProfiles')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? d.data() : null);
});

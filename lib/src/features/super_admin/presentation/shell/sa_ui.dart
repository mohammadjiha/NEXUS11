import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Super Admin, in the player's "clean athletic" look: ice ground, white cards,
// one navy hero per screen, orange for actions.
// ─────────────────────────────────────────────────────────────────────────────

/// Navy header used at the top of every Super Admin tab.
class SaHero extends StatelessWidget {
  const SaHero({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Optional content under the title (numbers, a search field…).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(5.w, top + 1.6.h, 5.w, 2.4.h),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
        boxShadow: Ax.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SUPER ADMIN',
                      style: TextStyle(
                        color: Ax.orange,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      title,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21.sp,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: Ax.onHeroMuted,
                          fontSize: 14.sp,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (child != null) ...[SizedBox(height: 1.8.h), child!],
        ],
      ),
    );
  }
}

/// A number on the navy hero.
class SaHeroStat extends StatelessWidget {
  const SaHeroStat(this.value, this.label, {super.key});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 2.w),
      decoration: BoxDecoration(
        color: Ax.heroRaised,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: Colors.white,
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp),
          ),
        ],
      ),
    ),
  );
}

class SaSectionTitle extends StatelessWidget {
  const SaSectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(1.w, 2.4.h, 1.w, 1.h),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Ax.ink,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// A tappable row inside a white card.
class SaTile extends StatelessWidget {
  const SaTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badge,
    this.color,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Shown as a red count pill when > 0.
  final int? badge;
  final Color? color;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Ax.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4.w),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.5.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Icon(icon, size: 16.sp, color: c),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
                    ),
                ],
              ),
            ),
            if (badge != null && badge! > 0)
              Container(
                margin: EdgeInsetsDirectional.only(end: 2.w),
                padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: Ax.danger,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${badge!}',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : Icon(Icons.chevron_right_rounded,
                        color: Ax.faint, size: 18.sp)),
          ],
        ),
      ),
    );
  }
}

/// A white card holding tiles, with hairlines between them.
class SaCard extends StatelessWidget {
  const SaCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    decoration: Ax.card,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1)
            const Divider(height: 1, thickness: 1, color: Ax.line),
        ],
      ],
    ),
  );
}

/// Search field on the hero.
class SaSearchField extends StatelessWidget {
  const SaSearchField({super.key, required this.onChanged, required this.hint});
  final ValueChanged<String> onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) => TextField(
    onChanged: onChanged,
    style: TextStyle(color: Colors.white, fontSize: 15.sp),
    cursorColor: Ax.orange,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Ax.onHeroMuted, fontSize: 14.5.sp),
      prefixIcon: const Icon(Icons.search_rounded, color: Ax.onHeroMuted),
      filled: true,
      fillColor: Ax.heroRaised,
      contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.5.w),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

/// A small coloured label.
class SaPill extends StatelessWidget {
  const SaPill(this.text, {super.key, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.5.sp,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    ),
  );
}

/// On/off switch in the player theme (the platform default rendered as a
/// black outline with a black thumb here).
class SaSwitch extends StatelessWidget {
  const SaSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Switch(
    value: value,
    onChanged: onChanged,
    thumbColor: const WidgetStatePropertyAll(Colors.white),
    trackColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.selected) ? Ax.orange : Ax.faint,
    ),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}

// ── Data ─────────────────────────────────────────────────────────────────────

/// config/security.deviceLockEnabled — the one switch AuthRepository reads
/// before binding or blocking any device. Missing = off.
final saDeviceLockProvider = StreamProvider.autoDispose<bool>((ref) {
  return FirebaseFirestore.instance
      .collection('config')
      .doc('security')
      .snapshots()
      .map((d) => d.data()?['deviceLockEnabled'] == true);
});

Future<void> saSetDeviceLock(bool on) => FirebaseFirestore.instance
    .collection('config')
    .doc('security')
    .set({
      'deviceLockEnabled': on,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

/// Every user, lightly: the Super Admin's people list and the home numbers
/// both read this one stream.
final saAllUsersProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance
          .collection('users')
          .snapshots()
          .map((s) => s.docs
              .where((d) => d.data()['deleted'] != true && d.data()['isDeleted'] != true)
              .map((d) => {...d.data(), 'uid': d.id})
              .toList());
    });

/// Every gym, whatever shape its document has.
///
/// NOT the service's allGymsStreamProvider: that one orders by createdAt, and
/// Firestore silently drops every document without the field from an ordered
/// query — which is how a gym written by an import script (قاما, GYM-2847)
/// went missing from the list. Older/imported gyms also use `gymName`/`code`
/// where the app writes `name`/`gymCode`; both are read here.
final saGymsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance.collection('gyms').snapshots().map((s) {
        final list = s.docs.map((d) => saNormalizeGym(d.id, d.data())).toList()
          ..sort((a, b) {
            final x = saDate(a['createdAt']), y = saDate(b['createdAt']);
            if (x == null && y == null) return '${a['name']}'.compareTo('${b['name']}');
            if (x == null) return 1;
            if (y == null) return -1;
            return y.compareTo(x);
          });
        return list;
      });
    });

Map<String, dynamic> saNormalizeGym(String id, Map<String, dynamic> d) {
  String? str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
  return {
    ...d,
    'id': id,
    'name': str(d['name']) ?? str(d['gymName']) ?? id,
    'gymCode': str(d['gymCode']) ?? str(d['code']) ?? '${d['gymCode'] ?? d['code'] ?? id}',
  };
}

final saVendorsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance
          .collection('vendors')
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
    });

/// Size of a live query — for the "needs your attention" counts.
final saCountProvider =
    StreamProvider.autoDispose.family<int, String>((ref, key) {
      final db = FirebaseFirestore.instance;
      final Query<Map<String, dynamic>> q = switch (key) {
        'feedback' => db.collection('feedback').where('status', isEqualTo: 'new'),
        'reports' => db.collection('contentReports').where('status', isEqualTo: 'open'),
        'devices' => db.collection('users').where('deviceChangeRequested', isEqualTo: true),
        'pro' => db.collection('proRequests').where('status', isEqualTo: 'pending'),
        'trials' => db.collection('trialRequests').where('status', isEqualTo: 'pending'),
        'disputes' => db.collection('mealOrders').where('receipt', isEqualTo: 'disputed'),
        'support' => db.collection('supportTickets').where('unreadForAdmin', isEqualTo: true),
        'kitchenReview' => db.collection('vendors').where('status', isEqualTo: 'pending_review'),
        'library' => db.collection('librarySubmissions').where('status', isEqualTo: 'pending'),
        _ => db.collection('feedback').limit(0),
      };
      // A disputed order the super admin cancelled is settled; it keeps
      // receipt == disputed, so it is dropped here rather than in the query.
      return q
          .snapshots()
          .map((s) => key == 'disputes'
              ? s.docs.where((d) => d.data()['status'] != 'cancelled').length
              : s.size)
          .handleError((_) => 0);
    });

/// A date field as the app has stored it over time: a Firestore Timestamp,
/// a DateTime, an ISO string like "2026-10-01", or epoch milliseconds.
/// Anything else is null — never a throw.
DateTime? saDate(Object? v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v.trim());
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return null;
}

String saUserName(Map<String, dynamic> u) {
  final n = '${u['firstName'] ?? ''} ${u['lastName'] ?? ''}'.trim();
  if (n.isNotEmpty) return n;
  final e = (u['email'] as String? ?? '').trim();
  return e.isEmpty ? '—' : e;
}

String saRoleLabel(String? role) => switch ((role ?? '').toLowerCase()) {
  'player' || '' => L.t('Player', 'لاعب'),
  'coach' => L.t('Coach', 'مدرب'),
  'owner' => L.t('Club owner', 'صاحب نادي'),
  'admin' || 'gym_admin' => L.t('Club admin', 'أدمن نادي'),
  'vendor' => L.t('Kitchen', 'مطبخ'),
  'super_admin' || 'superadmin' => L.t('Super admin', 'سوبر أدمن'),
  _ => role!,
};

Color saRoleColor(String? role) => switch ((role ?? '').toLowerCase()) {
  'coach' => Ax.blueText,
  'owner' || 'admin' || 'gym_admin' => Ax.orangeText,
  'vendor' => Ax.goodText,
  'super_admin' || 'superadmin' => Ax.danger,
  _ => Ax.muted,
};

// ── Push reach ───────────────────────────────────────────────────────────────

/// What the server's `push.status` on a notification means, for the person
/// who sent it (see sendFcmToUser in functions/index.js). The in-app copy is
/// always delivered; this is about the notification OUTSIDE the app.
String pushOutcomeText(String? status) => switch (status) {
      'sent' => L.t('Reached their phone as a notification ✅', 'وصل كإشعار على جواله ✅'),
      'no_token' =>
        L.t("Reached them in the app only, not on their phone: notifications aren't on — either they haven't opened the app since the last update, or they blocked notifications in phone settings. They'll be asked to turn them on the next time they open the app.", 'وصل داخل التطبيق بس، مش على جواله: ما عنده إشعارات مفعّلة — يا ما فتح التطبيق بعد آخر تحديث، يا رافض الإشعارات من إعدادات الجوال. بيظهرله تنبيه يفعّلها أول ما يفتح التطبيق.'),
      'token_dead' =>
        L.t("Didn't reach their phone: the app was deleted or reinstalled. Notifications work again as soon as they open it.", 'ما وصل لجواله: التطبيق انحذف أو انعاد تنزيله. أول ما يفتحه من جديد بترجع الإشعارات تشتغل.'),
      'apns_key' =>
        L.t("Didn't reach their phone (iPhone): the APNs key is missing or wrong in Firebase settings → Cloud Messaging. This stops notifications on every iPhone.", 'ما وصل لجواله (آيفون): مفتاح APNs ناقص أو غلط بإعدادات Firebase ← Cloud Messaging. هاي بتوقف الإشعارات عن كل الآيفونات.'),
      'failed' => L.t('Reached them in the app, but sending to their phone failed. Try again.', 'وصل داخل التطبيق، بس الإرسال لجواله فشل. جرّب كمان مرة.'),
      'no_user' => L.t("The account doesn't exist.", 'الحساب مش موجود.'),
      _ =>
        L.t('Reached them in the app. No reply from the server about the phone — check that the Cloud Functions are deployed (onNotificationCreated).', 'وصل داخل التطبيق. ما إجا رد من السيرفر عن الجوال — تأكد إن الـ Cloud Functions منشورة (onNotificationCreated).'),
    };

/// Whether [user]'s phone can be reached by a notification at all: the
/// device token the app stores on every launch (NotificationService).
String pushReachText(Map<String, dynamic> user) {
  final token = user['fcmToken'];
  if (token is! String || token.length < 20) {
    return L.t('📵 Notifications are off on their phone — it only reaches them in the app', '📵 الإشعارات على جواله مش مفعّلة — بيوصله داخل التطبيق بس');
  }
  final at = saDate(user['fcmTokenUpdatedAt']);
  if (at == null) return L.t('📱 Notifications are on on their phone', '📱 الإشعارات على جواله مفعّلة');
  final days = DateTime.now().difference(at).inDays;
  return days > 60
      ? L.t('📱 On, but they last opened the app $days days ago — it may not arrive', '📱 مفعّلة، بس آخر مرة فتح التطبيق من $days يوم — ممكن ما توصل')
      : L.t('📱 Notifications are on on their phone', '📱 الإشعارات على جواله مفعّلة');
}

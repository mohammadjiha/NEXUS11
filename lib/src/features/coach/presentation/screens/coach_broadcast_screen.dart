import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';

/// Lets a coach send an alert / message to their assigned players. The message
/// is delivered as a push notification WITH SOUND (via the coachBroadcastToPlayers
/// Cloud Function → onNotificationCreated trigger), so players actually notice it.
class CoachBroadcastScreen extends StatefulWidget {
  const CoachBroadcastScreen({super.key});

  @override
  State<CoachBroadcastScreen> createState() => _CoachBroadcastScreenState();
}

class _CoachBroadcastScreenState extends State<CoachBroadcastScreen> {
  // (type, emoji, arLabel, enLabel, colour) — same four types.
  static const _types = [
    ('general', '📢', 'عام', 'General', Ax.blueText),
    ('alert', '⚠️', 'تنبيه', 'Alert', Ax.orangeText),
    ('payment', '💰', 'دفع', 'Payment', Ax.goodText),
    ('event', '🎉', 'فعالية', 'Event', Color(0xFF6D28D9)),
  ];

  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _type = 'general';
  bool _sending = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      AppSnackbar.warning(
          context, L.t('Title and message are required', 'العنوان والرسالة مطلوبين'));
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('coachBroadcastToPlayers')
          .call({'title': title, 'body': body, 'type': _type});
      final sent = (res.data as Map?)?['sent'] ?? 0;
      if (!mounted) return;
      AppSnackbar.success(
          context, L.t('Sent to $sent players ✅', 'تم الإرسال لـ $sent لاعب ✅'));
      _titleCtrl.clear();
      _bodyCtrl.clear();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(context,
            '${L.t('Send failed', 'فشل الإرسال')}: ${e.toString()}');
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _types.firstWhere((x) => x.$1 == _type, orElse: () => _types.first);
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(
        children: [
          // Header — back, what this does.
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.dark,
              statusBarBrightness: Brightness.light,
            ),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                NxSpace.gutter,
                MediaQuery.paddingOf(context).top + NxSpace.xs,
                NxSpace.gutter,
                NxSpace.md,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadiusDirectional.only(
                  bottomStart: Radius.circular(NxRadius.sheet),
                  bottomEnd: Radius.circular(NxRadius.sheet),
                ),
                boxShadow: Ax.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Pressable(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: const BoxDecoration(color: Ax.fill, shape: BoxShape.circle),
                      child: Icon(Icons.arrow_back_rounded, size: NxIconSize.md, color: Ax.ink),
                    ),
                  ),
                  SizedBox(height: NxSpace.sm),
                  Text(L.t('Alert all my players', 'تنبيه لكل لاعبيّ'),
                      style: NxType.display.copyWith(color: Ax.ink)),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    L.t('Arrives on every one of your players\' phones as a notification with sound.',
                        'بتوصل لكل لاعبينك على جوالاتهم كإشعار مع صوت.'),
                    style: Ax.caption,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.lg, NxSpace.gutter, 4.h),
              children: [
                Text(L.t('1 · Type', '1 · النوع'), style: Ax.heading),
                SizedBox(height: NxSpace.xs),
                Wrap(
                  spacing: NxSpace.xs,
                  runSpacing: NxSpace.xs,
                  children: _types.map((x) {
                    final selected = _type == x.$1;
                    return Pressable(
                      onTap: () => setState(() => _type = x.$1),
                      child: AnimatedContainer(
                        duration: NxMotion.fast,
                        padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
                        decoration: BoxDecoration(
                          color: selected ? Ax.ink : Colors.white,
                          borderRadius: NxRadius.pillAll,
                          border: Border.all(color: selected ? Ax.ink : Ax.line),
                        ),
                        child: Text(
                          '${x.$2} ${L.t(x.$4, x.$3)}',
                          style: NxType.caption.copyWith(
                            fontWeight: NxType.emphasis,
                            color: selected ? Colors.white : Ax.inkSoft,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                SizedBox(height: NxSpace.lg),
                Text(L.t('2 · Message', '2 · الرسالة'), style: Ax.heading),
                SizedBox(height: NxSpace.xs),
                _field(_titleCtrl, L.t('Title', 'العنوان'), false),
                SizedBox(height: NxSpace.xs),
                _field(_bodyCtrl, L.t('Message', 'الرسالة'), true),
                SizedBox(height: NxSpace.lg),

                // What the player will see — live, as you type.
                Text(L.t('How it looks on their phone', 'هيك رح تطلع عندهم'), style: Ax.caption),
                SizedBox(height: NxSpace.xs),
                Container(
                  padding: EdgeInsets.all(NxSpace.sm),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: NxRadius.lgAll,
                    border: Border.all(color: Ax.line),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 9.w,
                        height: 9.w,
                        decoration: BoxDecoration(color: Ax.hero, borderRadius: NxRadius.smAll),
                        alignment: Alignment.center,
                        child: Text('N', style: NxType.body.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
                      ),
                      SizedBox(width: NxSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${t.$2} ${title.isEmpty ? L.t('Your title', 'العنوان') : title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Ax.body.copyWith(fontWeight: NxType.strong, color: title.isEmpty ? Ax.faint : Ax.ink),
                            ),
                            Text(
                              body.isEmpty ? L.t('Your message…', 'رسالتك…') : body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Ax.caption.copyWith(color: body.isEmpty ? Ax.faint : Ax.inkSoft),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: NxSpace.xl),
                FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    foregroundColor: Ax.onOrange,
                    disabledBackgroundColor: Ax.fill,
                    minimumSize: Size(double.infinity, 6.h),
                    shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Ax.ink, strokeWidth: 2),
                        )
                      : const Icon(Icons.campaign_rounded),
                  label: Text(
                    _sending ? L.t('Sending…', 'جارٍ الإرسال…') : L.t('Send to all my players', 'ابعت لكل لاعبيّ'),
                    style: NxType.body.copyWith(fontWeight: NxType.strong),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, bool multiline) {
    return TextField(
      controller: c,
      maxLines: multiline ? 5 : 1,
      minLines: multiline ? 3 : 1,
      onChanged: (_) => setState(() {}), // live preview
      style: Ax.body,
      decoration: InputDecoration(
        hintText: label,
        hintStyle: Ax.body.copyWith(color: Ax.faint),
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.sm),
        enabledBorder: OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: const BorderSide(color: Ax.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: const BorderSide(color: Ax.orange, width: 1.5),
        ),
      ),
    );
  }
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/units/weight_unit.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/data/avatar_catalog.dart';
import '../models/achievement.dart';

/// The card's design.
enum CardStyle { simple, number, photo }

/// Story (9:16) or post (1:1).
enum CardSize { story, post }

/// «بطاقة إنجاز» — a ready design for [achievement], reviewed before it
/// goes anywhere. The player picks the design, the size and the language,
/// may change the name on it (a nickname is fine), show or hide the number,
/// and the «إنجازي عبر NEXUS» line; then «مشاركة» opens the phone's share
/// sheet (WhatsApp, Instagram, save). Nothing is ever posted by itself.
///
/// Safe by default: no weight, measurements, health, gym name or training
/// times — only what the player turns on. Progress photos never go on it.
Future<void> openAchievementCard(BuildContext context, Achievement achievement) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => AchievementCardScreen(achievement: achievement),
      ),
    );

class AchievementCardScreen extends ConsumerStatefulWidget {
  const AchievementCardScreen({super.key, required this.achievement});
  final Achievement achievement;

  @override
  ConsumerState<AchievementCardScreen> createState() =>
      _AchievementCardScreenState();
}

class _AchievementCardScreenState extends ConsumerState<AchievementCardScreen> {
  final _boundary = GlobalKey();
  final _name = TextEditingController();
  CardStyle _style = CardStyle.simple;
  CardSize _size = CardSize.story;
  late bool _ar = L.isAr;
  bool _showWeight = false;
  bool _showName = true;
  bool _tagline = true;
  bool _sharing = false;

  /// The card's drawing size; it is captured at 1080 px wide.
  static const double _w = 360;
  double get _h => _size == CardSize.story ? 640 : 360;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      // Let the last frame (an image just loaded) paint first.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final box =
          _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (box == null) throw StateError('no card');
      final image = await box.toImage(pixelRatio: 1080 / _w);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('no bytes');
      await SharePlus.instance.share(ShareParams(
        files: [
          XFile.fromData(
            bytes.buffer.asUint8List(),
            mimeType: 'image/png',
            name: 'nexus-${widget.achievement.id}.png',
          ),
        ],
      ));
    } catch (caught) {
      logIgnoredError(caught, 'achievements.achievement_card_screen');
      if (mounted) {
        AppSnackbar.error(
            context, L.t("Couldn't make the image", 'ما زبط نعمل الصورة'));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Widget _chips<T>(T value, Map<T, String> options, ValueChanged<T> on) => Wrap(
        spacing: 2.w,
        runSpacing: 0.8.h,
        children: [
          for (final e in options.entries)
            ChoiceChip(
              selected: value == e.key,
              selectedColor: Ax.orangeBg,
              label: Text(e.value,
                  style:
                      TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800)),
              onSelected: (_) => setState(() => on(e.key)),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final unit = ref.watch(weightUnitProvider);
    final a = widget.achievement;
    final name = _showName ? cardName(_name.text, me?.firstName ?? '') : '';
    final card = _AchievementCard(
      achievement: a,
      ar: _ar,
      style: _style,
      width: _w,
      height: _h,
      name: name,
      number: a.bigNumber(
        showWeight: _showWeight,
        unitWeight: unit.withUnit(a.kg),
      ),
      tagline: _tagline,
      photoUrl: _style == CardStyle.photo ? me?.photoUrl : null,
      avatarId: _style == CardStyle.photo ? me?.avatarId : null,
    );

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        foregroundColor: Ax.ink,
        elevation: 0,
        title: Text(L.t('Achievement card', 'بطاقة إنجاز'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
        children: [
          // The preview is exactly what is shared.
          Center(
            child: SizedBox(
              height: _size == CardSize.story ? 52.h : 38.h,
              child: FittedBox(
                child: RepaintBoundary(key: _boundary, child: card),
              ),
            ),
          ),
          SizedBox(height: 2.h),
          Text(L.t('Design', 'الشكل'), style: Ax.heading),
          SizedBox(height: 0.6.h),
          _chips<CardStyle>(_style, {
            CardStyle.simple: L.t('Simple', 'بسيطة'),
            CardStyle.number: L.t('With the number', 'مع الرقم'),
            CardStyle.photo: L.t('With my photo', 'مع صورتي'),
          }, (v) => _style = v),
          SizedBox(height: 1.4.h),
          Text(L.t('Size', 'المقاس'), style: Ax.heading),
          SizedBox(height: 0.6.h),
          _chips<CardSize>(_size, {
            CardSize.story: L.t('Story', 'قصة'),
            CardSize.post: L.t('Post', 'منشور'),
          }, (v) => _size = v),
          SizedBox(height: 1.4.h),
          Text(L.t('Language', 'اللغة'), style: Ax.heading),
          SizedBox(height: 0.6.h),
          _chips<bool>(_ar, {true: 'العربية', false: 'English'}, (v) => _ar = v),
          SizedBox(height: 1.6.h),
          TextField(
            controller: _name,
            maxLength: 24,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: L.t('Name on the card (a nickname is fine)',
                  'الاسم على البطاقة (بتقدر تحط اسم مستعار)'),
              hintText: me?.firstName ?? '',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: const BorderSide(color: Ax.line),
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Ax.orange,
            title: Text(L.t('Show a name', 'اعرض اسم'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
            value: _showName,
            onChanged: (v) => setState(() => _showName = v),
          ),
          if (a.hasPrivateNumber)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Ax.orange,
              title: Text(L.t('Show the weight', 'اعرض الوزن'),
                  style:
                      TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
              subtitle: Text(
                  L.t('Off unless you turn it on.', 'مطفّى إلا إذا شغّلته.'),
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
              value: _showWeight,
              onChanged: (v) => setState(() {
                _showWeight = v;
                if (v && _style == CardStyle.simple) _style = CardStyle.number;
              }),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Ax.orange,
            title: Text(L.t('«My achievement via NEXUS»', '«إنجازي عبر NEXUS»'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
            value: _tagline,
            onChanged: (v) => setState(() => _tagline = v),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
              'Nothing is posted by itself. The card shows no weight, measurements, health details, gym name or training times unless you turn them on — and never progress photos.',
              'ما في شي بينزل لحاله. البطاقة ما بتعرض وزن ولا قياسات ولا صحة ولا اسم النادي ولا أوقات التمرين إلا إذا شغّلتها — وصور التقدم أبداً.',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.5),
          ),
          SizedBox(height: 2.h),
          FilledButton.icon(
            onPressed: _sharing ? null : _share,
            icon: _sharing
                ? SizedBox(
                    width: 5.w,
                    height: 5.w,
                    child: const CircularProgressIndicator(
                        strokeWidth: 2.4, color: Colors.white))
                : const Icon(Icons.ios_share_rounded, color: Ax.onOrange),
            label: Text(L.t('Share', 'مشاركة'),
                style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange)),
            style: FilledButton.styleFrom(
              backgroundColor: Ax.orange,
              padding: EdgeInsets.symmetric(vertical: 1.7.h),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card itself, at a fixed drawing size (FittedBox scales the preview).
class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.achievement,
    required this.ar,
    required this.style,
    required this.width,
    required this.height,
    required this.name,
    required this.number,
    required this.tagline,
    this.photoUrl,
    this.avatarId,
  });

  final Achievement achievement;
  final bool ar;
  final CardStyle style;
  final double width;
  final double height;
  final String name;
  final String number;
  final bool tagline;
  final String? photoUrl;
  final String? avatarId;

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final tall = height > width;
    final showNumber = style == CardStyle.number && number.isNotEmpty;
    final showPhoto = style == CardStyle.photo &&
        ((photoUrl ?? '').isNotEmpty || (avatarId ?? '').isNotEmpty);
    const font = 'Tajawal';
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        width: width,
        height: height,
        padding: EdgeInsets.fromLTRB(26, tall ? 34 : 20, 26, tall ? 30 : 18),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B1B3F), Color(0xFF132E66), Color(0xFF0B1B3F)],
          ),
        ),
        child: Stack(
          children: [
            // A soft orange glow behind the centre.
            Positioned.fill(
              child: Center(
                child: Container(
                  width: width * 0.9,
                  height: width * 0.9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [
                      Ax.orange.withValues(alpha: 0.28),
                      Ax.orange.withValues(alpha: 0),
                    ]),
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Image.asset('assets/images/nexus_logo_circle_white.png',
                        height: 22, errorBuilder: (_, _, _) => const Text(
                            'NEXUS',
                            style: TextStyle(
                                fontFamily: font,
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18))),
                    const Spacer(),
                    AppGlyph.emoji(a.emoji, size: 24, onDark: true),
                  ],
                ),
                // The middle shrinks to fit, so a long exercise name or a
                // square post never overflows the card.
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: width - 52,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showPhoto) ...[
                              Center(
                                child: UserAvatar(
                                  size: tall ? 120 : 76,
                                  photoUrl: photoUrl,
                                  avatarId: avatarId,
                                  borderColor: Ax.orange,
                                  borderWidth: 3,
                                ),
                              ),
                              SizedBox(height: tall ? 22 : 10),
                            ] else if (showNumber) ...[
                              Text(
                                number,
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontFamily: font,
                                  color: Ax.orange,
                                  fontSize: tall ? 92 : 64,
                                  fontWeight: FontWeight.w900,
                                  height: 1,
                                ),
                              ),
                              SizedBox(height: tall ? 16 : 8),
                            ] else ...[
                              Center(
                                child: AppGlyph.emoji(a.emoji,
                                    size: tall ? 92 : 60, onDark: true),
                              ),
                              SizedBox(height: tall ? 18 : 8),
                            ],
                            Text(
                              a.headline(ar: ar),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: font,
                                color: Colors.white,
                                fontSize: tall ? 27 : 21,
                                fontWeight: FontWeight.w900,
                                height: 1.3,
                              ),
                            ),
                            SizedBox(height: tall ? 12 : 6),
                            Text(
                              a.subline(ar: ar),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: font,
                                color: Colors.white.withValues(alpha: 0.82),
                                fontSize: tall ? 17 : 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (name.isNotEmpty)
                  Text(
                    '— $name',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: font,
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                if (tagline) ...[
                  const SizedBox(height: 8),
                  Text(
                    ar ? 'إنجازي عبر NEXUS' : 'My achievement via NEXUS',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: font,
                      color: Ax.orange.withValues(alpha: 0.95),
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/units/weight_unit.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/data/avatar_catalog.dart';
import '../models/achievement.dart';
import 'achievement_art.dart';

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
Future<void> openAchievementCard(
  BuildContext context,
  Achievement achievement,
) => Navigator.of(context, rootNavigator: true).push(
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The render must be decoded before the card is captured.
    precacheImage(
      AssetImage(achievementArt(widget.achievement).asset),
      context,
    );
  }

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
          _boundary.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (box == null) throw StateError('no card');
      final image = await box.toImage(pixelRatio: 1080 / _w);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('no bytes');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'nexus-${widget.achievement.id}.png',
            ),
          ],
        ),
      );
    } catch (caught) {
      logIgnoredError(caught, 'achievements.achievement_card_screen');
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t("Couldn't make the image", 'ما زبط نعمل الصورة'),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// A row of options, one selected, as a segmented pill.
  Widget _segments<T>(T value, Map<T, String> options, ValueChanged<T> on) =>
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            for (final e in options.entries)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => on(e.key)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: EdgeInsets.symmetric(vertical: 1.1.h),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == e.key ? Hp.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: value == e.key ? Hp.cardShadow : null,
                    ),
                    child: Text(
                      e.value,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: value == e.key ? Hp.ink : Hp.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _label(String text) => Padding(
    padding: EdgeInsets.only(bottom: 0.8.h),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.sp,
        fontWeight: FontWeight.w700,
        color: Hp.ink,
      ),
    ),
  );

  Widget _switch(
    String title,
    bool value,
    ValueChanged<bool> on, {
    String? subtitle,
  }) => SwitchListTile(
    contentPadding: EdgeInsets.symmetric(horizontal: 4.w),
    activeThumbColor: Colors.white,
    activeTrackColor: Hp.orange,
    title: Text(
      title,
      style: TextStyle(
        fontSize: 13.5.sp,
        fontWeight: FontWeight.w700,
        color: Hp.ink,
      ),
    ),
    subtitle: subtitle == null
        ? null
        : Text(
            subtitle,
            style: TextStyle(fontSize: 12.sp, color: Hp.muted),
          ),
    value: value,
    onChanged: on,
  );

  BoxDecoration get _panel => BoxDecoration(
    color: Hp.surface,
    borderRadius: BorderRadius.circular(5.w),
    border: Border.all(color: Hp.line),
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
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Hp.ink,
        elevation: 0,
        centerTitle: true,
        title: Text(
          L.t('Achievement card', 'بطاقة إنجاز'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            color: Hp.ink,
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.6.h),
        child: SizedBox(
          height: 6.8.h,
          child: FilledButton.icon(
            onPressed: _sharing ? null : _share,
            icon: _sharing
                ? SizedBox(
                    width: 5.w,
                    height: 5.w,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.ios_share_rounded, color: Hp.onOrange),
            label: Text(
              L.t('Share', 'مشاركة'),
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w700,
                color: Hp.onOrange,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.orange.withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0.6.h, 4.w, 2.h),
        children: [
          // The preview is exactly what is shared.
          Center(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: SizedBox(
                height: _size == CardSize.story ? 54.h : 40.h,
                child: FittedBox(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Hp.ink.withValues(alpha: 0.28),
                          blurRadius: 30,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: RepaintBoundary(key: _boundary, child: card),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 2.6.h),
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: _panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label(L.t('Design', 'الشكل')),
                _segments<CardStyle>(_style, {
                  CardStyle.simple: L.t('Simple', 'بسيطة'),
                  CardStyle.number: L.t('With the number', 'مع الرقم'),
                  CardStyle.photo: L.t('With my photo', 'مع صورتي'),
                }, (v) => _style = v),
                SizedBox(height: 1.8.h),
                _label(L.t('Size', 'المقاس')),
                _segments<CardSize>(_size, {
                  CardSize.story: L.t('Story', 'قصة'),
                  CardSize.post: L.t('Post', 'منشور'),
                }, (v) => _size = v),
                SizedBox(height: 1.8.h),
                _label(L.t('Language', 'اللغة')),
                _segments<bool>(_ar, {
                  true: 'العربية',
                  false: 'English',
                }, (v) => _ar = v),
              ],
            ),
          ),
          SizedBox(height: 1.6.h),
          Material(
            color: Hp.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5.w),
              side: const BorderSide(color: Hp.line),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 1.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0.4.h),
                    child: TextField(
                      controller: _name,
                      maxLength: 24,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: L.t(
                          'Name on the card (a nickname is fine)',
                          'الاسم على البطاقة (بتقدر تحط اسم مستعار)',
                        ),
                        hintText: me?.firstName ?? '',
                        filled: true,
                        fillColor: Hp.fill,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Hp.orange,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _switch(
                    L.t('Show a name', 'اعرض اسم'),
                    _showName,
                    (v) => setState(() => _showName = v),
                  ),
                  if (a.hasPrivateNumber)
                    _switch(
                      L.t('Show the weight', 'اعرض الوزن'),
                      _showWeight,
                      (v) => setState(() {
                        _showWeight = v;
                        if (v && _style == CardStyle.simple) {
                          _style = CardStyle.number;
                        }
                      }),
                      subtitle: L.t(
                        'Off unless you turn it on.',
                        'مطفّى إلا إذا شغّلته.',
                      ),
                    ),
                  _switch(
                    L.t('«My achievement via NEXUS»', '«إنجازي عبر NEXUS»'),
                    _tagline,
                    (v) => setState(() => _tagline = v),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 1.6.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, size: 4.6.w, color: Hp.muted),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  L.t(
                    'Nothing is posted by itself. The card shows no weight, measurements, health details, gym name or training times unless you turn them on — and never progress photos.',
                    'ما في شي بينزل لحاله. البطاقة ما بتعرض وزن ولا قياسات ولا صحة ولا اسم النادي ولا أوقات التمرين إلا إذا شغّلتها — وصور التقدم أبداً.',
                  ),
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: Hp.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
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

  static const _font = 'Tajawal';
  static const _top = Color(0xFF1A1E48);
  static const _mid = Color(0xFF252B5C);
  static const _bottom = Color(0xFF14173A);
  static const _indigo = Color(0xFF4F46E5);
  static const _lilac = Color(0xFFA5B4FC);

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final art = achievementArt(a);
    final tall = height > width;
    final showNumber = style == CardStyle.number && number.isNotEmpty;
    final showPhoto =
        style == CardStyle.photo &&
        ((photoUrl ?? '').isNotEmpty || (avatarId ?? '').isNotEmpty);
    final glow = tall ? width * 1.05 : width * 0.8;
    final footer = name.isNotEmpty || tagline;

    Widget hero;
    if (showPhoto) {
      final s = tall ? 132.0 : 92.0;
      hero = SizedBox(
        width: s + 24,
        height: s + 12,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [art.accent, _indigo]),
                boxShadow: [
                  BoxShadow(
                    color: _indigo.withValues(alpha: 0.5),
                    blurRadius: 30,
                  ),
                ],
              ),
              child: UserAvatar(
                size: s - 8,
                photoUrl: photoUrl,
                avatarId: avatarId,
                borderColor: _mid,
                borderWidth: 3,
              ),
            ),
            PositionedDirectional(
              bottom: 0,
              end: 0,
              child: AchievementArtImage(a, size: tall ? 62 : 46),
            ),
          ],
        ),
      );
    } else if (showNumber) {
      hero = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AchievementArtImage(a, size: tall ? 74 : 50),
          SizedBox(height: tall ? 4 : 0),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white,
                Color.lerp(art.accent, Colors.white, 0.35)!,
              ],
            ).createShader(r),
            child: Text(
              number,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontFamily: _font,
                color: Colors.white,
                fontSize: tall ? 96 : 66,
                fontWeight: FontWeight.w700,
                height: 1.05,
                letterSpacing: -1,
              ),
            ),
          ),
        ],
      );
    } else {
      hero = AchievementArtImage(a, size: tall ? 190 : 116);
    }

    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        width: width,
        height: height,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_top, _mid, _bottom],
          ),
        ),
        child: Stack(
          children: [
            // Light behind the hero: indigo, warmed by the achievement's
            // own colour, with faint rings radiating out.
            Positioned(
              left: (width - glow) / 2,
              top: height * (tall ? 0.36 : 0.44) - glow / 2,
              child: SizedBox(
                width: glow,
                height: glow,
                child: Stack(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            art.accent.withValues(alpha: 0.38),
                            _indigo.withValues(alpha: 0.26),
                            _indigo.withValues(alpha: 0),
                          ],
                          stops: const [0, 0.45, 1],
                        ),
                      ),
                    ),
                    for (final f in const [0.42, 0.62, 0.84])
                      Center(
                        child: Container(
                          width: glow * f,
                          height: glow * f,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: 0.07 * (1.1 - f),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                22,
                tall ? 28 : 18,
                22,
                tall ? 24 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Image.asset(
                        'assets/images/nexus_logo_circle_white.png',
                        height: 24,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'NEXUS',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontFamily: _font,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: art.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  a.tag(ar: ar),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: _font,
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  // The middle shrinks to fit, so a long exercise name or a
                  // square post never overflows the card.
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: width - 44,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(child: hero),
                              SizedBox(height: tall ? 22 : 10),
                              Text(
                                a.headline(ar: ar),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: _font,
                                  color: Colors.white,
                                  fontSize: tall ? 27 : 20,
                                  fontWeight: FontWeight.w700,
                                  height: 1.35,
                                ),
                              ),
                              SizedBox(height: tall ? 12 : 6),
                              Center(
                                child: Container(
                                  width: 36,
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: art.accent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                              SizedBox(height: tall ? 12 : 6),
                              Text(
                                a.subline(ar: ar),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: _font,
                                  color: _lilac,
                                  fontSize: tall ? 17 : 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (footer)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: tall ? 12 : 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (name.isNotEmpty)
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: _font,
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          else
                            const Spacer(),
                          if (tagline)
                            Flexible(
                              child: Text(
                                ar
                                    ? 'إنجازي عبر NEXUS'
                                    : 'My achievement via NEXUS',
                                style: const TextStyle(
                                  fontFamily: _font,
                                  color: _lilac,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

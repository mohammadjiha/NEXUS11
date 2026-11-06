import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../user/models/user_model.dart';
import '../../data/repositories/community_repository.dart';
import '../../domain/models/post_model.dart';

/// Create a community post, in two steps: pick a category, then write it.
///
/// A full screen rather than the old bottom sheet. Two steps, a photo picker,
/// a poll editor and two toggles do not fit in a sheet that also has to leave
/// room for the keyboard.
///
/// ── How this maps onto roles ──────────────────────────────────────────────
///
/// Every signed-in gym member may post. What changes by role is ONE thing:
/// **pinning**. Owner, admin and coach can pin a post to the top of their
/// gym's feed; a player cannot, and the rules refuse it rather than the UI
/// merely hiding it.
///
/// That is the reference design's "Boost Post" re-pointed at something real.
/// The reference gates it on "pro members only" — there is no Pro tier in this
/// app, and `subscriptionEnd` is a GYM MEMBERSHIP date, not a purchase. There
/// IS a staff/member split, and "let the gym pin an announcement" is a genuine
/// need the same control serves.
class CreatePostScreen extends ConsumerStatefulWidget {
  const CreatePostScreen({
    super.key,
    required this.gymId,
    required this.user,
    required this.authorUid,
    required this.authorName,
  });

  final String gymId;
  final UserModel user;
  final String authorUid;
  final String authorName;

  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tPage    27 / _sPage 14.5   the screen's title and the line under it
  //   _tSection 18.5               "Post content", "Attach"
  //   _tCard  15.5 / _sCard 12.5   a row's title and its explanation
  //   _tBody      15               what you type, and its placeholder
  //   _tChip      13.5             category tiles, attach chips, badges
  //   _tOption    14               a poll option
  //   _tButton    17               the footer button
  //   _tDialog  20 / _sDialog 14   the success dialog
  //
  // Every tier holds its subtitle near 0.8x its title. Two things were off
  // before: "Attach" sat at 15 while "Post content" sat at 18, though both are
  // section headings; and the category tiles were 13 — smaller than the
  // explanations under the toggles, while being the one choice step 1 exists
  // to make.
  static const _tPage = 27.0;
  static const _sPage = 14.5;
  static const _tSection = 18.5;
  static const _tCard = 15.5;
  static const _sCard = 12.5;
  static const _tBody = 15.0;
  static const _tChip = 13.5;
  static const _tOption = 14.0;
  static const _tButton = 17.0;
  static const _tDialog = 20.0;
  static const _sDialog = 14.0;

  final _controller = TextEditingController();

  int _step = 0;
  PostCategory? _category;
  File? _image;
  bool _private = false;
  bool _pinned = false;
  bool _sending = false;

  final List<TextEditingController> _pollOptions = [];
  bool get _isPoll => _pollOptions.isNotEmpty;

  /// Well under the rules' 10 KB per-document cap, which counts the whole
  /// document — name, avatar URL, poll options and all — not just the text.
  static const _maxChars = 300;
  static const _maxOptions = 4;

  /// Owner / admin / coach. Mirrors canManageGym() in the security rules; if
  /// the two ever disagree, the rules win and the write is simply refused.
  bool get _isStaff => AppRole.isPrivileged(widget.user.role);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    for (final c in _pollOptions) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Poll editing ───────────────────────────────────────────────────────────

  void _togglePoll() {
    setState(() {
      if (_isPoll) {
        for (final c in _pollOptions) {
          c.dispose();
        }
        _pollOptions.clear();
      } else {
        // A poll and a photo compete for the same space in the card, so
        // turning one on drops the other rather than posting both and letting
        // the card decide.
        _image = null;
        _pollOptions.addAll([
          TextEditingController()..addListener(_onChanged),
          TextEditingController()..addListener(_onChanged),
        ]);
      }
    });
  }

  void _addOption() {
    if (_pollOptions.length >= _maxOptions) return;
    setState(
      () => _pollOptions.add(TextEditingController()..addListener(_onChanged)),
    );
  }

  void _removeOption(int i) {
    if (_pollOptions.length <= 2) return;
    setState(() => _pollOptions.removeAt(i).dispose());
  }

  List<String> get _filledOptions => _pollOptions
      .map((c) => c.text.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  // ── Actions ────────────────────────────────────────────────────────────────

  Future<void> _pickImage() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        // Resized and re-encoded before upload. A phone photo is 3–6 MB and
        // every member of the gym downloads it on every feed load.
        maxWidth: 1400,
        imageQuality: 80,
      );
      if (picked != null && mounted) setState(() => _image = File(picked.path));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t("Couldn't open gallery", 'تعذّر فتح المعرض')),
        ),
      );
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);

    final post = Post(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      gymId: widget.gymId,
      userId: widget.authorUid,
      userName: widget.authorName,
      // The REF, not just the photo URL — so a user who picked a bundled
      // avatar has it travel with the post instead of showing initials to
      // everyone else. See avatarRef().
      userAvatar: avatarRef(
        photoUrl: widget.user.photoUrl,
        avatarId: widget.user.avatarId,
      ),
      userRole: widget.user.role,
      content: text,
      createdAt: DateTime.now(),
      category: _category ?? PostCategory.general,
      isPrivate: _private,
      // Guarded here as well as in the rules. Not because the UI is a security
      // boundary — it isn't — but so a player never sends a write that is
      // certain to be refused.
      isPinned: _isStaff && _pinned && !_private,
      pollOptions: _isPoll ? _filledOptions : const [],
    );

    // Captured before the await: popping this route destroys its context, and
    // reading ScaffoldMessenger.of(context) afterwards throws.
    final messenger = ScaffoldMessenger.of(context);

    try {
      await ref
          .read(communityRepositoryProvider)
          .createPost(post, imageFile: _image);
      if (!mounted) return;
      await _showSuccess();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      // The rules allow one post per 60 seconds. Saying so beats
      // "[cloud_firestore/permission-denied]".
      final denied = e.toString().contains('permission-denied');
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? L.t(
                    'You can post once a minute. Try again shortly.',
                    'يمكنك النشر مرة كل دقيقة. حاول بعد قليل.',
                  )
                : "${'failed_to_post'.tr(context)}$e",
          ),
          backgroundColor: Hp.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showSuccess() async {
    await showDialog<void>(
      context: context,
      // Dismissing by tapping outside would leave the composer open behind it,
      // over a post that has already been written.
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: EdgeInsets.symmetric(horizontal: 10.w),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7.w),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(6.w, 4.h, 6.w, 3.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18.w,
                height: 18.w,
                decoration: BoxDecoration(
                  color: Hp.good.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5.w),
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.check,
                  color: Hp.good,
                  size: 26.sp,
                ),
              ),
              SizedBox(height: 2.5.h),
              Text(
                L.t('Post published', 'تم النشر'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: _tDialog.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                  letterSpacing: -0.5,
                ),
              ),
              SizedBox(height: 1.h),
              Text(
                _private
                    ? L.t(
                        'Saved to your feed. Only you can see it.',
                        'حُفظ في خطّك الزمني. أنت وحدك من يراه.',
                      )
                    : L.t(
                        "It's live in your gym's feed.",
                        'ظهر الآن في خطّ ناديك الزمني.',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: _sDialog.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.muted,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 3.h),
              SizedBox(
                width: double.infinity,
                height: 6.h,
                child: ElevatedButton(
                  onPressed: () {
                    // Closes the dialog AND the composer, landing back on the
                    // feed where the new post already is.
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: Text(
                    L.t('See my post', 'شاهد منشوري'),
                    style: TextStyle(
                      fontSize: _tButton.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.onOrange,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final count = _controller.text.runes.length;
    final over = count > _maxChars;
    final pollReady = !_isPoll || _filledOptions.length >= 2;
    final canPost =
        _controller.text.trim().isNotEmpty && !over && !_sending && pollReady;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 3.h),
                child: _step == 0 ? _stepCategory() : _stepContent(count, over),
              ),
            ),
            _footer(canPost),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            // On step 2 the back arrow returns to the category picker rather
            // than throwing away everything typed.
            onTap: () => _step == 0
                ? Navigator.pop(context)
                : setState(() => _step = 0),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                // Carries matchTextDirection and flips in Arabic.
                PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                size: 17.sp,
                color: Hp.ink,
              ),
            ),
          ),
          const Spacer(),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.2.w, vertical: 0.6.h),
            decoration: BoxDecoration(
              color: Hp.orange.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              L.t('Community post', 'منشور مجتمع'),
              style: TextStyle(
                fontSize: _sCard.sp,
                fontWeight: FontWeight.w900,
                color: Hp.orangeText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 1 ─────────────────────────────────────────────────────────────────

  Widget _stepCategory() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          L.t('Add new post', 'منشور جديد'),
          style: TextStyle(
            fontSize: _tPage.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
            letterSpacing: -0.9,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t('Select a category', 'اختر قسماً'),
          style: TextStyle(
            fontSize: _sPage.sp,
            fontWeight: FontWeight.w600,
            color: Hp.muted,
          ),
        ),
        SizedBox(height: 3.h),
        // Wrap, not GridView: a grid inside a scroll view needs a fixed height
        // or shrinkWrap, and both fight the outer scroll. A Wrap just flows.
        Wrap(
          spacing: 3.w,
          runSpacing: 1.6.h,
          children: PostCategory.values.map((c) {
            final on = _category == c;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _category = c),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 43.w,
                padding: EdgeInsets.symmetric(
                  horizontal: 3.5.w,
                  vertical: 1.8.h,
                ),
                // Selected = indigo tint + indigo outline + indigo label,
                // the same "chosen option" the plan builder uses. The solid
                // tile read too heavy for a pick.
                decoration: BoxDecoration(
                  color: on ? Hp.orangeBg : Hp.fill,
                  borderRadius: BorderRadius.circular(4.w),
                  border: Border.all(
                    color: on ? Hp.orange : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: Row(
                  children: [
                    AppGlyph(
                      _categoryIcon(c),
                      size: 16.sp,
                      color: on ? Hp.orangeText : Hp.muted,
                    ),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        _categoryLabel(c),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _tChip.sp,
                          fontWeight: FontWeight.w800,
                          color: on ? Hp.orangeText : Hp.ink,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Step 2 ─────────────────────────────────────────────────────────────────

  Widget _stepContent(int count, bool over) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              L.t('Post content', 'محتوى المنشور'),
              style: TextStyle(
                fontSize: _tSection.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                letterSpacing: -0.5,
              ),
            ),
            const Spacer(),
            if (_category != null)
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 2.8.w,
                  vertical: 0.5.h,
                ),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _categoryLabel(_category!),
                  style: TextStyle(
                    fontSize: _sCard.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Author + text ──
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(5.w),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  UserAvatar(
                    size: 10.w,
                    photoUrl: widget.user.photoUrl,
                    avatarId: widget.user.avatarId,
                    initials: widget.authorName.trim().isEmpty
                        ? ''
                        : String.fromCharCode(
                            widget.authorName.trim().runes.first,
                          ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: _tCard.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                          ),
                        ),
                        if (_isStaff) ...[
                          SizedBox(height: 0.2.h),
                          Text(
                            _roleLabel(widget.user.role),
                            style: TextStyle(
                              fontSize: _sCard.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.orangeText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.5.w),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: TextField(
                  controller: _controller,
                  minLines: 4,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(
                    fontSize: _tBody.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                    height: 1.6,
                  ),
                  decoration: InputDecoration(
                    hintText: 'whats_on_your_mind'.tr(context),
                    hintStyle: TextStyle(
                      fontSize: _tBody.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.faint,
                    ),
                    // MUST stay false. AppTheme's global inputDecorationTheme
                    // sets `filled: true` with a WHITE fillColor — harmless
                    // here by luck, but it also overrides the corner radius.
                    filled: false,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                ),
              ),
              SizedBox(height: 0.8.h),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  '$count/$_maxChars',
                  style: TextStyle(
                    fontSize: _sCard.sp,
                    fontWeight: FontWeight.w800,
                    color: over ? Hp.danger : Hp.muted,
                  ),
                ),
              ),
            ],
          ),
        ),

        SizedBox(height: 2.5.h),
        Text(
          L.t('Attach', 'أرفِق'),
          style: TextStyle(
            // Same tier as "Post content" above it — both are section
            // headings, and 15 vs 18 made this one look like a caption.
            fontSize: _tSection.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
            letterSpacing: -0.5,
          ),
        ),
        SizedBox(height: 1.2.h),
        Row(
          children: [
            // A poll and a photo occupy the same slot in the card, so the
            // photo chip is hidden while a poll is open rather than offered
            // and then silently ignored.
            if (!_isPoll) ...[
              _chip(
                icon: PhosphorIconsDuotone.image,
                label: _image == null
                    ? L.t('Photo', 'صورة')
                    : L.t('Change', 'تغيير'),
                onTap: _sending ? null : _pickImage,
              ),
              SizedBox(width: 2.w),
            ],
            _chip(
              icon: PhosphorIconsDuotone.chartBar,
              label: L.t('Poll', 'استطلاع'),
              active: _isPoll,
              onTap: _sending ? null : _togglePoll,
            ),
          ],
        ),

        if (_image != null) ...[
          SizedBox(height: 1.5.h),
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5.w),
                child: Image.file(
                  _image!,
                  width: double.infinity,
                  height: 22.h,
                  fit: BoxFit.cover,
                ),
              ),
              PositionedDirectional(
                top: 2.w,
                end: 2.w,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _image = null),
                  child: Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Colors.white,
                      size: 15.sp,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],

        if (_isPoll) ...[SizedBox(height: 1.5.h), ..._pollEditor()],

        SizedBox(height: 2.5.h),

        // ── Visibility ──
        _switchRow(
          icon: _private ? PhosphorIconsDuotone.lock : PhosphorIconsDuotone.globe,
          title: L.t('Hide from community', 'إخفاء من المجتمع'),
          subtitle: _private
              ? L.t('Only you will see this post.',
                  'أنت وحدك من سيرى هذا المنشور.')
              : L.t('Everyone in your gym will see it.',
                  'سيراه كل من في ناديك.'),
          value: _private,
          onTap: () => setState(() {
            _private = !_private;
            // A private post has no feed to be pinned to.
            if (_private) _pinned = false;
          }),
        ),
        SizedBox(height: 1.2.h),

        // ── Pin ──
        // Shown to everyone, enabled for staff only. A player seeing the
        // control greyed out with a reason is clearer than a control that
        // silently doesn't exist for them.
        _switchRow(
          icon: PhosphorIconsDuotone.pushPin,
          title: L.t('Pin to top of feed', 'تثبيت أعلى الخطّ الزمني'),
          subtitle: !_isStaff
              ? L.t('Gym staff only.', 'لطاقم النادي فقط.')
              : _private
              ? L.t('Not available for hidden posts.',
                  'غير متاح للمنشورات المخفية.')
              : L.t('Stays above other posts.', 'يبقى فوق بقية المنشورات.'),
          value: _pinned,
          enabled: _isStaff && !_private,
          onTap: () => setState(() => _pinned = !_pinned),
        ),
      ],
    );
  }

  List<Widget> _pollEditor() {
    return [
      ...List.generate(_pollOptions.length, (i) {
        return Padding(
          padding: EdgeInsets.only(bottom: 1.h),
          child: Row(
            children: [
              Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: _sCard.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.orangeText,
                  ),
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 3.5.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: TextField(
                    controller: _pollOptions[i],
                    maxLength: 60,
                    style: TextStyle(
                      fontSize: _tOption.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                    decoration: InputDecoration(
                      hintText: L.t('Option ${i + 1}', 'خيار ${i + 1}'),
                      hintStyle: TextStyle(
                        fontSize: _tOption.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.faint,
                      ),
                      // Otherwise "0/60" prints under every option and
                      // triples the row's height.
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 1.3.h),
                    ),
                  ),
                ),
              ),
              // Only above two: removing the second would leave a poll that
              // isn't one.
              if (_pollOptions.length > 2)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _removeOption(i),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 1.5.w),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      size: 15.sp,
                      color: Hp.muted,
                    ),
                  ),
                ),
            ],
          ),
        );
      }),
      if (_pollOptions.length < _maxOptions)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _addOption,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 0.6.h),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.plus, size: 15.sp, color: Hp.orangeText),
                SizedBox(width: 1.5.w),
                Text(
                  L.t('Add option', 'أضِف خياراً'),
                  style: TextStyle(
                    fontSize: _tChip.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.orangeText,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  // ── Footer ─────────────────────────────────────────────────────────────────

  Widget _footer(bool canPost) {
    final onStep0 = _step == 0;
    // Step 1 needs a category; step 2 needs text. Disabled rather than
    // absent, so the button doesn't jump in and out as you type.
    final enabled = onStep0 ? _category != null : canPost;

    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
      child: SizedBox(
        width: double.infinity,
        height: 6.5.h,
        child: ElevatedButton(
          onPressed: enabled
              ? (onStep0 ? () => setState(() => _step = 1) : _submit)
              : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            disabledBackgroundColor: Hp.orangeBg,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          child: _sending
              ? SizedBox(
                  width: 5.w,
                  height: 5.w,
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Hp.onOrange,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      onStep0
                          ? L.t('Continue', 'متابعة')
                          : 'post_capital'.tr(context),
                      style: TextStyle(
                        fontSize: _tButton.sp,
                        fontWeight: FontWeight.w900,
                        color: enabled ? Hp.onOrange : Hp.orangeText,
                      ),
                    ),
                    SizedBox(width: 2.w),
                    AppGlyph(
                      PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                      color: enabled ? Hp.onOrange : Hp.orangeText,
                      size: 17.sp,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  // ── Small parts ────────────────────────────────────────────────────────────

  Widget _chip({
    required DuoIcon icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.2.h),
        decoration: BoxDecoration(
          color: active ? Hp.orange : Hp.orange.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph(icon, color: active ? Hp.onOrange : Hp.orangeText, size: 16.sp),
            SizedBox(width: 1.6.w),
            Text(
              label,
              style: TextStyle(
                fontSize: _tChip.sp,
                fontWeight: FontWeight.w900,
                color: active ? Hp.onOrange : Hp.orangeText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required bool value,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Row(
            children: [
              AppGlyph(
                icon,
                size: 16.sp,
                color: value ? Hp.orangeText : Hp.muted,
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: _tCard.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: _sCard.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              _Toggle(value: value),
            ],
          ),
        ),
      ),
    );
  }

  String _roleLabel(String? role) => switch (role?.toLowerCase()) {
    AppRole.coach => L.t('Coach', 'مدرّب'),
    AppRole.owner => L.t('Gym owner', 'صاحب النادي'),
    AppRole.admin || AppRole.gymAdmin => L.t('Gym staff', 'طاقم النادي'),
    _ => '',
  };
}

DuoIcon _categoryIcon(PostCategory c) => switch (c) {
  PostCategory.general => PhosphorIconsDuotone.chatCircle,
  PostCategory.fitness => PhosphorIconsDuotone.barbell,
  PostCategory.healthcare => PhosphorIconsDuotone.firstAid,
  PostCategory.weightLoss => PhosphorIconsDuotone.scales,
  PostCategory.recipe => PhosphorIconsDuotone.receipt,
  PostCategory.nutrition => PhosphorIconsDuotone.forkKnife,
  PostCategory.diet => PhosphorIconsDuotone.leaf,
  PostCategory.meditation => PhosphorIconsDuotone.personSimpleTaiChi,
  PostCategory.supplement => PhosphorIconsDuotone.pill,
  PostCategory.aiMl => PhosphorIconsDuotone.sparkle,
};

String _categoryLabel(PostCategory c) => switch (c) {
  PostCategory.general => L.t('General', 'عام'),
  PostCategory.fitness => L.t('Fitness', 'لياقة'),
  PostCategory.healthcare => L.t('Healthcare', 'صحة'),
  PostCategory.weightLoss => L.t('Weight loss', 'خسارة وزن'),
  PostCategory.recipe => L.t('Recipe', 'وصفة'),
  PostCategory.nutrition => L.t('Nutrition', 'تغذية'),
  PostCategory.diet => L.t('Diet', 'حِمية'),
  PostCategory.meditation => L.t('Meditation', 'تأمّل'),
  PostCategory.supplement => L.t('Supplement', 'مكمّلات'),
  PostCategory.aiMl => L.t('AI', 'ذكاء اصطناعي'),
};

/// A small on/off pill in the app's own language.
///
/// Display only: the whole row is the tap target, so this never needs its own
/// gesture handler — two nested ones would let a tap land on the switch and do
/// nothing while the same tap on the label worked.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: 12.w,
      height: 6.4.w,
      padding: EdgeInsets.all(0.7.w),
      decoration: BoxDecoration(
        color: value ? Hp.orange : Hp.line,
        borderRadius: BorderRadius.circular(99),
      ),
      alignment: value
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        width: 5.w,
        height: 5.w,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

part of '../create_post_screen.dart';

extension _CreatePostScreenStateIsPoll on _CreatePostScreenState {
  bool get _isPoll => _pollOptions.isNotEmpty;

  /// Owner / admin / coach. Mirrors canManageGym() in the security rules; if
  /// the two ever disagree, the rules win and the write is simply refused.
  bool get _isStaff => AppRole.isPrivileged(widget.user.role);

  void _onChanged() => _rebuild(() {});

  void _togglePoll() {
    _rebuild(() {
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
    if (_pollOptions.length >= _CreatePostScreenState._maxOptions) return;
    _rebuild(
      () => _pollOptions.add(TextEditingController()..addListener(_onChanged)),
    );
  }

  void _removeOption(int i) {
    if (_pollOptions.length <= 2) return;
    _rebuild(() => _pollOptions.removeAt(i).dispose());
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
      if (picked != null && mounted) _rebuild(() => _image = File(picked.path));
    } catch (caught) {
      logIgnoredError(caught, 'community.is_poll');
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
    _rebuild(() => _sending = true);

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
      _rebuild(() => _sending = false);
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
                  fontSize: _CreatePostScreenState._tDialog.sp,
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
                  fontSize: _CreatePostScreenState._sDialog.sp,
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
                      fontSize: _CreatePostScreenState._tButton.sp,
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
                : _rebuild(() => _step = 0),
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
                fontSize: _CreatePostScreenState._sCard.sp,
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
            fontSize: _CreatePostScreenState._tPage.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
            letterSpacing: -0.9,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t('Select a category', 'اختر قسماً'),
          style: TextStyle(
            fontSize: _CreatePostScreenState._sPage.sp,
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
              onTap: () => _rebuild(() => _category = c),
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
                          fontSize: _CreatePostScreenState._tChip.sp,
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
                fontSize: _CreatePostScreenState._tSection.sp,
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
                    fontSize: _CreatePostScreenState._sCard.sp,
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
                            fontSize: _CreatePostScreenState._tCard.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                          ),
                        ),
                        if (_isStaff) ...[
                          SizedBox(height: 0.2.h),
                          Text(
                            _roleLabel(widget.user.role),
                            style: TextStyle(
                              fontSize: _CreatePostScreenState._sCard.sp,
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
                    fontSize: _CreatePostScreenState._tBody.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                    height: 1.6,
                  ),
                  decoration: InputDecoration(
                    hintText: 'whats_on_your_mind'.tr(context),
                    hintStyle: TextStyle(
                      fontSize: _CreatePostScreenState._tBody.sp,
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
                  '$count/${_CreatePostScreenState._maxChars}',
                  style: TextStyle(
                    fontSize: _CreatePostScreenState._sCard.sp,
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
            fontSize: _CreatePostScreenState._tSection.sp,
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
                  onTap: () => _rebuild(() => _image = null),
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
          onTap: () => _rebuild(() {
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
          onTap: () => _rebuild(() => _pinned = !_pinned),
        ),
      ],
    );
  }
}

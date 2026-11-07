part of '../create_post_screen.dart';

extension _CreatePostScreenStatePollEditor on _CreatePostScreenState {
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
                    fontSize: _CreatePostScreenState._sCard.sp,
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
                      fontSize: _CreatePostScreenState._tOption.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                    decoration: InputDecoration(
                      hintText: L.t('Option ${i + 1}', 'خيار ${i + 1}'),
                      hintStyle: TextStyle(
                        fontSize: _CreatePostScreenState._tOption.sp,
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
      if (_pollOptions.length < _CreatePostScreenState._maxOptions)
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
                    fontSize: _CreatePostScreenState._tChip.sp,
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
              ? (onStep0 ? () => _rebuild(() => _step = 1) : _submit)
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
                        fontSize: _CreatePostScreenState._tButton.sp,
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
                fontSize: _CreatePostScreenState._tChip.sp,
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
                        fontSize: _CreatePostScreenState._tCard.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: _CreatePostScreenState._sCard.sp,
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

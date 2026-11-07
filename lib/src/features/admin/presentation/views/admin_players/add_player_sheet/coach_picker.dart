part of '../../admin_players_view.dart';

extension _AddPlayerSheetStateCoachPicker on _AddPlayerSheetState {
  Widget _buildCoachPicker() {
    final coaches =
        ref.watch(adminCoachesProvider(widget.gymId)).asData?.value ?? [];
    final selectedName = _selectedCoach != null
        ? '${_selectedCoach!.firstName ?? ''} ${_selectedCoach!.lastName ?? ''}'
              .trim()
        : null;

    return GestureDetector(
      onTap: () async {
        final picked = await showDialog<UserModel?>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            title: Text(
              L.t('Assign Coach', 'تعيين كوتش'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 18.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  // "No coach" option
                  ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 2.w,
                      vertical: 0.5.h,
                    ),
                    leading: CircleAvatar(
                      radius: 5.w,
                      backgroundColor: Hp.fill,
                      child: AppGlyph(
                        PhosphorIconsDuotone.userMinus,
                        color: Hp.muted,
                        size: 20.sp,
                      ),
                    ),
                    title: Text(
                      L.t('No coach', 'بدون كوتش'),
                      style: TextStyle(color: Hp.muted, fontSize: 14.sp),
                    ),
                    onTap: () => Navigator.pop(ctx),
                  ),
                  if (coaches.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(4.w),
                      child: Text(
                        L.t('No coaches available', 'لا يوجد كوتشات'),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 13.sp,
                        ),
                      ),
                    ),
                  ...coaches.map((c) {
                    final name = '${c.firstName ?? ''} ${c.lastName ?? ''}'
                        .trim();
                    return ListTile(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 2.w,
                        vertical: 0.5.h,
                      ),
                      leading: CircleAvatar(
                        radius: 5.w,
                        backgroundColor: const Color(
                          0xFF5BA8FF,
                        ).withValues(alpha: 0.2),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: Hp.blueText,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(
                        name.isEmpty ? c.email : name,
                        style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                      ),
                      subtitle: Text(
                        c.email,
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 12.5.sp,
                        ),
                      ),
                      onTap: () => Navigator.pop(ctx, c),
                    );
                  }),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  L.t('Cancel', 'إلغاء'),
                  style: const TextStyle(color: Hp.muted),
                ),
              ),
            ],
          ),
        );
        // null means user tapped "No coach" or dismissed — treat as no-coach
        if (picked != null || context.mounted) {
          _rebuild(() => _selectedCoach = picked);
        }
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          children: [
            AppGlyph(
              PhosphorIconsDuotone.user,
              color: _selectedCoach != null
                  ? Hp.blueText
                  : Hp.muted,
              size: 20.sp,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                selectedName?.isNotEmpty ?? false
                    ? selectedName!
                    : L.t(
                        'No coach assigned (optional)',
                        'لا يوجد مدرب معيّن (اختياري)',
                      ),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: selectedName?.isNotEmpty ?? false
                      ? Hp.ink
                      : Hp.muted,
                ),
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.faint,
              size: 12.sp,
            ),
          ],
        ),
      ),
    );
  }

  // ── Helper widgets ────────────────────────────────────────────────────────────

  Widget _section(String label) => Padding(
    padding: EdgeInsets.only(top: 2.5.h, bottom: 1.h),
    child: Text(
      label,
      style: TextStyle(
        color: Hp.orangeText,
        fontSize: 13.sp,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _row(List<Widget> children) => Row(
    children:
        children
            .expand((w) => [Expanded(child: w), SizedBox(width: 3.w)])
            .toList()
          ..removeLast(),
  );

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType type = TextInputType.text,
  }) => TextField(
    controller: ctrl,
    keyboardType: type,
    style: TextStyle(color: Hp.ink, fontSize: 15.sp),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
      filled: true,
      fillColor: Hp.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(2.5.w),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget _datePicker({
    required String label,
    required DateTime? value,
    required DateTime firstDate,
    required DateTime lastDate,
    required void Function(DateTime) onPick,
  }) {
    final display = value == null
        ? L.t('Tap to select', 'اضغط للاختيار')
        : DateFormat('MMM d, yyyy').format(value);
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: firstDate,
          lastDate: lastDate,
          builder: (ctx, child) => Theme(data: ThemeData.light(), child: child!),
        );
        if (picked != null) onPick(picked);
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: Hp.muted, fontSize: 13.sp),
            ),
            SizedBox(height: 0.4.h),
            Text(
              display,
              style: TextStyle(
                color: value != null ? Hp.blueText : Hp.muted,
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdown(
    String label,
    String current,
    Map<String, String> options,
    void Function(String) onChanged,
  ) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w),
    decoration: BoxDecoration(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(2.5.w),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: current,
        isExpanded: true,
        dropdownColor: Hp.fill,
        style: TextStyle(color: Hp.ink, fontSize: 15.sp),
        items: options.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(
                  e.value,
                  style: TextStyle(color: Hp.ink, fontSize: 15.sp),
                ),
              ),
            )
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    ),
  );
}

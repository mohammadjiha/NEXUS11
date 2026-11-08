part of '../bmi_detail_screen.dart';

class _NumberSheetState extends State<_NumberSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  String _error = '';
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final parsed = double.tryParse(_controller.text.trim());
    if (parsed == null || parsed < widget.min || parsed > widget.max) {
      setState(() => _error = L.t(
            'Enter a value between ${widget.min.toStringAsFixed(0)} and '
                '${widget.max.toStringAsFixed(0)}.',
            'أدخل قيمة بين ${widget.min.toStringAsFixed(0)} و'
                '${widget.max.toStringAsFixed(0)}.',
          ));
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.onSave(parsed);
      if (mounted) Navigator.pop(context);
    } catch (caught) {
      logIgnoredError(caught, 'player.bmi_detail_screen');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            L.t('Could not save. Try again.', 'تعذّر الحفظ. حاول مرة أخرى.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 5.5.w,
        right: 5.5.w,
        top: 2.h,
        // Lifts the sheet clear of the keyboard, which otherwise covers the
        // save button on every phone.
        bottom: MediaQuery.of(context).viewInsets.bottom + 3.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 11.w,
              height: 0.55.h,
              decoration: BoxDecoration(
                color: kMdLine,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          SizedBox(height: 3.h),
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w800,
              color: kMdInk,
              letterSpacing: -0.3,
            ),
          ),
          if (widget.note != null) ...[
            SizedBox(height: 0.8.h),
            Text(
              widget.note!,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w500,
                color: kMdMuted,
                height: 1.5,
              ),
            ),
          ],
          SizedBox(height: 2.5.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            decoration: BoxDecoration(
              color: kMdFill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: widget.decimals,
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    cursorColor: Hp.orange,
                    style: TextStyle(
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w800,
                      color: kMdInk,
                    ),
                    decoration: InputDecoration(
                      // AppTheme's global inputDecorationTheme fills every
                      // field white; that would paint over the container's
                      // own fill.
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '0',
                      hintStyle: TextStyle(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w800,
                        color: kMdLine,
                      ),
                      contentPadding: EdgeInsets.symmetric(vertical: 1.8.h),
                    ),
                  ),
                ),
                Text(
                  widget.unit,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: kMdMuted,
                  ),
                ),
              ],
            ),
          ),
          if (_error.isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Text(
              _error,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Hp.danger,
              ),
            ),
          ],
          SizedBox(height: 3.h),
          GestureDetector(
            onTap: _saving ? null : _save,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.9.h),
              decoration: BoxDecoration(
                color: _saving ? kMdLine : Hp.orange,
                borderRadius: BorderRadius.circular(99),
              ),
              alignment: Alignment.center,
              child: _saving
                  ? SizedBox(
                      width: 5.w,
                      height: 5.w,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Hp.onOrange,
                      ),
                    )
                  : Text(
                      L.t('Save', 'حفظ'),
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.onOrange,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

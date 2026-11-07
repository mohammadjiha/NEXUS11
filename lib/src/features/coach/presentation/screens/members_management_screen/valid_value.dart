part of '../members_management_screen.dart';

extension _AddPlayerFormStateValidValue on _AddPlayerFormState {
  String _validValue(String? value, Set<String> values, String fallback) {
    if (value != null && values.contains(value)) return value;
    return fallback;
  }

  TextStyle _fieldStyle() {
    return TextStyle(
      color: Hp.ink,
      fontSize: 14.sp,
      fontWeight: FontWeight.w700,
    );
  }

  InputDecoration _inputDec(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: Hp.muted,
        fontSize: 14.sp,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.faint),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.faint),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.blueText, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.danger),
      ),
    );
  }
}

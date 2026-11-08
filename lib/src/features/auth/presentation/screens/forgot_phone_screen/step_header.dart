part of '../forgot_phone_screen.dart';

extension _ForgotPhoneScreenStateStepHeader on _ForgotPhoneScreenState {
  Widget _stepHeader({required String title, required String subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 24.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
            height: 1.25,
            letterSpacing: -0.3,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
            height: 1.6,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required DuoIcon icon,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      inputFormatters: formatters,
      textDirection: TextDirection.ltr,
      cursorColor: Hp.orange,
      style: TextStyle(
        fontSize: 15.sp,
        fontWeight: FontWeight.w600,
        color: Hp.ink,
      ),
      decoration: _decoration(label: label, hint: hint, prefix: AppGlyph(icon)),
    );
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool show,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: !show,
      textDirection: TextDirection.ltr,
      cursorColor: Hp.orange,
      style: TextStyle(
        fontSize: 15.sp,
        fontWeight: FontWeight.w600,
        color: Hp.ink,
      ),
      decoration: _decoration(
        label: label,
        hint: '••••••',
        prefix: const AppGlyph(PhosphorIconsDuotone.lock),
        suffix: IconButton(
          icon: AppGlyph(show ? PhosphorIconsDuotone.eyeSlash : PhosphorIconsDuotone.eye),
          onPressed: onToggle,
        ),
      ),
    );
  }

  InputDecoration _decoration({
    required String label,
    required String hint,
    required Widget prefix,
    Widget? suffix,
  }) {
    final radius = BorderRadius.all(Radius.circular(3.5.w));
    const side   = BorderSide(color: Hp.line);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefix,
      suffixIcon: suffix,
      // The label sits ON the border once it floats, so it has to be the same
      // colour as the ring it interrupts.
      // The deep orange: the floating label is text, and #F97316 as text
      // on white is 2.8:1.
      floatingLabelStyle: const TextStyle(
        color: Hp.orangeText,
        fontWeight: FontWeight.w700,
      ),
      labelStyle: const TextStyle(color: Hp.muted),
      hintStyle: const TextStyle(color: Hp.faint),
      prefixIconColor: Hp.muted,
      suffixIconColor: Hp.muted,
      filled: true,
      fillColor: Hp.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      border:        OutlineInputBorder(borderRadius: radius, borderSide: side),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: side),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Hp.orange, width: 1.5),
      ),
    );
  }

  Widget _errorWidget() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 1.5.h),
      child: Text(
        _error!,
        style: TextStyle(
          color: Hp.danger,
          fontSize: 13.sp,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _primaryButton({required String label, required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          // White on indigo is 6.3:1.
          foregroundColor: Hp.onOrange,
          disabledBackgroundColor: Hp.fill,
          elevation: 0,
          padding: EdgeInsets.symmetric(vertical: 2.2.h),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Hp.onOrange),
              )
            : Text(label, style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

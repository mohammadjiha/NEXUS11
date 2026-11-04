import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../design/nexus_athletic.dart';

/// A six-digit SMS code as six boxes over one hidden field.
///
/// The field is the real input (it keeps the keyboard, paste and SMS
/// autofill); the boxes only draw what is in [controller]. [onCompleted]
/// fires once the sixth digit is typed.
class OtpCodeBoxes extends StatelessWidget {
  const OtpCodeBoxes({
    super.key,
    required this.controller,
    required this.focusNode,
    this.autofocus = true,
    this.onCompleted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final ValueChanged<String>? onCompleted;

  static const length = 6;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focusNode.requestFocus,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Real input — invisible & tiny, drives the boxes.
          SizedBox(
            width: 1,
            height: 1,
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                autofocus: autofocus,
                showCursor: false,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: length,
                onChanged: (v) {
                  if (v.length == length) onCompleted?.call(v);
                },
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
          // Left to right in both languages. A code is read and typed as one
          // number; under the Arabic Directionality the first digit landed in
          // the right-hand box, so "123456" showed as 654321 reading the row
          // the way the SMS shows it.
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final text = value.text;
              return Directionality(
                textDirection: TextDirection.ltr,
                // The gaps sit BETWEEN the boxes, outside them, so all six
                // Expanded slots get the same width. (A gap padded into each
                // slot but the last left the last slot wider, and with the
                // square boxes that made the last box visibly bigger.)
                child: Row(
                  children: [
                    for (var i = 0; i < length; i++) ...[
                      if (i > 0) SizedBox(width: 2.2.w),
                      Expanded(
                        // Square, whatever the screen width: the row sets
                        // the width and the height follows it.
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: _OtpBox(
                            digit: i < text.length ? text[i] : null,
                            active: i == text.length,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One digit of the code.
///
/// Empty boxes sit back on the grey fill; a typed digit gets a white box with
/// a navy edge; the box waiting for the next digit is outlined in orange with
/// a soft halo and a caret, so it is obvious where typing lands.
class _OtpBox extends StatelessWidget {
  const _OtpBox({required this.digit, required this.active});

  final String? digit;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final filled = digit != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: filled || active ? Colors.white : Ax.fill,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(
          color: active
              ? Ax.orange
              : filled
                  ? Ax.ink.withValues(alpha: 0.7)
                  : Ax.line,
          width: active ? 2 : 1.4,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: Ax.orange.withValues(alpha: 0.16),
                  spreadRadius: 3,
                ),
              ]
            : filled
                ? Ax.cardShadow
                : const [],
      ),
      alignment: Alignment.center,
      child: filled
          ? Transform.translate(
              // Tajawal keeps a deep Arabic descent (357/1000 em) under its
              // digits, so a centred line box leaves them ~0.18 em high.
              offset: Offset(0, 22.sp * 0.18),
              child: Text(
                digit!,
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink,
                  height: 1,
                ),
              ),
            )
          : active
              ? Container(
                  width: 2.5,
                  height: 2.6.h,
                  decoration: BoxDecoration(
                    color: Ax.orange,
                    borderRadius: BorderRadius.circular(2),
                  ),
                )
              : null,
    );
  }
}

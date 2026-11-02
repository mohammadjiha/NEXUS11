import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../domain/library_rules.dart';

/// The pieces the suggest-an-exercise / suggest-a-food forms and the super
/// admin's review are built from. One look for all three, so what the super
/// admin reviews is laid out exactly as the player filled it in.

class LibFormScaffold extends StatelessWidget {
  const LibFormScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    required this.bottom,
    this.action,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget bottom;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsetsDirectional.only(
                top: top + 1.2.h,
                start: 5.w,
                end: 5.w,
                bottom: 2.4.h,
              ),
              decoration: BoxDecoration(
                color: Hp.hero,
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(7.w)),
                boxShadow: Hp.heroShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                          color: Colors.white),
                    ),
                    const Spacer(),
                    ?action,
                  ]),
                  SizedBox(height: 0.6.h),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -0.4,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.onHeroMuted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: children,
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.5.h),
                child: bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A titled white card grouping a few fields.
class LibSection extends StatelessWidget {
  const LibSection({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Container(
        decoration: Hp.card,
        padding: EdgeInsets.fromLTRB(4.w, 1.8.h, 4.w, 0.6.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.4.h),
            ...children,
          ],
        ),
      ),
    );
  }
}

InputDecoration _decoration(String label, {String? hint, String? helper}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      errorMaxLines: 3,
      filled: true,
      fillColor: Hp.fill,
      isDense: true,
      labelStyle: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
      hintStyle: TextStyle(fontSize: 13.sp, color: Hp.faint),
      helperStyle: TextStyle(fontSize: 12.sp, color: Hp.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.orange, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Hp.danger),
      ),
    );

class LibTextField extends StatelessWidget {
  const LibTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.maxLength,
    this.maxLines = 1,
    this.number = false,
    this.validator,
    this.textDirection,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final int? maxLength;
  final int maxLines;
  final bool number;
  final String? Function(String)? validator;
  final TextDirection? textDirection;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.4.h),
      child: TextFormField(
        controller: controller,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        textDirection: textDirection,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
        onChanged: onChanged,
        style: TextStyle(fontSize: 14.5.sp, color: Hp.ink),
        decoration: _decoration(label, hint: hint, helper: helper)
            .copyWith(counterText: maxLength == null ? null : ''),
        validator: validator == null
            ? null
            : (v) => validator!((v ?? '').trim()),
      ),
    );
  }
}

/// One choice from a fixed list, picked in a bottom sheet. Free text is
/// never an option for a category — see library_rules.dart.
class LibPicker extends FormField<String> {
  LibPicker({
    super.key,
    required String label,
    required List<LibOption> options,
    required String? value,
    required ValueChanged<String> onChanged,
    bool required = true,
  }) : super(
          initialValue: value,
          validator: (v) =>
              required && (v == null || v.isEmpty) ? L.t('Required', 'مطلوب') : null,
          builder: (state) {
            final ctx = state.context;
            final current = options.where((o) => o.key == state.value);
            return Padding(
              padding: EdgeInsets.only(bottom: 1.4.h),
              child: InkWell(
                borderRadius: BorderRadius.circular(3.w),
                onTap: () async {
                  final picked = await showModalBottomSheet<String>(
                    context: ctx,
                    useSafeArea: true,
                    isScrollControlled: true,
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(6.w)),
                    ),
                    builder: (_) => _OptionSheet(
                      title: label,
                      options: options,
                      selected: state.value,
                    ),
                  );
                  if (picked != null) {
                    state.didChange(picked);
                    onChanged(picked);
                  }
                },
                child: InputDecorator(
                  isEmpty: current.isEmpty,
                  decoration: _decoration(label).copyWith(
                    errorText: state.errorText,
                    suffixIcon: const AppGlyph(PhosphorIconsDuotone.caretDown),
                  ),
                  child: Text(
                    current.isEmpty ? '' : current.first.label(L.isAr),
                    style: TextStyle(fontSize: 14.5.sp, color: Hp.ink),
                  ),
                ),
              ),
            );
          },
        );
}

class _OptionSheet extends StatelessWidget {
  const _OptionSheet({
    required this.title,
    required this.options,
    required this.selected,
  });
  final String title;
  final List<LibOption> options;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: 75.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 1.h),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    title: Text(
                      o.label(L.isAr),
                      style: TextStyle(fontSize: 14.5.sp, color: Hp.ink),
                    ),
                    // The English key too, so an Arabic speaker sees the term
                    // a coach or a video will use.
                    subtitle: L.isAr
                        ? Text(o.key,
                            style: TextStyle(fontSize: 12.sp, color: Hp.muted))
                        : null,
                    trailing: o.key == selected
                        ? const AppGlyph(PhosphorIconsDuotone.check, color: Hp.orangeText)
                        : null,
                    onTap: () => Navigator.of(context).pop(o.key),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Several choices from a fixed list, as chips.
class LibMultiChips extends StatelessWidget {
  const LibMultiChips({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.max = 6,
  });

  final String label;
  final List<LibOption> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.4.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 13.5.sp, color: Hp.muted)),
          SizedBox(height: 0.8.h),
          Wrap(
            spacing: 1.6.w,
            runSpacing: 0.8.h,
            children: [
              for (final o in options)
                FilterChip(
                  label: Text(o.label(L.isAr),
                      style: TextStyle(fontSize: 12.5.sp)),
                  selected: selected.contains(o.key),
                  selectedColor: Hp.orangeBg,
                  checkmarkColor: Hp.orangeText,
                  onSelected: (on) {
                    final next = {...selected};
                    if (on) {
                      if (next.length >= max) return;
                      next.add(o.key);
                    } else {
                      next.remove(o.key);
                    }
                    onChanged(next);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// An ordered list of short texts (the exercise's steps), one field each.
class LibStepsEditor extends StatelessWidget {
  const LibStepsEditor({
    super.key,
    required this.label,
    required this.controllers,
    required this.onChanged,
    this.textDirection,
  });

  final String label;
  final List<TextEditingController> controllers;
  final VoidCallback onChanged;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < controllers.length; i++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LibTextField(
                  controller: controllers[i],
                  label: '$label ${i + 1}',
                  maxLines: 3,
                  maxLength: LibLimits.step,
                  textDirection: textDirection,
                  validator: (v) => textProblem(v, '$label ${i + 1}'),
                ),
              ),
              if (controllers.length > 1)
                IconButton(
                  onPressed: () {
                    controllers.removeAt(i).dispose();
                    onChanged();
                  },
                  icon: const AppGlyph(PhosphorIconsDuotone.minusCircle,
                      color: Hp.muted),
                ),
            ],
          ),
        if (controllers.length < LibLimits.steps)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () {
                controllers.add(TextEditingController());
                onChanged();
              },
              icon: const AppGlyph(PhosphorIconsDuotone.plus, color: Hp.orangeText),
              label: Text(
                L.t('Add a step', 'أضف خطوة'),
                style: TextStyle(
                  color: Hp.orangeText,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5.sp,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The orange primary button with a spinner while [busy].
class LibPrimaryButton extends StatelessWidget {
  const LibPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.color = Hp.orange,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          padding: EdgeInsets.symmetric(vertical: 1.7.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4.w),
          ),
        ),
        onPressed: busy ? null : onPressed,
        child: busy
            ? SizedBox(
                width: 5.w,
                height: 5.w,
                child: const CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900),
              ),
      ),
    );
  }
}

/// Parses what a person types as a number: Arabic-Indic digits and a comma
/// decimal included. Null for anything else.
double? parseLibNumber(String s) {
  final t = foldDigits(s.trim()).replaceAll('٫', '.').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

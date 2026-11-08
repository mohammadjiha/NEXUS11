part of '../profile_settings_screen.dart';

/// Edits users/{uid}.allergies — free text, the player's own words ("فستق،
/// جلوتين"). Self-editable in firestore.rules; nobody else writes it.
class _AllergiesSheet extends ConsumerStatefulWidget {
  const _AllergiesSheet({required this.initial});

  final String initial;

  static Future<void> show(BuildContext context, String current) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _AllergiesSheet(initial: current),
      );

  @override
  ConsumerState<_AllergiesSheet> createState() => _AllergiesSheetState();
}

class _AllergiesSheetState extends ConsumerState<_AllergiesSheet> {
  late final _ctrl = TextEditingController(text: widget.initial);
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(userRepositoryProvider).updateUser(uid, {
        'allergies': _ctrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.success(context, L.t('Saved', 'انحفظ'));
    } catch (caught) {
      logIgnoredError(caught, 'profile.allergies_sheet');
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, L.t('Could not save', 'تعذّر الحفظ'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t('Food allergies', 'الحساسية من الأكل'),
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: Hp.ink),
              ),
              SizedBox(height: 0.8.h),
              Text(
                L.t(
                  'Sent with every meal order so the kitchen knows. Separate with commas.',
                  'بتنبعت مع كل طلب أكل ليعرف المطبخ. افصل بينها بفاصلة.',
                ),
                style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.5),
              ),
              SizedBox(height: 1.6.h),
              TextField(
                controller: _ctrl,
                maxLines: 2,
                maxLength: 200,
                autofocus: true,
                style: TextStyle(fontSize: 15.sp, color: Hp.ink),
                decoration: InputDecoration(
                  hintText: L.t('e.g. peanuts, gluten, shrimp', 'مثلاً: فستق، جلوتين، جمبري'),
                  hintStyle: TextStyle(fontSize: 14.sp, color: Hp.muted),
                  filled: true,
                  fillColor: Hp.fill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              SizedBox(height: 1.4.h),
              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    foregroundColor: Hp.onOrange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Hp.onOrange),
                        )
                      : Text(
                          L.t('Save', 'حفظ'),
                          style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

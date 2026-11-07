import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/data/user_repository.dart';
import '../../data/avatar_catalog.dart';

/// Pick one of the bundled avatars, or upload a photo instead.
///
/// Both, not either. The upload path already exists and works (crop + Storage
/// via _pickAndUploadPhoto), so replacing it with a grid would delete a
/// working feature to add a new one.
///
/// [onUpload] is handed in rather than imported, so this screen doesn't need
/// to know about ImageCropper, Storage, or the profile provider — it stays a
/// picker.
class AvatarPickerScreen extends ConsumerStatefulWidget {
  const AvatarPickerScreen({
    super.key,
    this.currentAvatarId,
    this.hasPhoto = false,
    required this.onUpload,
  });

  final String? currentAvatarId;

  /// True when the user already has an uploaded photo — which OUTRANKS any
  /// avatar, so the screen has to say so or a new selection looks broken.
  final bool hasPhoto;

  final VoidCallback onUpload;

  @override
  ConsumerState<AvatarPickerScreen> createState() => _AvatarPickerScreenState();
}

class _AvatarPickerScreenState extends ConsumerState<AvatarPickerScreen> {
  String? _selected;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.currentAvatarId;
  }

  Future<void> _save() async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null || _saving) return;
    setState(() => _saving = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      // A single field on the user's own document. photoUrl is untouched —
      // choosing an avatar must not delete a photo the user uploaded.
      await ref.read(userRepositoryProvider).updateUser(uid, {
        'avatarId': _selected,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      navigator.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            L.t("Couldn't save ($e).", 'تعذّر الحفظ ($e).'),
          ),
          backgroundColor: Hp.danger,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ids = AvatarCatalog.ids;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ──
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.h),
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.pop(context),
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
                        size: 15.sp,
                        color: Hp.ink,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (_selected != null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _selected = null),
                      child: Text(
                        L.t('Clear', 'إزالة'),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Choose your avatar', 'اختر صورتك'),
                      style: TextStyle(
                        fontSize: 25.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                        letterSpacing: -0.9,
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      L.t(
                        '${AvatarCatalog.count} to pick from, or upload your own photo.',
                        '${AvatarCatalog.count} صورة جاهزة، أو ارفع صورتك.',
                      ),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                        height: 1.5,
                      ),
                    ),

                    // An uploaded photo beats any avatar. Without saying so,
                    // a user picks a face, saves, and sees their old photo
                    // still there — and concludes the screen is broken.
                    if (widget.hasPhoto) ...[
                      SizedBox(height: 2.h),
                      Container(
                        padding: EdgeInsets.all(3.5.w),
                        decoration: BoxDecoration(
                          color: Hp.orange.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4.w),
                        ),
                        child: Row(
                          children: [
                            AppGlyph(
                              PhosphorIconsDuotone.info,
                              size: 16.sp,
                              color: Hp.orange,
                            ),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: Text(
                                L.t(
                                  'Your uploaded photo is shown instead. Remove it to use an avatar.',
                                  'صورتك المرفوعة تُعرض بدلاً منها. احذفها لاستخدام أفاتار.',
                                ),
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Hp.orange,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    SizedBox(height: 2.5.h),

                    // Wrap, not GridView: a grid inside a scroll view needs a
                    // fixed height or shrinkWrap, and both fight the outer
                    // scroll. A Wrap just flows.
                    Wrap(
                      spacing: 4.w,
                      runSpacing: 2.h,
                      children: ids.map((id) {
                        final on = _selected == id;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _selected = id),
                          child: AnimatedScale(
                            duration: const Duration(milliseconds: 160),
                            scale: on ? 1.0 : 0.94,
                            child: UserAvatar(
                              size: 26.w,
                              avatarId: id,
                              // The ring is the selection: these images have
                              // OPAQUE backgrounds, so a tinted circle behind
                              // them would never show.
                              borderColor: on
                                  ? Hp.orange
                                  : Colors.transparent,
                              borderWidth: on ? 3 : 3,
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    SizedBox(height: 3.h),

                    // ── Upload instead ──
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onUpload,
                      child: Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(vertical: 2.5.h),
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(5.w),
                        ),
                        child: Column(
                          children: [
                            AppGlyph(
                              PhosphorIconsDuotone.uploadSimple,
                              size: 22.sp,
                              color: Hp.orange,
                            ),
                            SizedBox(height: 1.h),
                            Text(
                              L.t('Upload your own photo', 'ارفع صورتك'),
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.ink,
                              ),
                            ),
                            SizedBox(height: 0.3.h),
                            Text(
                              L.t('JPG or PNG', 'JPG أو PNG'),
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w600,
                                color: Hp.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Save ──
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
              child: SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  // Enabled even with nothing selected, because clearing the
                  // avatar is a real choice — the "Clear" action above sets
                  // _selected to null and this is what commits it.
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    disabledBackgroundColor:
                        Hp.orange.withValues(alpha: 0.35),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: _saving
                      ? SizedBox(
                          width: 5.w,
                          height: 5.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          L.t('Save', 'حفظ'),
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

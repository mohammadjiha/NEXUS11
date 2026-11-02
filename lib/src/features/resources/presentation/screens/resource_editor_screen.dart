import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/resources_repository.dart';
import '../../domain/models/resource_model.dart';

/// Write or edit one library resource. Super admin only.
///
/// The rules are the boundary, not this screen: `resources` allows create,
/// update and delete to `isSuperAdmin()` alone, so a player who somehow
/// reached this form would simply have every save refused.
class ResourceEditorScreen extends ConsumerStatefulWidget {
  const ResourceEditorScreen({super.key, this.existing});

  /// null = new. Otherwise the document being edited.
  final ResourceItem? existing;

  @override
  ConsumerState<ResourceEditorScreen> createState() =>
      _ResourceEditorScreenState();
}

class _ResourceEditorScreenState extends ConsumerState<ResourceEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _excerpt;
  late final TextEditingController _body;
  late final TextEditingController _authorName;
  late final TextEditingController _authorTitle;
  late final TextEditingController _tags;
  late final TextEditingController _readMinutes;

  late ResourceType _type;
  late bool _featured;
  late bool _published;

  String _coverUrl = '';
  bool _uploading = false;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _excerpt = TextEditingController(text: e?.excerpt ?? '');
    _body = TextEditingController(text: e?.body ?? '');
    _authorName = TextEditingController(text: e?.authorName ?? '');
    _authorTitle = TextEditingController(text: e?.authorTitle ?? '');
    _tags = TextEditingController(text: (e?.tags ?? const []).join(', '));
    _readMinutes = TextEditingController(
      text: (e?.readMinutes ?? 0) > 0 ? '${e!.readMinutes}' : '',
    );
    _type = e?.type ?? ResourceType.article;
    _featured = e?.isFeatured ?? false;
    // A NEW resource starts published. The draft switch is for taking
    // something back down, which is the rarer case.
    _published = e?.isPublished ?? true;
    _coverUrl = e?.coverUrl ?? '';

    for (final c in [_title, _excerpt, _body]) {
      c.addListener(_onChanged);
    }
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    for (final c in [
      _title,
      _excerpt,
      _body,
      _authorName,
      _authorTitle,
      _tags,
      _readMinutes,
    ]) {
      c.removeListener(_onChanged);
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickCover() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      // Covers are shown at 22.h wide — 1600px is already generous, and it
      // keeps a 6 MB camera file from becoming a 6 MB download for every
      // reader.
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null) return;

    setState(() => _uploading = true);
    final bytes = await picked.readAsBytes();
    final url = await ref
        .read(resourcesRepositoryProvider)
        .uploadCover(bytes, '${DateTime.now().millisecondsSinceEpoch}.jpg');
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url != null) _coverUrl = url;
    });
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.t(
              'Upload failed — are you signed in as super admin?',
              'فشل الرفع — هل أنت مسجّل كسوبر أدمن؟',
            ),
          ),
          backgroundColor: NexusPalette.bad,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final item = ResourceItem(
      id: widget.existing?.id ?? '',
      type: _type,
      title: _title.text.trim(),
      excerpt: _excerpt.text.trim(),
      body: _body.text.trim(),
      coverUrl: _coverUrl,
      authorName: _authorName.text.trim(),
      authorTitle: _authorTitle.text.trim(),
      authorPhotoUrl: widget.existing?.authorPhotoUrl ?? '',
      tags: _tags.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList(),
      readMinutes: int.tryParse(_readMinutes.text.trim()) ?? 0,
      isFeatured: _featured,
      isPublished: _published,
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
      // Never rewritten from the form — an edit must not reset the count.
      likesCount: widget.existing?.likesCount ?? 0,
      likedBy: widget.existing?.likedBy ?? const [],
    );

    try {
      await ref
          .read(resourcesRepositoryProvider)
          .save(item, id: widget.existing?.id);
      navigator.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final denied = e.toString().contains('permission-denied');
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? L.t(
                    'Only the super admin can publish here.',
                    'النشر هنا للسوبر أدمن وحده.',
                  )
                : '$e',
          ),
          backgroundColor: NexusPalette.bad,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  bool get _canSave =>
      _title.text.trim().isNotEmpty &&
      _excerpt.text.trim().isNotEmpty &&
      _body.text.trim().isNotEmpty &&
      !_saving &&
      !_uploading;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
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
                        color: NexusPalette.fill,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: AppGlyph(
                        PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                        size: 15.sp,
                        color: NexusPalette.ink,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      _isEdit
                          ? L.t('Edit resource', 'تعديل مادة')
                          : L.t('New resource', 'مادة جديدة'),
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w900,
                        color: NexusPalette.ink,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 3.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Cover ──
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _uploading ? null : _pickCover,
                      child: Container(
                        height: 20.h,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: NexusPalette.fill,
                          borderRadius: BorderRadius.circular(5.w),
                          image: _coverUrl.isEmpty
                              ? null
                              : DecorationImage(
                                  image: netImage(_coverUrl, cacheWidth: 1080),
                                  fit: BoxFit.cover,
                                ),
                        ),
                        alignment: Alignment.center,
                        child: _uploading
                            ? const CircularProgressIndicator(
                                color: kBrandOrange,
                              )
                            : _coverUrl.isEmpty
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppGlyph(
                                    PhosphorIconsDuotone.imageSquare,
                                    size: 24.sp,
                                    color: kBrandOrange,
                                  ),
                                  SizedBox(height: 1.h),
                                  Text(
                                    L.t('Add a cover', 'أضِف غلافاً'),
                                    style: TextStyle(
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w800,
                                      color: NexusPalette.muted,
                                    ),
                                  ),
                                ],
                              )
                            : null,
                      ),
                    ),
                    SizedBox(height: 2.5.h),

                    // ── Type ──
                    _label(L.t('Type', 'النوع')),
                    SizedBox(height: 1.h),
                    Wrap(
                      spacing: 2.w,
                      runSpacing: 1.h,
                      children: ResourceType.values.map((t) {
                        final on = _type == t;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _type = t),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.h,
                            ),
                            decoration: BoxDecoration(
                              color: on ? kBrandOrange : NexusPalette.fill,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              t.name,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: on ? Colors.white : NexusPalette.muted,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    SizedBox(height: 2.5.h),

                    _field(L.t('Title', 'العنوان'), _title),
                    _field(
                      L.t('Excerpt (one or two lines)', 'مقتطف (سطر أو سطران)'),
                      _excerpt,
                      lines: 2,
                    ),
                    _field(
                      L.t(
                        'Body — separate paragraphs with a blank line',
                        'النصّ — افصل الفقرات بسطر فارغ',
                      ),
                      _body,
                      lines: 10,
                    ),
                    _field(L.t('Author name', 'اسم الكاتب'), _authorName),
                    _field(
                      L.t('Author title', 'صفة الكاتب'),
                      _authorTitle,
                    ),
                    _field(
                      L.t('Tags, comma separated', 'الوسوم، مفصولة بفاصلة'),
                      _tags,
                    ),
                    _field(
                      L.t('Read minutes', 'دقائق القراءة'),
                      _readMinutes,
                      number: true,
                    ),

                    _switchRow(
                      icon: PhosphorIconsDuotone.star,
                      title: L.t('Featured', 'مميّزة'),
                      subtitle: L.t(
                        'Shown large at the top of the tab.',
                        'تظهر كبيرة في أعلى التبويب.',
                      ),
                      value: _featured,
                      onTap: () => setState(() => _featured = !_featured),
                    ),
                    SizedBox(height: 1.2.h),
                    _switchRow(
                      icon: _published
                          ? PhosphorIconsDuotone.eye
                          : PhosphorIconsDuotone.eyeSlash,
                      title: L.t('Published', 'منشورة'),
                      subtitle: _published
                          ? L.t('Visible to everyone.', 'مرئية للجميع.')
                          : L.t(
                              'Draft — nobody but you sees it.',
                              'مسوّدة — لا يراها أحد غيرك.',
                            ),
                      value: _published,
                      onTap: () => setState(() => _published = !_published),
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
              child: SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  onPressed: _canSave ? _save : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kBrandOrange,
                    disabledBackgroundColor:
                        kBrandOrange.withValues(alpha: 0.35),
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
                          _isEdit
                              ? L.t('Save changes', 'حفظ التعديلات')
                              : L.t('Publish', 'نشر'),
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

  Widget _label(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12.5.sp,
      fontWeight: FontWeight.w800,
      color: NexusPalette.muted,
    ),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    int lines = 1,
    bool number = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          SizedBox(height: 0.8.h),
          TextField(
            controller: controller,
            minLines: lines,
            maxLines: lines,
            keyboardType: number ? TextInputType.number : TextInputType.multiline,
            cursorColor: kBrandOrange,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: NexusPalette.ink,
              height: 1.5,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: NexusPalette.fill,
              border: _border(),
              enabledBorder: _border(),
              focusedBorder: _border(focused: true),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 4.w,
                vertical: 1.8.h,
              ),
            ),
          ),
        ],
      ),
    );
  }

  OutlineInputBorder _border({bool focused = false}) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(4.w),
    borderSide: focused
        ? const BorderSide(color: kBrandOrange, width: 1.6)
        : BorderSide.none,
  );

  Widget _switchRow({
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required bool value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: NexusPalette.fill,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Row(
          children: [
            AppGlyph(
              icon,
              size: 16.sp,
              color: value ? kBrandOrange : NexusPalette.muted,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: NexusPalette.ink,
                    ),
                  ),
                  SizedBox(height: 0.2.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w600,
                      color: NexusPalette.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 12.w,
              height: 6.4.w,
              padding: EdgeInsets.all(0.7.w),
              decoration: BoxDecoration(
                color: value ? kBrandOrange : NexusPalette.line,
                borderRadius: BorderRadius.circular(99),
              ),
              alignment: value
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Container(
                width: 5.w,
                height: 5.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

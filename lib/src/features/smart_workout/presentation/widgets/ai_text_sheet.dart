import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../services/ai_training_text.dart';

/// A short AI explanation in a sheet: the plain-words [fallback] shows at
/// once, and the AI's wording replaces it when it arrives — or the fallback
/// simply stays if the AI isn't available.
Future<void> showAiTextSheet(
  BuildContext context, {
  required String title,
  required String kind,
  required Map<String, dynamic> facts,
  required String fallback,
  String? forUid,
  String? cacheKey,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => AiTextBody(
      title: title,
      kind: kind,
      facts: facts,
      fallback: fallback,
      forUid: forUid,
      cacheKey: cacheKey,
    ),
  );
}

class AiTextBody extends StatefulWidget {
  const AiTextBody({
    super.key,
    required this.title,
    required this.kind,
    required this.facts,
    required this.fallback,
    this.forUid,
    this.cacheKey,
    this.inSheet = true,
  });

  final String title;
  final String kind;
  final Map<String, dynamic> facts;
  final String fallback;
  final String? forUid;
  final String? cacheKey;
  final bool inSheet;

  @override
  State<AiTextBody> createState() => _AiTextBodyState();
}

class _AiTextBodyState extends State<AiTextBody> {
  late Future<String> _ai;

  @override
  void initState() {
    super.initState();
    _ai = Future(() => AiTrainingText.fetch(
          kind: widget.kind,
          facts: widget.facts,
          isAr: L.isAr,
          forUid: widget.forUid,
          key: widget.cacheKey,
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.inSheet
          ? EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 4.h)
          : EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.inSheet) ...[
            Text(widget.title, style: Ax.title),
            SizedBox(height: 1.4.h),
          ],
          FutureBuilder<String>(
            future: _ai,
            builder: (context, snap) {
              final loading = snap.connectionState != ConnectionState.done;
              final text = snap.hasData ? snap.data! : widget.fallback;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: Ax.body.copyWith(
                      height: 1.6,
                      color: loading ? Ax.muted : Ax.ink,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  Row(
                    children: [
                      if (loading) ...[
                        SizedBox(
                          width: 3.5.w,
                          height: 3.5.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Ax.orange,
                          ),
                        ),
                        SizedBox(width: 2.w),
                      ],
                      Expanded(
                        child: Text(
                          loading
                              ? L.t('Writing a clearer explanation…',
                                  'بنجهّز شرح أوضح…')
                              : snap.hasData
                                  ? L.t(
                                      'Written by AI from your own numbers — it explains, it doesn\'t change your plan.',
                                      'مكتوب بالذكاء الاصطناعي من أرقامك — بيشرح بس، وما بيغيّر خطتك.')
                                  : L.t('From your numbers.', 'من أرقامك.'),
                          style: Ax.caption,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

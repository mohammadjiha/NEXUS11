part of '../coach_player_detail_screen.dart';

class _PushWorkoutTemplateSheet extends ConsumerStatefulWidget {
  final List<UserModel> players;

  const _PushWorkoutTemplateSheet({required this.players});

  @override
  ConsumerState<_PushWorkoutTemplateSheet> createState() =>
      _PushWorkoutTemplateSheetState();
}

class _PushWorkoutTemplateSheetState
    extends ConsumerState<_PushWorkoutTemplateSheet> {
  final Set<String> _selectedPlayerIds = {};
  String _query = '';
  String? _templateId;
  bool _saving = false;

  String _playerName(UserModel player) {
    final name = '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
    return name.isNotEmpty ? name : player.email;
  }

  Future<void> _push(List<CoachWorkoutTemplate> templates) async {
    CoachWorkoutTemplate? template;
    for (final item in templates) {
      if (item.id == _templateId) {
        template = item;
        break;
      }
    }
    final coachId = ref.read(authStateProvider).asData?.value?.uid;
    if (template == null) {
      _toast(L.t('Pick a template first', 'اختار قالب أولًا'));
      return;
    }
    if (_selectedPlayerIds.isEmpty) {
      _toast(L.t('Pick at least one player', 'اختار لاعب واحد على الأقل'));
      return;
    }
    if (coachId == null || coachId.isEmpty) {
      _toast(L.t("Couldn't identify the coach account", 'تعذر تحديد حساب المدرب'));
      return;
    }

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    var closedAfterSave = false;
    try {
      await ref
          .read(coachPlanRepositoryProvider)
          .pushTemplateToPlayers(
            template: template,
            playerIds: _selectedPlayerIds.toList(),
            coachId: coachId,
          );
      if (!mounted) return;
      final message = '\u062A\u0645 \u0625\u0631\u0633\u0627\u0644 ${template.name} \u0625\u0644\u0649 ${_selectedPlayerIds.length} \u0644\u0627\u0639\u0628 \u2705';
      setState(() => _saving = false);
      closedAfterSave = true;
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    } catch (e) {
      _toast('\u062A\u0639\u0630\u0631 \u0625\u0631\u0633\u0627\u0644 \u0627\u0644\u062C\u062F\u0648\u0644: $e');
    } finally {
      if (mounted && !closedAfterSave) setState(() => _saving = false);
    }
  }

  void _toast(String message) {
    AppSnackbar.auto(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final templatesAsync = ref.watch(coachWorkoutTemplatesProvider);
    final players = widget.players.where((player) {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return _playerName(player).toLowerCase().contains(q) ||
          player.email.toLowerCase().contains(q);
    }).toList();

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.55,
        builder: (ctx, scrollController) {
          return Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h),
            child: templatesAsync.when(
              loading: () => const SkeletonListPage(count: 5),
              error: (e, _) => Center(child: Text(L.t("Couldn't load templates: $e", 'تعذر تحميل القوالب: $e'))),
              data: (templates) {
                if (_templateId == null && templates.isNotEmpty) {
                  _templateId = templates.first.id;
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 12.w,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Hp.line,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      L.t('Send a plan to a group', 'إرسال جدول لمجموعة'),
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.5.h),
                    Text(
                      L.t("The selected players will be locked to the coach's plan.", 'اللاعبين المختارين راح يتقفل عليهم جدول المدرب.'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        color: Hp.muted,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    if (templates.isEmpty)
                      Expanded(
                        child: Center(
                          child: Text(
                            L.t('No templates yet. Open a saved player plan and tap Save as template.', 'ما في قوالب بعد. افتح جدول لاعب محفوظ واضغط حفظ كقالب.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: Hp.muted,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      Text(
                        L.t('Template', 'القالب'),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      SizedBox(
                        height: 5.5.h,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: templates.length,
                          separatorBuilder: (_, _) => SizedBox(width: 2.w),
                          itemBuilder: (_, index) {
                            final template = templates[index];
                            final selected = template.id == _templateId;
                            return GestureDetector(
                              onTap: () =>
                                  setState(() => _templateId = template.id),
                              child: Container(
                                padding: EdgeInsets.symmetric(horizontal: 4.w),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Hp.ink
                                      : Hp.fill,
                                  borderRadius: BorderRadius.circular(3.w),
                                  border: Border.all(
                                    color: selected
                                        ? Hp.ink
                                        : Hp.line,
                                  ),
                                ),
                                child: Text(
                                  L.t('${template.name} · ${template.days.length} days', '${template.name} · ${template.days.length} أيام'),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: selected
                                        ? Colors.white
                                        : Hp.ink,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(height: 2.h),
                      TextField(
                        onChanged: (value) => debounceSetState(this, () => setState(() => _query = value)),
                        decoration: InputDecoration(
                          hintText: L.t('Search for a player...', 'ابحث عن لاعب...'),
                          prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(3.w),
                          ),
                        ),
                      ),
                      SizedBox(height: 1.h),
                      Row(
                        children: [
                          Text(
                            L.t('Selected: ${_selectedPlayerIds.length}', 'مختار: ${_selectedPlayerIds.length}'),
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.muted,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(() {
                              if (_selectedPlayerIds.length ==
                                  widget.players.length) {
                                _selectedPlayerIds.clear();
                              } else {
                                _selectedPlayerIds
                                  ..clear()
                                  ..addAll(widget.players.map((p) => p.uid));
                              }
                            }),
                            child: Text(
                              _selectedPlayerIds.length == widget.players.length
                                  ? L.t('Clear all', 'إلغاء الكل')
                                  : L.t('Select all', 'تحديد الكل'),
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          itemCount: players.length,
                          itemBuilder: (_, index) {
                            final player = players[index];
                            final selected = _selectedPlayerIds.contains(
                              player.uid,
                            );
                            return CheckboxListTile(
                              value: selected,
                              onChanged: (_) => setState(() {
                                if (selected) {
                                  _selectedPlayerIds.remove(player.uid);
                                } else {
                                  _selectedPlayerIds.add(player.uid);
                                }
                              }),
                              title: Text(
                                _playerName(player),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(player.email),
                              activeColor: Hp.ink,
                              controlAffinity: ListTileControlAffinity.leading,
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _saving ? null : () => _push(templates),
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const AppGlyph(PhosphorIconsDuotone.lock),
                          label: Text(
                            _saving ? L.t('Sending...', 'جار الإرسال...') : L.t('Send and lock the plan', 'إرسال وقفل الخطة'),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Hp.ink,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(vertical: 1.8.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

// Split-type VALUES are stored/compared in English everywhere (Firestore,
// providers, matching logic) — only the on-screen label is translated.
const _splitTypeKeys = {
  'Push/Pull/Legs': 'split_ppl',
  'Upper/Lower': 'split_upper_lower',
  'Full Body': 'split_full_body',
  'Bro Split': 'split_bro',
  'Arnold Split': 'split_arnold',
  'Custom': 'custom_label',
};
String splitTypeDisplayLabel(BuildContext context, String s) {
  final key = _splitTypeKeys[s];
  return key != null ? key.tr(context) : s;
}

// ─── Edit Plan Sheet ──────────────────────────────────────────────────────────

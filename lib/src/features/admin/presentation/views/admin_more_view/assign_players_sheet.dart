part of '../admin_more_view.dart';

/// Multi-select: search, «بدون كوتش» filter, select all, then one button.
class _AssignPlayersSheet extends StatefulWidget {
  const _AssignPlayersSheet({required this.coachName, required this.players});
  final String coachName;
  final List<UserModel> players;

  @override
  State<_AssignPlayersSheet> createState() => _AssignPlayersSheetState();
}

class _AssignPlayersSheetState extends State<_AssignPlayersSheet> {
  final Set<String> _picked = {};
  String _q = '';
  bool _noCoachOnly = false;

  String _name(UserModel p) {
    final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return n.isEmpty ? p.email : n;
  }

  List<UserModel> get _shown {
    final q = _q.trim().toLowerCase();
    return widget.players.where((p) {
      if (_noCoachOnly && (p.assignedCoachUid ?? '').isNotEmpty) return false;
      if (q.isEmpty) return true;
      return _name(p).toLowerCase().contains(q) || (p.phone ?? '').contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final allShownPicked = shown.isNotEmpty && shown.every((p) => _picked.contains(p.uid));
    final picked = widget.players.where((p) => _picked.contains(p.uid)).toList();

    Widget chip(String label, bool sel, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: sel ? Hp.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: sel ? null : Border.all(color: Hp.line),
            ),
            child: Text(label,
                style: TextStyle(
                    fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: sel ? Colors.white : Hp.inkSoft)),
          ),
        );

    return Container(
      height: 88.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: Column(
        children: [
          SizedBox(height: 1.2.h),
          Container(width: 12.w, height: 4, decoration: BoxDecoration(color: Hp.line, borderRadius: BorderRadius.circular(9))),
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 1.h),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.t('Assign players to ${widget.coachName}', 'تعيين لاعبين لـ ${widget.coachName}'),
                          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                      Text(L.t('Tick as many as you want', 'علّم على قد ما بدك'),
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const AppGlyph(PhosphorIconsDuotone.x, color: Hp.ink),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: TextField(
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
              style: TextStyle(color: Hp.ink, fontSize: 14.sp),
              decoration: InputDecoration(
                hintText: L.t('Search by name or phone…', 'ابحث بالاسم أو الرقم…'),
                hintStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted),
                filled: true,
                fillColor: Hp.fill,
                contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
              ),
            ),
          ),
          SizedBox(height: 1.2.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: Row(
              children: [
                chip(L.t('Everyone', 'الكل'), !_noCoachOnly, () => setState(() => _noCoachOnly = false)),
                SizedBox(width: 2.w),
                chip(L.t('No coach', 'بدون كوتش'), _noCoachOnly, () => setState(() => _noCoachOnly = true)),
                const Spacer(),
                // Select / clear everything currently in the list.
                TextButton.icon(
                  onPressed: shown.isEmpty
                      ? null
                      : () => setState(() {
                            if (allShownPicked) {
                              _picked.removeAll(shown.map((p) => p.uid));
                            } else {
                              _picked.addAll(shown.map((p) => p.uid));
                            }
                          }),
                  icon: AppGlyph(allShownPicked ? PhosphorIconsDuotone.checkSquareOffset : PhosphorIconsDuotone.checks,
                      color: Hp.blueText, size: 17.sp),
                  label: Text(
                    allShownPicked ? L.t('Clear all', 'إلغاء الكل') : L.t('Select all (${shown.length})', 'تحديد الكل (${shown.length})'),
                    style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.blueText),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Hp.line),
          Expanded(
            child: shown.isEmpty
                ? Center(child: Text(L.t('No players match', 'ما في لاعبين بهالبحث'), style: TextStyle(color: Hp.muted, fontSize: 13.sp)))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final p = shown[i];
                      final on = _picked.contains(p.uid);
                      final otherCoach = (p.assignedCoachUid ?? '').isNotEmpty;
                      return CheckboxListTile(
                        value: on,
                        onChanged: (_) => setState(() => on ? _picked.remove(p.uid) : _picked.add(p.uid)),
                        activeColor: Hp.orange,
                        checkColor: Hp.ink,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(_name(p),
                            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
                        subtitle: Text(
                          otherCoach
                              ? L.t('Now with ${p.assignedCoachName ?? 'another coach'} — will move',
                                  'حالياً عند ${p.assignedCoachName ?? 'مدرب ثاني'} — رح ينتقل')
                              : (p.subscriptionPlan ?? L.t('No coach', 'بدون كوتش')),
                          style: TextStyle(fontSize: 12.5.sp, color: otherCoach ? Hp.orangeText : Hp.muted),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.h),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: picked.isEmpty ? null : () => Navigator.pop(context, picked),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    disabledBackgroundColor: Hp.fill,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.5.w)),
                  ),
                  child: Text(
                    picked.isEmpty
                        ? L.t('Pick players', 'اختار لاعبين')
                        : L.t('Assign ${picked.length} players', 'تعيين ${picked.length} لاعب'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: picked.isEmpty ? Hp.muted : Hp.ink),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

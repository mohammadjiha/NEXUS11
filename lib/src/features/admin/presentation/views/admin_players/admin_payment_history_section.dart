part of '../admin_players_view.dart';

// ─── Admin Payment History Section ───────────────────────────────────────────

final _adminPlayerPaymentsProvider = StreamProvider.autoDispose
    .family<List<PaymentRecord>, String>((ref, uid) {
      final repo = ref.watch(adminRepositoryProvider);
      return repo.getPlayerPaymentsStream(uid);
    });

/// Live stream of a single player's Firestore document — keeps the detail
/// sheet in sync after any write (payment add / delete / subscription update).
final _adminPlayerDocProvider = StreamProvider.autoDispose
    .family<UserModel?, String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .map((snap) {
            if (!snap.exists) return null;
            final data = snap.data()!;
            data['uid'] = snap.id;
            return UserModel.fromMap(data);
          });
    });

class _AdminPaymentHistorySection extends ConsumerWidget {
  final UserModel player;
  final AdminRepository adminRepo;

  const _AdminPaymentHistorySection({
    required this.player,
    required this.adminRepo,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(_adminPlayerPaymentsProvider(player.uid));
    // Live player document so the summary totals below stay in sync with the
    // header and with edits/deletions from any role (not the stale snapshot
    // that was passed in when the sheet first opened).
    final livePlayer =
        ref.watch(_adminPlayerDocProvider(player.uid)).asData?.value ?? player;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: Hp.line),
        SizedBox(height: 1.h),
        Row(
          children: [
            const AppGlyph(
              PhosphorIconsDuotone.receipt,
              color: Hp.orangeText,
              size: 20,
            ),
            SizedBox(width: 2.w),
            Text(
              L.t('Payment history', 'سجل المدفوعات'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 16.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        SizedBox(height: 1.5.h),
        paymentsAsync.when(
          loading: () => const SkeletonListPage(),
          error: (e, _) => Text(
            'Error: $e',
            style: TextStyle(color: Colors.red, fontSize: 12.sp),
          ),
          data: (payments) {
            if (payments.isEmpty) {
              return Text(
                L.t('No payment history', 'لا يوجد سجل مدفوعات'),
                style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
              );
            }

            // Summary totals come from the player's STORED fields (kept
            // current by every add/delete/edit), so they match the header and
            // update on any change — even ones that don't add or remove an
            // individual payment record. The list below still shows the raw
            // records for the audit trail.
            final totalPaid = livePlayer.amountPaid ?? 0.0;
            final totalAmount = (livePlayer.totalAmount ?? 0.0) > 0
                ? livePlayer.totalAmount!
                : totalPaid;
            final remaining =
                (livePlayer.amountRemaining ?? (totalAmount - totalPaid)).clamp(
                  0.0,
                  double.infinity,
                );

            return Column(
              children: [
                // ── Summary banner ──────────────────────────────────────
                Container(
                  margin: EdgeInsets.only(bottom: 2.h),
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(3.w),
                    border: Border.all(
                      color: Hp.line,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _summaryChip(
                          L.t('Total', 'الإجمالي'),
                          totalAmount,
                          Hp.muted,
                        ),
                      ),
                      _vDivider(),
                      Expanded(
                        child: _summaryChip(
                          L.t('Paid', 'المدفوع'),
                          totalPaid,
                          Hp.good,
                        ),
                      ),
                      _vDivider(),
                      Expanded(
                        child: _summaryChip(
                          L.t('Remaining', 'المتبقي'),
                          remaining,
                          remaining > 0
                              ? Hp.orange
                              : Hp.good,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Records ─────────────────────────────────────────────
                ...payments.map((p) {
                  return Container(
                    margin: EdgeInsets.only(bottom: 1.5.h),
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 2.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(
                        color: Hp.line,
                      ),
                    ),
                    child: Row(
                      children: [
                        const AppGlyph(
                          PhosphorIconsDuotone.creditCard,
                          color: Hp.orangeText,
                          size: 22,
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.planName,
                                style: TextStyle(
                                  color: Hp.ink,
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                '${DateFormat('MMM dd, yyyy').format(p.date)}  •  ${p.paymentMethod}',
                                style: TextStyle(
                                  color: Hp.muted,
                                  fontSize: 12.sp,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '+${p.amount.toStringAsFixed(0)} JD',
                          style: TextStyle(
                            color: Hp.goodText,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        GestureDetector(
                          onTap: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: Colors.white,
                                title: Text(
                                  L.t('Delete record', 'حذف السجل'),
                                  style: TextStyle(
                                    color: Hp.ink,
                                    fontSize: 14.sp,
                                  ),
                                ),
                                content: Text(
                                  L.t('Delete this record?', 'هل تريد حذف هذا السجل؟'),
                                  style: TextStyle(
                                    color: Hp.inkSoft,
                                    fontSize: 12.sp,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(
                                      L.t('Cancel', 'إلغاء'),
                                      style: const TextStyle(color: Hp.muted),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(
                                      L.t('Delete', 'حذف'),
                                      style: const TextStyle(
                                        color: Hp.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed ?? false) {
                              await adminRepo.deletePaymentRecord(
                                player.uid,
                                p.id,
                              );
                            }
                          },
                          child: AppGlyph(
                            PhosphorIconsDuotone.trash,
                            color: Colors.red.shade400,
                            size: 22.sp,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _summaryChip(String label, double value, Color valueColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(color: Hp.muted, fontSize: 12.sp),
        ),
        SizedBox(height: 0.4.h),
        Text(
          '${value.toStringAsFixed(0)} JD',
          style: TextStyle(
            color: valueColor,
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _vDivider() => Container(
    width: 1,
    height: 4.h,
    color: Hp.line,
  );
}

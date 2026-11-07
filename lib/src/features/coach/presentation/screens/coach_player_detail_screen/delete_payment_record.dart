part of '../coach_player_detail_screen.dart';

extension _CoachPlayerDetailScreenStateDeletePaymentRecord on _CoachPlayerDetailScreenState {
  Future<void> _deletePaymentRecord(UserModel player, PaymentRecord p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Hp.ink,
        title: Text(
          'delete_record'.tr(context),
          style: TextStyle(color: Colors.white, fontSize: 16.sp),
        ),
        content: Text(
          'delete_record_confirm_full'.tr(context),
          style: TextStyle(color: Colors.white70, fontSize: 13.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(context),
              style: const TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'delete_label'.tr(context),
              style: const TextStyle(color: Hp.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(coachRepositoryProvider)
          .deletePaymentRecord(player.uid, p.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('error_with_detail'.trP(context, {'e': e})),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildPaymentRecordCard(PaymentRecord p, UserModel player) {
    final isFallback = p.type == 'current_balance';

    return Container(
      margin: EdgeInsets.only(bottom: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  p.planName,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                isFallback
                    ? '-${p.amountRemaining.toStringAsFixed(0)} JD'
                    : '+${p.amount.toStringAsFixed(0)} JD',
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.bold,
                  color: isFallback ? Colors.red : Colors.green,
                ),
              ),
              // Taking a payment off the books is the owner's call — the
              // rules refuse a coach's delete (firestore.rules → payments).
              if (!isFallback &&
                  ref.watch(currentUserRoleProvider) != 'coach') ...[
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => _deletePaymentRecord(player, p),
                  child: AppGlyph(
                    PhosphorIconsDuotone.trash,
                    color: Colors.red.shade300,
                    size: 18.sp,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 0.6.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                DateFormat('MMM dd, yyyy').format(p.paymentDate),
                style: TextStyle(fontSize: 14.sp, color: Colors.grey[600]),
              ),
              Text(
                p.paymentMethod,
                style: TextStyle(fontSize: 14.sp, color: Colors.grey[600]),
              ),
            ],
          ),
          if (isFallback || p.totalAmount > 0 || p.amountRemaining > 0) ...[
            SizedBox(height: 1.2.h),
            Container(height: 1, color: Hp.fill),
            SizedBox(height: 1.2.h),
            Row(
              children: [
                Expanded(
                  child: _buildMiniFinanceValue(
                    'total_label'.tr(context),
                    p.totalAmount,
                    Hp.ink,
                  ),
                ),
                Expanded(
                  child: _buildMiniFinanceValue(
                    'paid_label'.tr(context),
                    p.amount,
                    Colors.green,
                  ),
                ),
                Expanded(
                  child: _buildMiniFinanceValue(
                    'remaining_label'.tr(context),
                    p.amountRemaining,
                    isFallback ? Colors.red : Hp.orange,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMiniFinanceValue(String label, double value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13.sp, color: Colors.grey[600]),
        ),
        SizedBox(height: 0.3.h),
        Text(
          '${value.toStringAsFixed(0)} JD',
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildCard({
    required String title,
    required String icon,
    required Color iconBg,
    required Color iconColor,
    String? actionText,
    VoidCallback? onAction,
    required List<Widget> children,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: NxSpace.gutter, vertical: NxSpace.xs),
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Hp.fill, borderRadius: NxRadius.mdAll),
                child: AppGlyph.emoji(icon, size: 16.sp),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(child: Text(title, style: Hp.heading)),
              if (actionText != null && onAction != null)
                Pressable(
                  onTap: onAction,
                  child: Padding(
                    padding: EdgeInsets.all(NxSpace.xxs),
                    child: Text(actionText,
                        style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                  ),
                ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
      child: Row(
        children: [
          Text(label, style: Hp.body.copyWith(color: Hp.muted)),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Hp.body.copyWith(fontWeight: NxType.emphasis, color: valueColor ?? Hp.ink),
            ),
          ),
        ],
      ),
    );
  }
}

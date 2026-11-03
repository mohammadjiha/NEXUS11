import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/utils/debounce.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/skeleton.dart';
import 'commission_invoice_model.dart';
import 'invoice_pdf_generator.dart';

// ─────────────────────────────────────────────────────────────────────────────
/// Invoice history screen for Admin & Coach — reads from
/// `users/{uid}/commissionInvoices` sorted by date desc.
// ─────────────────────────────────────────────────────────────────────────────
class CommissionHistoryScreen extends StatefulWidget {
  final String title;

  const CommissionHistoryScreen({
    super.key,
    this.title = '',
  });

  @override
  State<CommissionHistoryScreen> createState() =>
      _CommissionHistoryScreenState();
}

class _CommissionHistoryScreenState
    extends State<CommissionHistoryScreen> {
  // The player's light palette (was a dark sheet with cyan accents).
  static const _card  = Colors.white;
  static const _cyan  = Ax.orangeText; // accent: totals, print

  String _filter = 'all'; // 'all' | 'stripe' | 'credit'
  String _search = '';

  Stream<List<CommissionInvoice>> _stream() {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return const Stream.empty();
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('commissionInvoices')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs
            .map((d) => CommissionInvoice.fromMap(d.id, d.data()))
            .toList());
  }

  List<CommissionInvoice> _applyFilter(List<CommissionInvoice> all) {
    var list = all;
    if (_filter == 'stripe') {
      list = list.where((i) => i.status == 'paid').toList();
    } else if (_filter == 'credit') {
      list = list.where((i) => i.status == 'paid_by_credit').toList();
    }
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      list = list.where((i) =>
          i.invoiceNumber.toLowerCase().contains(q) ||
          i.playerName.toLowerCase().contains(q) ||
          i.operationLabel.toLowerCase().contains(q)).toList();
    }
    return list;
  }

  /// A visible back button and a title. The old screen had neither on
  /// screen — the dark app bar showed nothing, so the only way out was the
  /// phone's own back gesture.
  @override
  Widget build(BuildContext context) {
    final title = widget.title.isNotEmpty ? widget.title : L.t('Invoices', 'الفواتير');
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(4.w, MediaQuery.paddingOf(context).top + 1.h, 4.w, 1.6.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadiusDirectional.only(
                bottomStart: Radius.circular(6.w),
                bottomEnd: Radius.circular(6.w),
              ),
              boxShadow: Ax.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pressable(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 11.w,
                        height: 11.w,
                        decoration: const BoxDecoration(color: Ax.fill, shape: BoxShape.circle),
                        child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Ax.ink, size: 18.sp),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: TextStyle(fontSize: 20.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                          Text(L.t('Commission invoices you paid', 'فواتير العمولة يلي دفعتها'),
                              style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 1.4.h),
                _buildFilterRow(),
              ],
            ),
          ),
          _buildSearch(),
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  Widget _buildFilterRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _chip(L.t('All', 'الكل'), 'all'),
          const SizedBox(width: 8),
          _chip(L.t('Card (Stripe)', 'بطاقة (Stripe)'), 'stripe'),
          const SizedBox(width: 8),
          _chip(L.t('From credit', 'من الرصيد'), 'credit'),
        ],
      ),
    );
  }

  Widget _chip(String label, String val) {
    final sel = _filter == val;
    return Pressable(
      onTap: () => setState(() => _filter = val),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: sel ? Ax.ink : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: sel ? null : Border.all(color: Ax.line),
        ),
        child: Text(label,
            style: TextStyle(
              color: sel ? Colors.white : Ax.inkSoft,
              fontWeight: FontWeight.w700,
              fontSize: 12.sp,
            )),
      ),
    );
  }

  Widget _buildSearch() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: TextField(
        style: const TextStyle(color: Ax.ink),
        decoration: InputDecoration(
          hintText: L.t('Search invoice # or player…', 'ابحث برقم الفاتورة أو اسم اللاعب…'),
          hintStyle: const TextStyle(color: Ax.muted),
          prefixIcon:
              const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Ax.muted),
          filled: true,
          fillColor: _card,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(),
        ),
        onChanged: (v) => debounceSetState(this, () => setState(() => _search = v.toLowerCase())),
      ),
    );
  }

  Widget _buildList() {
    return StreamBuilder<List<CommissionInvoice>>(
      stream: _stream(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const SkeletonListPage(count: 6);
        }
        if (snap.hasError) {
          return Center(
              child: Text('error_with_detail'.trP(context, {'e': snap.error}),
                  style: const TextStyle(color: Ax.danger)));
        }
        final all = snap.data ?? [];
        final filtered = _applyFilter(all);

        if (filtered.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppGlyph(PhosphorIconsDuotone.receipt,
                    color: Ax.faint, size: 56),
                const SizedBox(height: 12),
                Text(L.t('No invoices yet', 'ما في فواتير لسا'),
                    style: TextStyle(
                        color: Ax.inkSoft, fontSize: 14.sp, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(L.t('Invoices appear here after you pay a commission.', 'الفواتير بتطلع هون بعد ما تدفع عمولة.'),
                    style: TextStyle(color: Ax.muted, fontSize: 12.sp)),
              ],
            ),
          );
        }

        // Summary row
        final totalJod = filtered.fold<double>(
            0, (s, i) => s + i.commissionJod);

        return Column(
          children: [
            _buildSummaryBanner(filtered.length, totalJod),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: filtered.length,
                itemBuilder: (_, i) => _buildCard(filtered[i]),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSummaryBanner(int count, double totalJod) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('invoices_count'.trP(context, {'n': count}),
              style: TextStyle(color: Ax.onHeroMuted, fontSize: 12.sp)),
          Text('total_jod'.trP(context, {'v': totalJod.toStringAsFixed(3)}),
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.sp,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildCard(CommissionInvoice inv) {
    final byCredit = inv.paidByCredit;
    final dateStr = DateFormat('dd MMM yyyy  HH:mm').format(inv.createdAt);
    final statusColor = byCredit ? Ax.goodText : Ax.blueText;
    final statusLabel = byCredit ? L.t('CREDIT', 'من الرصيد') : L.t('CARD', 'بطاقة');

    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        children: [
          // Card header
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.08),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(13)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Status badge
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(statusLabel,
                      style: TextStyle(
                          color: statusColor,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.bold)),
                ),
                // Invoice number
                Text(inv.invoiceNumber,
                    style: TextStyle(
                        color: Ax.inkSoft,
                        fontSize: 12.sp,
                        fontFamily: 'monospace')),
              ],
            ),
          ),

          // Card body
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(inv.operationLabel,
                        style: TextStyle(
                            color: Ax.ink,
                            fontSize: 13.sp,
                            fontWeight: FontWeight.bold)),
                    Text('${inv.commissionJod.toStringAsFixed(3)} JOD',
                        style: TextStyle(
                            color: _cyan,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 6),
                if (inv.playerName.isNotEmpty)
                  _row(PhosphorIconsDuotone.user,
                      inv.playerName, Ax.inkSoft),
                if (inv.gymName.isNotEmpty)
                  _row(PhosphorIconsDuotone.personSimpleTaiChi,
                      inv.gymName, Ax.inkSoft),
                if (inv.months > 0)
                  _row(PhosphorIconsDuotone.calendarBlank,
                      '${inv.months} month${inv.months > 1 ? 's' : ''}'
                      ' × ${inv.monthlyPrice.toStringAsFixed(2)} JOD',
                      Ax.muted),
                if (inv.creditUsed > 0)
                  _row(PhosphorIconsDuotone.wallet,
                      'Credit used: ${inv.creditUsed.toStringAsFixed(3)} JOD',
                      Ax.goodText),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(dateStr,
                        style: TextStyle(
                            color: Ax.muted, fontSize: 12.sp)),
                    TextButton.icon(
                      onPressed: () => printCommissionInvoice(inv),
                      icon: const AppGlyph(PhosphorIconsDuotone.filePdf,
                          color: _cyan, size: 16),
                      label: Text('print_btn'.tr(context),
                          style: TextStyle(
                              color: _cyan, fontSize: 12.sp)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(DuoIcon icon, String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          AppGlyph(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                style: TextStyle(color: color, fontSize: 12.5.sp),
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}

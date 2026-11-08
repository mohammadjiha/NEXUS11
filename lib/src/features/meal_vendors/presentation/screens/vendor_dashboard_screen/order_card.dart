part of '../vendor_dashboard_screen.dart';

extension _VendorDashboardScreenStateOrderCard on _VendorDashboardScreenState {
  /// A ticket, not a card. The time it came in is the headline — a kitchen
  /// cooks in order of arrival — then a tear line, the dishes, another tear
  /// line, the total. A new order carries an orange edge until it is
  /// accepted: the one colour on the list, on the one card that needs a
  /// decision.
  Widget _orderCard(MealOrder o) {
    final t = o.createdAt;
    final when = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final shortId = o.id.length >= 5
        ? o.id.substring(0, 5).toUpperCase()
        : o.id;
    final fresh = o.status == MealOrderStatus.placed;
    final pad = NxSpace.md;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, NxSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      when.isNotEmpty ? when : '#$shortId',
                      textDirection: TextDirection.ltr,
                      style: NxType.title,
                    ),
                    SizedBox(height: NxSpace.xxs * 0.5),
                    Text(
                      [
                        if (when.isNotEmpty) '#$shortId',
                        L.t('${o.itemCount} items', '${o.itemCount} صنف'),
                      ].join('  ·  '),
                      style: NxType.caption,
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: NxMotion.base,
                transitionBuilder: (c, a) => ScaleTransition(
                  scale: a,
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: KeyedSubtree(
                  key: ValueKey(o.status),
                  child: _statusChip(o.status),
                ),
              ),
            ],
          ),
        ),
        const NxDashedLine(),

        // Every line, spelled out — an order is a cooking list before it
        // is a number.
        Padding(
          padding: EdgeInsets.fromLTRB(pad, NxSpace.sm, pad, NxSpace.xxs),
          child: Column(
            children: [
              for (final l in o.lines)
                Padding(
                  padding: EdgeInsets.only(bottom: NxSpace.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NxBadge('${l.quantity}×'),
                      SizedBox(width: NxSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.productName,
                              style: NxType.body.copyWith(
                                fontWeight: NxType.emphasis,
                              ),
                            ),
                            // The extras are part of the instruction.
                            if (l.options.isNotEmpty)
                              Text(
                                '+ ${l.options.map((x) => x.name).join('، ')}',
                                style: NxType.caption,
                              ),
                            // "No onions" — an instruction, not a caption.
                            if (l.note.trim().isNotEmpty)
                              Text(
                                '« ${l.note} »',
                                style: NxType.caption.copyWith(
                                  fontWeight: NxType.strong,
                                  color: NxColor.brandInk,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        l.lineTotal.toStringAsFixed(0),
                        style: NxType.body.copyWith(
                          color: NxColor.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const NxDashedLine(),
        Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    L.t('Total', 'المجموع'),
                    style: NxType.body.copyWith(color: NxColor.muted),
                  ),
                  const Spacer(),
                  Text(o.totalAmount.toStringAsFixed(0), style: NxType.title),
                  SizedBox(width: NxSpace.xxs),
                  Text(L.t('JD', 'د.أ'), style: NxType.caption),
                ],
              ),
              // The player's answer about the delivery. Read-only: the rules
              // let a kitchen write only status/deliveredAt/updatedAt.
              if (o.status == MealOrderStatus.delivered) ...[
                SizedBox(height: NxSpace.sm),
                _receiptBlock(o),
              ],
              // Above the customer block: the one line where getting it
              // wrong hurts somebody gets the loudest treatment.
              if (o.allergies.trim().isNotEmpty) ...[
                SizedBox(height: NxSpace.sm),
                NxNotice(
                  color: NxColor.bad,
                  icon: Icons.warning_amber_rounded,
                  title: L.t('Allergy', 'حساسية'),
                  text: o.allergies,
                  detail: o.allergyMatches.isEmpty
                      ? null
                      : L.t(
                          'The player was warned this order contains: ${o.allergyMatches.join('، ')} — and confirmed.',
                          'اللاعب انبّه إنه الطلب فيه: ${o.allergyMatches.join('، ')} — وأكّد.',
                        ),
                  urgent: true,
                ),
              ],
              if (o.isBundle) ...[
                SizedBox(height: NxSpace.sm),
                NxInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Weekly bundle — cook each day from the prep board',
                            'باقة أسبوعية — حضّر كل يوم من شاشة التحضير'),
                        style: NxType.body.copyWith(fontWeight: NxType.strong),
                      ),
                      for (final d in o.schedule)
                        Text(
                          '${d.date.substring(5)} · ${d.skipped ? L.t('skipped', 'موقوف') : d.productName}'
                          '${o.daysDone.contains(d.date) ? ' ✓' : ''}',
                          style: NxType.caption,
                        ),
                    ],
                  ),
                ),
              ],
              SizedBox(height: NxSpace.sm),

              // The four fields, and only these four.
              NxInset(
                padding: EdgeInsets.fromLTRB(
                  NxSpace.sm,
                  NxSpace.sm,
                  NxSpace.sm,
                  NxSpace.xxs,
                ),
                child: Column(
                  children: [
                    _line(Icons.person_outline_rounded, o.playerName),
                    o.isPickup
                        ? _line(Icons.storefront_outlined,
                            L.t('Pickup from the kitchen', 'استلام من المطبخ'))
                        : _line(Icons.location_on_outlined, o.address),
                    _line(Icons.payments_outlined,
                        L.t('Cash on ${o.isPickup ? 'pickup' : 'delivery'}',
                            'نقداً عند ${o.isPickup ? 'الاستلام' : 'التوصيل'}')),
                    if (o.note.trim().isNotEmpty)
                      _line(Icons.sticky_note_2_outlined, o.note),
                    if (o.startDate != null)
                      _line(
                        Icons.event_outlined,
                        L.t(
                          'Starts ${_VendorDashboardScreenState._d(o.startDate!)}',
                          'يبدأ ${_VendorDashboardScreenState._d(o.startDate!)}',
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: NxSpace.md),
              Row(
                children: [
                  // Calling the customer is the most common action in a
                  // delivery kitchen, so it is a button, not a number.
                  NxIconButton(
                    icon: Icons.phone_rounded,
                    color: NxColor.good,
                    tinted: true,
                    semanticLabel: L.t('Call customer', 'اتصل بالزبون'),
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _call(o.phone);
                    },
                  ),
                  SizedBox(width: NxSpace.xs),
                  Expanded(child: _advance(o)),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return NxCard(
      margin: EdgeInsets.only(bottom: NxSpace.md),
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: NxRadius.lgAll,
        child: Stack(
          children: [
            body,
            // The orange edge on a ticket nobody has picked up yet.
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              child: AnimatedContainer(
                duration: NxMotion.base,
                width: fresh ? NxSpace.xxs : 0,
                color: NxColor.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The one button that moves an order forward — the kitchen has one next
  /// step at any moment, and naming it removes the decision.
  Widget _advance(MealOrder o) {
    final next = switch (o.status) {
      MealOrderStatus.placed => MealOrderStatus.accepted,
      MealOrderStatus.accepted => MealOrderStatus.preparing,
      MealOrderStatus.preparing => MealOrderStatus.ready,
      // Pickup: the player collects it — no delivery leg.
      MealOrderStatus.ready =>
        o.isPickup ? MealOrderStatus.delivered : MealOrderStatus.outForDelivery,
      MealOrderStatus.outForDelivery => MealOrderStatus.delivered,
      _ => null,
    };
    if (next == null) return const SizedBox.shrink();

    final label = switch (next) {
      MealOrderStatus.accepted => L.t('Accept', 'اقبل الطلب'),
      MealOrderStatus.preparing => L.t('Start cooking', 'بدأ التحضير'),
      MealOrderStatus.ready => L.t('Ready', 'جاهز'),
      MealOrderStatus.outForDelivery => L.t('Out for delivery', 'طلع للتوصيل'),
      MealOrderStatus.delivered => o.isPickup
          ? L.t('Collected', 'استلمها الزبون')
          : L.t('Delivered', 'تم التسليم'),
      _ => '',
    };

    return NxButton(
      label: label,
      kind: NxButtonKind.brand,
      icon: Icons.arrow_forward_rounded,
      haptic: false,
      onPressed: () async {
        unawaited(HapticFeedback.mediumImpact());
        // Allergies: the kitchen confirms it can cook around them BEFORE
        // it accepts — not after the food is made.
        if (next == MealOrderStatus.accepted &&
            o.allergies.trim().isNotEmpty &&
            !o.allergyAck) {
          final ok = await _confirmAllergy(o);
          if (!ok) return;
          await _setStatus(o, next, allergyAck: true);
          return;
        }
        await _setStatus(o, next);
      },
    );
  }

  Future<bool> _confirmAllergy(MealOrder o) async {
    var checked = false;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(L.t('Allergy on this order', 'في حساسية على هالطلب')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NxColor.bad.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('⚠️ ${o.allergies}',
                    style: NxType.body.copyWith(fontWeight: FontWeight.w800, color: NxColor.bad)),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: checked,
                onChanged: (v) => setD(() => checked = v ?? false),
                title: Text(L.t(
                    'I can prepare this order safely without these ingredients',
                    'بقدر أحضّر هالطلب بأمان بدون هالمكوّنات')),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: checked ? () => Navigator.pop(ctx, true) : null,
              child: Text(L.t('Accept order', 'اقبل الطلب')),
            ),
          ],
        ),
      ),
    );
    return r ?? false;
  }

  Future<void> _setStatus(MealOrder o, MealOrderStatus next,
      {bool allergyAck = false}) async {
    final isDelivery = next == MealOrderStatus.delivered;
    try {
      // status, updatedAt, and on the last step deliveredAt. The rules hold
      // the kitchen to exactly these three keys — deliberately NOT `receipt`,
      // which is the player's word and not the kitchen's.
      await ref.read(mealVendorRepositoryProvider).updateOrder(
        o.id,
        {
          'status': next.id,
          // Written once, by the kitchen, and never touched again. This is what
          // the 24-hour auto-confirm counts from — not `updatedAt`, which moves
          // on every write and would let any later edit quietly restart the
          // player's window to object.
          if (isDelivery) 'deliveredAt': FieldValue.serverTimestamp(),
          if (allergyAck) 'allergyAck': true,
          if (allergyAck) 'allergyAckAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );

      // No notification is written from here.
      //
      // The player's "did it arrive?" prompt is raised by onMealDelivered in
      // functions/meal_orders.js, watching for exactly this status transition.
      //
      // Not a preference. firestore.rules has no clause that lets a kitchen
      // create a document under users/{uid}/notifications — every create
      // branch requires canManageGym() (same gym, and a kitchen has no
      // gymId), a chat thread, or a player writing to their own coach. A
      // write attempted here would be REFUSED, and refused inside a catch
      // that swallows it: no notification, no error, nothing to find later.
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not update the order', 'تعذّر تحديث الطلب'),
        );
      }
    }
  }

  /// What the customer said about a delivery this kitchen marked done:
  ///   pending   — nothing yet; said plainly rather than implying agreement
  ///   confirmed — closed, no action
  ///   disputed  — a complaint, in the customer's own words, outlined
  Widget _receiptBlock(MealOrder o) {
    final isAr = L.isAr;
    final (Color c, IconData icon, String text) = switch (o.receipt) {
      MealReceipt.pending => (
        NxColor.muted,
        Icons.hourglass_empty_rounded,
        isAr
            ? 'بانتظار تأكيد العميل — يتأكّد تلقائياً بعد ٢٤ ساعة'
            : 'Awaiting the customer — auto-confirms after 24 hours',
      ),
      MealReceipt.confirmed => (
        NxColor.good,
        Icons.check_circle_rounded,
        isAr ? 'العميل أكّد الاستلام' : 'Customer confirmed receipt',
      ),
      MealReceipt.disputed => (
        NxColor.bad,
        Icons.flag_rounded,
        isAr ? 'العميل بلّغ إنه ما وصله' : 'Customer reports it never arrived',
      ),
    };
    return NxNotice(
      color: c,
      icon: icon,
      text: text,
      // Verbatim, never summarised — the customer's account.
      detail: o.disputeNote,
      urgent: o.receipt == MealReceipt.disputed,
    );
  }

  Future<void> _call(String phone) async {
    final e164 = normalizePhone(phone);
    if (!isUsablePhone(e164)) {
      AppSnackbar.error(
        context,
        L.t('No phone number on this order', 'ما في رقم على هذا الطلب'),
      );
      return;
    }
    final uri = Uri.parse('tel:$e164');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppSnackbar.error(context, L.t('Could not dial', 'تعذّر الاتصال'));
      }
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.order_card');
      if (mounted) {
        AppSnackbar.error(context, L.t('Could not dial', 'تعذّر الاتصال'));
      }
    }
  }

  // ── Pieces ──────────────────────────────────────────────────────────────

  Widget _line(IconData icon, String text) => Padding(
    padding: EdgeInsets.only(bottom: NxSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: NxIconSize.sm, color: NxColor.muted),
        SizedBox(width: NxSpace.xs),
        Expanded(child: Text(text, style: NxType.body)),
      ],
    ),
  );

  Widget _statusChip(MealOrderStatus s) => NxChip(
    s.labelFor(L.isAr),
    color: switch (s) {
      // brandInk, not brand: this is text on a pale tint.
      MealOrderStatus.placed => NxColor.brandInk,
      MealOrderStatus.delivered => NxColor.good,
      MealOrderStatus.cancelled => NxColor.bad,
      _ => NxColor.neutral,
    },
  );

  Widget _problem(String text, {IconData icon = Icons.error_outline_rounded}) =>
      Center(
        child: NxEmptyState(icon: icon, message: text),
      );
}

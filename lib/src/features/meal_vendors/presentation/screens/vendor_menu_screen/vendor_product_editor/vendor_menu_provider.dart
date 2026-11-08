part of '../../vendor_menu_screen.dart';

/// One kitchen's whole menu, hidden items included.
///
/// Public because the player-facing browser reads the same collection — it
/// filters to `isActive` itself rather than having a second provider that
/// could drift out of step with this one.
final vendorMenuProvider = StreamProvider.autoDispose
    .family<List<VendorProduct>, String>((ref, vid) {
      return ref
          .watch(mealVendorRepositoryProvider)
          .watchVendorProducts(vid)
          .map((l) => l..sort((a, b) => a.name.compareTo(b.name)));
    });

extension on Widget {
  /// Under the empty menu: the shortcut to import an existing menu instead of
  /// typing every dish.
  Widget withImportLink(BuildContext context, String vendorId) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(child: this),
      TextButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VendorMenuAiImportScreen(vendorId: vendorId),
          ),
        ),
        icon: const Icon(Icons.document_scanner_rounded),
        label: Text(
          L.t('Or import it from a photo, PDF or WhatsApp',
              'أو استورده من صورة أو PDF أو واتساب'),
        ),
      ),
    ],
  );
}

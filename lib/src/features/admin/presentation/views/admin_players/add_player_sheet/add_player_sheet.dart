part of '../../admin_players_view.dart';

class _AddPlayerSheet extends ConsumerStatefulWidget {
  final String gymId;
  final VoidCallback onAdded;

  /// Opened by the super admin from inside a club. The player still goes to
  /// [gymId] (never to the super admin, who has no gym), and there is no
  /// platform-commission step: the super admin IS the platform.
  final bool bySuperAdmin;

  const _AddPlayerSheet({
    required this.gymId,
    required this.onAdded,
    this.bySuperAdmin = false,
  });

  @override
  ConsumerState<_AddPlayerSheet> createState() => _AddPlayerSheetState();
}

/// Opens the full "register new player" sheet for [gymId] — the same form a
/// club owner uses, so the player gets the exact same account, member,
/// invite, metrics, recovery and payment records.
Future<void> showAddPlayerSheetForGym(
  BuildContext context, {
  required String gymId,
  bool bySuperAdmin = false,
  VoidCallback? onAdded,
}) {
  return showModalBottomSheet<void>(
    useSafeArea: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AddPlayerSheet(
      gymId: gymId,
      bySuperAdmin: bySuperAdmin,
      onAdded: onAdded ?? () {},
    ),
  );
}

part of '../../admin_players_view.dart';

class _AddPlayerSheet extends ConsumerStatefulWidget {
  final String gymId;
  final VoidCallback onAdded;

  const _AddPlayerSheet({required this.gymId, required this.onAdded});

  @override
  ConsumerState<_AddPlayerSheet> createState() => _AddPlayerSheetState();
}

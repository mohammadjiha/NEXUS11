part of '../../admin_players_view.dart';

class _PlayerDetailSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onRefresh;

  const _PlayerDetailSheet({
    required this.player,
    required this.gymId,
    required this.adminRepo,
    required this.onRefresh,
  });

  @override
  ConsumerState<_PlayerDetailSheet> createState() => _PlayerDetailSheetState();
}

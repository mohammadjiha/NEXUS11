part of '../coach_player_detail_screen.dart';

class _CoachPlanTabState extends ConsumerState<_CoachPlanTab> {
  bool _savingTemplate = false;

  @override
  Widget build(BuildContext context) {
    final setupAsync = ref.watch(playerSplitSetupProvider(widget.player.uid));
    final planAsync = ref.watch(playerGeneratedPlanProvider(widget.player.uid));

    return setupAsync.when(
      data: (setup) => _buildContent(context, setup, planAsync),
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: CircularProgressIndicator(color: Hp.ink),
        ),
      ),
      error: (e, _) => Center(
        child: Text(
          'error_with_detail'.trP(context, {'e': e}),
          style: const TextStyle(color: Colors.red),
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

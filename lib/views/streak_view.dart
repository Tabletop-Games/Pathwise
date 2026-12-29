import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import '../viewmodels/streak_viewmodel.dart';
import 'components/economy_navigation.dart';
import 'game_navigation.dart';
import 'main_menu_view.dart' show openPuzzle;
import 'store_view.dart';

class StreakView extends StatelessWidget {
  const StreakView({super.key});

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final vm = StreakViewModel(model);
    final palette = BoardPalette.palettes[model.theme]!;
    final freezeFull = vm.storageError || vm.freezeFull;
    final week = vm.week;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(palette),
      child: Scaffold(
        bottomNavigationBar: const GameNavigation(tab: GameTab.home),
        appBar: AppBar(
          leading: pageBackButton(context),
          toolbarHeight: 56,
          titleSpacing: 0,
          title: Text('Daily streak', style: GameText.title(palette)),
          actions: [
            BalanceChip(
              coins: model.coinBalance,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const StoreView(section: StoreSection.coins),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: AtmosphericBackdrop(
          scenic: true,
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: GameTokens.contentWidth,
                ),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    GameTokens.margin,
                    GameTokens.space2xs,
                    GameTokens.margin,
                    GameTokens.spaceLg,
                  ),
                  children: [
                    _Hero(vm: vm, palette: palette),
                    const SizedBox(height: GameTokens.spaceMd),
                    GameCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: GameTokens.spaceXs,
                        vertical: GameTokens.spaceSm,
                      ),
                      child: Row(
                        children: [
                          for (final day in week)
                            Expanded(
                              child: WeeklyCalendarCell(
                                weekday: _weekdays[day.date.weekday - 1],
                                date: day.date,
                                isToday: day.date == week.last.date,
                                state: switch (day.kind) {
                                  StreakDayKind.played => WeeklyCellState.done,
                                  StreakDayKind.protected =>
                                    WeeklyCellState.frozen,
                                  StreakDayKind.recovered =>
                                    WeeklyCellState.recovered,
                                  StreakDayKind.today => WeeklyCellState.today,
                                  StreakDayKind.missed =>
                                    WeeklyCellState.missed,
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (vm.recovering)
                      Padding(
                        padding: const EdgeInsets.only(top: GameTokens.spaceSm),
                        child: Text(
                          'Restore your streak by completing each missed Daily Challenge and today’s.',
                          textAlign: TextAlign.center,
                          style: GameText.label(palette),
                        ),
                      ),
                    const SizedBox(height: GameTokens.spaceSm),
                    GameCard(
                      padding: const EdgeInsets.all(GameTokens.spaceMd),
                      child: Row(
                        children: [
                          const SemanticAssetImage(
                            SemanticAsset.coin,
                            size: 40,
                          ),
                          const SizedBox(width: GameTokens.spaceSm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Next Daily Challenge pays at least ${formatCoins(vm.nextReward)} coins',
                                  style: GameText.heading(palette),
                                ),
                                const SizedBox(height: GameTokens.space2xs),
                                Text(
                                  vm.daysUntilRewardRise == 1
                                      ? 'Streak bonus rises by 5 coins after 1 more day'
                                      : 'Streak bonus rises by 5 coins after ${vm.daysUntilRewardRise} more days',
                                  style: GameText.caption(palette),
                                ),
                                const SizedBox(height: GameTokens.spaceXs),
                                GameBar(value: vm.rewardRiseProgress),
                                if (vm.lifetimeBonus > 0) ...[
                                  const SizedBox(height: GameTokens.spaceXs),
                                  Text(
                                    'Includes ${formatCoins(vm.lifetimeBonus)} coins that stay even if your streak resets.',
                                    style: GameText.caption(palette),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: GameTokens.spaceSm),
                    GameCard(
                      padding: const EdgeInsets.all(GameTokens.spaceMd),
                      child: Row(
                        children: [
                          const SemanticAssetImage(
                            SemanticAsset.freeze,
                            size: 50,
                          ),
                          const SizedBox(width: GameTokens.spaceSm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Streak Freeze',
                                  style: GameText.heading(palette),
                                ),
                                const SizedBox(height: GameTokens.space2xs),
                                Text(
                                  'Protects your streak if you miss a day. Holds up to ${vm.maxFreezes}.',
                                  style: GameText.caption(palette),
                                ),
                                const SizedBox(height: GameTokens.spaceXs),
                                Semantics(
                                  label:
                                      '${vm.freezes} of ${vm.maxFreezes} owned',
                                  excludeSemantics: true,
                                  child: ProgressPips(
                                    done: vm.freezes,
                                    total: vm.maxFreezes,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: GameTokens.spaceXs),
                          if (freezeFull && !vm.storageError)
                            const ActionPill(
                              label: 'Full',
                              tone: ActionTone.selected,
                            )
                          else
                            PricePill(
                              price: vm.freezePrice,
                              affordable: model.coinBalance >= vm.freezePrice,
                              semanticLabel:
                                  'Buy Streak Freeze for ${vm.freezePrice} ${vm.freezePrice == 1 ? 'coin' : 'coins'}',
                              onTap: freezeFull
                                  ? null
                                  : () => _buyFreeze(context, model, vm),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: GameTokens.spaceMd),
                    if (vm.dailyDone)
                      GameButton(
                        label: 'View today’s Daily Challenge',
                        variant: GameButtonVariant.secondary,
                        onPressed: () => openPuzzle(context, vm.dailyTarget),
                      )
                    else
                      GameButton(
                        label: vm.dailyActionLabel,
                        icon: PathGlyph.play,
                        onPressed: () => openPuzzle(context, vm.dailyTarget),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _buyFreeze(
    BuildContext context,
    AppModel model,
    StreakViewModel vm,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await vm.buyFreeze();
    if (!context.mounted) return;
    switch (outcome) {
      case FreezeInsufficientCoins(:final shortfall):
        await showInsufficientCoins(
          context,
          itemName: 'Streak Freeze',
          requiredCoins: model.coinBalance + shortfall,
          currentBalance: model.coinBalance,
        );
      case FreezePurchased():
        if (messenger.mounted) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Streak Freeze added.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      case FreezePurchaseUnavailable():
        if (messenger.mounted) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Couldn’t buy Streak Freeze. Try again.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
    }
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.vm, required this.palette});

  final StreakViewModel vm;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final state = vm.presentationState;
    final flame = vm.flameAsset;
    return Padding(
      padding: const EdgeInsets.only(top: GameTokens.spaceSm),
      child: Column(
        children: [
          SemanticAssetImage(flame, size: 100),
          const SizedBox(height: GameTokens.spaceXs),
          Semantics(
            label:
                '${state == StreakPresentationState.recovering ? 'Streak to recover' : 'Current streak'}: ${vm.count} ${vm.count == 1 ? 'day' : 'days'}',
            excludeSemantics: true,
            child: Column(
              children: [
                Text(
                  '${vm.count}',
                  style: GameText.numeric(
                    GameText.display(palette).copyWith(fontSize: 56, height: 1),
                  ),
                ),
                Text(
                  state == StreakPresentationState.recovering
                      ? 'Streak to recover'
                      : state == StreakPresentationState.lost
                      ? 'Current streak'
                      : 'Current streak',
                  style: GameText.heading(palette),
                ),
              ],
            ),
          ),
          const SizedBox(height: GameTokens.spaceXs),
          Semantics(
            label:
                'Best streak: ${vm.longest} ${vm.longest == 1 ? 'day' : 'days'}',
            excludeSemantics: true,
            child: InfoChip(
              icon: const SemanticAssetImage(
                SemanticAsset.achievementTrophy,
                size: 16,
              ),
              label: 'Best streak ${vm.longest}',
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/ranking/ranking_models.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import '../../games/battleship/battleship_screen.dart';
import '../../games/checkers/checkers_screen.dart';
import '../../games/connect4/connect4_screen.dart';
import '../../games/domino/domino_screen.dart';
import '../../games/dots_and_boxes/dots_and_boxes_screen.dart';
import '../../games/ludo/ludo_screen.dart';
import '../../games/memory/memory_screen.dart';
import '../../games/pong/pong_screen.dart';
import '../../games/tictactoe/tictactoe_screen.dart';
import '../lobby/lobby_screen.dart';
import '../ranking/ranking_screen.dart';

class HomeScreen extends StatefulWidget {
  final SessionController session;

  const HomeScreen({super.key, required this.session});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PlayMode _localMode = PlayMode.vsCpu;
  int _gameFilter = 0; // 0 = Todos, 1 = Até 4P, 2 = 2P

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onChanged);
    widget.session.refreshEnvironmentStatus();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _editNickname() async {
    final palette = AppTheme.paletteOf(context);
    final controller = TextEditingController(text: widget.session.playerName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Seu nome no jogo',
          style: AppTheme.title(fontSize: 17, color: palette.textPrimary),
        ),
        content: TextField(
          controller: controller,
          maxLength: 16,
          autofocus: true,
          style: AppTheme.body(fontSize: 14, color: palette.textPrimary),
          decoration: const InputDecoration(
            hintText: 'Ex: Maria ou Lucas',
          ),
          onSubmitted: (val) => Navigator.of(ctx).pop(val),
        ),
        actions: [
          ArcadeButton(
            label: 'Cancelar',
            compact: true,
            color: palette.textSecondary,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ArcadeButton(
            label: 'Salvar',
            compact: true,
            filled: true,
            color: ArcadeColors.primaryBlue,
            onPressed: () => Navigator.of(ctx).pop(controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated != null) {
      widget.session.setPlayerName(updated);
    }
  }

  void _openLobby(LobbyTab tab, {GameId? preselect}) {
    RetroSfx.play(RetroSound.tap);
    if (preselect != null) {
      widget.session.setSelectedGame(preselect, broadcast: false);
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LobbyScreen(
          session: widget.session,
          initialTab: tab,
        ),
      ),
    );
  }

  void _launchLocalGame(GameId game) {
    RetroSfx.play(RetroSound.connect);
    final config = widget.session.buildLocalMatchConfig(game, _localMode);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => buildGameScreen(widget.session, config),
      ),
    );
  }

  void _openRanking({GameId? game, int tab = 0}) {
    RetroSfx.play(RetroSound.tap);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RankingScreen(
          session: widget.session,
          initialGame: game,
          initialTab: tab,
        ),
      ),
    );
  }

  Widget _buildLocalSeatChip(
    int seatIndex,
    SessionController session,
    AppPalette palette,
  ) {
    final store = session.rankingStore;
    final profile =
        seatIndex == 0 ? store.activePlayer : store.localSeatPlayer(seatIndex);
    final name =
        seatIndex == 0 ? session.playerName : (profile?.name ?? 'Jogador ${seatIndex + 1}');
    final dotColor = profile != null
        ? Color(profile.colorValue)
        : PlayerSide.fromIndex(seatIndex).color;

    return InkWell(
      onTap: () => _pickLocalSeatPlayer(seatIndex),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: palette.bgSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: dotColor.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              'P${seatIndex + 1}: $name',
              style: AppTheme.label(fontSize: 11.5, color: palette.textPrimary),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down_rounded,
                size: 16, color: palette.textSecondary),
          ],
        ),
      ),
    );
  }

  Future<void> _pickLocalSeatPlayer(int seatIndex) async {
    RetroSfx.play(RetroSound.tap);
    final session = widget.session;
    final store = session.rankingStore;
    final palette = AppTheme.paletteOf(context);
    final players = store.players;
    final currentId = seatIndex == 0
        ? store.activePlayerId
        : (store.localSeatPlayer(seatIndex)?.id ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Escolher Perfil para P${seatIndex + 1}',
          style: AppTheme.title(fontSize: 16, color: palette.textPrimary),
        ),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (seatIndex > 0)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: PlayerSide.fromIndex(seatIndex).color,
                      child: Text(
                        'P${seatIndex + 1}',
                        style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    title: Text('Padrão (Jogador ${seatIndex + 1})'),
                    trailing: currentId.isEmpty
                        ? const Icon(Icons.check_rounded,
                            color: ArcadeColors.emerald)
                        : null,
                    onTap: () {
                      store.setLocalSeatPlayer(seatIndex, '');
                      Navigator.of(ctx).pop();
                    },
                  ),
                for (final p in players)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: Color(p.colorValue),
                      child: Text(
                        p.name.isNotEmpty ? p.name[0].toUpperCase() : 'J',
                        style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    title: Text(p.name),
                    subtitle: Text(
                      '${p.overallStats.rankingPoints} pts • ${p.overallStats.wins}V',
                      style: AppTheme.caption(
                          fontSize: 10.5, color: palette.textSecondary),
                    ),
                    trailing: currentId == p.id
                        ? const Icon(Icons.check_rounded,
                            color: ArcadeColors.emerald)
                        : null,
                    onTap: () {
                      if (seatIndex == 0) {
                        session.selectActiveProfile(p.id);
                      } else {
                        store.setLocalSeatPlayer(seatIndex, p.id);
                      }
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          ArcadeButton(
            label: '+ Novo Jogador',
            compact: true,
            color: ArcadeColors.primaryBlue,
            onPressed: () async {
              Navigator.of(ctx).pop();
              final ctrl = TextEditingController();
              final name = await showDialog<String>(
                context: context,
                builder: (nCtx) => AlertDialog(
                  title: Text(
                    'Novo Jogador (P${seatIndex + 1})',
                    style: AppTheme.title(
                        fontSize: 16, color: palette.textPrimary),
                  ),
                  content: TextField(
                    controller: ctrl,
                    maxLength: 16,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Ex: Maria',
                    ),
                    onSubmitted: (val) => Navigator.of(nCtx).pop(val),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(nCtx).pop(),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(nCtx).pop(ctrl.text),
                      child: const Text('Salvar'),
                    ),
                  ],
                ),
              );
              ctrl.dispose();
              if (name != null && name.trim().isNotEmpty) {
                final created = store.createOrUpdatePlayer(
                  name: name.trim(),
                  colorValue: kPlayerAvatarColors[
                      store.players.length % kPlayerAvatarColors.length],
                );
                if (seatIndex == 0) {
                  session.selectActiveProfile(created.id);
                } else {
                  store.setLocalSeatPlayer(seatIndex, created.id);
                }
              }
            },
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final session = widget.session;
    final visibleGames = GameId.values.where((g) {
      if (_gameFilter == 1) return g.supportsUpTo4;
      if (_gameFilter == 2) return !g.supportsUpTo4;
      return true;
    }).toList();

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final crossCount = width >= 880 ? 3 : (width >= 580 ? 2 : 1);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Clean Modern Header Card
                      ArcadePanel(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        ArcadeColors.primaryBlue,
                                        ArcadeColors.indigo,
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.extension_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Jogos Clássicos',
                                        style: AppTheme.heading(
                                          fontSize: 21,
                                          color: palette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Ludo, Dominó, Batalha Naval e mais — até 4 jogadores',
                                        style: AppTheme.caption(
                                          fontSize: 12,
                                          color: palette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Ranking e Jogadores',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _openRanking(),
                                      icon: const Icon(
                                        Icons.emoji_events_rounded,
                                        color: ArcadeColors.amber,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Som',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: session.toggleSfx,
                                      icon: Icon(
                                        session.sfxEnabled
                                            ? Icons.volume_up_rounded
                                            : Icons.volume_off_rounded,
                                        color: session.sfxEnabled
                                            ? ArcadeColors.primaryBlue
                                            : palette.textSecondary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: session.darkMode
                                          ? 'Modo claro'
                                          : 'Modo escuro',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: session.toggleDarkMode,
                                      icon: Icon(
                                        session.darkMode
                                            ? Icons.light_mode_rounded
                                            : Icons.dark_mode_rounded,
                                        color: session.darkMode
                                            ? ArcadeColors.amber
                                            : palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                InkWell(
                                  onTap: _editNickname,
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: palette.bgSubtle,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: palette.border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.person_rounded,
                                            size: 16,
                                            color: ArcadeColors.primaryBlue),
                                        const SizedBox(width: 6),
                                        Text(
                                          session.playerName,
                                          style: AppTheme.label(
                                            fontSize: 12,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(Icons.edit_rounded,
                                            size: 14,
                                            color: palette.textSecondary),
                                      ],
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    RetroSfx.play(RetroSound.tap);
                                    session.setDifficulty(
                                      session.difficulty == CpuDifficulty.hard
                                          ? CpuDifficulty.normal
                                          : CpuDifficulty.hard,
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: palette.bgSubtle,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: palette.border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.smart_toy_rounded,
                                            size: 16,
                                            color: ArcadeColors.amber),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Robô: ${session.difficulty.label}',
                                          style: AppTheme.label(
                                            fontSize: 12,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _openRanking(),
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: ArcadeColors.amber
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: ArcadeColors.amber
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.emoji_events_rounded,
                                            size: 16,
                                            color: ArcadeColors.amber),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Ranking & Amigos (${session.rankingStore.players.length})',
                                          style: AppTheme.label(
                                            fontSize: 12,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Section: Play Modes
                      Text(
                        'Como você quer jogar?',
                        style: AppTheme.title(
                          fontSize: 16,
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: width >= 640 ? 4 : 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: width >= 640 ? 1.4 : 1.45,
                        children: [
                          _ModeQuickCard(
                            title: 'Via Bluetooth',
                            subtitle: 'Até 4 celulares',
                            icon: Icons.bluetooth_searching_rounded,
                            color: ArcadeColors.primaryBlue,
                            badge: 'Sem internet',
                            onTap: () => _openLobby(LobbyTab.bluetooth),
                          ),
                          _ModeQuickCard(
                            title: 'Via Wi-Fi / Roteador',
                            subtitle: 'Até 4 no mesmo Wi-Fi',
                            icon: Icons.wifi_tethering_rounded,
                            color: ArcadeColors.coral,
                            badge: 'IP / QR',
                            onTap: () => _openLobby(LobbyTab.lan),
                          ),
                          _ModeQuickCard(
                            title: 'Contra o Robô',
                            subtitle: 'Solo contra 1–3 robôs',
                            icon: Icons.smart_toy_rounded,
                            color: ArcadeColors.emerald,
                            badge: _localMode == PlayMode.vsCpu
                                ? 'Ativo'
                                : 'Solo',
                            selected: _localMode == PlayMode.vsCpu,
                            onTap: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _localMode = PlayMode.vsCpu);
                            },
                          ),
                          _ModeQuickCard(
                            title: 'Mesmo Celular',
                            subtitle: '2 a 4 pessoas local',
                            icon: Icons.people_alt_rounded,
                            color: ArcadeColors.amber,
                            badge: _localMode == PlayMode.local2P
                                ? 'Ativo'
                                : 'Local',
                            selected: _localMode == PlayMode.local2P,
                            onTap: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _localMode = PlayMode.local2P);
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 22),

                      // Section: Classic Games Grid
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Escolha um jogo',
                              style: AppTheme.title(
                                fontSize: 16,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          StatusBadge(
                            text: _localMode == PlayMode.vsCpu
                                ? 'Modo: Contra o Robô'
                                : 'Modo: Mesmo Celular',
                            color: _localMode == PlayMode.vsCpu
                                ? ArcadeColors.emerald
                                : ArcadeColors.amber,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Filter pills + 2-4P player count selector
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ArcadeButton(
                            label: 'Todos (${GameId.values.length})',
                            color: ArcadeColors.primaryBlue,
                            filled: _gameFilter == 0,
                            compact: true,
                            onPressed: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _gameFilter = 0);
                            },
                          ),
                          ArcadeButton(
                            label:
                                'Até 4P (${GameId.values.where((g) => g.supportsUpTo4).length})',
                            icon: Icons.groups_rounded,
                            color: ArcadeColors.emerald,
                            filled: _gameFilter == 1,
                            compact: true,
                            onPressed: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _gameFilter = 1);
                            },
                          ),
                          ArcadeButton(
                            label:
                                '2P (${GameId.values.where((g) => !g.supportsUpTo4).length})',
                            color: ArcadeColors.coral,
                            filled: _gameFilter == 2,
                            compact: true,
                            onPressed: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _gameFilter = 2);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ArcadePanel(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        borderRadius: 14,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Jogadores (2–4P):',
                                  style: AppTheme.label(
                                    fontSize: 12,
                                    color: palette.textSecondary,
                                  ),
                                ),
                                for (final count in const <int>[2, 3, 4])
                                  ArcadeButton(
                                    label: '${count}P',
                                    color: ArcadeColors.emerald,
                                    filled: session.localPlayerCount == count,
                                    compact: true,
                                    onPressed: () {
                                      RetroSfx.play(RetroSound.tap);
                                      session.setLocalPlayerCount(count);
                                    },
                                  ),
                              ],
                            ),
                            if (_localMode == PlayMode.local2P) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Perfis na partida:',
                                    style: AppTheme.caption(
                                      fontSize: 11,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  for (var i = 0;
                                      i < session.localPlayerCount;
                                      i++)
                                    _buildLocalSeatChip(i, session, palette),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      GridView.builder(
                        itemCount: visibleGames.length,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossCount,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent: 158,
                        ),
                        itemBuilder: (context, idx) {
                          final game = visibleGames[idx];
                          final count = game.supportsUpTo4
                              ? session.localPlayerCount
                              : 2;
                          final localLabel = _localMode == PlayMode.vsCpu
                              ? (game.supportsUpTo4
                                  ? 'Solo (${count}P)'
                                  : 'Jogar solo')
                              : 'Jogar ${count}P';
                          return _GameCard(
                            game: game,
                            localModeLabel: localLabel,
                            onPlayLocal: () => _launchLocalGame(game),
                            onPlayMultiplayer: () =>
                                _openLobby(LobbyTab.lan, preselect: game),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

Widget buildGameScreen(SessionController session, MatchConfig config) {
  switch (config.gameId) {
    case GameId.battleship:
      return BattleshipScreen(session: session, config: config);
    case GameId.checkers:
      return CheckersScreen(session: session, config: config);
    case GameId.tictactoe:
      return TicTacToeScreen(session: session, config: config);
    case GameId.connect4:
      return Connect4Screen(session: session, config: config);
    case GameId.pong:
      return PongScreen(session: session, config: config);
    case GameId.ludo:
      return LudoScreen(session: session, config: config);
    case GameId.domino:
      return DominoScreen(session: session, config: config);
    case GameId.dotsAndBoxes:
      return DotsAndBoxesScreen(session: session, config: config);
    case GameId.memory:
      return MemoryScreen(session: session, config: config);
  }
}

class _ModeQuickCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String badge;
  final bool selected;
  final VoidCallback onTap;

  const _ModeQuickCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.badge,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: palette.isDark ? 0.22 : 0.08)
                : palette.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? color : palette.border,
              width: selected ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: palette.shadow,
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: color.withValues(
                          alpha: palette.isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: StatusBadge(text: badge, color: color),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label(
                      fontSize: 13,
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.caption(
                      fontSize: 11,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final GameId game;
  final String localModeLabel;
  final VoidCallback onPlayLocal;
  final VoidCallback onPlayMultiplayer;

  const _GameCard({
    required this.game,
    required this.localModeLabel,
    required this.onPlayLocal,
    required this.onPlayMultiplayer,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final accent = game.accentColor;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPlayLocal,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.bgSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.border, width: 1),
            boxShadow: [
              BoxShadow(
                color: palette.shadow,
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 84,
                height: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(
                      alpha: palette.isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: CustomPaint(
                  painter: _GamePreviewPainter(game: game),
                  child: const SizedBox.expand(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            game.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.title(
                              fontSize: 15,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        StatusBadge(
                          text: game.playersBadge,
                          color: game.supportsUpTo4
                              ? ArcadeColors.emerald
                              : palette.textSecondary,
                        ),
                      ],
                    ),
                    Text(
                      game.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.caption(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: ArcadeButton(
                            label: localModeLabel,
                            icon: Icons.play_arrow_rounded,
                            color: accent,
                            filled: true,
                            compact: true,
                            onPressed: onPlayLocal,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ArcadeButton(
                          label: 'Convidar',
                          icon: Icons.group_rounded,
                          color: ArcadeColors.primaryBlue,
                          compact: true,
                          onPressed: onPlayMultiplayer,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GamePreviewPainter extends CustomPainter {
  final GameId game;

  _GamePreviewPainter({required this.game});

  @override
  void paint(Canvas canvas, Size size) {
    switch (game) {
      case GameId.battleship:
        final waterBg = Paint()..color = const Color(0xFFDBEAFE);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
          waterBg,
        );
        final gridPaint = Paint()
          ..color = const Color(0xFF93C5FD)
          ..strokeWidth = 1;
        for (var i = 1; i < 4; i++) {
          final x = size.width * i / 4;
          final y = size.height * i / 4;
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
          canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(size.width * 0.5, size.height * 0.55),
              width: size.width * 0.72,
              height: 14,
            ),
            const Radius.circular(7),
          ),
          Paint()..color = ArcadeColors.primaryBlue,
        );
        canvas.drawCircle(
          Offset(size.width * 0.65, size.height * 0.55),
          6,
          Paint()..color = ArcadeColors.coral,
        );

      case GameId.checkers:
        final sq = math.min(size.width, size.height) / 4;
        final top = (size.height - sq * 4) / 2;
        for (var r = 0; r < 4; r++) {
          for (var c = 0; c < 4; c++) {
            canvas.drawRect(
              Rect.fromLTWH(c * sq, top + r * sq, sq, sq),
              Paint()
                ..color = (r + c) % 2 == 1
                    ? ArcadeColors.woodDark
                    : ArcadeColors.woodLight,
            );
          }
        }
        canvas.drawCircle(
          Offset(size.width * 0.35, size.height * 0.34),
          sq * 0.42,
          Paint()..color = ArcadeColors.coral,
        );
        canvas.drawCircle(
          Offset(size.width * 0.65, size.height * 0.66),
          sq * 0.42,
          Paint()..color = ArcadeColors.primaryBlue,
        );

      case GameId.tictactoe:
        final line = Paint()
          ..color = const Color(0xFF94A3B8)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(size.width / 3, 6),
            Offset(size.width / 3, size.height - 6), line);
        canvas.drawLine(Offset(size.width * 2 / 3, 6),
            Offset(size.width * 2 / 3, size.height - 6), line);
        canvas.drawLine(Offset(6, size.height / 3),
            Offset(size.width - 6, size.height / 3), line);
        canvas.drawLine(Offset(6, size.height * 2 / 3),
            Offset(size.width - 6, size.height * 2 / 3), line);
        final xPaint = Paint()
          ..color = ArcadeColors.primaryBlue
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
            const Offset(6, 12), Offset(size.width * 0.28, 28), xPaint);
        canvas.drawLine(
            Offset(size.width * 0.28, 12), const Offset(6, 28), xPaint);
        canvas.drawCircle(
          Offset(size.width * 0.5, size.height * 0.5),
          size.width * 0.12,
          Paint()
            ..color = ArcadeColors.coral
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2,
        );

      case GameId.connect4:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
          Paint()..color = ArcadeColors.primaryBlue,
        );
        const cols = 4;
        const rows = 4;
        final cell = math.min(size.width / cols, size.height / rows);
        final top = (size.height - cell * 4) / 2;
        for (var r = 0; r < rows; r++) {
          for (var c = 0; c < cols; c++) {
            Color color = Colors.white;
            if (r == 3 && (c == 0 || c == 1 || c == 2)) {
              color = ArcadeColors.sunnyYellow;
            }
            if (r == 2 && c == 1) color = ArcadeColors.coral;
            if (r == 1 && c == 1) color = ArcadeColors.sunnyYellow;
            canvas.drawCircle(
              Offset((c + 0.5) * cell, top + (r + 0.5) * cell),
              cell * 0.34,
              Paint()..color = color,
            );
          }
        }

      case GameId.pong:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
          Paint()..color = const Color(0xFF131C31),
        );
        final dash = Paint()
          ..color = const Color(0xFF334155)
          ..strokeWidth = 2;
        canvas.drawLine(
          Offset(6, size.height / 2),
          Offset(size.width - 6, size.height / 2),
          dash,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(size.width * 0.5, 16), width: 32, height: 7),
            const Radius.circular(4),
          ),
          Paint()..color = ArcadeColors.coral,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(size.width * 0.5, size.height - 16),
                width: 32,
                height: 7),
            const Radius.circular(4),
          ),
          Paint()..color = ArcadeColors.primaryBlue,
        );
        canvas.drawCircle(
          Offset(size.width * 0.62, size.height * 0.48),
          5,
          Paint()..color = Colors.white,
        );

      case GameId.ludo:
        final s = math.min(size.width, size.height);
        final pad = (size.height - s) / 2;
        final box = Rect.fromLTWH(0, pad, s, s);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(8)),
          Paint()..color = Colors.white,
        );
        final q = s * 0.40;
        canvas.drawRect(Rect.fromLTWH(0, pad, q, q),
            Paint()..color = ArcadeColors.primaryBlue);
        canvas.drawRect(Rect.fromLTWH(s - q, pad, q, q),
            Paint()..color = ArcadeColors.coral);
        canvas.drawRect(Rect.fromLTWH(s - q, pad + s - q, q, q),
            Paint()..color = ArcadeColors.emerald);
        canvas.drawRect(Rect.fromLTWH(0, pad + s - q, q, q),
            Paint()..color = ArcadeColors.amber);
        canvas.drawCircle(
          Offset(s / 2, pad + s / 2),
          s * 0.14,
          Paint()..color = const Color(0xFF0EA5E9),
        );

      case GameId.domino:
        final t1 = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(size.width * 0.36, size.height * 0.50),
            width: 24,
            height: 46,
          ),
          const Radius.circular(6),
        );
        final t2 = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(size.width * 0.68, size.height * 0.60),
            width: 22,
            height: 40,
          ),
          const Radius.circular(6),
        );
        canvas.drawRRect(t1, Paint()..color = Colors.white);
        canvas.drawRRect(
          t1,
          Paint()
            ..color = const Color(0xFF7C3AED)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        canvas.drawLine(
          Offset(size.width * 0.36 - 10, size.height * 0.50),
          Offset(size.width * 0.36 + 10, size.height * 0.50),
          Paint()
            ..color = const Color(0xFFCBD5E1)
            ..strokeWidth = 1.4,
        );
        canvas.drawCircle(
          Offset(size.width * 0.36, size.height * 0.38),
          3.2,
          Paint()..color = const Color(0xFF1E293B),
        );
        canvas.drawCircle(
          Offset(size.width * 0.30, size.height * 0.61),
          2.8,
          Paint()..color = const Color(0xFF1E293B),
        );
        canvas.drawCircle(
          Offset(size.width * 0.42, size.height * 0.67),
          2.8,
          Paint()..color = const Color(0xFF1E293B),
        );
        canvas.drawRRect(t2, Paint()..color = const Color(0xFFF3E8FF));
        canvas.drawCircle(
          Offset(size.width * 0.68, size.height * 0.50),
          3,
          Paint()..color = const Color(0xFF7C3AED),
        );

      case GameId.dotsAndBoxes:
        final step = size.width * 0.32;
        final ox = size.width * 0.18;
        final oy = size.height * 0.22;
        canvas.drawRect(
          Rect.fromLTWH(ox, oy, step, step),
          Paint()..color = ArcadeColors.primaryBlue.withValues(alpha: 0.25),
        );
        final lineP = Paint()
          ..color = ArcadeColors.primaryBlue
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(ox, oy), Offset(ox + step, oy), lineP);
        canvas.drawLine(Offset(ox + step, oy), Offset(ox + step, oy + step), lineP);
        canvas.drawLine(Offset(ox, oy + step), Offset(ox + step, oy + step), lineP);
        canvas.drawLine(Offset(ox, oy), Offset(ox, oy + step), lineP);
        canvas.drawLine(
          Offset(ox + step, oy),
          Offset(ox + step * 2, oy),
          Paint()
            ..color = ArcadeColors.coral
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
        final dotP = Paint()..color = const Color(0xFF1E293B);
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 3; c++) {
            canvas.drawCircle(Offset(ox + c * step, oy + r * step), 3.6, dotP);
          }
        }

      case GameId.memory:
        final cw = size.width * 0.38;
        final ch = size.height * 0.36;
        final colors = [
          const Color(0xFFDB2777),
          ArcadeColors.primaryBlue,
          ArcadeColors.primaryBlue,
          const Color(0xFFDB2777),
        ];
        final coords = [
          Offset(size.width * 0.08, size.height * 0.10),
          Offset(size.width * 0.54, size.height * 0.10),
          Offset(size.width * 0.08, size.height * 0.54),
          Offset(size.width * 0.54, size.height * 0.54),
        ];
        for (var i = 0; i < 4; i++) {
          final rect = Rect.fromLTWH(coords[i].dx, coords[i].dy, cw, ch);
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(6)),
            Paint()..color = colors[i].withValues(alpha: 0.22),
          );
          canvas.drawCircle(
            rect.center,
            cw * 0.24,
            Paint()..color = colors[i],
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant _GamePreviewPainter oldDelegate) =>
      oldDelegate.game != game;
}

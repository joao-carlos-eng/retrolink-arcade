import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import '../../games/battleship/battleship_screen.dart';
import '../../games/checkers/checkers_screen.dart';
import '../../games/connect4/connect4_screen.dart';
import '../../games/pong/pong_screen.dart';
import '../../games/tictactoe/tictactoe_screen.dart';
import '../lobby/lobby_screen.dart';

class HomeScreen extends StatefulWidget {
  final SessionController session;

  const HomeScreen({super.key, required this.session});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PlayMode _localMode = PlayMode.vsCpu;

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
    final controller = TextEditingController(text: widget.session.playerName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'APELIDO NO ARCADE',
          style: ArcadeTheme.pixelTitle(fontSize: 12, color: ArcadeColors.cyan),
        ),
        content: TextField(
          controller: controller,
          maxLength: 16,
          autofocus: true,
          style: ArcadeTheme.pixelLabel(fontSize: 14),
          decoration: const InputDecoration(
            hintText: 'Ex: Cyber_BR',
          ),
          onSubmitted: (val) => Navigator.of(ctx).pop(val),
        ),
        actions: [
          ArcadeButton(
            label: 'CANCELAR',
            compact: true,
            color: ArcadeColors.magenta,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ArcadeButton(
            label: 'SALVAR',
            compact: true,
            filled: true,
            color: ArcadeColors.cyan,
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

  @override
  Widget build(BuildContext context) {
    final session = widget.session;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final crossCount = width >= 880 ? 3 : (width >= 560 ? 2 : 1);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Retro Arcade Header
                      ArcadePanel(
                        borderColor: ArcadeColors.cyan.withValues(alpha: 0.7),
                        glow: true,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          NeonText(
                                            'RETROLINK',
                                            glowColor: ArcadeColors.cyan,
                                            style: ArcadeTheme.pixelTitle(
                                              fontSize: 17,
                                              color: ArcadeColors.cyan,
                                            ),
                                          ),
                                          NeonText(
                                            'ARCADE',
                                            glowColor: ArcadeColors.magenta,
                                            style: ArcadeTheme.pixelTitle(
                                              fontSize: 17,
                                              color: ArcadeColors.magenta,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'MULTIPLAYER P2P • BLUETOOTH & REDE LOCAL',
                                        style: ArcadeTheme.pixelLabel(
                                          fontSize: 10,
                                          color: ArcadeColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Som 8-bit',
                                      onPressed: session.toggleSfx,
                                      icon: Icon(
                                        session.sfxEnabled
                                            ? Icons.volume_up
                                            : Icons.volume_off,
                                        color: session.sfxEnabled
                                            ? ArcadeColors.cyan
                                            : ArcadeColors.textMuted,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Filtro CRT',
                                      onPressed: session.toggleCrt,
                                      icon: Icon(
                                        Icons.tv,
                                        color: session.crtEnabled
                                            ? ArcadeColors.magenta
                                            : ArcadeColors.textMuted,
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
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                InkWell(
                                  onTap: _editNickname,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: ArcadeColors.bgCard,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: ArcadeColors.cyan
                                              .withValues(alpha: 0.65)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.person,
                                            size: 15, color: ArcadeColors.cyan),
                                        const SizedBox(width: 6),
                                        Text(
                                          'P1: ${session.playerName}',
                                          style: ArcadeTheme.pixelLabel(
                                              fontSize: 11),
                                        ),
                                        const SizedBox(width: 6),
                                        const Icon(Icons.edit,
                                            size: 13,
                                            color: ArcadeColors.textMuted),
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
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: ArcadeColors.bgCard,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: ArcadeColors.amber
                                              .withValues(alpha: 0.65)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.memory,
                                            size: 15,
                                            color: ArcadeColors.amber),
                                        const SizedBox(width: 6),
                                        Text(
                                          'CPU: ${session.difficulty.label}',
                                          style: ArcadeTheme.pixelLabel(
                                              fontSize: 11,
                                              color: ArcadeColors.amber),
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

                      const SizedBox(height: 16),

                      // Section: Connection & Mode Selector
                      Text(
                        'MODO DE CONEXÃO & JOGO',
                        style: ArcadeTheme.pixelTitle(
                            fontSize: 11, color: ArcadeColors.textMuted),
                      ),
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: width >= 640 ? 4 : 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: width >= 640 ? 1.5 : 1.55,
                        children: [
                          _ModeQuickCard(
                            title: 'BLUETOOTH P2P',
                            subtitle: 'Parear celulares próximos',
                            icon: Icons.bluetooth_searching,
                            color: ArcadeColors.cyan,
                            badge: 'OFFLINE',
                            onTap: () => _openLobby(LobbyTab.bluetooth),
                          ),
                          _ModeQuickCard(
                            title: 'WI-FI / HOTSPOT',
                            subtitle: 'Mesma rede ou roteado',
                            icon: Icons.wifi_tethering,
                            color: ArcadeColors.magenta,
                            badge: 'IP + QR',
                            onTap: () => _openLobby(LobbyTab.lan),
                          ),
                          _ModeQuickCard(
                            title: 'TREINO VS CPU',
                            subtitle: 'Jogar solo offline',
                            icon: Icons.smart_toy_outlined,
                            color: ArcadeColors.green,
                            badge: _localMode == PlayMode.vsCpu
                                ? 'ATIVO'
                                : 'SOLO',
                            selected: _localMode == PlayMode.vsCpu,
                            onTap: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _localMode = PlayMode.vsCpu);
                            },
                          ),
                          _ModeQuickCard(
                            title: '2P MESMO APARELHO',
                            subtitle: 'Passar e jogar local',
                            icon: Icons.devices,
                            color: ArcadeColors.amber,
                            badge: _localMode == PlayMode.local2P
                                ? 'ATIVO'
                                : 'LOCAL',
                            selected: _localMode == PlayMode.local2P,
                            onTap: () {
                              RetroSfx.play(RetroSound.tap);
                              setState(() => _localMode = PlayMode.local2P);
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 18),

                      // Section: Game Cartridges
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'CARTUCHOS ARCADE (5 JOGOS)',
                              style: ArcadeTheme.pixelTitle(
                                  fontSize: 11, color: ArcadeColors.textMuted),
                            ),
                          ),
                          StatusBadge(
                            text: _localMode == PlayMode.vsCpu
                                ? 'TOQUE: VS CPU'
                                : 'TOQUE: 2P LOCAL',
                            color: _localMode == PlayMode.vsCpu
                                ? ArcadeColors.green
                                : ArcadeColors.amber,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      GridView.builder(
                        itemCount: GameId.values.length,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossCount,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent: 158,
                        ),
                        itemBuilder: (context, idx) {
                          final game = GameId.values[idx];
                          return _GameCartridgeCard(
                            game: game,
                            localModeLabel: _localMode == PlayMode.vsCpu
                                ? 'VS CPU'
                                : '2P LOCAL',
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.16)
                : ArcadeColors.bgPanel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? color : color.withValues(alpha: 0.55),
              width: selected ? 2.0 : 1.3,
            ),
            boxShadow: selected
                ? [BoxShadow(color: color.withValues(alpha: 0.22), blurRadius: 12)]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, color: color, size: 22),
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
                    style: ArcadeTheme.pixelLabel(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArcadeTheme.pixelLabel(
                      fontSize: 9,
                      color: ArcadeColors.textMuted,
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

class _GameCartridgeCard extends StatelessWidget {
  final GameId game;
  final String localModeLabel;
  final VoidCallback onPlayLocal;
  final VoidCallback onPlayMultiplayer;

  const _GameCartridgeCard({
    required this.game,
    required this.localModeLabel,
    required this.onPlayLocal,
    required this.onPlayMultiplayer,
  });

  @override
  Widget build(BuildContext context) {
    final accent = game.accentColor;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPlayLocal,
        borderRadius: BorderRadius.circular(10),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ArcadeColors.bgPanel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withValues(alpha: 0.7), width: 1.6),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.14),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            children: [
              // Pixel Cartridge Thumbnail
              Container(
                width: 82,
                height: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgVoid,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: CustomPaint(
                  painter: _CartridgeArtPainter(game: game),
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
                            style: ArcadeTheme.pixelTitle(
                              fontSize: 11,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        StatusBadge(
                          text: game.modeBadge,
                          color: accent,
                        ),
                      ],
                    ),
                    Text(
                      game.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ArcadeTheme.pixelLabel(
                        fontSize: 10,
                        color: ArcadeColors.textMuted,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: ArcadeButton(
                            label: localModeLabel,
                            icon: Icons.play_arrow,
                            color: accent,
                            filled: true,
                            compact: true,
                            onPressed: onPlayLocal,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ArcadeButton(
                          label: 'P2P',
                          icon: Icons.hub,
                          color: ArcadeColors.cyan,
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

class _CartridgeArtPainter extends CustomPainter {
  final GameId game;

  _CartridgeArtPainter({required this.game});

  @override
  void paint(Canvas canvas, Size size) {
    final accent = game.accentColor;
    switch (game) {
      case GameId.battleship:
        final gridPaint = Paint()
          ..color = accent.withValues(alpha: 0.28)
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
              height: 12,
            ),
            const Radius.circular(3),
          ),
          Paint()..color = accent,
        );
        canvas.drawCircle(
          Offset(size.width * 0.65, size.height * 0.55),
          6,
          Paint()
            ..color = ArcadeColors.magenta
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );

      case GameId.checkers:
        final sq = math.min(size.width, size.height) / 4;
        for (var r = 0; r < 4; r++) {
          for (var c = 0; c < 4; c++) {
            if ((r + c) % 2 == 1) {
              canvas.drawRect(
                Rect.fromLTWH(c * sq, r * sq + (size.height - sq * 4) / 2, sq, sq),
                Paint()..color = ArcadeColors.bgCard,
              );
            }
          }
        }
        canvas.drawCircle(
          Offset(size.width * 0.35, size.height * 0.34),
          sq * 0.42,
          Paint()..color = ArcadeColors.magenta,
        );
        canvas.drawCircle(
          Offset(size.width * 0.65, size.height * 0.66),
          sq * 0.42,
          Paint()..color = ArcadeColors.cyan,
        );

      case GameId.tictactoe:
        final line = Paint()
          ..color = accent.withValues(alpha: 0.7)
          ..strokeWidth = 2;
        canvas.drawLine(Offset(size.width / 3, 4), Offset(size.width / 3, size.height - 4), line);
        canvas.drawLine(Offset(size.width * 2 / 3, 4), Offset(size.width * 2 / 3, size.height - 4), line);
        canvas.drawLine(Offset(4, size.height / 3), Offset(size.width - 4, size.height / 3), line);
        canvas.drawLine(Offset(4, size.height * 2 / 3), Offset(size.width - 4, size.height * 2 / 3), line);
        final xPaint = Paint()
          ..color = ArcadeColors.cyan
          ..strokeWidth = 3;
        canvas.drawLine(const Offset(6, 6), Offset(size.width * 0.28, size.height * 0.28), xPaint);
        canvas.drawLine(Offset(size.width * 0.28, 6), const Offset(6, 22), xPaint);
        canvas.drawCircle(
          Offset(size.width * 0.5, size.height * 0.5),
          size.width * 0.11,
          Paint()
            ..color = ArcadeColors.magenta
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );

      case GameId.connect4:
        final cols = 4;
        final rows = 4;
        final cell = math.min(size.width / cols, size.height / rows);
        for (var r = 0; r < rows; r++) {
          for (var c = 0; c < cols; c++) {
            Color color = ArcadeColors.bgCard;
            if (r == 3 && (c == 0 || c == 1 || c == 2)) color = ArcadeColors.amber;
            if (r == 2 && c == 1) color = ArcadeColors.magenta;
            if (r == 1 && c == 1) color = ArcadeColors.amber;
            canvas.drawCircle(
              Offset((c + 0.5) * cell, (r + 0.5) * cell + (size.height - cell * 4) / 2),
              cell * 0.34,
              Paint()..color = color,
            );
          }
        }

      case GameId.pong:
        final dash = Paint()
          ..color = ArcadeColors.borderSubtle
          ..strokeWidth = 2;
        canvas.drawLine(
          Offset(6, size.height / 2),
          Offset(size.width - 6, size.height / 2),
          dash,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(size.width * 0.5, 14), width: 32, height: 6),
            const Radius.circular(3),
          ),
          Paint()..color = ArcadeColors.magenta,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(size.width * 0.5, size.height - 14),
                width: 32,
                height: 6),
            const Radius.circular(3),
          ),
          Paint()..color = ArcadeColors.cyan,
        );
        canvas.drawCircle(
          Offset(size.width * 0.62, size.height * 0.48),
          5,
          Paint()..color = ArcadeColors.textPrimary,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _CartridgeArtPainter oldDelegate) =>
      oldDelegate.game != game;
}

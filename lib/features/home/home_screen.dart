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

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final session = widget.session;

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
                                        'Batalha Naval, Damas e mais — via Bluetooth ou Wi-Fi',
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
                                      tooltip: 'Som',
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
                            subtitle: 'Parear celulares',
                            icon: Icons.bluetooth_searching_rounded,
                            color: ArcadeColors.primaryBlue,
                            badge: 'Sem internet',
                            onTap: () => _openLobby(LobbyTab.bluetooth),
                          ),
                          _ModeQuickCard(
                            title: 'Via Wi-Fi / Roteador',
                            subtitle: 'Mesma rede ou roteado',
                            icon: Icons.wifi_tethering_rounded,
                            color: ArcadeColors.coral,
                            badge: 'IP / QR',
                            onTap: () => _openLobby(LobbyTab.lan),
                          ),
                          _ModeQuickCard(
                            title: 'Contra o Robô',
                            subtitle: 'Jogar sozinho offline',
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
                            title: '2 no Mesmo Celular',
                            subtitle: 'Passar e jogar local',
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
                                : 'Modo: 2 no Celular',
                            color: _localMode == PlayMode.vsCpu
                                ? ArcadeColors.emerald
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
                          mainAxisExtent: 154,
                        ),
                        itemBuilder: (context, idx) {
                          final game = GameId.values[idx];
                          return _GameCard(
                            game: game,
                            localModeLabel: _localMode == PlayMode.vsCpu
                                ? 'Jogar solo'
                                : 'Jogar 2P',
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
        canvas.drawLine(Offset(size.width / 3, 6), Offset(size.width / 3, size.height - 6), line);
        canvas.drawLine(Offset(size.width * 2 / 3, 6), Offset(size.width * 2 / 3, size.height - 6), line);
        canvas.drawLine(Offset(6, size.height / 3), Offset(size.width - 6, size.height / 3), line);
        canvas.drawLine(Offset(6, size.height * 2 / 3), Offset(size.width - 6, size.height * 2 / 3), line);
        final xPaint = Paint()
          ..color = ArcadeColors.primaryBlue
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(6, 12), Offset(size.width * 0.28, 28), xPaint);
        canvas.drawLine(Offset(size.width * 0.28, 12), const Offset(6, 28), xPaint);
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
            if (r == 3 && (c == 0 || c == 1 || c == 2)) color = ArcadeColors.sunnyYellow;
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
    }
  }

  @override
  bool shouldRepaint(covariant _GamePreviewPainter oldDelegate) =>
      oldDelegate.game != game;
}

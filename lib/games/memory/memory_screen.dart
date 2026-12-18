import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'memory_ai.dart';
import 'memory_engine.dart';

class MemoryScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const MemoryScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  static const List<({IconData icon, Color color, String label})> _pairThemes =
      <({IconData icon, Color color, String label})>[
    (icon: Icons.rocket_launch_rounded, color: Color(0xFF2563EB), label: 'Foguete'),
    (icon: Icons.pets_rounded, color: Color(0xFFE11D48), label: 'Patinha'),
    (icon: Icons.star_rounded, color: Color(0xFFD97706), label: 'Estrela'),
    (icon: Icons.local_pizza_rounded, color: Color(0xFFEA580C), label: 'Pizza'),
    (icon: Icons.music_note_rounded, color: Color(0xFF7C3AED), label: 'Música'),
    (icon: Icons.sports_soccer_rounded, color: Color(0xFF059669), label: 'Bola'),
    (icon: Icons.cake_rounded, color: Color(0xFFDB2777), label: 'Bolo'),
    (icon: Icons.directions_car_rounded, color: Color(0xFF0284C7), label: 'Carro'),
    (icon: Icons.eco_rounded, color: Color(0xFF16A34A), label: 'Folha'),
    (icon: Icons.wb_sunny_rounded, color: Color(0xFFCA8A04), label: 'Sol'),
    (icon: Icons.anchor_rounded, color: Color(0xFF4F46E5), label: 'Âncora'),
    (icon: Icons.diamond_rounded, color: Color(0xFF0D9488), label: 'Joia'),
  ];

  late MemoryEngine _engine;
  late MemoryAi _ai;
  final Set<PlayerSide> _rematchSides = <PlayerSide>{};
  String _subtext = 'Encontre pares iguais para pontuar e jogar de novo!';

  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<PlayerSide>? _rematchSideSub;
  Timer? _mismatchTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _engine = MemoryEngine(
      playerCount: widget.config.playerCount,
      seed: widget.config.seed,
    );
    _ai = MemoryAi(math.Random(widget.config.seed ^ 0x4D45));

    if (widget.config.playMode.isMultiplayer) {
      _msgSub = widget.session.messageStream.listen(_onNetworkMessage);
      _rematchSideSub = widget.session.rematchSideStream.listen((side) {
        if (!mounted) return;
        setState(() => _rematchSides.add(side));
        _checkMultiplayerRematchReady();
      });
    } else {
      _maybeScheduleBot();
    }
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _rematchSideSub?.cancel();
    _mismatchTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  bool get _isLocalHumanTurn =>
      !_engine.isGameOver &&
      !_engine.pendingMismatch &&
      widget.config.isLocalHuman(_engine.currentTurn);

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    if (msg.payload['action'] != 'flip') return;
    final idx = (msg.payload['index'] as num?)?.toInt();
    if (idx == null) return;
    // If mismatch timer is running locally when remote sends next flip, resolve it first inside engine!
    _mismatchTimer?.cancel();
    _applyFlip(idx, fromNetwork: true);
  }

  void _onCardTap(int index) {
    if (!_isLocalHumanTurn) return;
    _applyFlip(index, fromNetwork: false);
  }

  void _applyFlip(int index, {required bool fromNetwork}) {
    final actor = _engine.currentPlayerIndex;
    final actorName = widget.config.nameFor(PlayerSide.fromIndex(actor));
    final res = _engine.flipCard(index);
    if (!res.valid) return;

    _ai.observeCard(
      res.cardIndex,
      res.pairId,
      hard: widget.config.difficulty == CpuDifficulty.hard,
    );

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'flip',
          'index': index,
          'player': actor,
        },
      );
    }

    if (res.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          res.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else if (res.isDraw) {
      RetroSfx.play(RetroSound.splash);
    } else if (res.matched) {
      RetroSfx.play(RetroSound.hit);
      _subtext = '$actorName acertou um par e continua jogando!';
    } else if (res.mismatchPending) {
      RetroSfx.play(RetroSound.move);
      _subtext = 'Ops! Não combinou — aguarde virar...';
      _mismatchTimer?.cancel();
      _mismatchTimer = Timer(const Duration(milliseconds: 850), () {
        if (!mounted) return;
        _engine.resolvePendingMismatch();
        _subtext =
            'Pares restantes: ${MemoryEngine.totalPairs - _engine.scores.take(_engine.playerCount).fold<int>(0, (a, b) => a + b)}';
        setState(() {});
        _maybeScheduleBot();
      });
    } else {
      RetroSfx.play(RetroSound.tap);
      _subtext = '$actorName virou a 1ª carta...';
    }

    setState(() {});

    if (!res.mismatchPending) {
      _maybeScheduleBot();
    }
  }

  void _maybeScheduleBot() {
    _botTimer?.cancel();
    if (_engine.isGameOver || _engine.pendingMismatch) return;
    final side = _engine.currentTurn;
    if (!widget.config.isBot(side)) return;

    _botTimer = Timer(const Duration(milliseconds: 440), () {
      if (!mounted ||
          _engine.isGameOver ||
          _engine.pendingMismatch ||
          _engine.currentTurn != side) {
        return;
      }
      final idx = _ai.chooseCard(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (idx >= 0) {
        _applyFlip(idx, fromNetwork: false);
      }
    });
  }

  void _startNextRound() {
    _mismatchTimer?.cancel();
    _botTimer?.cancel();
    _engine.resetRound(incrementRound: true);
    _ai.reset();
    _rematchSides.clear();
    _subtext = 'Encontre pares iguais para pontuar e jogar de novo!';
    setState(() {});
    _maybeScheduleBot();
  }

  void _checkMultiplayerRematchReady() {
    if (_rematchSides.length >= widget.config.playerCount) {
      _startNextRound();
    }
  }

  void _handleRematch() {
    if (widget.config.playMode.isMultiplayer) {
      setState(() => _rematchSides.add(widget.config.localSide));
      widget.session.requestRematch();
      _checkMultiplayerRematchReady();
    } else {
      _startNextRound();
    }
  }

  GameResultSummary? _buildResult() {
    if (!_engine.isGameOver) return null;
    final ranking = List<String>.generate(_engine.playerCount, (i) {
      final s = PlayerSide.fromIndex(i);
      return '${widget.config.nameFor(s)}: ${_engine.scores[i]}';
    }).join(' • ');
    final scoreMap = <PlayerSide, int>{
      for (var i = 0; i < _engine.playerCount; i++)
        PlayerSide.fromIndex(i): _engine.scores[i],
    };

    if (_engine.isDraw) {
      return GameResultSummary(
        title: 'Empate no Jogo da Memória!',
        subtitle: ranking,
        accentColor: ArcadeColors.amber,
        isWin: false,
        isDraw: true,
        scoresBySide: scoreMap,
      );
    }
    final winner = _engine.winner!;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        winner == widget.config.localSide;
    final winnerName = widget.config.nameFor(winner);
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '$winnerName venceu na Memória!'
          : (isWin ? 'Você venceu na Memória!' : '$winnerName venceu!'),
      subtitle: ranking,
      accentColor: winner.color,
      isWin: isWin,
      winnerSide: winner,
      scoresBySide: scoreMap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnSide = _engine.currentTurn;
    final turnName = widget.config.nameFor(turnSide);

    final scores = List<PlayerScoreEntry>.generate(_engine.playerCount, (i) {
      final side = PlayerSide.fromIndex(i);
      return PlayerScoreEntry(
        name: widget.config.nameFor(side),
        score: _engine.scores[i],
        color: side.color,
        isActiveTurn: !_engine.isGameOver && i == _engine.currentPlayerIndex,
        isLocal: widget.config.playMode.isMultiplayer &&
            side == widget.config.localSide,
      );
    });

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      playerScores: scores,
      turnLabel: 'Vez: $turnName',
      turnColor: turnSide.color,
      statusSubtext: _subtext,
      result: _buildResult(),
      waitingRematch: _rematchSides.contains(widget.config.localSide) &&
          _rematchSides.length < widget.config.playerCount,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = math.min(constraints.maxWidth - 20, 420.0);
          final maxH = math.min(constraints.maxHeight - 20, 560.0);
          // 4 columns x 6 rows
          final cardSize = math.min((maxW - 30) / 4, (maxH - 40) / 6);
          final gridW = cardSize * 4 + 24;
          final gridH = cardSize * 6 + 38;

          return Center(
            child: SizedBox(
              width: gridW,
              height: gridH,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(4),
                itemCount: MemoryEngine.totalCards,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (_, idx) {
                  final card = _engine.cards[idx];
                  final visible = _engine.isCardVisible(idx);
                  final theme = _pairThemes[card.pairId % _pairThemes.length];
                  final ownerColor = card.matchedBy != null
                      ? PlayerSide.fromIndex(card.matchedBy!).color
                      : turnSide.color;

                  return GestureDetector(
                    onTap: _isLocalHumanTurn && !visible
                        ? () => _onCardTap(idx)
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        color: visible
                            ? theme.color.withValues(
                                alpha: palette.isDark ? 0.22 : 0.12)
                            : ArcadeColors.primaryBlue.withValues(
                                alpha: palette.isDark ? 0.24 : 0.10),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: visible
                              ? (card.isMatched ? ownerColor : theme.color)
                              : ArcadeColors.primaryBlue
                                  .withValues(alpha: 0.35),
                          width: card.isMatched ? 2.2 : 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: palette.shadow,
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: visible
                          ? Icon(
                              theme.icon,
                              size: (cardSize * 0.48).clamp(20.0, 34.0),
                              color: theme.color,
                            )
                          : Center(
                              child: Icon(
                                Icons.question_mark_rounded,
                                size: (cardSize * 0.40).clamp(18.0, 28.0),
                                color: ArcadeColors.primaryBlue
                                    .withValues(alpha: 0.65),
                              ),
                            ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

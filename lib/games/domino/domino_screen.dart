import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'domino_ai.dart';
import 'domino_engine.dart';

class DominoScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const DominoScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<DominoScreen> createState() => _DominoScreenState();
}

class _DominoScreenState extends State<DominoScreen> {
  late DominoEngine _engine;
  late DominoAi _ai;
  final Set<PlayerSide> _rematchSides = <PlayerSide>{};
  final ScrollController _chainScroll = ScrollController();

  String? _pendingChoiceTileId;
  bool _passCurtainVisible = false;
  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<PlayerSide>? _rematchSideSub;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _engine = DominoEngine(
      playerCount: widget.config.playerCount,
      seed: widget.config.seed,
    );
    _ai = DominoAi(math.Random(widget.config.seed ^ 0x444F));
    _passCurtainVisible = widget.config.playMode == PlayMode.local2P;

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
    _botTimer?.cancel();
    _chainScroll.dispose();
    super.dispose();
  }

  bool get _isLocalHumanTurn =>
      !_engine.isGameOver && widget.config.isLocalHuman(_engine.currentTurn);

  int get _visibleHandPlayerIndex {
    if (widget.config.playMode == PlayMode.local2P) {
      return _engine.currentPlayerIndex;
    }
    if (widget.config.playMode == PlayMode.vsCpu) {
      return 0;
    }
    return widget.config.localSide.index.clamp(0, _engine.playerCount - 1);
  }

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _engine.currentPlayerIndex) return;

    if (action == 'play') {
      final tileId = msg.payload['tileId'] as String?;
      final onLeft = msg.payload['onLeft'] as bool? ?? false;
      if (tileId != null) {
        _applyPlay(tileId, onLeft: onLeft, fromNetwork: true);
      }
    } else if (action == 'draw') {
      _applyDraw(fromNetwork: true);
    } else if (action == 'pass') {
      _applyPass(fromNetwork: true);
    }
  }

  void _onTileTap(DominoTile tile) {
    if (!_isLocalHumanTurn || _passCurtainVisible) return;
    if (_engine.chain.isEmpty) {
      _applyPlay(tile.id, onLeft: true, fromNetwork: false);
      return;
    }
    final canL = tile.matches(_engine.leftEnd!);
    final canR = tile.matches(_engine.rightEnd!);
    if (!canL && !canR) return;

    if (canL && canR && _engine.leftEnd != _engine.rightEnd) {
      setState(() => _pendingChoiceTileId = tile.id);
      return;
    }
    _applyPlay(tile.id, onLeft: canL, fromNetwork: false);
  }

  void _applyPlay(
    String tileId, {
    required bool onLeft,
    required bool fromNetwork,
  }) {
    final prevTurn = _engine.currentPlayerIndex;
    final res = _engine.playTile(tileId, onLeft: onLeft);
    if (!res.valid) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'play',
          'tileId': tileId,
          'onLeft': onLeft,
          'player': prevTurn,
        },
      );
    }

    if (res.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          res.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else {
      RetroSfx.play(RetroSound.move);
    }

    setState(() {
      _pendingChoiceTileId = null;
      if (widget.config.playMode == PlayMode.local2P &&
          !_engine.isGameOver &&
          _engine.currentPlayerIndex != prevTurn) {
        _passCurtainVisible = true;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chainScroll.hasClients) {
        final target = onLeft ? 0.0 : _chainScroll.position.maxScrollExtent;
        _chainScroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });

    _maybeScheduleBot();
  }

  void _applyDraw({required bool fromNetwork}) {
    if (!fromNetwork && (!_isLocalHumanTurn || _passCurtainVisible)) return;
    final actor = _engine.currentPlayerIndex;
    final drawn = _engine.drawFromBoneyard();
    if (drawn == null) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{'action': 'draw', 'player': actor},
      );
    }
    RetroSfx.play(RetroSound.tap);
    setState(() => _pendingChoiceTileId = null);
    _maybeScheduleBot();
  }

  void _applyPass({required bool fromNetwork}) {
    if (!fromNetwork && (!_isLocalHumanTurn || _passCurtainVisible)) return;
    final actor = _engine.currentPlayerIndex;
    final res = _engine.passTurn();
    if (!res.passed) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{'action': 'pass', 'player': actor},
      );
    }
    if (res.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          res.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else {
      RetroSfx.play(RetroSound.splash);
    }

    setState(() {
      _pendingChoiceTileId = null;
      if (widget.config.playMode == PlayMode.local2P && !_engine.isGameOver) {
        _passCurtainVisible = true;
      }
    });
    _maybeScheduleBot();
  }

  void _maybeScheduleBot() {
    _botTimer?.cancel();
    if (_engine.isGameOver) return;
    final side = _engine.currentTurn;
    if (!widget.config.isBot(side)) return;

    _botTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _engine.isGameOver || _engine.currentTurn != side) return;
      final act = _ai.chooseAction(
        _engine,
        hard: widget.config.difficulty == CpuDifficulty.hard,
      );
      if (act.type == 'play' && act.tileId != null) {
        _applyPlay(act.tileId!, onLeft: act.onLeft, fromNetwork: false);
      } else if (act.type == 'draw') {
        _applyDraw(fromNetwork: false);
      } else {
        _applyPass(fromNetwork: false);
      }
    });
  }

  void _startNextRound() {
    _botTimer?.cancel();
    _engine.resetRound(incrementRound: true);
    _rematchSides.clear();
    _pendingChoiceTileId = null;
    _passCurtainVisible = widget.config.playMode == PlayMode.local2P;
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
    if (_engine.isDraw) {
      return GameResultSummary(
        title: 'Jogo trancado — Empate!',
        subtitle: _scoreBreakdownText(),
        accentColor: ArcadeColors.amber,
        isWin: false,
        isDraw: true,
      );
    }
    final winner = _engine.winner!;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        winner == widget.config.localSide;
    final wName = widget.config.nameFor(winner);
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '$wName bateu no Dominó!'
          : (isWin ? 'Você venceu no Dominó!' : '$wName venceu!'),
      subtitle: _engine.lockedGame
          ? 'Jogo trancado (menor soma vence) • ${_scoreBreakdownText()}'
          : '$wName zerou as peças! Vitórias: ${_engine.matchWins[winner.index]}',
      accentColor: winner.color,
      isWin: isWin,
      winnerSide: winner,
    );
  }

  String _scoreBreakdownText() {
    return List<String>.generate(_engine.playerCount, (i) {
      final s = PlayerSide.fromIndex(i);
      return '${widget.config.nameFor(s)}: ${_engine.pipSum(i)} pts';
    }).join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnSide = _engine.currentTurn;
    final turnName = widget.config.nameFor(turnSide);
    final handIndex = _visibleHandPlayerIndex;
    final hand = _engine.hands[handIndex];
    final canActOnHand =
        _isLocalHumanTurn && _engine.currentPlayerIndex == handIndex && !_passCurtainVisible;
    final hasMove = canActOnHand && _engine.hasLegalMove(handIndex);

    final scores = List<PlayerScoreEntry>.generate(_engine.playerCount, (i) {
      final side = PlayerSide.fromIndex(i);
      return PlayerScoreEntry(
        name: widget.config.nameFor(side),
        score: _engine.hands[i].length,
        color: side.color,
        isActiveTurn: !_engine.isGameOver && i == _engine.currentPlayerIndex,
        isLocal: widget.config.playMode.isMultiplayer &&
            side == widget.config.localSide,
      );
    });

    final tableStatus = _engine.chain.isEmpty
        ? 'Mesa livre • Começa quem tiver a maior bucha • Monte: ${_engine.boneyard.length}'
        : 'Pontas: ${_engine.leftEnd} e ${_engine.rightEnd} • Monte: ${_engine.boneyard.length}';

    return GameScaffold(
      session: widget.session,
      config: widget.config,
      playerScores: scores,
      turnLabel: 'Vez: $turnName',
      turnColor: turnSide.color,
      statusSubtext: tableStatus,
      result: _buildResult(),
      waitingRematch: _rematchSides.contains(widget.config.localSide) &&
          _rematchSides.length < widget.config.playerCount,
      onRematch: _handleRematch,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Board / Chain Table
            Expanded(
              child: ArcadePanel(
                padding: const EdgeInsets.all(12),
                borderRadius: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        StatusBadge(
                          text: _engine.leftEnd != null
                              ? 'Esq: ${_engine.leftEnd}'
                              : 'Mesa vazia',
                          color: ArcadeColors.primaryBlue,
                        ),
                        StatusBadge(
                          text: 'Monte: ${_engine.boneyard.length}',
                          color: ArcadeColors.amber,
                        ),
                        StatusBadge(
                          text: _engine.rightEnd != null
                              ? 'Dir: ${_engine.rightEnd}'
                              : '7 peças/jog',
                          color: ArcadeColors.coral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: _engine.chain.isEmpty
                          ? Center(
                              child: Text(
                                _isLocalHumanTurn
                                    ? 'Escolha uma pedra abaixo para abrir a mesa.'
                                    : 'Aguardando $turnName jogar a primeira pedra...',
                                textAlign: TextAlign.center,
                                style: AppTheme.body(
                                  fontSize: 13,
                                  color: palette.textSecondary,
                                ),
                              ),
                            )
                          : Center(
                              child: SingleChildScrollView(
                                controller: _chainScroll,
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 8),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: _engine.chain.map((placed) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 2.5),
                                      child: _DominoTileWidget(
                                        leftPip: placed.leftPip,
                                        rightPip: placed.rightPip,
                                        vertical: placed.tile.isDouble,
                                        accentColor:
                                            PlayerSide.fromIndex(placed.ownerIndex)
                                                .color,
                                        compact: true,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Left vs Right chooser if tile fits both distinct ends
            if (_pendingChoiceTileId != null && canActOnHand) ...[
              ArcadePanel(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                borderColor: turnSide.color,
                child: Column(
                  children: [
                    Text(
                      'Esta pedra encaixa nos dois lados. Onde jogar?',
                      style: AppTheme.label(
                        fontSize: 12,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ArcadeButton(
                            label: 'Esquerda (${_engine.leftEnd})',
                            icon: Icons.west_rounded,
                            color: ArcadeColors.primaryBlue,
                            filled: true,
                            compact: true,
                            onPressed: () => _applyPlay(
                              _pendingChoiceTileId!,
                              onLeft: true,
                              fromNetwork: false,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ArcadeButton(
                            label: 'Direita (${_engine.rightEnd})',
                            icon: Icons.east_rounded,
                            color: ArcadeColors.coral,
                            filled: true,
                            compact: true,
                            onPressed: () => _applyPlay(
                              _pendingChoiceTileId!,
                              onLeft: false,
                              fromNetwork: false,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // Local Player Hand (or Pass-and-Play Curtain)
            ArcadePanel(
              padding: const EdgeInsets.all(12),
              borderRadius: 18,
              borderColor: canActOnHand ? turnSide.color : null,
              child: _passCurtainVisible && widget.config.playMode == PlayMode.local2P
                  ? Column(
                      children: [
                        Text(
                          'Passe o celular para $turnName',
                          style: AppTheme.title(
                            fontSize: 14,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'As pedras estão escondidas para manter o segredo.',
                          textAlign: TextAlign.center,
                          style: AppTheme.caption(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ArcadeButton(
                          label: 'Mostrar minhas pedras',
                          icon: Icons.visibility_rounded,
                          color: turnSide.color,
                          filled: true,
                          onPressed: () =>
                              setState(() => _passCurtainVisible = false),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Suas pedras (${hand.length})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.label(
                                  fontSize: 13,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            if (canActOnHand && !hasMove) ...[
                              if (_engine.boneyard.isNotEmpty)
                                ArcadeButton(
                                  label: 'Comprar (${_engine.boneyard.length})',
                                  icon: Icons.add_box_rounded,
                                  color: ArcadeColors.amber,
                                  filled: true,
                                  compact: true,
                                  onPressed: () =>
                                      _applyDraw(fromNetwork: false),
                                )
                              else
                                ArcadeButton(
                                  label: 'Passar a vez',
                                  icon: Icons.skip_next_rounded,
                                  color: ArcadeColors.coral,
                                  filled: true,
                                  compact: true,
                                  onPressed: () =>
                                      _applyPass(fromNetwork: false),
                                ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 76,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: hand.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final tile = hand[idx];
                              final playable = canActOnHand &&
                                  (_engine.chain.isEmpty ||
                                      tile.matches(_engine.leftEnd!) ||
                                      tile.matches(_engine.rightEnd!));
                              return GestureDetector(
                                onTap: playable ? () => _onTileTap(tile) : null,
                                child: Opacity(
                                  opacity: canActOnHand
                                      ? (playable ? 1.0 : 0.48)
                                      : 0.78,
                                  child: _DominoTileWidget(
                                    leftPip: tile.a,
                                    rightPip: tile.b,
                                    vertical: true,
                                    highlighted: _pendingChoiceTileId == tile.id ||
                                        playable,
                                    accentColor: turnSide.color,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DominoTileWidget extends StatelessWidget {
  final int leftPip;
  final int rightPip;
  final bool vertical;
  final bool highlighted;
  final bool compact;
  final Color accentColor;

  const _DominoTileWidget({
    required this.leftPip,
    required this.rightPip,
    required this.vertical,
    this.highlighted = false,
    this.compact = false,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final shortSide = compact ? 28.0 : 38.0;
    final longSide = compact ? 52.0 : 72.0;

    return Container(
      width: vertical ? shortSide : longSide,
      height: vertical ? longSide : shortSide,
      decoration: BoxDecoration(
        color: palette.isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlighted ? accentColor : palette.border,
          width: highlighted ? 2.0 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: vertical
          ? Column(
              children: [
                Expanded(child: _PipGrid(pips: leftPip, compact: compact)),
                Divider(height: 1, thickness: 1, color: palette.border),
                Expanded(child: _PipGrid(pips: rightPip, compact: compact)),
              ],
            )
          : Row(
              children: [
                Expanded(child: _PipGrid(pips: leftPip, compact: compact)),
                VerticalDivider(width: 1, thickness: 1, color: palette.border),
                Expanded(child: _PipGrid(pips: rightPip, compact: compact)),
              ],
            ),
    );
  }
}

class _PipGrid extends StatelessWidget {
  final int pips;
  final bool compact;

  const _PipGrid({required this.pips, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return CustomPaint(
      painter: _PipPainter(
        pips: pips,
        dotColor: palette.textPrimary,
        dotRadius: compact ? 2.1 : 2.8,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _PipPainter extends CustomPainter {
  final int pips;
  final Color dotColor;
  final double dotRadius;

  const _PipPainter({
    required this.pips,
    required this.dotColor,
    required this.dotRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    final w = size.width;
    final h = size.height;

    final spots = switch (pips) {
      1 => <Offset>[Offset(w * 0.5, h * 0.5)],
      2 => <Offset>[Offset(w * 0.28, h * 0.28), Offset(w * 0.72, h * 0.72)],
      3 => <Offset>[
          Offset(w * 0.28, h * 0.28),
          Offset(w * 0.5, h * 0.5),
          Offset(w * 0.72, h * 0.72),
        ],
      4 => <Offset>[
          Offset(w * 0.28, h * 0.28),
          Offset(w * 0.72, h * 0.28),
          Offset(w * 0.28, h * 0.72),
          Offset(w * 0.72, h * 0.72),
        ],
      5 => <Offset>[
          Offset(w * 0.28, h * 0.28),
          Offset(w * 0.72, h * 0.28),
          Offset(w * 0.5, h * 0.5),
          Offset(w * 0.28, h * 0.72),
          Offset(w * 0.72, h * 0.72),
        ],
      6 => <Offset>[
          Offset(w * 0.28, h * 0.24),
          Offset(w * 0.72, h * 0.24),
          Offset(w * 0.28, h * 0.5),
          Offset(w * 0.72, h * 0.5),
          Offset(w * 0.28, h * 0.76),
          Offset(w * 0.72, h * 0.76),
        ],
      _ => const <Offset>[],
    };

    for (final s in spots) {
      canvas.drawCircle(s, dotRadius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PipPainter oldDelegate) =>
      oldDelegate.pips != pips || oldDelegate.dotColor != dotColor;
}

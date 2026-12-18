import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import 'ludo_ai.dart';
import 'ludo_engine.dart';

class LudoScreen extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;

  const LudoScreen({
    super.key,
    required this.session,
    required this.config,
  });

  @override
  State<LudoScreen> createState() => _LudoScreenState();
}

class _LudoScreenState extends State<LudoScreen> {
  late LudoEngine _engine;
  late LudoAi _ai;
  late math.Random _rng;
  final Set<PlayerSide> _rematchSides = <PlayerSide>{};
  StreamSubscription<ProtocolMessage>? _msgSub;
  StreamSubscription<PlayerSide>? _rematchSideSub;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _engine = LudoEngine(playerCount: widget.config.playerCount);
    _rng = math.Random(widget.config.seed);
    _ai = LudoAi(math.Random(widget.config.seed ^ 0x4C55));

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
    super.dispose();
  }

  bool get _isLocalHumanTurn =>
      !_engine.isGameOver && widget.config.isLocalHuman(_engine.currentTurn);

  void _onNetworkMessage(ProtocolMessage msg) {
    if (!mounted || msg.type != MessageType.move) return;
    final action = msg.payload['action'] as String?;
    final playerIdx = (msg.payload['player'] as num?)?.toInt();
    if (playerIdx != null && playerIdx != _engine.currentPlayerIndex) return;

    if (action == 'roll') {
      final value = (msg.payload['value'] as num?)?.toInt();
      if (value != null) {
        _applyRoll(value, fromNetwork: true);
      }
    } else if (action == 'move') {
      final pawnIdx = (msg.payload['pawn'] as num?)?.toInt();
      if (pawnIdx != null) {
        _applyMove(pawnIdx, fromNetwork: true);
      }
    }
  }

  void _rollDice() {
    if (!_engine.needsRoll || !_isLocalHumanTurn) return;
    final val = _rng.nextInt(6) + 1;
    _applyRoll(val, fromNetwork: false);
  }

  void _applyRoll(int value, {required bool fromNetwork}) {
    final actorIndex = _engine.currentPlayerIndex;
    final rollRes = _engine.rollDice(value);

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'roll',
          'value': value,
          'player': actorIndex,
        },
      );
    }

    if (rollRes.threeSixesForfeited || rollRes.autoPassed) {
      RetroSfx.play(RetroSound.splash);
    } else {
      RetroSfx.play(RetroSound.tap);
    }

    setState(() {});

    // Auto-advance if single human move option? Keep manual tap or quick chip for clarity;
    // for bots, schedule move/next turn.
    _maybeScheduleBot();
  }

  void _movePawn(int pawnIndex) {
    if (_engine.needsRoll || !_isLocalHumanTurn) return;
    _applyMove(pawnIndex, fromNetwork: false);
  }

  void _applyMove(int pawnIndex, {required bool fromNetwork}) {
    final actorIndex = _engine.currentPlayerIndex;
    final res = _engine.movePawn(pawnIndex);
    if (!res.moved) return;

    if (!fromNetwork && widget.config.playMode.isMultiplayer) {
      widget.session.sendMessage(
        MessageType.move,
        payload: <String, dynamic>{
          'action': 'move',
          'pawn': pawnIndex,
          'player': actorIndex,
        },
      );
    }

    if (res.winner != null) {
      final isWin = widget.config.playMode == PlayMode.local2P ||
          res.winner == widget.config.localSide;
      RetroSfx.play(isWin ? RetroSound.win : RetroSound.lose);
    } else if (res.capturedCount > 0 || res.finishedNow) {
      RetroSfx.play(RetroSound.hit);
    } else {
      RetroSfx.play(RetroSound.move);
    }

    setState(() {});
    _maybeScheduleBot();
  }

  void _maybeScheduleBot() {
    _botTimer?.cancel();
    if (_engine.isGameOver) return;
    final side = _engine.currentTurn;
    if (!widget.config.isBot(side)) return;

    _botTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted || _engine.isGameOver || _engine.currentTurn != side) return;
      if (_engine.needsRoll) {
        final val = _ai.rollValue();
        _applyRoll(val, fromNetwork: false);
      } else {
        final pawn = _ai.choosePawn(
          _engine,
          hard: widget.config.difficulty == CpuDifficulty.hard,
        );
        if (pawn >= 0) {
          _applyMove(pawn, fromNetwork: false);
        }
      }
    });
  }

  void _onBoardTap(Offset localPosition, double boardSize) {
    if (_engine.needsRoll || !_isLocalHumanTurn) return;
    final legal = _engine.legalPawnIndices();
    if (legal.isEmpty) return;

    final cell = boardSize / 15.0;
    int? bestPawn;
    double bestDist = double.infinity;

    for (final pawnIdx in legal) {
      final center = _engine.pawnBoardCenter(_engine.currentPlayerIndex, pawnIdx);
      final px = (center.col + 0.5) * cell;
      final py = (center.row + 0.5) * cell;
      final dist = (Offset(px, py) - localPosition).distance;
      if (dist <= cell * 1.45 && dist < bestDist) {
        bestDist = dist;
        bestPawn = pawnIdx;
      }
    }

    if (bestPawn != null) {
      _movePawn(bestPawn);
    }
  }

  void _startNextRound() {
    _botTimer?.cancel();
    _engine.resetRound();
    _rematchSides.clear();
    setState(() {});
    _maybeScheduleBot();
  }

  void _checkMultiplayerRematchReady() {
    final needed = widget.config.playerCount;
    if (_rematchSides.length >= needed) {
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
    final winner = _engine.winner;
    if (winner == null) return null;
    final isWin = widget.config.playMode == PlayMode.local2P ||
        winner == widget.config.localSide;
    final winnerName = widget.config.nameFor(winner);
    return GameResultSummary(
      title: widget.config.playMode == PlayMode.local2P
          ? '$winnerName venceu no Ludo!'
          : (isWin ? 'Você venceu no Ludo!' : '$winnerName venceu!'),
      subtitle:
          'Todos os 4 peões de $winnerName chegaram ao centro do tabuleiro.',
      accentColor: winner.color,
      isWin: isWin,
      winnerSide: winner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final turnSide = _engine.currentTurn;
    final turnName = widget.config.nameFor(turnSide);
    final legalPawns =
        _isLocalHumanTurn ? _engine.legalPawnIndices() : const <int>[];

    final scores = List<PlayerScoreEntry>.generate(_engine.playerCount, (i) {
      final side = PlayerSide.fromIndex(i);
      return PlayerScoreEntry(
        name: widget.config.nameFor(side),
        score: _engine.finishedCount(i),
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
      statusSubtext: _engine.statusMessage,
      result: _buildResult(),
      waitingRematch: _rematchSides.contains(widget.config.localSide) &&
          _rematchSides.length < widget.config.playerCount,
      onRematch: _handleRematch,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = math.min(
            constraints.maxWidth - 20,
            constraints.maxHeight - 104,
          ).clamp(196.0, 420.0);

          final displayRoll = _engine.diceValue ?? _engine.lastRollValue ?? 6;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ArcadePanel(
                  padding: const EdgeInsets.all(6),
                  borderRadius: 18,
                  child: GestureDetector(
                    onTapUp: (d) => _onBoardTap(d.localPosition, boardSize),
                    child: SizedBox(
                      width: boardSize,
                      height: boardSize,
                      child: CustomPaint(
                        painter: _LudoBoardPainter(
                          engine: _engine,
                          legalPawns: legalPawns,
                          isDark: palette.isDark,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ArcadePanel(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  borderRadius: 16,
                  borderColor: _isLocalHumanTurn ? turnSide.color : null,
                  child: Row(
                    children: [
                      _DiceFaceWidget(
                        value: displayRoll,
                        color: turnSide.color,
                        active: !_engine.needsRoll,
                      ),
                      const SizedBox(width: 10),
                      if (_engine.needsRoll)
                        Expanded(
                          child: ArcadeButton(
                            label: _isLocalHumanTurn
                                ? 'Rolar Dado'
                                : 'Aguardando $turnName...',
                            icon: Icons.casino_rounded,
                            color: turnSide.color,
                            filled: _isLocalHumanTurn,
                            onPressed: _isLocalHumanTurn ? _rollDice : null,
                          ),
                        )
                      else if (legalPawns.isNotEmpty)
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: legalPawns.map((pIdx) {
                              return ArcadeButton(
                                label: 'Peão ${pIdx + 1}',
                                icon: Icons.navigation_rounded,
                                color: turnSide.color,
                                filled: true,
                                compact: true,
                                onPressed: () => _movePawn(pIdx),
                              );
                            }).toList(),
                          ),
                        )
                      else
                        Expanded(
                          child: Text(
                            '$turnName tirou ${_engine.diceValue}...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.label(
                              fontSize: 13,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DiceFaceWidget extends StatelessWidget {
  final int value;
  final Color color;
  final bool active;

  const _DiceFaceWidget({
    required this.value,
    required this.color,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: active ? color : palette.bgSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color,
          width: 1.6,
        ),
      ),
      child: Center(
        child: Text(
          '$value',
          style: AppTheme.heading(
            fontSize: 20,
            color: active ? Colors.white : color,
          ),
        ),
      ),
    );
  }
}

class _LudoBoardPainter extends CustomPainter {
  final LudoEngine engine;
  final List<int> legalPawns;
  final bool isDark;

  _LudoBoardPainter({
    required this.engine,
    required this.legalPawns,
    required this.isDark,
  });

  Color _cornerColor(int cornerIdx) {
    // Map board corners cleanly to player colors when fewer than 4 players too.
    for (var pIdx = 0; pIdx < engine.playerCount; pIdx++) {
      if (engine.cornerOf(pIdx) == cornerIdx) {
        return PlayerSide.fromIndex(pIdx).color;
      }
    }
    return PlayerSide.fromIndex(cornerIdx).color;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15.0;
    final bgColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final trackBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final safeBg =
        isDark ? const Color(0xFF283548) : const Color(0xFFF1F5F9);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      Paint()..color = bgColor,
    );

    // Draw 15x15 track grid outlines
    final cellBorder = Paint()
      ..color = trackBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (var r = 0; r < 15; r++) {
      for (var c = 0; c < 15; c++) {
        final inTopLeft = r < 6 && c < 6;
        final inTopRight = r < 6 && c > 8;
        final inBottomRight = r > 8 && c > 8;
        final inBottomLeft = r > 8 && c < 6;
        final inCenter = r >= 6 && r <= 8 && c >= 6 && c <= 8;
        if (inTopLeft || inTopRight || inBottomRight || inBottomLeft || inCenter) {
          continue;
        }
        canvas.drawRect(
          Rect.fromLTWH(c * cell, r * cell, cell, cell),
          cellBorder,
        );
      }
    }

    // Highlight start squares & home lanes
    for (var corner = 0; corner < 4; corner++) {
      final col = _cornerColor(corner);
      final startCoord =
          LudoEngine.mainTrackCoords[LudoEngine.startTrackByCorner[corner]];
      canvas.drawRect(
        Rect.fromLTWH(
            startCoord.col * cell, startCoord.row * cell, cell, cell),
        Paint()..color = col.withValues(alpha: 0.78),
      );
      canvas.drawRect(
        Rect.fromLTWH(
            startCoord.col * cell, startCoord.row * cell, cell, cell),
        cellBorder,
      );

      for (final hc in LudoEngine.homeColumnCoordsByCorner[corner]) {
        canvas.drawRect(
          Rect.fromLTWH(hc.col * cell, hc.row * cell, cell, cell),
          Paint()..color = col.withValues(alpha: 0.65),
        );
        canvas.drawRect(
          Rect.fromLTWH(hc.col * cell, hc.row * cell, cell, cell),
          cellBorder,
        );
      }
    }

    // Highlight non-start star safe squares
    for (final starIdx in const <int>[8, 21, 34, 47]) {
      final coord = LudoEngine.mainTrackCoords[starIdx];
      final rect = Rect.fromLTWH(coord.col * cell, coord.row * cell, cell, cell);
      canvas.drawRect(rect, Paint()..color = safeBg);
      canvas.drawRect(rect, cellBorder);
      canvas.drawCircle(
        rect.center,
        cell * 0.24,
        Paint()..color = const Color(0xFF94A3B8),
      );
    }

    // Draw 4 corner yards
    void drawYard(int corner, double x, double y) {
      final color = _cornerColor(corner);
      final rect = Rect.fromLTWH(x, y, cell * 6, cell * 6);
      canvas.drawRect(rect, Paint()..color = color);
      final inner = rect.deflate(cell * 0.9);
      canvas.drawRRect(
        RRect.fromRectAndRadius(inner, Radius.circular(cell * 0.6)),
        Paint()..color = bgColor,
      );
      for (final pad in LudoEngine.yardCentersByCorner[corner]) {
        canvas.drawCircle(
          Offset((pad.col + 0.5) * cell, (pad.row + 0.5) * cell),
          cell * 0.42,
          Paint()..color = color.withValues(alpha: 0.24),
        );
      }
    }

    drawYard(0, 0, 0);
    drawYard(1, 9 * cell, 0);
    drawYard(2, 9 * cell, 9 * cell);
    drawYard(3, 0, 9 * cell);

    // Draw 4 colored finish triangles in the 3x3 center
    final centerRect = Rect.fromLTWH(6 * cell, 6 * cell, 3 * cell, 3 * cell);
    final mid = centerRect.center;
    final triangles = <List<Offset>>[
      <Offset>[centerRect.topLeft, mid, centerRect.bottomLeft],
      <Offset>[centerRect.topLeft, centerRect.topRight, mid],
      <Offset>[centerRect.topRight, centerRect.bottomRight, mid],
      <Offset>[centerRect.bottomRight, centerRect.bottomLeft, mid],
    ];
    for (var corner = 0; corner < 4; corner++) {
      final path = Path()
        ..moveTo(triangles[corner][0].dx, triangles[corner][0].dy)
        ..lineTo(triangles[corner][1].dx, triangles[corner][1].dy)
        ..lineTo(triangles[corner][2].dx, triangles[corner][2].dy)
        ..close();
      canvas.drawPath(path, Paint()..color = _cornerColor(corner));
      canvas.drawPath(path, cellBorder);
    }

    // Group pawns occupying exact same visual cell so they offset cleanly without hiding each other
    final grouped = <String, List<({int pIdx, int pawnIdx, Offset pos})>>{};
    for (var pIdx = 0; pIdx < engine.playerCount; pIdx++) {
      for (var pawnIdx = 0; pawnIdx < LudoEngine.pawnsPerPlayer; pawnIdx++) {
        final c = engine.pawnBoardCenter(pIdx, pawnIdx);
        final key =
            '${(c.row * 10).round()}_${(c.col * 10).round()}';
        grouped.putIfAbsent(key, () => []).add((
          pIdx: pIdx,
          pawnIdx: pawnIdx,
          pos: Offset((c.col + 0.5) * cell, (c.row + 0.5) * cell),
        ));
      }
    }

    for (final list in grouped.values) {
      final multi = list.length > 1;
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        final side = PlayerSide.fromIndex(item.pIdx);
        final angle = (2 * math.pi * i) / list.length;
        final offset = multi
            ? Offset(math.cos(angle) * cell * 0.22, math.sin(angle) * cell * 0.22)
            : Offset.zero;
        final center = item.pos + offset;
        final radius = multi ? cell * 0.29 : cell * 0.36;
        final isSelectable = item.pIdx == engine.currentPlayerIndex &&
            legalPawns.contains(item.pawnIdx);

        if (isSelectable) {
          canvas.drawCircle(
            center,
            radius + cell * 0.14,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.6,
          );
          canvas.drawCircle(
            center,
            radius + cell * 0.17,
            Paint()
              ..color = side.color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }

        canvas.drawCircle(
          center + const Offset(0, 1.5),
          radius,
          Paint()..color = Colors.black.withValues(alpha: 0.22),
        );
        canvas.drawCircle(center, radius, Paint()..color = side.color);
        canvas.drawCircle(
          center,
          radius * 0.65,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.38)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LudoBoardPainter oldDelegate) => true;
}

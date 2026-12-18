import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../audio/chiptune_synth.dart';
import '../audio/retro_sfx.dart';
import '../session/session_controller.dart';
import '../theme/arcade_theme.dart';
import '../transport/protocol.dart';

class NeonText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final Color glowColor;
  final double glowRadius;
  final TextAlign? textAlign;
  final int? maxLines;

  const NeonText(
    this.text, {
    super.key,
    this.style,
    this.glowColor = ArcadeColors.primaryBlue,
    this.glowRadius = 0,
    this.textAlign,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final effectiveStyle = (style ?? AppTheme.heading(color: palette.textPrimary));
    return Text(
      text,
      style: effectiveStyle,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : null,
    );
  }
}

class ArcadePanel extends StatelessWidget {
  final Widget child;
  final Color? borderColor;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool glow;

  const ArcadePanel({
    super.key,
    required this.child,
    this.borderColor,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 16,
    this.glow = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? palette.bgSurface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? palette.border,
          width: glow ? 1.6 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: glow ? 16 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class ArcadeButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color color;
  final VoidCallback? onPressed;
  final bool filled;
  final bool compact;

  const ArcadeButton({
    super.key,
    required this.label,
    this.icon,
    this.color = ArcadeColors.primaryBlue,
    this.onPressed,
    this.filled = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final enabled = onPressed != null;
    final effectiveColor = enabled ? color : palette.textSecondary;
    final fgColor = filled
        ? Colors.white
        : effectiveColor;

    return Container(
      decoration: filled && enabled
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.24),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            )
          : null,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled
              ? () {
                  RetroSfx.play(RetroSound.tap);
                  onPressed!();
                }
              : null,
          borderRadius: BorderRadius.circular(12),
          child: Ink(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 16,
              vertical: compact ? 9 : 13,
            ),
            decoration: BoxDecoration(
              color: filled
                  ? (enabled ? color : palette.bgSubtle)
                  : (enabled
                      ? color.withValues(alpha: palette.isDark ? 0.16 : 0.08)
                      : palette.bgSubtle),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: filled
                    ? (enabled ? color : palette.border)
                    : (enabled ? color.withValues(alpha: 0.45) : palette.border),
                width: 1.3,
              ),
            ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: compact ? 16 : 19,
                  color: filled && !enabled ? palette.textSecondary : fgColor,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.label(
                    fontSize: compact ? 12 : 13,
                    color: filled && !enabled ? palette.textSecondary : fgColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const StatusBadge({
    super.key,
    required this.text,
    this.color = ArcadeColors.primaryBlue,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: palette.isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.caption(
                fontSize: 11,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PixelQrCode extends StatelessWidget {
  final String data;
  final double size;

  const PixelQrCode({
    super.key,
    required this.data,
    this.size = 152,
  });

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ArcadeColors.primaryBlue.withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _QrPainter(qrImage),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage image;

  _QrPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    final cell = size.width / count;
    final paint = Paint()..color = const Color(0xFF131B2E);

    for (var r = 0; r < count; r++) {
      for (var c = 0; c < count; c++) {
        if (image.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.35, cell + 0.35),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.image != image;
}

class GameResultSummary {
  final String title;
  final String subtitle;
  final Color accentColor;
  final bool isWin;
  final bool isDraw;
  final PlayerSide? winnerSide;
  final Map<PlayerSide, int>? scoresBySide;

  const GameResultSummary({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.isWin,
    this.isDraw = false,
    this.winnerSide,
    this.scoresBySide,
  });
}

class PlayerScoreEntry {
  final String name;
  final int score;
  final Color color;
  final bool isActiveTurn;
  final bool isLocal;
  final String? tag;

  const PlayerScoreEntry({
    required this.name,
    required this.score,
    required this.color,
    this.isActiveTurn = false,
    this.isLocal = false,
    this.tag,
  });
}

class GameScaffold extends StatefulWidget {
  final SessionController session;
  final MatchConfig config;
  final String turnLabel;
  final Color turnColor;
  final String? statusSubtext;
  final int p1Score;
  final int p2Score;
  final Color p1Color;
  final Color p2Color;
  final List<PlayerScoreEntry>? playerScores;
  final Widget child;
  final GameResultSummary? result;
  final bool waitingRematch;
  final VoidCallback onRematch;
  final List<Widget> extraActions;

  const GameScaffold({
    super.key,
    required this.session,
    required this.config,
    required this.turnLabel,
    required this.turnColor,
    this.statusSubtext,
    this.p1Score = 0,
    this.p2Score = 0,
    this.p1Color = ArcadeColors.primaryBlue,
    this.p2Color = ArcadeColors.coral,
    this.playerScores,
    required this.child,
    this.result,
    this.waitingRematch = false,
    required this.onRematch,
    this.extraActions = const <Widget>[],
  });

  @override
  State<GameScaffold> createState() => _GameScaffoldState();
}

class _GameScaffoldState extends State<GameScaffold> {
  RemoteEmoteEvent? _visibleEmote;
  Timer? _emoteTimer;
  DateTime? _lastEmoteShown;
  bool _showEmoteBar = false;
  bool _resultRecorded = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChange);
    _maybeRecordResult();
  }

  @override
  void didUpdateWidget(covariant GameScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.result == null) {
      _resultRecorded = false;
    } else if (oldWidget.result == null || !_resultRecorded) {
      _maybeRecordResult();
    }
  }

  void _maybeRecordResult() {
    final result = widget.result;
    if (result == null || _resultRecorded) return;
    _resultRecorded = true;
    Future<void>.microtask(() {
      widget.session.recordCompletedMatch(
        config: widget.config,
        winnerSide: result.winnerSide,
        isDraw: result.isDraw,
        scoresBySide: result.scoresBySide,
      );
    });
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChange);
    _emoteTimer?.cancel();
    super.dispose();
  }

  void _onSessionChange() {
    if (!mounted) return;
    final incoming = widget.session.lastEmote;
    if (incoming != null && incoming.timestamp != _lastEmoteShown) {
      _lastEmoteShown = incoming.timestamp;
      setState(() => _visibleEmote = incoming);
      _emoteTimer?.cancel();
      _emoteTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _visibleEmote = null);
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _confirmExit() async {
    final palette = AppTheme.paletteOf(context);
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Sair da partida?',
          style: AppTheme.title(fontSize: 17, color: palette.textPrimary),
        ),
        content: Text(
          widget.config.playMode.isMultiplayer
              ? 'Você voltará para a sala de conexão.'
              : 'Deseja encerrar a partida atual e voltar para os jogos?',
          style: AppTheme.body(fontSize: 13, color: palette.textSecondary),
        ),
        actions: [
          ArcadeButton(
            label: 'Continuar jogando',
            compact: true,
            color: ArcadeColors.primaryBlue,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          ArcadeButton(
            label: 'Sair',
            color: ArcadeColors.coral,
            filled: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (shouldLeave == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final session = widget.session;
    final config = widget.config;
    final ping = session.pingMs;

    final modeText = config.playMode.isMultiplayer
        ? '${session.activeTransportKind?.label ?? "Conectado"} • ${config.localSide.shortLabel}${config.playerCount > 2 ? ' (${config.playerCount}P)' : ''}'
        : (config.playMode == PlayMode.vsCpu
            ? (config.playerCount > 2
                ? 'Você + ${config.playerCount - 1} Robôs (${config.difficulty.label})'
                : 'Contra o Robô (${config.difficulty.label})')
            : '${config.playerCount} no mesmo celular');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  // Modern Top Header & Scoreboard
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: palette.bgSurface,
                      border: Border(
                        bottom: BorderSide(color: palette.border, width: 1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: palette.shadow,
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              onTap: _confirmExit,
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: palette.bgSubtle,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.arrow_back_rounded,
                                  size: 20,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    config.gameId.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.title(
                                      fontSize: 16,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    modeText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.caption(
                                      fontSize: 11,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (config.playMode.isMultiplayer) ...[
                              StatusBadge(
                                text: ping != null ? '${ping}ms' : 'Online',
                                color: ping != null && ping > 140
                                    ? ArcadeColors.amber
                                    : ArcadeColors.emerald,
                                icon: Icons.wifi_tethering,
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Enviar reação',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 34, minHeight: 34),
                                icon: Icon(
                                  Icons.sentiment_satisfied_alt_rounded,
                                  size: 20,
                                  color: _showEmoteBar
                                      ? ArcadeColors.amber
                                      : palette.textSecondary,
                                ),
                                onPressed: () =>
                                    setState(() => _showEmoteBar = !_showEmoteBar),
                              ),
                            ],
                            ...widget.extraActions,
                            IconButton(
                              tooltip: 'Som',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 34, minHeight: 34),
                              icon: Icon(
                                session.sfxEnabled
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                size: 20,
                                color: session.sfxEnabled
                                    ? ArcadeColors.primaryBlue
                                    : palette.textSecondary,
                              ),
                              onPressed: session.toggleSfx,
                            ),
                            IconButton(
                              tooltip: session.darkMode
                                  ? 'Modo claro'
                                  : 'Modo escuro',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 34, minHeight: 34),
                              icon: Icon(
                                session.darkMode
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                                size: 20,
                                color: session.darkMode
                                    ? ArcadeColors.amber
                                    : palette.textSecondary,
                              ),
                              onPressed: session.toggleDarkMode,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Scoreboard & Turn Strip
                        if (widget.playerScores != null &&
                            widget.playerScores!.length > 2) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: widget.turnColor.withValues(
                                  alpha: palette.isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color:
                                    widget.turnColor.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              widget.turnLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.caption(
                                fontSize: 11,
                                color: widget.turnColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: _CompactMultiPlayerChip(
                                  entry: widget.playerScores![0],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _CompactMultiPlayerChip(
                                  entry: widget.playerScores![1],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: _CompactMultiPlayerChip(
                                  entry: widget.playerScores![2],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: widget.playerScores!.length > 3
                                    ? _CompactMultiPlayerChip(
                                        entry: widget.playerScores![3],
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: _PlayerScoreChip(
                                  name: widget.playerScores != null &&
                                          widget.playerScores!.isNotEmpty
                                      ? widget.playerScores![0].name
                                      : config.hostName,
                                  score: widget.playerScores != null &&
                                          widget.playerScores!.isNotEmpty
                                      ? widget.playerScores![0].score
                                      : widget.p1Score,
                                  color: widget.playerScores != null &&
                                          widget.playerScores!.isNotEmpty
                                      ? widget.playerScores![0].color
                                      : widget.p1Color,
                                  isLocal: config.localSide == PlayerSide.p1 &&
                                      config.playMode.isMultiplayer,
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: widget.turnColor.withValues(
                                        alpha: palette.isDark ? 0.22 : 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: widget.turnColor
                                          .withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    widget.turnLabel,
                                    style: AppTheme.caption(
                                      fontSize: 11,
                                      color: widget.turnColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _PlayerScoreChip(
                                  name: widget.playerScores != null &&
                                          widget.playerScores!.length > 1
                                      ? widget.playerScores![1].name
                                      : config.guestName,
                                  score: widget.playerScores != null &&
                                          widget.playerScores!.length > 1
                                      ? widget.playerScores![1].score
                                      : widget.p2Score,
                                  color: widget.playerScores != null &&
                                          widget.playerScores!.length > 1
                                      ? widget.playerScores![1].color
                                      : widget.p2Color,
                                  alignRight: true,
                                  isLocal: config.localSide == PlayerSide.p2 &&
                                      config.playMode.isMultiplayer,
                                ),
                              ),
                            ],
                          ),
                        if (widget.statusSubtext != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            widget.statusSubtext!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AppTheme.caption(
                              fontSize: 12,
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (_showEmoteBar && config.playMode.isMultiplayer) ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: SessionController.quickEmotes.map((e) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ArcadeButton(
                                    label: e,
                                    compact: true,
                                    color: ArcadeColors.amber,
                                    onPressed: () {
                                      session.sendEmote(e);
                                      setState(() => _showEmoteBar = false);
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Game Body
                  Expanded(child: widget.child),
                ],
              ),

              // Floating Remote Reaction Toast
              if (_visibleEmote != null)
                Positioned(
                  top: 108,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: ArcadePanel(
                      borderColor: ArcadeColors.amber,
                      glow: true,
                      borderRadius: 999,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: Text(
                        '${_visibleEmote!.sender}: ${_visibleEmote!.emote}',
                        style: AppTheme.label(
                          fontSize: 13,
                          color: ArcadeColors.amber,
                        ),
                      ),
                    ),
                  ),
                ),

              // Connection lost modal
              if (config.playMode.isMultiplayer && !session.isConnected)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.55),
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ArcadePanel(
                        borderRadius: 20,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: ArcadeColors.coral.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.link_off_rounded,
                                color: ArcadeColors.coral,
                                size: 36,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Conexão perdida',
                              style: AppTheme.heading(
                                fontSize: 18,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'O outro aparelho saiu da partida.',
                              textAlign: TextAlign.center,
                              style: AppTheme.body(
                                fontSize: 13,
                                color: palette.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 18),
                            ArcadeButton(
                              label: 'Voltar ao início',
                              icon: Icons.home_rounded,
                              filled: true,
                              color: ArcadeColors.primaryBlue,
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Victory / Defeat / Draw Overlay
              if (widget.result != null)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.48),
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ArcadePanel(
                        borderRadius: 22,
                        borderColor: widget.result!.accentColor,
                        glow: true,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: widget.result!.accentColor
                                    .withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                widget.result!.isDraw
                                    ? Icons.handshake_rounded
                                    : (widget.result!.isWin
                                        ? Icons.emoji_events_rounded
                                        : Icons.sports_esports_rounded),
                                size: 42,
                                color: widget.result!.accentColor,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              widget.result!.title,
                              textAlign: TextAlign.center,
                              style: AppTheme.heading(
                                fontSize: 20,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              widget.result!.subtitle,
                              textAlign: TextAlign.center,
                              style: AppTheme.body(
                                fontSize: 13,
                                color: palette.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const StatusBadge(
                              text: 'Salvo no Ranking',
                              color: ArcadeColors.emerald,
                              icon: Icons.emoji_events_rounded,
                            ),
                            const SizedBox(height: 20),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                ArcadeButton(
                                  label: widget.waitingRematch
                                      ? 'Aguardando amigo...'
                                      : 'Jogar de novo',
                                  icon: Icons.replay_rounded,
                                  color: ArcadeColors.emerald,
                                  filled: !widget.waitingRematch,
                                  onPressed: widget.waitingRematch
                                      ? null
                                      : widget.onRematch,
                                ),
                                ArcadeButton(
                                  label: 'Voltar',
                                  icon: Icons.arrow_back_rounded,
                                  color: palette.textSecondary,
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerScoreChip extends StatelessWidget {
  final String name;
  final int score;
  final Color color;
  final bool alignRight;
  final bool isLocal;

  const _PlayerScoreChip({
    required this.name,
    required this.score,
    required this.color,
    this.alignRight = false,
    this.isLocal = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isLocal ? color : palette.border,
          width: isLocal ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment:
            alignRight ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!alignRight) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.label(fontSize: 12, color: palette.textPrimary),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$score',
              style: AppTheme.title(fontSize: 15, color: color),
            ),
          ] else ...[
            Text(
              '$score',
              style: AppTheme.title(fontSize: 15, color: color),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                name,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.label(fontSize: 12, color: palette.textPrimary),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactMultiPlayerChip extends StatelessWidget {
  final PlayerScoreEntry entry;

  const _CompactMultiPlayerChip({required this.entry});

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final label = entry.isLocal
        ? '${entry.name} (Vc)'
        : (entry.tag != null ? '${entry.name} • ${entry.tag}' : entry.name);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: entry.isActiveTurn
            ? entry.color.withValues(alpha: palette.isDark ? 0.22 : 0.10)
            : palette.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: entry.isActiveTurn ? entry.color : palette.border,
          width: entry.isActiveTurn ? 1.8 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: entry.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.label(
                fontSize: 11.5,
                color: palette.textPrimary,
                fontWeight:
                    entry.isActiveTurn ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${entry.score}',
            style: AppTheme.title(fontSize: 14, color: entry.color),
          ),
        ],
      ),
    );
  }
}

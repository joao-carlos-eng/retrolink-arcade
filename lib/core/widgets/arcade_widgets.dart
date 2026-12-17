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
    this.glowColor = ArcadeColors.cyan,
    this.glowRadius = 10,
    this.textAlign,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (style ?? ArcadeTheme.pixelTitle()).copyWith(
      shadows: [
        Shadow(color: glowColor.withValues(alpha: 0.75), blurRadius: glowRadius),
      ],
    );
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
  final Color borderColor;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool glow;

  const ArcadePanel({
    super.key,
    required this.child,
    this.borderColor = ArcadeColors.borderSubtle,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 8,
    this.glow = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? ArcadeColors.bgPanel,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1.6),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: borderColor.withValues(alpha: 0.22),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ]
            : null,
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
    this.color = ArcadeColors.cyan,
    this.onPressed,
    this.filled = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final effectiveColor = enabled ? color : ArcadeColors.textMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled
            ? () {
                RetroSfx.play(RetroSound.tap);
                onPressed!();
              }
            : null,
        borderRadius: BorderRadius.circular(6),
        child: Ink(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 8 : 12,
          ),
          decoration: BoxDecoration(
            color: filled
                ? (enabled ? color : ArcadeColors.bgCard)
                : effectiveColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: effectiveColor, width: 1.6),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.2),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: compact ? 15 : 18,
                  color: filled && enabled ? ArcadeColors.bgVoid : effectiveColor,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArcadeTheme.pixelLabel(
                    fontSize: compact ? 11 : 12,
                    color: filled && enabled ? ArcadeColors.bgVoid : effectiveColor,
                    fontWeight: FontWeight.w700,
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

class StatusBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const StatusBadge({
    super.key,
    required this.text,
    this.color = ArcadeColors.cyan,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.8), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ArcadeTheme.pixelLabel(fontSize: 10, color: color),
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
    this.size = 148,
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
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F9FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ArcadeColors.cyan, width: 2),
        boxShadow: [
          BoxShadow(
            color: ArcadeColors.cyan.withValues(alpha: 0.25),
            blurRadius: 12,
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
    final paint = Paint()..color = const Color(0xFF070812);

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

  const GameResultSummary({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.isWin,
    this.isDraw = false,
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
    required this.p1Score,
    required this.p2Score,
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

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChange);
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
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'SAIR DA PARTIDA?',
          style: ArcadeTheme.pixelTitle(fontSize: 13, color: ArcadeColors.amber),
        ),
        content: Text(
          widget.config.playMode.isMultiplayer
              ? 'Você voltará para o saguão ou menu principal.'
              : 'Deseja encerrar a partida atual e voltar ao menu?',
          style: ArcadeTheme.pixelLabel(fontSize: 12),
        ),
        actions: [
          ArcadeButton(
            label: 'FICAR',
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          ArcadeButton(
            label: 'SAIR',
            color: ArcadeColors.magenta,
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
    final session = widget.session;
    final config = widget.config;
    final ping = session.pingMs;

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
                  // Top Arcade HUD
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: const BoxDecoration(
                      color: ArcadeColors.bgPanel,
                      border: Border(
                        bottom: BorderSide(color: ArcadeColors.borderSubtle, width: 1.5),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              onTap: _confirmExit,
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  border: Border.all(color: ArcadeColors.borderSubtle),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(Icons.arrow_back, size: 18, color: ArcadeColors.cyan),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    config.gameId.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ArcadeTheme.pixelTitle(
                                      fontSize: 11,
                                      color: config.gameId.accentColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    config.playMode.isMultiplayer
                                        ? '${session.activeTransportKind?.shortTag ?? "P2P"} • ${config.localSide.shortLabel}'
                                        : (config.playMode == PlayMode.vsCpu
                                            ? 'VS CPU (${config.difficulty.label})'
                                            : '2P MESMO APARELHO'),
                                    style: ArcadeTheme.pixelLabel(
                                      fontSize: 9,
                                      color: ArcadeColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (config.playMode.isMultiplayer) ...[
                              StatusBadge(
                                text: ping != null ? '${ping}ms' : 'LINK',
                                color: ping != null && ping > 140
                                    ? ArcadeColors.amber
                                    : ArcadeColors.green,
                                icon: Icons.wifi_tethering,
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Emotes rápidos',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                icon: Icon(
                                  Icons.chat_bubble_outline,
                                  size: 18,
                                  color: _showEmoteBar ? ArcadeColors.amber : ArcadeColors.textMuted,
                                ),
                                onPressed: () => setState(() => _showEmoteBar = !_showEmoteBar),
                              ),
                            ],
                            ...widget.extraActions,
                            IconButton(
                              tooltip: 'Som 8-bit',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              icon: Icon(
                                session.sfxEnabled ? Icons.volume_up : Icons.volume_off,
                                size: 18,
                                color: session.sfxEnabled ? ArcadeColors.cyan : ArcadeColors.textMuted,
                              ),
                              onPressed: session.toggleSfx,
                            ),
                            IconButton(
                              tooltip: 'Filtro CRT',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              icon: Icon(
                                Icons.tv,
                                size: 18,
                                color: session.crtEnabled ? ArcadeColors.magenta : ArcadeColors.textMuted,
                              ),
                              onPressed: session.toggleCrt,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Scoreboard & Turn Bar
                        Row(
                          children: [
                            Expanded(
                              child: _PlayerScoreChip(
                                sideLabel: 'P1',
                                name: config.hostName,
                                score: widget.p1Score,
                                color: ArcadeColors.cyan,
                                isLocal: config.localSide == PlayerSide.p1 && config.playMode.isMultiplayer,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: widget.turnColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: widget.turnColor, width: 1.2),
                                ),
                                child: Text(
                                  widget.turnLabel,
                                  style: ArcadeTheme.pixelLabel(
                                    fontSize: 10,
                                    color: widget.turnColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: _PlayerScoreChip(
                                sideLabel: 'P2',
                                name: config.guestName,
                                score: widget.p2Score,
                                color: ArcadeColors.magenta,
                                alignRight: true,
                                isLocal: config.localSide == PlayerSide.p2 && config.playMode.isMultiplayer,
                              ),
                            ),
                          ],
                        ),
                        if (widget.statusSubtext != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.statusSubtext!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ArcadeTheme.pixelLabel(
                              fontSize: 10,
                              color: ArcadeColors.amber,
                            ),
                          ),
                        ],
                        if (_showEmoteBar && config.playMode.isMultiplayer) ...[
                          const SizedBox(height: 6),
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

              // Floating Remote Emote Toast
              if (_visibleEmote != null)
                Positioned(
                  top: 96,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: ArcadePanel(
                      borderColor: ArcadeColors.amber,
                      backgroundColor: ArcadeColors.bgCard,
                      glow: true,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Text(
                        '${_visibleEmote!.sender}: ${_visibleEmote!.emote}',
                        style: ArcadeTheme.pixelLabel(
                          fontSize: 12,
                          color: ArcadeColors.amber,
                        ),
                      ),
                    ),
                  ),
                ),

              // Connection lost banner
              if (config.playMode.isMultiplayer && !session.isConnected)
                Positioned.fill(
                  child: Container(
                    color: ArcadeColors.bgVoid.withValues(alpha: 0.88),
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ArcadePanel(
                        borderColor: ArcadeColors.red,
                        glow: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.link_off, color: ArcadeColors.red, size: 42),
                            const SizedBox(height: 12),
                            NeonText(
                              'CONEXÃO PERDIDA',
                              glowColor: ArcadeColors.red,
                              style: ArcadeTheme.pixelTitle(fontSize: 14, color: ArcadeColors.red),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'O outro aparelho foi desconectado da partida.',
                              textAlign: TextAlign.center,
                              style: ArcadeTheme.pixelLabel(fontSize: 12),
                            ),
                            const SizedBox(height: 16),
                            ArcadeButton(
                              label: 'VOLTAR AO MENU',
                              icon: Icons.home,
                              color: ArcadeColors.cyan,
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
                    color: ArcadeColors.bgVoid.withValues(alpha: 0.84),
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: ArcadePanel(
                        borderColor: widget.result!.accentColor,
                        backgroundColor: ArcadeColors.bgPanel,
                        glow: true,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.result!.isDraw
                                  ? Icons.handshake
                                  : (widget.result!.isWin
                                      ? Icons.emoji_events
                                      : Icons.videogame_asset_off),
                              size: 48,
                              color: widget.result!.accentColor,
                            ),
                            const SizedBox(height: 14),
                            NeonText(
                              widget.result!.title,
                              glowColor: widget.result!.accentColor,
                              textAlign: TextAlign.center,
                              style: ArcadeTheme.pixelTitle(
                                fontSize: 16,
                                color: widget.result!.accentColor,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              widget.result!.subtitle,
                              textAlign: TextAlign.center,
                              style: ArcadeTheme.pixelLabel(fontSize: 12),
                            ),
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                ArcadeButton(
                                  label: widget.waitingRematch
                                      ? 'AGUARDANDO P2...'
                                      : 'REVANCHE',
                                  icon: Icons.replay,
                                  color: ArcadeColors.green,
                                  filled: !widget.waitingRematch,
                                  onPressed: widget.waitingRematch ? null : widget.onRematch,
                                ),
                                ArcadeButton(
                                  label: 'SAIR',
                                  icon: Icons.exit_to_app,
                                  color: ArcadeColors.magenta,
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
  final String sideLabel;
  final String name;
  final int score;
  final Color color;
  final bool alignRight;
  final bool isLocal;

  const _PlayerScoreChip({
    required this.sideLabel,
    required this.name,
    required this.score,
    required this.color,
    this.alignRight = false,
    this.isLocal = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ArcadeColors.bgCard,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isLocal ? color : color.withValues(alpha: 0.45),
          width: isLocal ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment:
            alignRight ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!alignRight) ...[
            Text(
              '$sideLabel ',
              style: ArcadeTheme.pixelLabel(fontSize: 10, color: color),
            ),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ArcadeTheme.pixelLabel(fontSize: 10),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '$score',
              style: ArcadeTheme.pixelTitle(fontSize: 11, color: color),
            ),
          ] else ...[
            Text(
              '$score',
              style: ArcadeTheme.pixelTitle(fontSize: 11, color: color),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                name,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ArcadeTheme.pixelLabel(fontSize: 10),
              ),
            ),
            Text(
              ' $sideLabel',
              style: ArcadeTheme.pixelLabel(fontSize: 10, color: color),
            ),
          ],
        ],
      ),
    );
  }
}

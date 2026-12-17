import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/game_transport.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import '../home/home_screen.dart';

enum LobbyTab {
  lan,
  bluetooth,
  simulator,
}

class LobbyScreen extends StatefulWidget {
  final SessionController session;
  final LobbyTab initialTab;

  const LobbyScreen({
    super.key,
    required this.session,
    this.initialTab = LobbyTab.lan,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen>
    with SingleTickerProviderStateMixin {
  late LobbyTab _tab;
  bool _isHostSubTab = true;
  bool _logsExpanded = false;
  bool _busy = false;
  String? _errorBanner;
  RemoteEmoteEvent? _visibleEmote;
  DateTime? _lastEmoteShown;

  final TextEditingController _manualAddressCtrl = TextEditingController();
  late final AnimationController _radarAnim;
  StreamSubscription<MatchConfig>? _matchSub;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _radarAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    widget.session.addListener(_onSessionChanged);
    widget.session.refreshEnvironmentStatus();
    _matchSub = widget.session.matchStartStream.listen((config) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => buildGameScreen(widget.session, config),
        ),
      );
    });
  }

  @override
  void dispose() {
    _radarAnim.dispose();
    _manualAddressCtrl.dispose();
    _matchSub?.cancel();
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    final emote = widget.session.lastEmote;
    if (emote != null && emote.timestamp != _lastEmoteShown) {
      _lastEmoteShown = emote.timestamp;
      _visibleEmote = emote;
    }
    setState(() {});
  }

  Future<void> _runGuarded(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _errorBanner = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _errorBanner = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copiado: $value')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SALA MULTIPLAYER P2P'),
        actions: [
          if (session.isConnected)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: StatusBadge(
                  text: session.pingMs != null
                      ? 'PING ${session.pingMs}ms'
                      : 'CONECTADO',
                  color: ArcadeColors.green,
                  icon: Icons.wifi_tethering,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!session.isConnected) ...[
                    // Mode Tabs
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ArcadeButton(
                          label: 'WI-FI / HOTSPOT',
                          icon: Icons.wifi_tethering,
                          color: ArcadeColors.magenta,
                          filled: _tab == LobbyTab.lan,
                          compact: true,
                          onPressed: () => setState(() {
                            _tab = LobbyTab.lan;
                            _errorBanner = null;
                          }),
                        ),
                        ArcadeButton(
                          label: 'BLUETOOTH',
                          icon: Icons.bluetooth,
                          color: ArcadeColors.cyan,
                          filled: _tab == LobbyTab.bluetooth,
                          compact: true,
                          onPressed: () => setState(() {
                            _tab = LobbyTab.bluetooth;
                            _errorBanner = null;
                          }),
                        ),
                        ArcadeButton(
                          label: 'SIMULADOR P2P',
                          icon: Icons.hub,
                          color: ArcadeColors.amber,
                          filled: _tab == LobbyTab.simulator,
                          compact: true,
                          onPressed: () => setState(() {
                            _tab = LobbyTab.simulator;
                            _errorBanner = null;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_errorBanner != null) ...[
                    ArcadePanel(
                      borderColor: ArcadeColors.red,
                      backgroundColor: ArcadeColors.red.withValues(alpha: 0.12),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline,
                              color: ArcadeColors.red),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorBanner!,
                              style: ArcadeTheme.pixelLabel(
                                  fontSize: 11, color: ArcadeColors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (session.isConnected)
                    _buildConnectedReadyRoom(session)
                  else if (_tab == LobbyTab.lan)
                    _buildLanLobby(session)
                  else if (_tab == LobbyTab.bluetooth)
                    _buildBluetoothLobby(session)
                  else
                    _buildSimulatorLobby(session),

                  const SizedBox(height: 14),

                  // Collapsible Connection Log Terminal
                  ArcadePanel(
                    borderColor: ArcadeColors.borderSubtle,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () =>
                              setState(() => _logsExpanded = !_logsExpanded),
                          child: Row(
                            children: [
                              const Icon(Icons.terminal,
                                  size: 16, color: ArcadeColors.green),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'LOG DE CONEXÃO (${session.logs.length})',
                                  style: ArcadeTheme.pixelLabel(
                                      fontSize: 11, color: ArcadeColors.green),
                                ),
                              ),
                              Icon(
                                _logsExpanded
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                                color: ArcadeColors.textMuted,
                              ),
                            ],
                          ),
                        ),
                        if (_logsExpanded) ...[
                          const Divider(color: ArcadeColors.borderSubtle),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 160),
                            child: session.logs.isEmpty
                                ? Text(
                                    'Nenhum evento registrado ainda.',
                                    style: ArcadeTheme.terminalMono(
                                        color: ArcadeColors.textMuted),
                                  )
                                : ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: session.logs.length,
                                    itemBuilder: (_, i) {
                                      final item = session
                                          .logs[session.logs.length - 1 - i];
                                      return Text(
                                        item,
                                        style: ArcadeTheme.terminalMono(
                                          fontSize: 16,
                                          color: ArcadeColors.green,
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHostClientSwitch() {
    return Row(
      children: [
        Expanded(
          child: ArcadeButton(
            label: 'CRIAR SALA',
            icon: Icons.radar,
            color: ArcadeColors.cyan,
            filled: _isHostSubTab,
            compact: true,
            onPressed: () => setState(() => _isHostSubTab = true),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ArcadeButton(
            label: 'ENTRAR EM SALA',
            icon: Icons.search,
            color: ArcadeColors.magenta,
            filled: !_isHostSubTab,
            compact: true,
            onPressed: () => setState(() => _isHostSubTab = false),
          ),
        ),
      ],
    );
  }

  Widget _buildLanLobby(SessionController session) {
    final isHosting =
        session.connectionState == TransportConnectionState.hosting &&
            session.activeTransportKind == TransportKind.lan;
    final isDiscovering =
        session.connectionState == TransportConnectionState.discovering &&
            session.activeTransportKind == TransportKind.lan;
    final ip = session.activeHostIp;
    final code = session.roomCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHostClientSwitch(),
        const SizedBox(height: 12),
        if (_isHostSubTab) ...[
          ArcadePanel(
            borderColor: ArcadeColors.magenta.withValues(alpha: 0.7),
            glow: isHosting,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.router, color: ArcadeColors.magenta),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ROTEAMENTO / WI-FI / HOTSPOT',
                        style: ArcadeTheme.pixelTitle(
                            fontSize: 11, color: ArcadeColors.magenta),
                      ),
                    ),
                    if (isHosting)
                      const StatusBadge(
                          text: 'SALA ABERTA', color: ArcadeColors.green),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Ative o Roteador Wi-Fi (Hotspot) em um celular e conecte o outro nele, ou conecte ambos na mesma rede Wi-Fi.',
                  style: ArcadeTheme.pixelLabel(
                      fontSize: 11, color: ArcadeColors.textMuted),
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 8),
                  const StatusBadge(
                    text: 'NAVEGADOR: USE O APK ANDROID OU SIMULADOR P2P',
                    color: ArcadeColors.amber,
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArcadeButton(
                      label: isHosting
                          ? 'REINICIAR SALA'
                          : 'ABRIR SALA WI-FI / HOTSPOT',
                      icon: Icons.wifi_tethering,
                      color: ArcadeColors.magenta,
                      filled: !isHosting,
                      onPressed: _busy
                          ? null
                          : () => _runGuarded(() => session.startLanHost()),
                    ),
                    if (isHosting)
                      ArcadeButton(
                        label: 'FECHAR SALA',
                        icon: Icons.stop_circle_outlined,
                        color: ArcadeColors.red,
                        onPressed: () => session.closeTransport(),
                      ),
                  ],
                ),
                if (isHosting) ...[
                  const SizedBox(height: 14),
                  const Divider(color: ArcadeColors.borderSubtle),
                  const SizedBox(height: 10),
                  Center(
                    child: Column(
                      children: [
                        if (ip != null) ...[
                          PixelQrCode(
                            data:
                                'retrolink://$ip:${session.activeHostPort}',
                            size: 144,
                          ),
                          const SizedBox(height: 10),
                          SelectableText(
                            'IP: $ip:${session.activeHostPort}',
                            style: ArcadeTheme.pixelTitle(
                                fontSize: 12, color: ArcadeColors.cyan),
                          ),
                          const SizedBox(height: 6),
                          if (code != null)
                            Wrap(
                              spacing: 8,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusBadge(
                                  text: 'CÓDIGO: $code',
                                  color: ArcadeColors.amber,
                                ),
                                ArcadeButton(
                                  label: 'COPIAR CÓDIGO',
                                  icon: Icons.copy,
                                  compact: true,
                                  color: ArcadeColors.amber,
                                  onPressed: () => _copyText(code, 'Código'),
                                ),
                              ],
                            ),
                        ] else ...[
                          Text(
                            'Nenhum IP Wi-Fi/Hotspot detectado. Verifique se o Wi-Fi ou Roteador está ativo.',
                            textAlign: TextAlign.center,
                            style: ArcadeTheme.pixelLabel(
                                fontSize: 11, color: ArcadeColors.amber),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _RadarPulseBar(
                          animation: _radarAnim,
                          label: 'AGUARDANDO JOGADOR 2 CONECTAR...',
                          color: ArcadeColors.green,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ] else ...[
          ArcadePanel(
            borderColor: ArcadeColors.cyan.withValues(alpha: 0.7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'CONEXÃO DIRETA POR IP OU CÓDIGO',
                  style: ArcadeTheme.pixelTitle(
                      fontSize: 11, color: ArcadeColors.cyan),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualAddressCtrl,
                        style: ArcadeTheme.pixelLabel(fontSize: 12),
                        decoration: const InputDecoration(
                          hintText: '192.168.43.1 ou RL-C0A8-2B01',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ArcadeButton(
                      label: 'ENTRAR',
                      icon: Icons.login,
                      color: ArcadeColors.cyan,
                      filled: true,
                      onPressed: _busy
                          ? null
                          : () => _runGuarded(() => session
                              .connectLanByInput(_manualAddressCtrl.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(color: ArcadeColors.borderSubtle),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'SALAS DETECTADAS NA REDE',
                      style: ArcadeTheme.pixelLabel(
                          fontSize: 11, color: ArcadeColors.textMuted),
                    ),
                    ArcadeButton(
                      label: isDiscovering ? 'BUSCANDO...' : 'BUSCAR SALAS',
                      icon: Icons.radar,
                      color: ArcadeColors.magenta,
                      compact: true,
                      onPressed: _busy
                          ? null
                          : () =>
                              _runGuarded(() => session.startLanDiscovery()),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (isDiscovering)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _RadarPulseBar(
                      animation: _radarAnim,
                      label: 'ESCANEANDO PORTA UDP 45454...',
                      color: ArcadeColors.magenta,
                    ),
                  ),
                _PeerList(
                  peers: session.discoveredPeers,
                  emptyText:
                      'Nenhuma sala encontrada automaticamente. Você pode digitar o IP ou Código acima.',
                  onConnect: (peer) =>
                      _runGuarded(() => session.connectPeer(peer)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBluetoothLobby(SessionController session) {
    final isHosting =
        session.connectionState == TransportConnectionState.hosting &&
            session.activeTransportKind == TransportKind.bluetooth;
    final isDiscovering =
        session.connectionState == TransportConnectionState.discovering &&
            session.activeTransportKind == TransportKind.bluetooth;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHostClientSwitch(),
        const SizedBox(height: 12),
        ArcadePanel(
          borderColor: ArcadeColors.cyan.withValues(alpha: 0.75),
          glow: isHosting || isDiscovering,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.bluetooth, color: ArcadeColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'CONEXÃO DIRETA BLUETOOTH',
                      style: ArcadeTheme.pixelTitle(
                          fontSize: 11, color: ArcadeColors.cyan),
                    ),
                  ),
                  StatusBadge(
                    text: session.bluetoothAvailable
                        ? (session.bluetoothEnabled ? 'ATIVO' : 'DESLIGADO')
                        : 'INDISPONÍVEL',
                    color: session.bluetoothAvailable
                        ? (session.bluetoothEnabled
                            ? ArcadeColors.green
                            : ArcadeColors.amber)
                        : ArcadeColors.red,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                session.bluetoothAvailable
                    ? 'Jogue sem internet e sem roteador! Um aparelho cria a sala e fica visível; o outro procura e conecta.'
                    : 'Adaptador Bluetooth nativo indisponível neste dispositivo/navegador. No Android físico, instale o APK ou use o Simulador P2P.',
                style: ArcadeTheme.pixelLabel(
                    fontSize: 11, color: ArcadeColors.textMuted),
              ),
              const SizedBox(height: 12),
              if (_isHostSubTab) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArcadeButton(
                      label: isHosting
                          ? 'SALA BLUETOOTH ATIVA'
                          : 'ABRIR SALA BLUETOOTH',
                      icon: Icons.bluetooth_connected,
                      color: ArcadeColors.cyan,
                      filled: !isHosting,
                      onPressed: _busy
                          ? null
                          : () =>
                              _runGuarded(() => session.startBluetoothHost()),
                    ),
                    if (isHosting)
                      ArcadeButton(
                        label: 'CANCELAR',
                        icon: Icons.close,
                        color: ArcadeColors.red,
                        onPressed: () => session.closeTransport(),
                      ),
                  ],
                ),
                if (isHosting) ...[
                  const SizedBox(height: 12),
                  _RadarPulseBar(
                    animation: _radarAnim,
                    label: 'APARELHO VISÍVEL — AGUARDANDO PAREAMENTO...',
                    color: ArcadeColors.cyan,
                  ),
                ],
              ] else ...[
                ArcadeButton(
                  label: isDiscovering
                      ? 'PROCURANDO APARELHOS...'
                      : 'PROCURAR APARELHOS BLUETOOTH',
                  icon: Icons.bluetooth_searching,
                  color: ArcadeColors.cyan,
                  filled: !isDiscovering,
                  onPressed: _busy
                      ? null
                      : () => _runGuarded(
                          () => session.startBluetoothDiscovery()),
                ),
                const SizedBox(height: 12),
                if (isDiscovering)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _RadarPulseBar(
                      animation: _radarAnim,
                      label: 'ESCANEANDO BLUETOOTH PRÓXIMO...',
                      color: ArcadeColors.cyan,
                    ),
                  ),
                _PeerList(
                  peers: session.discoveredPeers,
                  emptyText:
                      'Toque em PROCURAR APARELHOS para listar dispositivos pareados e próximos.',
                  onConnect: (peer) =>
                      _runGuarded(() => session.connectPeer(peer)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSimulatorLobby(SessionController session) {
    return ArcadePanel(
      borderColor: ArcadeColors.amber.withValues(alpha: 0.75),
      glow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.hub, color: ArcadeColors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'SIMULADOR DE PROTOCOLO P2P',
                  style: ArcadeTheme.pixelTitle(
                      fontSize: 11, color: ArcadeColors.amber),
                ),
              ),
              const StatusBadge(text: 'LOOPBACK', color: ArcadeColors.amber),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Cria um par real de transporte P2P em memória com handshake, medição de ping, seleção de cartucho, emotes e pronto sincronizado em um único aparelho.',
            style: ArcadeTheme.pixelLabel(
                fontSize: 11, color: ArcadeColors.textMuted),
          ),
          const SizedBox(height: 14),
          ArcadeButton(
            label: 'CONECTAR PAR SIMULADO',
            icon: Icons.bolt,
            color: ArcadeColors.amber,
            filled: true,
            onPressed: _busy
                ? null
                : () => _runGuarded(() => session.startSimulatedSession()),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedReadyRoom(SessionController session) {
    final isHost = session.localSide == PlayerSide.p1;
    final p1Name =
        isHost ? session.playerName : (session.remotePlayerName ?? 'Host P1');
    final p2Name =
        isHost ? (session.remotePlayerName ?? 'Jogador 2') : session.playerName;
    final p1Ready = isHost ? session.localReady : session.remoteReady;
    final p2Ready = isHost ? session.remoteReady : session.localReady;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadePanel(
          borderColor: ArcadeColors.green,
          glow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  StatusBadge(
                    text:
                        'SALA CONECTADA (${session.activeTransportKind?.shortTag ?? "P2P"})',
                    color: ArcadeColors.green,
                    icon: Icons.link,
                  ),
                  if (session.pingMs != null)
                    StatusBadge(
                      text: '${session.pingMs}ms',
                      color: ArcadeColors.cyan,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ReadyPlayerCard(
                      side: 'P1 (HOST)',
                      name: p1Name,
                      ready: p1Ready,
                      color: ArcadeColors.cyan,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ReadyPlayerCard(
                      side: 'P2 (CONVIDADO)',
                      name: p2Name,
                      ready: p2Ready,
                      color: ArcadeColors.magenta,
                    ),
                  ),
                ],
              ),
              if (_visibleEmote != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: ArcadeColors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: ArcadeColors.amber),
                  ),
                  child: Text(
                    '${_visibleEmote!.sender}: ${_visibleEmote!.emote}',
                    textAlign: TextAlign.center,
                    style: ArcadeTheme.pixelLabel(
                        fontSize: 11, color: ArcadeColors.amber),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                isHost
                    ? 'ESCOLHA O JOGO DA PARTIDA:'
                    : 'JOGO SELECIONADO PELO HOST:',
                style: ArcadeTheme.pixelLabel(
                    fontSize: 11, color: ArcadeColors.textMuted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: GameId.values.map((g) {
                  final selected = session.selectedGame == g;
                  return ArcadeButton(
                    label: g.title,
                    color: g.accentColor,
                    filled: selected,
                    compact: true,
                    onPressed: isHost
                        ? () => session.setSelectedGame(g, broadcast: true)
                        : null,
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Text(
                'EMOTES RÁPIDOS:',
                style: ArcadeTheme.pixelLabel(
                    fontSize: 10, color: ArcadeColors.textMuted),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: SessionController.quickEmotes.map((e) {
                  return ArcadeButton(
                    label: e,
                    color: ArcadeColors.amber,
                    compact: true,
                    onPressed: () => session.sendEmote(e),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ArcadeButton(
                    label: session.localReady ? 'PRONTO ✓' : 'ESTOU PRONTO',
                    icon: session.localReady
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: ArcadeColors.green,
                    filled: session.localReady,
                    onPressed: session.toggleReady,
                  ),
                  if (isHost)
                    ArcadeButton(
                      label: 'INICIAR PARTIDA',
                      icon: Icons.play_arrow,
                      color: ArcadeColors.cyan,
                      filled: true,
                      onPressed: () {
                        RetroSfx.play(RetroSound.connect);
                        session.startMultiplayerMatch();
                      },
                    ),
                  ArcadeButton(
                    label: 'DESCONECTAR',
                    icon: Icons.link_off,
                    color: ArcadeColors.red,
                    onPressed: () => session.closeTransport(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReadyPlayerCard extends StatelessWidget {
  final String side;
  final String name;
  final bool ready;
  final Color color;

  const _ReadyPlayerCard({
    required this.side,
    required this.name,
    required this.ready,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ArcadeColors.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: ready ? ArcadeColors.green : color.withValues(alpha: 0.65),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            side,
            style: ArcadeTheme.pixelLabel(fontSize: 9, color: color),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ArcadeTheme.pixelTitle(fontSize: 10),
          ),
          const SizedBox(height: 6),
          StatusBadge(
            text: ready ? 'PRONTO' : 'AGUARDANDO',
            color: ready ? ArcadeColors.green : ArcadeColors.amber,
          ),
        ],
      ),
    );
  }
}

class _PeerList extends StatelessWidget {
  final List<DiscoveredPeer> peers;
  final String emptyText;
  final void Function(DiscoveredPeer peer) onConnect;

  const _PeerList({
    required this.peers,
    required this.emptyText,
    required this.onConnect,
  });

  @override
  Widget build(BuildContext context) {
    if (peers.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: ArcadeColors.bgVoid,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        child: Text(
          emptyText,
          textAlign: TextAlign.center,
          style: ArcadeTheme.pixelLabel(
              fontSize: 11, color: ArcadeColors.textMuted),
        ),
      );
    }

    return Column(
      children: peers.map((peer) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: ArcadeColors.bgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: ArcadeColors.cyan.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                Icon(
                  peer.kind == TransportKind.bluetooth
                      ? Icons.bluetooth
                      : Icons.wifi,
                  color: ArcadeColors.cyan,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArcadeTheme.pixelLabel(fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        peer.kind == TransportKind.bluetooth
                            ? (peer.bonded ? 'Pareado • ${peer.id}' : peer.id)
                            : '${peer.address ?? ""}:${peer.port ?? 45455} • ${peer.gameTitle ?? ""}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArcadeTheme.pixelLabel(
                            fontSize: 10, color: ArcadeColors.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ArcadeButton(
                  label: 'CONECTAR',
                  color: ArcadeColors.green,
                  filled: true,
                  compact: true,
                  onPressed: () => onConnect(peer),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _RadarPulseBar extends StatelessWidget {
  final Animation<double> animation;
  final String label;
  final Color color;

  const _RadarPulseBar({
    required this.animation,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, _) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08 + 0.08 * animation.value),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: color.withValues(alpha: 0.45 + 0.45 * animation.value),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: color,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArcadeTheme.pixelLabel(fontSize: 10, color: color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

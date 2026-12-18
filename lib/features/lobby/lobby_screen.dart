import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/ranking/ranking_models.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/game_transport.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';
import '../home/home_screen.dart';
import '../ranking/ranking_screen.dart';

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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late LobbyTab _tab;
  bool _isHostSubTab = true;
  bool _logsExpanded = false;
  bool _busy = false;
  int _simPlayerCount = 4;
  String? _errorBanner;
  RemoteEmoteEvent? _visibleEmote;
  DateTime? _lastEmoteShown;

  final TextEditingController _manualAddressCtrl = TextEditingController();
  late final AnimationController _radarAnim;
  StreamSubscription<MatchConfig>? _matchSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tab = widget.initialTab;
    _radarAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    widget.session.addListener(_onSessionChanged);
    widget.session.refreshEnvironmentStatus();
    if (_tab == LobbyTab.bluetooth && !_isHostSubTab) {
      widget.session.loadBluetoothBondedDevices();
    }
    _matchSub = widget.session.matchStartStream.listen((config) {
      if (!mounted) return;
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => buildGameScreen(widget.session, config),
            ),
          )
          .then((_) {
        if (mounted) {
          widget.session.onReturnToLobby();
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      widget.session.refreshEnvironmentStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    widget.session.clearError();
    setState(() {
      _busy = true;
      _errorBanner = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        final msg = e is StateError ? e.message : e.toString();
        setState(() => _errorBanner = msg);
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

  void _openRanking({
    GameId? game,
    int tab = 0,
    List<String>? highlightIds,
  }) {
    RetroSfx.play(RetroSound.tap);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RankingScreen(
          session: widget.session,
          initialGame: game,
          initialTab: tab,
          highlightPlayerIds: highlightIds,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final session = widget.session;
    final humanIds = session.roomPlayers
        .where((p) => !p.isBot)
        .map((p) => p.resolvedPlayerId)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Jogar Juntos'),
        actions: [
          IconButton(
            tooltip: 'Ranking e Jogadores',
            onPressed: () => _openRanking(
              game: session.selectedGame,
              highlightIds: humanIds.isEmpty ? null : humanIds,
            ),
            icon: const Icon(
              Icons.emoji_events_rounded,
              color: ArcadeColors.amber,
            ),
          ),
          if (session.isConnected)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: StatusBadge(
                  text: session.pingMs != null
                      ? '${session.pingMs}ms'
                      : 'Conectado',
                  color: ArcadeColors.emerald,
                  icon: Icons.wifi_tethering,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!session.isConnected) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ArcadeButton(
                          label: 'Wi-Fi / Roteador',
                          icon: Icons.wifi_tethering_rounded,
                          color: ArcadeColors.coral,
                          filled: _tab == LobbyTab.lan,
                          compact: true,
                          onPressed: () => setState(() {
                            _tab = LobbyTab.lan;
                            _errorBanner = null;
                          }),
                        ),
                        ArcadeButton(
                          label: 'Bluetooth',
                          icon: Icons.bluetooth_rounded,
                          color: ArcadeColors.primaryBlue,
                          filled: _tab == LobbyTab.bluetooth,
                          compact: true,
                          onPressed: () => setState(() {
                            _tab = LobbyTab.bluetooth;
                            _errorBanner = null;
                          }),
                        ),
                        ArcadeButton(
                          label: 'Simulador',
                          icon: Icons.hub_rounded,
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
                    const SizedBox(height: 14),
                  ],

                  if (_errorBanner != null) ...[
                    ArcadePanel(
                      borderColor: ArcadeColors.red,
                      backgroundColor: ArcadeColors.red.withValues(alpha: 0.08),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: ArcadeColors.red),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorBanner!,
                              style: AppTheme.body(
                                  fontSize: 12, color: ArcadeColors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (session.isConnected)
                    _buildConnectedReadyRoom(session, palette)
                  else if (_tab == LobbyTab.lan)
                    _buildLanLobby(session, palette)
                  else if (_tab == LobbyTab.bluetooth)
                    _buildBluetoothLobby(session, palette)
                  else
                    _buildSimulatorLobby(session, palette),

                  const SizedBox(height: 14),

                  // Collapsible Connection Details
                  ArcadePanel(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () =>
                              setState(() => _logsExpanded = !_logsExpanded),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  size: 18, color: palette.textSecondary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Detalhes da conexão (${session.logs.length})',
                                  style: AppTheme.label(
                                      fontSize: 12,
                                      color: palette.textSecondary),
                                ),
                              ),
                              Icon(
                                _logsExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                color: palette.textSecondary,
                              ),
                            ],
                          ),
                        ),
                        if (_logsExpanded) ...[
                          Divider(color: palette.border),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 150),
                            child: session.logs.isEmpty
                                ? Text(
                                    'Nenhum evento registrado ainda.',
                                    style: AppTheme.caption(
                                        color: palette.textSecondary),
                                  )
                                : ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: session.logs.length,
                                    itemBuilder: (_, i) {
                                      final item = session
                                          .logs[session.logs.length - 1 - i];
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 2),
                                        child: Text(
                                          item,
                                          style: AppTheme.caption(
                                            fontSize: 11,
                                            color: palette.textSecondary,
                                          ),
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
            label: 'Criar Sala',
            icon: Icons.add_circle_outline_rounded,
            color: ArcadeColors.primaryBlue,
            filled: _isHostSubTab,
            compact: true,
            onPressed: () => setState(() => _isHostSubTab = true),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ArcadeButton(
            label: 'Entrar na Sala',
            icon: Icons.login_rounded,
            color: ArcadeColors.coral,
            filled: !_isHostSubTab,
            compact: true,
            onPressed: () => setState(() => _isHostSubTab = false),
          ),
        ),
      ],
    );
  }

  Widget _buildLanLobby(SessionController session, AppPalette palette) {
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
            borderColor: isHosting ? ArcadeColors.emerald : null,
            glow: isHosting,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: ArcadeColors.coral.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.router_rounded,
                          color: ArcadeColors.coral),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Wi-Fi ou Roteador do Celular',
                        style: AppTheme.title(
                            fontSize: 15, color: palette.textPrimary),
                      ),
                    ),
                    if (isHosting)
                      const StatusBadge(
                          text: 'Aberta', color: ArcadeColors.emerald),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Conectem os dois celulares no mesmo Wi-Fi, ou liguem o Roteador (Hotspot) em um celular e conectem o outro nele.',
                  style: AppTheme.body(
                      fontSize: 13, color: palette.textSecondary),
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 8),
                  const StatusBadge(
                    text: 'No navegador use a aba Simulador ou instale o APK',
                    color: ArcadeColors.amber,
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArcadeButton(
                      label: isHosting
                          ? 'Reiniciar Sala'
                          : 'Abrir Sala Wi-Fi',
                      icon: Icons.wifi_tethering_rounded,
                      color: ArcadeColors.coral,
                      filled: !isHosting,
                      onPressed: _busy
                          ? null
                          : () => _runGuarded(() => session.startLanHost()),
                    ),
                    if (isHosting)
                      ArcadeButton(
                        label: 'Fechar Sala',
                        icon: Icons.close_rounded,
                        color: ArcadeColors.red,
                        onPressed: () => session.closeTransport(),
                      ),
                  ],
                ),
                if (isHosting) ...[
                  const SizedBox(height: 16),
                  Divider(color: palette.border),
                  const SizedBox(height: 12),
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
                            style: AppTheme.title(
                                fontSize: 15, color: ArcadeColors.primaryBlue),
                          ),
                          const SizedBox(height: 8),
                          if (code != null)
                            Wrap(
                              spacing: 8,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusBadge(
                                  text: 'Código: $code',
                                  color: ArcadeColors.amber,
                                ),
                                ArcadeButton(
                                  label: 'Copiar código',
                                  icon: Icons.copy_rounded,
                                  compact: true,
                                  color: ArcadeColors.amber,
                                  onPressed: () => _copyText(code, 'Código'),
                                ),
                              ],
                            ),
                        ] else ...[
                          Text(
                            'Nenhum IP local encontrado. Confira se o Wi-Fi ou Roteador está ligado.',
                            textAlign: TextAlign.center,
                            style: AppTheme.body(
                                fontSize: 12, color: ArcadeColors.amber),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _RadarPulseBar(
                          animation: _radarAnim,
                          label: 'Aguardando outro jogador entrar...',
                          color: ArcadeColors.emerald,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Entrar usando IP ou Código',
                  style: AppTheme.title(
                      fontSize: 15, color: palette.textPrimary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualAddressCtrl,
                        style: AppTheme.body(
                            fontSize: 13, color: palette.textPrimary),
                        decoration: const InputDecoration(
                          hintText: '192.168.43.1 ou RL-C0A8-2B01',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ArcadeButton(
                      label: 'Entrar',
                      icon: Icons.login_rounded,
                      color: ArcadeColors.primaryBlue,
                      filled: true,
                      onPressed: _busy
                          ? null
                          : () => _runGuarded(() => session
                              .connectLanByInput(_manualAddressCtrl.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(color: palette.border),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Salas na mesma rede',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.label(
                            fontSize: 13, color: palette.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ArcadeButton(
                      label: isDiscovering ? 'Buscando...' : 'Buscar Salas',
                      icon: Icons.search_rounded,
                      color: ArcadeColors.coral,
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
                      label: 'Procurando salas próximas...',
                      color: ArcadeColors.coral,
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

  bool _lastBluetoothClientVisible = false;

  Widget _buildBluetoothLobby(SessionController session, AppPalette palette) {
    final isHosting =
        session.connectionState == TransportConnectionState.hosting &&
            session.activeTransportKind == TransportKind.bluetooth;
    final isDiscovering =
        session.connectionState == TransportConnectionState.discovering &&
            session.activeTransportKind == TransportKind.bluetooth;
    final isConnecting =
        session.connectionState == TransportConnectionState.connecting &&
            session.activeTransportKind == TransportKind.bluetooth;

    if (_isHostSubTab) {
      _lastBluetoothClientVisible = false;
    } else if (!_lastBluetoothClientVisible) {
      _lastBluetoothClientVisible = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          session.loadBluetoothBondedDevices();
        }
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHostClientSwitch(),
        const SizedBox(height: 12),
        if (session.lastTransportError != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: ArcadeColors.red.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: ArcadeColors.red.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.error_outline_rounded,
                    color: ArcadeColors.red,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    session.lastTransportError!,
                    style: AppTheme.body(
                      fontSize: 12.5,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Fechar aviso',
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: palette.textSecondary,
                  ),
                  onPressed: () => session.clearError(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        ArcadePanel(
          borderColor: (isHosting || isDiscovering || isConnecting)
              ? ArcadeColors.primaryBlue
              : null,
          glow: isHosting || isDiscovering || isConnecting,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: ArcadeColors.primaryBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.bluetooth_rounded,
                        color: ArcadeColors.primaryBlue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Conexão via Bluetooth',
                      style: AppTheme.title(
                          fontSize: 15, color: palette.textPrimary),
                    ),
                  ),
                  StatusBadge(
                    text: session.bluetoothAvailable
                        ? (session.bluetoothEnabled ? 'Ligado' : 'Desligado')
                        : 'Indisponível',
                    color: session.bluetoothAvailable
                        ? (session.bluetoothEnabled
                            ? ArcadeColors.emerald
                            : ArcadeColors.amber)
                        : ArcadeColors.red,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                session.bluetoothAvailable
                    ? 'Jogue sem internet e sem roteador entre dois celulares Android! (Para conectar Android com iPhone, use a aba Wi-Fi / Roteador.) Um aparelho cria a sala e o outro procura e conecta.'
                    : 'Bluetooth nativo não está disponível neste navegador. Para jogar via Bluetooth, instale o APK no celular Android.',
                style:
                    AppTheme.body(fontSize: 13, color: palette.textSecondary),
              ),
              if (session.bluetoothAvailable &&
                  session.bluetoothLocalName != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: ArcadeColors.primaryBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: ArcadeColors.primaryBlue.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.smartphone_rounded,
                        size: 16,
                        color: ArcadeColors.primaryBlue,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Nome deste aparelho no Bluetooth: ${session.bluetoothLocalName}',
                          style: AppTheme.label(
                            fontSize: 12,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_isHostSubTab) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArcadeButton(
                      label: isHosting
                          ? 'Sala Bluetooth Ativa'
                          : 'Abrir Sala Bluetooth',
                      icon: Icons.bluetooth_connected_rounded,
                      color: ArcadeColors.primaryBlue,
                      filled: !isHosting,
                      onPressed: (_busy || isConnecting)
                          ? null
                          : () =>
                              _runGuarded(() => session.startBluetoothHost()),
                    ),
                    if (isHosting) ...[
                      ArcadeButton(
                        label: 'Tornar visível (5 min)',
                        icon: Icons.visibility_rounded,
                        color: ArcadeColors.primaryBlue,
                        compact: true,
                        onPressed: () =>
                            session.requestBluetoothDiscoverable(),
                      ),
                      ArcadeButton(
                        label: 'Cancelar',
                        icon: Icons.close_rounded,
                        color: ArcadeColors.red,
                        onPressed: () => session.closeTransport(),
                      ),
                    ],
                    if (session.bluetoothAvailable)
                      ArcadeButton(
                        label: 'Configurações Bluetooth',
                        icon: Icons.settings_bluetooth_rounded,
                        color: ArcadeColors.primaryBlue,
                        compact: true,
                        onPressed: () => session.openBluetoothSettings(),
                      ),
                  ],
                ),
                if (isHosting) ...[
                  const SizedBox(height: 12),
                  _RadarPulseBar(
                    animation: _radarAnim,
                    label: 'Aparelho visível — aguardando conexão...',
                    color: ArcadeColors.primaryBlue,
                  ),
                ],
              ] else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ArcadeButton(
                      label: isDiscovering
                          ? 'Procurando aparelhos...'
                          : 'Procurar Aparelhos',
                      icon: Icons.bluetooth_searching_rounded,
                      color: ArcadeColors.primaryBlue,
                      filled: !isDiscovering,
                      onPressed: (_busy || isConnecting)
                          ? null
                          : () => _runGuarded(
                              () => session.startBluetoothDiscovery()),
                    ),
                    if (isDiscovering)
                      ArcadeButton(
                        label: 'Parar busca',
                        icon: Icons.stop_rounded,
                        color: ArcadeColors.amber,
                        compact: true,
                        onPressed: () => session.stopDiscovery(),
                      ),
                    if (session.bluetoothAvailable)
                      ArcadeButton(
                        label: 'Configurações Bluetooth',
                        icon: Icons.settings_bluetooth_rounded,
                        color: ArcadeColors.primaryBlue,
                        compact: true,
                        onPressed: () => session.openBluetoothSettings(),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (isConnecting) ...[
                  _RadarPulseBar(
                    animation: _radarAnim,
                    label: 'Conectando via Bluetooth...',
                    color: ArcadeColors.primaryBlue,
                  ),
                  const SizedBox(height: 10),
                  ArcadeButton(
                    label: 'Cancelar Conexão',
                    icon: Icons.close_rounded,
                    color: ArcadeColors.red,
                    onPressed: () => session.closeTransport(),
                  ),
                  const SizedBox(height: 10),
                ] else if (isDiscovering)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _RadarPulseBar(
                      animation: _radarAnim,
                      label: 'Procurando celulares próximos...',
                      color: ArcadeColors.primaryBlue,
                    ),
                  ),
                _PeerList(
                  peers: session.discoveredPeers,
                  emptyText:
                      'Toque em "Procurar Aparelhos" para listar celulares pareados e próximos. Se preferir, toque em "Configurações Bluetooth".',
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

  Widget _buildSimulatorLobby(SessionController session, AppPalette palette) {
    return ArcadePanel(
      borderColor: ArcadeColors.amber.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: ArcadeColors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.hub_rounded, color: ArcadeColors.amber),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Simulador de Partida em Rede',
                  style: AppTheme.title(
                      fontSize: 15, color: palette.textPrimary),
                ),
              ),
              const StatusBadge(text: '2–4P', color: ArcadeColors.amber),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Simula uma sala multiplayer completa para 2 a 4 jogadores em um único aparelho, com robôs amigos, medição de ping, reações e todos os 9 jogos.',
            style: AppTheme.body(fontSize: 13, color: palette.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Jogadores na sala:',
                style: AppTheme.label(
                    fontSize: 12, color: palette.textSecondary),
              ),
              for (final count in const <int>[2, 3, 4])
                ArcadeButton(
                  label: '${count}P',
                  color: ArcadeColors.amber,
                  filled: _simPlayerCount == count,
                  compact: true,
                  onPressed: _busy
                      ? null
                      : () => setState(() => _simPlayerCount = count),
                ),
            ],
          ),
          const SizedBox(height: 14),
          ArcadeButton(
            label: 'Conectar Simulador ($_simPlayerCount P)',
            icon: Icons.bolt_rounded,
            color: ArcadeColors.amber,
            filled: true,
            onPressed: _busy
                ? null
                : () => _runGuarded(
                      () => session.startSimulatedSession(
                        totalPlayers: _simPlayerCount,
                      ),
                    ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedReadyRoom(
    SessionController session,
    AppPalette palette,
  ) {
    final isHost = session.localSide == PlayerSide.p1;
    final players = session.roomPlayers.isNotEmpty
        ? session.roomPlayers
        : <RoomPlayer>[
            RoomPlayer(
              side: PlayerSide.p1,
              peerId: 'host',
              name: isHost
                  ? session.playerName
                  : (session.remotePlayerName ?? 'Host'),
              ready: isHost ? session.localReady : session.remoteReady,
            ),
            RoomPlayer(
              side: PlayerSide.p2,
              peerId: 'p2',
              name: isHost
                  ? (session.remotePlayerName ?? 'Jogador 2')
                  : session.playerName,
              ready: isHost ? session.remoteReady : session.localReady,
            ),
          ];

    final needs4POnly = players.length > 2;
    final ip = session.activeHostIp;
    final code = session.roomCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadePanel(
          borderColor: ArcadeColors.emerald,
          glow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: StatusBadge(
                      text:
                          'Sala (${players.length}/4 • ${session.activeTransportKind?.label ?? "P2P"})',
                      color: ArcadeColors.emerald,
                      icon: Icons.check_circle_rounded,
                    ),
                  ),
                  if (session.pingMs != null) ...[
                    const SizedBox(width: 8),
                    StatusBadge(
                      text: '${session.pingMs}ms',
                      color: ArcadeColors.primaryBlue,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildReadyCard(players[0], session),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: players.length > 1
                        ? _buildReadyCard(players[1], session)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              if (players.length > 2) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildReadyCard(players[2], session),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: players.length > 3
                          ? _buildReadyCard(players[3], session)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
              if (isHost && !session.isSimulatedPeer && players.length < 4) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: ArcadeColors.primaryBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: ArcadeColors.primaryBlue.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Convidar mais amigos (até 4 celulares • ${players.length}/4 na sala)',
                        style: AppTheme.label(
                          fontSize: 12,
                          color: ArcadeColors.primaryBlue,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (session.activeTransportKind == TransportKind.lan &&
                          ip != null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusBadge(
                              text: 'IP: $ip:${session.activeHostPort}',
                              color: ArcadeColors.primaryBlue,
                            ),
                            if (code != null)
                              ArcadeButton(
                                label: 'Copiar $code',
                                icon: Icons.copy_rounded,
                                color: ArcadeColors.amber,
                                compact: true,
                                onPressed: () => _copyText(code, 'Código'),
                              ),
                          ],
                        )
                      else if (session.activeTransportKind ==
                          TransportKind.bluetooth)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ArcadeButton(
                              label: 'Tornar visível (5 min)',
                              icon: Icons.visibility_rounded,
                              color: ArcadeColors.primaryBlue,
                              compact: true,
                              onPressed: () =>
                                  session.requestBluetoothDiscoverable(),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
              if (_visibleEmote != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: ArcadeColors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: ArcadeColors.amber.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    '${_visibleEmote!.sender}: ${_visibleEmote!.emote}',
                    textAlign: TextAlign.center,
                    style: AppTheme.label(
                        fontSize: 12, color: ArcadeColors.amber),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                isHost
                    ? 'Escolha o jogo da partida:'
                    : 'Jogo escolhido pelo anfitrião:',
                style: AppTheme.label(
                    fontSize: 13, color: palette.textSecondary),
              ),
              if (needs4POnly) ...[
                const SizedBox(height: 3),
                Text(
                  'Com ${players.length} jogadores, escolha Ludo, Dominó, Pontos e Caixas ou Memória.',
                  style: AppTheme.caption(
                      fontSize: 11.5, color: ArcadeColors.emerald),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: GameId.values.map((g) {
                  final selected = session.selectedGame == g;
                  final allowed = players.length <= g.maxPlayers;
                  return ArcadeButton(
                    label: '${g.title} (${g.playersBadge})',
                    color: g.accentColor,
                    filled: selected,
                    compact: true,
                    onPressed: (isHost && allowed)
                        ? () => session.setSelectedGame(g, broadcast: true)
                        : null,
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              _buildRoomRankingCard(session, players, palette),
              const SizedBox(height: 14),
              Text(
                'Enviar reação:',
                style: AppTheme.caption(
                    fontSize: 12, color: palette.textSecondary),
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
                    label: session.localReady ? 'Pronto ✓' : 'Estou Pronto',
                    icon: session.localReady
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: ArcadeColors.emerald,
                    filled: session.localReady,
                    onPressed: session.toggleReady,
                  ),
                  if (isHost)
                    ArcadeButton(
                      label: 'Começar Jogo',
                      icon: Icons.play_arrow_rounded,
                      color: ArcadeColors.primaryBlue,
                      filled: true,
                      onPressed: () {
                        RetroSfx.play(RetroSound.connect);
                        session.startMultiplayerMatch();
                      },
                    ),
                  ArcadeButton(
                    label: 'Sair da Sala',
                    icon: Icons.logout_rounded,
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

  Widget _buildReadyCard(RoomPlayer player, SessionController session) {
    final isMe = player.side == session.localSide;
    final sideLabel = player.side == PlayerSide.p1
        ? 'Anfitrião (${player.side.shortLabel})'
        : 'Jogador (${player.side.shortLabel})';
    return _ReadyPlayerCard(
      side: sideLabel,
      name: isMe ? '${player.name} (Você)' : player.name,
      ready: player.ready,
      color: player.side.color,
    );
  }

  Widget _buildRoomRankingCard(
    SessionController session,
    List<RoomPlayer> players,
    AppPalette palette,
  ) {
    final store = session.rankingStore;
    final game = session.selectedGame;
    final humanIds = players
        .where((p) => !p.isBot)
        .map((p) => p.resolvedPlayerId)
        .toList();

    final ranked = List<RoomPlayer>.from(players)
      ..sort((a, b) {
        final statA = a.isBot
            ? const GameStat()
            : (store.playerById(a.resolvedPlayerId)?.statsFor(game) ??
                const GameStat());
        final statB = b.isBot
            ? const GameStat()
            : (store.playerById(b.resolvedPlayerId)?.statsFor(game) ??
                const GameStat());
        final ptsCmp = statB.rankingPoints.compareTo(statA.rankingPoints);
        if (ptsCmp != 0) return ptsCmp;
        final winsCmp = statB.wins.compareTo(statA.wins);
        if (winsCmp != 0) return winsCmp;
        return a.side.index.compareTo(b.side.index);
      });

    final humanPlayers = players.where((p) => !p.isBot).toList();
    RoomPlayer? playerA;
    RoomPlayer? playerB;
    if (humanPlayers.length >= 2) {
      playerA = humanPlayers.firstWhere(
        (p) => p.side == session.localSide,
        orElse: () => humanPlayers[0],
      );
      playerB = humanPlayers.firstWhere(
        (p) => p.side != playerA!.side,
        orElse: () => humanPlayers[1],
      );
    }

    final h2h = (playerA != null && playerB != null)
        ? store.headToHeadBetween(
            playerA.resolvedPlayerId,
            playerB.resolvedPlayerId,
          )
        : null;
    final winsA = (playerA != null && h2h != null)
        ? h2h.winsFor(playerA.resolvedPlayerId, game: game)
        : 0;
    final winsB = (playerB != null && h2h != null)
        ? h2h.winsFor(playerB.resolvedPlayerId, game: game)
        : 0;
    final draws = h2h?.drawsFor(game: game) ?? 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.bgSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.emoji_events_rounded,
                size: 18,
                color: ArcadeColors.amber,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Ranking da Sala • ${game.title}',
                  style: AppTheme.label(
                    fontSize: 13,
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ArcadeButton(
                label: 'Ranking Completo',
                color: ArcadeColors.amber,
                compact: true,
                onPressed: () => _openRanking(
                  game: game,
                  highlightIds: humanIds,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < ranked.length; i++) ...[
            Builder(
              builder: (context) {
                final rp = ranked[i];
                final profile =
                    rp.isBot ? null : store.playerById(rp.resolvedPlayerId);
                final stat = profile?.statsFor(game) ?? const GameStat();
                final globalRank =
                    (!rp.isBot && profile != null && stat.played > 0)
                        ? store.rankOf(profile.id, gameId: game)
                        : null;
                final badgeText = rp.isBot
                    ? 'Robô'
                    : (globalRank != null ? '#$globalRank Geral' : 'Estreante');
                final badgeColor = rp.isBot
                    ? palette.textSecondary
                    : (globalRank != null
                        ? ArcadeColors.primaryBlue
                        : ArcadeColors.amber);

                return Container(
                  margin: EdgeInsets.only(bottom: i < ranked.length - 1 ? 6 : 0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.bgSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: rp.side.color.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: rp.side.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Text(
                            '${i + 1}º',
                            style: AppTheme.label(
                              fontSize: 11,
                              color: rp.side.color,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${rp.name} (${rp.side.shortLabel})',
                                  style: AppTheme.label(
                                    fontSize: 12,
                                    color: palette.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                StatusBadge(
                                  text: badgeText,
                                  color: badgeColor,
                                ),
                              ],
                            ),
                            Text(
                              '${stat.rankingPoints} pts • ${stat.wins}V ${stat.draws}E ${stat.losses}D',
                              style: AppTheme.caption(
                                fontSize: 11,
                                color: palette.textSecondary,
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
          ],
          const SizedBox(height: 10),
          if (playerA != null && playerB != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: ArcadeColors.primaryBlue.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: ArcadeColors.primaryBlue.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Confronto Direto (${game.title}): ${playerA.name} $winsA × $winsB ${playerB.name}${draws > 0 ? ' ($draws E)' : ''}',
                      style: AppTheme.label(
                        fontSize: 11.5,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ArcadeButton(
                    label: 'Comparar',
                    color: ArcadeColors.primaryBlue,
                    compact: true,
                    onPressed: () => _openRanking(
                      game: game,
                      tab: 1,
                      highlightIds: [
                        playerA!.resolvedPlayerId,
                        playerB!.resolvedPlayerId,
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              'Confrontos diretos entre amigos são salvos automaticamente ao jogar em celulares reais.',
              style: AppTheme.caption(
                fontSize: 11,
                color: palette.textSecondary,
              ),
            ),
        ],
      ),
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
    final palette = AppTheme.paletteOf(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.bgSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ready ? ArcadeColors.emerald : palette.border,
          width: ready ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            side,
            style: AppTheme.caption(
                fontSize: 11, color: color, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.title(fontSize: 14, color: palette.textPrimary),
          ),
          const SizedBox(height: 8),
          StatusBadge(
            text: ready ? 'Pronto' : 'Aguardando',
            color: ready ? ArcadeColors.emerald : ArcadeColors.amber,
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
    final palette = AppTheme.paletteOf(context);
    if (peers.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.bgSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Text(
          emptyText,
          textAlign: TextAlign.center,
          style: AppTheme.body(fontSize: 12, color: palette.textSecondary),
        ),
      );
    }

    return Column(
      children: peers.map((peer) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: palette.bgSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                Icon(
                  peer.kind == TransportKind.bluetooth
                      ? Icons.bluetooth_rounded
                      : Icons.wifi_rounded,
                  color: ArcadeColors.primaryBlue,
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
                        style: AppTheme.label(
                            fontSize: 13, color: palette.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        peer.kind == TransportKind.bluetooth
                            ? (peer.bonded ? 'Pareado • ${peer.id}' : peer.id)
                            : '${peer.address ?? ""}:${peer.port ?? 45455} • ${peer.gameTitle ?? ""}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.caption(
                            fontSize: 11, color: palette.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ArcadeButton(
                  label: 'Conectar',
                  color: ArcadeColors.emerald,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08 + 0.06 * animation.value),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: color.withValues(alpha: 0.35 + 0.35 * animation.value),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: color,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.label(fontSize: 12, color: color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

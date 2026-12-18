import 'package:material_ui/material_ui.dart';

import '../../core/audio/chiptune_synth.dart';
import '../../core/audio/retro_sfx.dart';
import '../../core/ranking/ranking_models.dart';
import '../../core/ranking/ranking_store.dart';
import '../../core/session/session_controller.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/transport/protocol.dart';
import '../../core/widgets/arcade_widgets.dart';

class RankingScreen extends StatefulWidget {
  final SessionController session;
  final GameId? initialGame;
  final int initialTab;
  final List<String>? highlightPlayerIds;

  const RankingScreen({
    super.key,
    required this.session,
    this.initialGame,
    this.initialTab = 0,
    this.highlightPlayerIds,
  });

  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  late int _tabIndex;
  GameId? _selectedGame;
  String? _playerAId;
  String? _playerBId;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
    _selectedGame = widget.initialGame;
    _initSelectedPair();
  }

  void _initSelectedPair() {
    final store = widget.session.rankingStore;
    final players = store.players;
    final highlights = widget.highlightPlayerIds ?? const <String>[];

    if (highlights.isNotEmpty && store.playerById(highlights.first) != null) {
      _playerAId = highlights.first;
    } else {
      _playerAId = store.activePlayerId;
    }

    if (highlights.length > 1) {
      final second = highlights.firstWhere(
        (id) => id != _playerAId && store.playerById(id) != null,
        orElse: () => '',
      );
      if (second.isNotEmpty) {
        _playerBId = second;
        return;
      }
    }

    final rivals = _playerAId != null
        ? store.rivalsOf(_playerAId!, gameId: _selectedGame)
        : const [];
    if (rivals.isNotEmpty && store.playerById(rivals.first.opponent.id) != null) {
      _playerBId = rivals.first.opponent.id;
      return;
    }

    for (final p in players) {
      if (p.id != _playerAId) {
        _playerBId = p.id;
        return;
      }
    }
    _playerBId = null;
  }

  void _syncPairAvailability() {
    final store = widget.session.rankingStore;
    final players = store.players;
    if (players.isEmpty) {
      _playerAId = null;
      _playerBId = null;
      return;
    }
    if (_playerAId == null || store.playerById(_playerAId!) == null) {
      _playerAId = store.activePlayerId;
    }
    if (_playerBId == null ||
        _playerBId == _playerAId ||
        store.playerById(_playerBId!) == null) {
      _playerBId = null;
      for (final p in players) {
        if (p.id != _playerAId) {
          _playerBId = p.id;
          break;
        }
      }
    }
  }

  Future<void> _showPlayerDialog({PlayerProfile? existing}) async {
    final ctrl = TextEditingController(text: existing?.name ?? '');
    var selectedColor = existing?.colorValue ??
        kPlayerAvatarColors[
            widget.session.rankingStore.players.length %
                kPlayerAvatarColors.length];

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = AppTheme.paletteOf(ctx);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(
                existing == null ? 'Novo Jogador' : 'Editar Jogador',
                style: AppTheme.title(fontSize: 16, color: palette.textPrimary),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: ctrl,
                      maxLength: 16,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Nome do jogador',
                        hintText: 'Ex.: Maria',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Cor do perfil',
                      style: AppTheme.label(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kPlayerAvatarColors.map((colorVal) {
                        final isSelected = selectedColor == colorVal;
                        return GestureDetector(
                          onTap: () =>
                              setDialogState(() => selectedColor = colorVal),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Color(colorVal),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? palette.textPrimary
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    final clean = ctrl.text.trim();
                    if (clean.isEmpty) return;
                    final saved = widget.session.rankingStore
                        .createOrUpdatePlayer(
                      name: clean,
                      colorValue: selectedColor,
                      existingId: existing?.id,
                    );
                    if (_playerBId == null &&
                        saved.id != _playerAId &&
                        mounted) {
                      setState(() => _playerBId = saved.id);
                    }
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Salvar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeletePlayer(PlayerProfile profile) async {
    final palette = AppTheme.paletteOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Remover jogador?',
          style: AppTheme.title(fontSize: 16, color: palette.textPrimary),
        ),
        content: Text(
          'Deseja remover "${profile.name}" da lista local de perfis?',
          style: AppTheme.body(fontSize: 13, color: palette.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ArcadeColors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      widget.session.rankingStore.deletePlayer(profile.id);
    }
  }

  Future<void> _showPlayerDetails(PlayerProfile profile) async {
    final store = widget.session.rankingStore;
    final palette = AppTheme.paletteOf(context);
    final overall = profile.overallStats;
    final rivals = store.rivalsOf(profile.id);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Row(
            children: [
              _PlayerAvatar(profile: profile, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.title(
                        fontSize: 16,
                        color: palette.textPrimary,
                      ),
                    ),
                    Text(
                      '${overall.rankingPoints} pts • ${overall.wins}V ${overall.draws}E ${overall.losses}D',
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
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Desempenho por Jogo',
                    style: AppTheme.label(
                      fontSize: 12,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...GameId.values.map((game) {
                    final st = profile.statsFor(game);
                    final rank =
                        st.played > 0 ? store.rankOf(profile.id, gameId: game) : null;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.bgSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  game.title,
                                  style: AppTheme.label(
                                    fontSize: 12,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                Text(
                                  st.played == 0
                                      ? 'Sem partidas'
                                      : '${st.wins}V • ${st.draws}E • ${st.losses}D${st.bestScore > 0 ? ' • Recorde ${st.bestScore}' : ''}',
                                  style: AppTheme.caption(
                                    fontSize: 11,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusBadge(
                            text: rank != null
                                ? '#$rank • ${st.rankingPoints} pts'
                                : '${st.rankingPoints} pts',
                            color: st.played > 0
                                ? game.accentColor
                                : palette.textSecondary,
                          ),
                        ],
                      ),
                    );
                  }),
                  if (rivals.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Confrontos com Amigos',
                      style: AppTheme.label(
                        fontSize: 12,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...rivals.map((r) {
                      final w = r.record.winsFor(profile.id);
                      final d = r.record.drawsFor();
                      final l = r.record.lossesFor(profile.id);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            _PlayerAvatar(profile: r.opponent, size: 26),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                r.opponent.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.label(
                                  fontSize: 12,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            StatusBadge(
                              text: '${w}V • ${d}E • ${l}D',
                              color: w > l
                                  ? ArcadeColors.emerald
                                  : (w < l
                                      ? ArcadeColors.coral
                                      : ArcadeColors.amber),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _showPlayerDialog(existing: profile);
              },
              child: const Text('Editar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fechar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.paletteOf(context);
    final store = widget.session.rankingStore;

    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        _syncPairAvailability();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Ranking e Jogadores'),
            actions: [
              IconButton(
                tooltip: 'Novo jogador',
                onPressed: () => _showPlayerDialog(),
                icon: const Icon(
                  Icons.person_add_alt_1_rounded,
                  color: ArcadeColors.primaryBlue,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: _buildTabSwitcher(palette),
                    ),
                    Expanded(
                      child: IndexedStack(
                        index: _tabIndex,
                        children: [
                          _buildLeaderboardTab(store, palette),
                          _buildHeadToHeadTab(store, palette),
                          _buildPlayersTab(store, palette),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabSwitcher(AppPalette palette) {
    final tabs = <({String label, IconData icon})>[
      (label: 'Classificação', icon: Icons.emoji_events_rounded),
      (label: 'Confrontos', icon: Icons.compare_arrows_rounded),
      (label: 'Jogadores', icon: Icons.groups_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.bgSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: List<Widget>.generate(tabs.length, (index) {
          final selected = _tabIndex == index;
          final tab = tabs[index];
          return Expanded(
            child: GestureDetector(
              onTap: () {
                RetroSfx.play(RetroSound.tap);
                setState(() => _tabIndex = index);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                decoration: BoxDecoration(
                  color: selected ? palette.bgSurface : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: palette.shadow,
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tab.icon,
                        size: 16,
                        color: selected
                            ? ArcadeColors.primaryBlue
                            : palette.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        tab.label,
                        style: AppTheme.label(
                          fontSize: 12,
                          color: selected
                              ? palette.textPrimary
                              : palette.textSecondary,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildGameFilterBar(AppPalette palette) {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _buildGameFilterChip(
            label: 'Geral',
            color: ArcadeColors.primaryBlue,
            selected: _selectedGame == null,
            onTap: () => setState(() => _selectedGame = null),
            palette: palette,
          ),
          ...GameId.values.map(
            (g) => Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _buildGameFilterChip(
                label: g.title,
                color: g.accentColor,
                selected: _selectedGame == g,
                onTap: () => setState(() => _selectedGame = g),
                palette: palette,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameFilterChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
    required AppPalette palette,
  }) {
    return InkWell(
      onTap: () {
        RetroSfx.play(RetroSound.tap);
        onTap();
      },
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : palette.bgSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? color : palette.border),
        ),
        child: Center(
          child: Text(
            label,
            style: AppTheme.label(
              fontSize: 12,
              color: selected ? Colors.white : palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeaderboardTab(RankingStore store, AppPalette palette) {
    final entries = store.leaderboard(gameId: _selectedGame);
    final highlights = (widget.highlightPlayerIds ?? const <String>[]).toSet();
    final matches = store.recentMatches
        .where((m) => _selectedGame == null || m.gameId == _selectedGame)
        .take(10)
        .toList();

    return ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 28),
      children: [
        _buildGameFilterBar(palette),
        const SizedBox(height: 12),
        if (highlights.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ArcadePanel(
              borderColor: ArcadeColors.primaryBlue,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.groups_2_rounded,
                        size: 18,
                        color: ArcadeColors.primaryBlue,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Jogadores da Sala • ${_selectedGame?.title ?? 'Geral'}',
                          style: AppTheme.label(
                            fontSize: 13,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: entries
                        .where((e) => highlights.contains(e.profile.id))
                        .map((e) {
                      return StatusBadge(
                        text:
                            '#${e.rank} ${e.profile.name} (${e.stats.rankingPoints} pts)',
                        color: Color(e.profile.colorValue),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _selectedGame == null
                      ? 'Ranking Geral (Todos os Jogos)'
                      : 'Ranking • ${_selectedGame!.title}',
                  style: AppTheme.title(fontSize: 15, color: palette.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'V=3 pts • E=1 pt',
                style: AppTheme.caption(
                  fontSize: 11,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ...entries.map((entry) {
          final isHighlighted = highlights.contains(entry.profile.id);
          final isActive = entry.profile.id == store.activePlayerId;
          final rankColor = switch (entry.rank) {
            1 => ArcadeColors.amber,
            2 => const Color(0xFF64748B),
            3 => const Color(0xFFB45309),
            _ => palette.textSecondary,
          };

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: InkWell(
              onTap: () => _showPlayerDetails(entry.profile),
              borderRadius: BorderRadius.circular(14),
              child: ArcadePanel(
                padding: const EdgeInsets.all(12),
                borderColor: isHighlighted
                    ? ArcadeColors.primaryBlue
                    : (entry.rank == 1 && entry.stats.played > 0
                        ? ArcadeColors.amber.withValues(alpha: 0.65)
                        : null),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: rankColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Center(
                        child: Text(
                          '#${entry.rank}',
                          style: AppTheme.label(
                            fontSize: 12,
                            color: rankColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _PlayerAvatar(profile: entry.profile, size: 36),
                    const SizedBox(width: 10),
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
                                entry.profile.name,
                                style: AppTheme.label(
                                  fontSize: 13,
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (isActive)
                                const StatusBadge(
                                  text: 'Você',
                                  color: ArcadeColors.primaryBlue,
                                ),
                              if (isHighlighted)
                                const StatusBadge(
                                  text: 'Na Sala',
                                  color: ArcadeColors.emerald,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.stats.played == 0
                                ? 'Estreante • Sem partidas neste ranking'
                                : '${entry.stats.wins}V • ${entry.stats.draws}E • ${entry.stats.losses}D • ${(entry.stats.winRate * 100).round()}%${entry.stats.bestScore > 0 ? ' • Recorde ${entry.stats.bestScore}' : ''}',
                            style: AppTheme.caption(
                              fontSize: 11,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        StatusBadge(
                          text: '${entry.stats.rankingPoints} pts',
                          color: _selectedGame?.accentColor ??
                              ArcadeColors.primaryBlue,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${entry.stats.played} jogos',
                          style: AppTheme.caption(
                            fontSize: 10,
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
        }),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Histórico Recente',
            style: AppTheme.title(fontSize: 15, color: palette.textPrimary),
          ),
        ),
        const SizedBox(height: 8),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ArcadePanel(
              child: Text(
                'Nenhuma partida salva ainda neste filtro. Complete uma partida em qualquer jogo para registrar pontuação e confrontos.',
                style: AppTheme.body(
                  fontSize: 12,
                  color: palette.textSecondary,
                ),
              ),
            ),
          )
        else
          ...matches.map((m) {
            final winnerProfile = (!m.isDraw && m.winnerId != null)
                ? store.playerById(m.winnerId!)
                : null;
            final winnerName = m.isDraw
                ? 'Empate'
                : (winnerProfile?.name ??
                    (m.winnerId != null ? 'Robô' : 'Encerrado'));
            final badgeColor = m.isDraw
                ? ArcadeColors.amber
                : (winnerProfile != null
                    ? ArcadeColors.emerald
                    : ArcadeColors.coral);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ArcadePanel(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: m.gameId.accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        m.gameId.icon,
                        size: 18,
                        color: m.gameId.accentColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.gameId.title} • ${m.modeLabel}',
                            style: AppTheme.label(
                              fontSize: 12,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            m.participantNames.join(' × '),
                            style: AppTheme.caption(
                              fontSize: 11,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(
                      text: winnerName,
                      color: badgeColor,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildHeadToHeadTab(RankingStore store, AppPalette palette) {
    final players = store.players;
    if (players.length < 2) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ArcadePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Adicione um amigo para comparar confrontos',
                  style: AppTheme.title(
                    fontSize: 15,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Crie o perfil de um segundo jogador ou conecte-se com um amigo via Wi-Fi/Bluetooth para acompanhar o placar direto Player A × Player B.',
                  style: AppTheme.body(
                    fontSize: 12,
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                ArcadeButton(
                  label: 'Adicionar Amigo',
                  icon: Icons.person_add_alt_1_rounded,
                  filled: true,
                  onPressed: () => _showPlayerDialog(),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final pA = store.playerById(_playerAId ?? '') ?? players.first;
    final pB = store.playerById(_playerBId ?? '') ??
        players.firstWhere((p) => p.id != pA.id);
    final h2h = store.headToHeadBetween(pA.id, pB.id);
    final aWins = h2h?.winsFor(pA.id, game: _selectedGame) ?? 0;
    final bWins = h2h?.winsFor(pB.id, game: _selectedGame) ?? 0;
    final draws = h2h?.drawsFor(game: _selectedGame) ?? 0;
    final total = aWins + bWins + draws;

    final rankA = store.rankOf(pA.id, gameId: _selectedGame);
    final rankB = store.rankOf(pB.id, gameId: _selectedGame);
    final statA = _selectedGame == null
        ? pA.overallStats
        : pA.statsFor(_selectedGame!);
    final statB = _selectedGame == null
        ? pB.overallStats
        : pB.statsFor(_selectedGame!);

    final rivals = store.rivalsOf(pA.id, gameId: _selectedGame);

    String summaryText;
    Color summaryColor;
    if (total == 0) {
      summaryText = 'Nenhuma partida direta registrada ainda';
      summaryColor = palette.textSecondary;
    } else if (aWins > bWins) {
      summaryText = '${pA.name} lidera o confronto';
      summaryColor = Color(pA.colorValue);
    } else if (bWins > aWins) {
      summaryText = '${pB.name} lidera o confronto';
      summaryColor = Color(pB.colorValue);
    } else {
      summaryText = 'Confronto empatado!';
      summaryColor = ArcadeColors.amber;
    }

    return ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 28),
      children: [
        _buildGameFilterBar(palette),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: _buildPlayerSelectorBox(
                  label: 'Player A',
                  value: pA.id,
                  players: players,
                  palette: palette,
                  onChanged: (nextId) {
                    if (nextId == null) return;
                    setState(() {
                      if (nextId == _playerBId) {
                        _playerBId = _playerAId;
                      }
                      _playerAId = nextId;
                    });
                  },
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.swap_horiz_rounded,
                  color: ArcadeColors.primaryBlue,
                ),
              ),
              Expanded(
                child: _buildPlayerSelectorBox(
                  label: 'Player B',
                  value: pB.id,
                  players: players,
                  palette: palette,
                  onChanged: (nextId) {
                    if (nextId == null) return;
                    setState(() {
                      if (nextId == _playerAId) {
                        _playerAId = _playerBId;
                      }
                      _playerBId = nextId;
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ArcadePanel(
            borderColor: ArcadeColors.primaryBlue.withValues(alpha: 0.45),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Placar Direto • ${_selectedGame?.title ?? 'Geral'}',
                        style: AppTheme.title(
                          fontSize: 14,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(
                      text: '$total ${total == 1 ? 'jogo' : 'jogos'}',
                      color: ArcadeColors.primaryBlue,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _PlayerAvatar(profile: pA, size: 42),
                          const SizedBox(height: 6),
                          Text(
                            pA.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.label(
                              fontSize: 12,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            '$aWins',
                            style: AppTheme.heading(
                              fontSize: 26,
                              color: Color(pA.colorValue),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        Text(
                          '×',
                          style: AppTheme.heading(
                            fontSize: 20,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        StatusBadge(
                          text: '$draws E',
                          color: ArcadeColors.amber,
                        ),
                      ],
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _PlayerAvatar(profile: pB, size: 42),
                          const SizedBox(height: 6),
                          Text(
                            pB.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.label(
                              fontSize: 12,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            '$bWins',
                            style: AppTheme.heading(
                              fontSize: 26,
                              color: Color(pB.colorValue),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (total > 0) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 10,
                      child: Row(
                        children: [
                          if (aWins > 0)
                            Expanded(
                              flex: aWins,
                              child: Container(color: Color(pA.colorValue)),
                            ),
                          if (draws > 0)
                            Expanded(
                              flex: draws,
                              child: Container(color: ArcadeColors.amber),
                            ),
                          if (bWins > 0)
                            Expanded(
                              flex: bWins,
                              child: Container(color: Color(pB.colorValue)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Center(
                  child: StatusBadge(text: summaryText, color: summaryColor),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ArcadePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Classificação em ${_selectedGame?.title ?? 'Todos os Jogos'}',
                  style: AppTheme.title(
                    fontSize: 14,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildStandingComparisonTile(
                        profile: pA,
                        rank: rankA,
                        stat: statA,
                        palette: palette,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStandingComparisonTile(
                        profile: pB,
                        rank: rankB,
                        stat: statB,
                        palette: palette,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ArcadePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Histórico por Jogo',
                  style: AppTheme.title(
                    fontSize: 14,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (h2h == null || h2h.matchesPlayed() == 0)
                  Text(
                    'Ainda não há confrontos salvos entre ${pA.name} e ${pB.name}.',
                    style: AppTheme.body(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  )
                else
                  ...GameId.values
                      .where((g) => h2h.matchesPlayed(game: g) > 0)
                      .map((g) {
                    final gwA = h2h.winsFor(pA.id, game: g);
                    final gwB = h2h.winsFor(pB.id, game: g);
                    final gd = h2h.drawsFor(game: g);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.bgSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          Icon(g.icon, size: 17, color: g.accentColor),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              g.title,
                              style: AppTheme.label(
                                fontSize: 12,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '$gwA × $gd E × $gwB',
                            style: AppTheme.label(
                              fontSize: 12,
                              color: g.accentColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        if (rivals.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ArcadePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Rivais de ${pA.name}',
                    style: AppTheme.title(
                      fontSize: 14,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: rivals.map((r) {
                      final w = r.record.winsFor(pA.id, game: _selectedGame);
                      final l = r.record.lossesFor(pA.id, game: _selectedGame);
                      final selected = r.opponent.id == pB.id;
                      return InkWell(
                        onTap: () =>
                            setState(() => _playerBId = r.opponent.id),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? Color(r.opponent.colorValue)
                                    .withValues(alpha: 0.16)
                                : palette.bgSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: selected
                                  ? Color(r.opponent.colorValue)
                                  : palette.border,
                            ),
                          ),
                          child: Text(
                            '${r.opponent.name} ($w×$l)',
                            style: AppTheme.label(
                              fontSize: 11,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPlayerSelectorBox({
    required String label,
    required String value,
    required List<PlayerProfile> players,
    required AppPalette palette,
    required ValueChanged<String?> onChanged,
  }) {
    return ArcadePanel(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTheme.caption(
              fontSize: 10,
              color: palette.textSecondary,
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              isDense: true,
              items: players.map((p) {
                return DropdownMenuItem<String>(
                  value: p.id,
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label(
                      fontSize: 12,
                      color: palette.textPrimary,
                    ),
                  ),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandingComparisonTile({
    required PlayerProfile profile,
    required int? rank,
    required GameStat stat,
    required AppPalette palette,
  }) {
    final c = Color(profile.colorValue);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.bgSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            profile.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.label(fontSize: 12, color: c),
          ),
          const SizedBox(height: 4),
          Text(
            rank != null ? 'Posição #$rank' : 'Sem posição',
            style: AppTheme.title(fontSize: 15, color: palette.textPrimary),
          ),
          Text(
            '${stat.rankingPoints} pts • ${stat.wins}V ${stat.draws}E ${stat.losses}D',
            style: AppTheme.caption(
              fontSize: 11,
              color: palette.textSecondary,
            ),
          ),
          if (stat.bestScore > 0)
            Text(
              'Melhor placar: ${stat.bestScore}',
              style: AppTheme.caption(
                fontSize: 10,
                color: palette.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlayersTab(RankingStore store, AppPalette palette) {
    final players = store.players;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        ArcadeButton(
          label: '+ Novo Jogador',
          icon: Icons.person_add_alt_1_rounded,
          color: ArcadeColors.primaryBlue,
          filled: true,
          onPressed: () => _showPlayerDialog(),
        ),
        const SizedBox(height: 12),
        ...players.map((p) {
          final isActive = p.id == store.activePlayerId;
          final overall = p.overallStats;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ArcadePanel(
              padding: const EdgeInsets.all(12),
              borderColor: isActive ? ArcadeColors.primaryBlue : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _PlayerAvatar(profile: p, size: 38),
                      const SizedBox(width: 10),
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
                                  p.name,
                                  style: AppTheme.title(
                                    fontSize: 14,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                if (isActive)
                                  const StatusBadge(
                                    text: 'Perfil ativo',
                                    color: ArcadeColors.primaryBlue,
                                  ),
                              ],
                            ),
                            Text(
                              '${overall.rankingPoints} pts • ${overall.played} partidas (${overall.wins}V/${overall.draws}E/${overall.losses}D)',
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
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!isActive)
                        ArcadeButton(
                          label: 'Usar como Você',
                          icon: Icons.check_circle_outline_rounded,
                          color: ArcadeColors.emerald,
                          compact: true,
                          onPressed: () =>
                              widget.session.selectActiveProfile(p.id),
                        ),
                      ArcadeButton(
                        label: 'Editar',
                        icon: Icons.edit_rounded,
                        color: ArcadeColors.primaryBlue,
                        compact: true,
                        onPressed: () => _showPlayerDialog(existing: p),
                      ),
                      ArcadeButton(
                        label: 'Estatísticas',
                        icon: Icons.bar_chart_rounded,
                        color: ArcadeColors.amber,
                        compact: true,
                        onPressed: () => _showPlayerDetails(p),
                      ),
                      if (!isActive)
                        ArcadeButton(
                          label: 'Remover',
                          icon: Icons.delete_outline_rounded,
                          color: ArcadeColors.red,
                          compact: true,
                          onPressed: () => _confirmDeletePlayer(p),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _PlayerAvatar extends StatelessWidget {
  final PlayerProfile profile;
  final double size;

  const _PlayerAvatar({
    required this.profile,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final initial =
        profile.name.trim().isNotEmpty ? profile.name.trim()[0].toUpperCase() : 'J';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Color(profile.colorValue),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          initial,
          style: AppTheme.label(
            fontSize: size * 0.42,
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

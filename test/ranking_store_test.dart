import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/audio/retro_sfx.dart';
import 'package:retrolink_arcade/core/ranking/ranking_models.dart';
import 'package:retrolink_arcade/core/ranking/ranking_persistence.dart';
import 'package:retrolink_arcade/core/ranking/ranking_store.dart';
import 'package:retrolink_arcade/core/session/session_controller.dart';
import 'package:retrolink_arcade/core/transport/loopback_transport.dart';
import 'package:retrolink_arcade/core/transport/protocol.dart';

void main() {
  setUpAll(() {
    RetroSfx.testMode = true;
  });

  group('normalizePlayerId', () {
    test('normalizes accents, spaces, casing, and empty input cleanly', () {
      expect(normalizePlayerId('João Antônio'), 'joao_antonio');
      expect(normalizePlayerId('  José-Carlos  '), 'jose_carlos');
      expect(normalizePlayerId('Ágata   Silva!!!'), 'agata_silva');
      expect(normalizePlayerId('   '), 'jogador');
      expect(normalizePlayerId('---'), 'jogador');
    });
  });

  group('RankingStore', () {
    test('persists and restores profiles, per-game stats, H2H, and seats via JSON', () async {
      final storage = InMemoryRankingPersistence();
      final store1 = RankingStore(persistence: storage);
      await store1.load();

      final joao = store1.setActivePlayerByName('João');
      final maria = store1.createOrUpdatePlayer(
        name: 'Maria',
        colorValue: kPlayerAvatarColors[1],
      );
      store1.setLocalSeatPlayer(1, maria.id);

      await store1.recordMatch(
        gameId: GameId.pong,
        participants: [
          MatchParticipantInput(
            id: joao.id,
            name: joao.name,
            isHuman: true,
            score: 7,
          ),
          MatchParticipantInput(
            id: maria.id,
            name: maria.name,
            isHuman: true,
            score: 4,
          ),
        ],
        winnerId: joao.id,
        isDraw: false,
        modeLabel: 'Mesmo Celular',
      );
      store1.dispose();

      final store2 = RankingStore(persistence: storage);
      await store2.load();
      addTearDown(store2.dispose);

      expect(store2.activePlayerId, 'joao');
      expect(store2.localSeatPlayer(1)?.id, 'maria');

      final restoredJoao = store2.playerById('joao')!;
      final restoredMaria = store2.playerById('maria')!;
      expect(restoredJoao.statsFor(GameId.pong).wins, 1);
      expect(restoredJoao.statsFor(GameId.pong).rankingPoints, 3);
      expect(restoredJoao.statsFor(GameId.pong).bestScore, 7);
      expect(restoredJoao.statsFor(GameId.pong).totalScore, 7);
      expect(restoredMaria.statsFor(GameId.pong).losses, 1);
      expect(restoredMaria.statsFor(GameId.pong).rankingPoints, 0);
      expect(restoredMaria.statsFor(GameId.pong).bestScore, 4);

      final h2h = store2.headToHeadBetween('joao', 'maria');
      expect(h2h, isNotNull);
      expect(h2h!.winsFor('joao', game: GameId.pong), 1);
      expect(h2h.lossesFor('joao', game: GameId.pong), 0);
      expect(h2h.winsFor('maria', game: GameId.pong), 0);
      expect(h2h.lossesFor('maria', game: GameId.pong), 1);
      expect(store2.recentMatches.length, 1);
      expect(store2.recentMatches.first.modeLabel, 'Mesmo Celular');
    });

    test('computes +3/+1/0 points, rankOf, leaderboard sorting, and 4P stats', () async {
      final store = RankingStore(persistence: InMemoryRankingPersistence());
      await store.load();
      addTearDown(store.dispose);

      final alice = store.setActivePlayerByName('Alice');
      final bruno = store.createOrUpdatePlayer(
        name: 'Bruno',
        colorValue: kPlayerAvatarColors[1],
      );
      final carla = store.createOrUpdatePlayer(
        name: 'Carla',
        colorValue: kPlayerAvatarColors[2],
      );
      final diego = store.createOrUpdatePlayer(
        name: 'Diego',
        colorValue: kPlayerAvatarColors[3],
      );

      // 4P Ludo match won by Carla
      await store.recordMatch(
        gameId: GameId.ludo,
        participants: [
          MatchParticipantInput(id: alice.id, name: alice.name, isHuman: true),
          MatchParticipantInput(id: bruno.id, name: bruno.name, isHuman: true),
          MatchParticipantInput(id: carla.id, name: carla.name, isHuman: true),
          MatchParticipantInput(id: diego.id, name: diego.name, isHuman: true),
        ],
        winnerId: carla.id,
        isDraw: false,
        modeLabel: 'Mesmo Celular',
      );

      // Draw between Alice and Bruno in Jogo da Velha
      await store.recordMatch(
        gameId: GameId.tictactoe,
        participants: [
          MatchParticipantInput(id: alice.id, name: alice.name, isHuman: true),
          MatchParticipantInput(id: bruno.id, name: bruno.name, isHuman: true),
        ],
        winnerId: null,
        isDraw: true,
        modeLabel: 'Mesmo Celular',
      );

      expect(store.rankOf(carla.id, gameId: GameId.ludo), 1);
      expect(store.playerById(carla.id)!.statsFor(GameId.ludo).rankingPoints, 3);
      expect(store.playerById(alice.id)!.statsFor(GameId.tictactoe).draws, 1);
      expect(
        store.playerById(alice.id)!.statsFor(GameId.tictactoe).rankingPoints,
        1,
      );

      final ludoBoard = store.leaderboard(gameId: GameId.ludo);
      expect(ludoBoard.first.profile.id, carla.id);
      expect(ludoBoard.first.rank, 1);

      // Carla vs Alice/Bruno/Diego got H2H wins; Alice vs Bruno non-winner pair was skipped in 4P
      final carlaVsAlice = store.headToHeadBetween(carla.id, alice.id)!;
      expect(carlaVsAlice.winsFor(carla.id, game: GameId.ludo), 1);
      expect(store.headToHeadBetween(alice.id, bruno.id)?.matchesPlayed(game: GameId.ludo) ?? 0, 0);
      expect(
        store.headToHeadBetween(alice.id, bruno.id)!.drawsFor(game: GameId.tictactoe),
        1,
      );
    });
  });

  group('SessionController multi-phone sync & bot exclusion', () {
    test('exchanges playerId and profileSummary over LoopbackTransport and saves human matches cleanly', () async {
      final host = SessionController(
        rankingPersistence: InMemoryRankingPersistence(),
      );
      final guest = SessionController(
        rankingPersistence: InMemoryRankingPersistence(),
      );
      host.setPlayerName('Carlos');
      guest.setPlayerName('Beatriz');

      // Seed existing match for Carlos before connecting so Beatriz sees Carlos's prior rank
      await host.rankingStore.recordMatch(
        gameId: GameId.checkers,
        participants: const [
          MatchParticipantInput(id: 'carlos', name: 'Carlos', isHuman: true),
          MatchParticipantInput(id: 'robo', name: 'Robô', isHuman: false),
        ],
        winnerId: 'carlos',
        isDraw: false,
        modeLabel: 'Contra o Robô',
      );

      final pair = LoopbackTransport.createPair(
        latency: const Duration(milliseconds: 5),
      );

      addTearDown(() async {
        await host.closeTransport(notify: false);
        await guest.closeTransport(notify: false);
        host.dispose();
        guest.dispose();
      });

      await host.attachTransport(pair.host, role: PlayMode.multiplayerHost);
      await guest.attachTransport(pair.client, role: PlayMode.multiplayerClient);
      pair.client.connectImmediate();
      await Future<void>.delayed(const Duration(milliseconds: 80));

      // Both players should know each other's profiles and pre-existing stats without creating duplicates
      expect(host.rankingStore.playerById('beatriz'), isNotNull);
      expect(guest.rankingStore.playerById('carlos'), isNotNull);
      expect(
        guest.rankingStore.playerById('carlos')!.statsFor(GameId.checkers).wins,
        1,
      );
      expect(host.rankingStore.playerById('robo'), isNull);

      host.setSelectedGame(GameId.battleship, broadcast: true);
      final cfgFuture = guest.matchStartStream.first;
      final hostCfg = await host.startMultiplayerMatch();
      final guestCfg = await cfgFuture;

      expect(hostCfg.isHumanPlayer(PlayerSide.p1), isTrue);
      expect(hostCfg.isHumanPlayer(PlayerSide.p2), isTrue);
      expect(hostCfg.playerIdFor(PlayerSide.p1), 'carlos');
      expect(hostCfg.playerIdFor(PlayerSide.p2), 'beatriz');

      await host.recordCompletedMatch(
        config: hostCfg,
        winnerSide: PlayerSide.p2,
        isDraw: false,
      );
      await guest.recordCompletedMatch(
        config: guestCfg,
        winnerSide: PlayerSide.p2,
        isDraw: false,
      );

      expect(
        host.rankingStore.playerById('beatriz')!.statsFor(GameId.battleship).wins,
        1,
      );
      expect(
        guest.rankingStore.playerById('beatriz')!.statsFor(GameId.battleship).rankingPoints,
        3,
      );
      expect(
        host.rankingStore.headToHeadBetween('carlos', 'beatriz')!.winsFor('beatriz'),
        1,
      );
    });

    test('never saves simulated Lobby bots into RankingStore', () async {
      final session = SessionController(
        rankingPersistence: InMemoryRankingPersistence(),
      );
      session.setPlayerName('Lucas');
      addTearDown(() async {
        await session.closeTransport(notify: false);
        session.dispose();
      });

      await session.startSimulatedSession(totalPlayers: 4);
      await Future<void>.delayed(const Duration(milliseconds: 220));

      expect(session.roomPlayers.length, 4);
      expect(session.roomPlayers.where((p) => p.isBot).length, 3);
      expect(session.rankingStore.players.length, 1);
      expect(session.rankingStore.playerById('robo_bia'), isNull);
      expect(session.rankingStore.playerById('robo_leo'), isNull);
      expect(session.rankingStore.playerById('robo_mel'), isNull);

      final cfg = await session.startMultiplayerMatch();
      await session.recordCompletedMatch(
        config: cfg,
        winnerSide: PlayerSide.p1,
        isDraw: false,
      );

      // Still only Lucas in RankingStore and 0 H2H rivals (bots excluded)
      expect(session.rankingStore.players.length, 1);
      expect(session.rankingStore.rivalsOf('lucas'), isEmpty);
      expect(
        session.rankingStore.playerById('lucas')!.statsFor(cfg.gameId).wins,
        1,
      );
    });
  });
}

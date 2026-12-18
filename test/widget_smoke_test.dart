import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/audio/retro_sfx.dart';
import 'package:retrolink_arcade/core/ranking/ranking_persistence.dart';
import 'package:retrolink_arcade/core/session/session_controller.dart';
import 'package:retrolink_arcade/core/transport/protocol.dart';
import 'package:retrolink_arcade/features/home/home_screen.dart';
import 'package:retrolink_arcade/main.dart';

void main() {
  setUpAll(() {
    RetroSfx.testMode = true;
  });

  void configurePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets(
      'Home Hub renders clean Light Mode, 9 games, 2-4P selector, and toggles Dark Mode without overflow',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(session.dispose);

    await tester.pumpWidget(RetroLinkApp(session: session));
    await tester.pump(const Duration(milliseconds: 100));

    expect(session.darkMode, isFalse);
    expect(find.text('Jogos Clássicos'), findsOneWidget);
    expect(find.text('Via Bluetooth'), findsOneWidget);
    expect(find.text('Via Wi-Fi / Roteador'), findsOneWidget);
    expect(find.text('Contra o Robô'), findsOneWidget);
    expect(find.text('Mesmo Celular'), findsOneWidget);
    expect(find.text('Todos (9)'), findsOneWidget);
    expect(find.text('Até 4P (4)'), findsOneWidget);
    expect(find.text('2P (5)'), findsOneWidget);

    for (final game in GameId.values) {
      expect(find.text(game.title), findsOneWidget);
    }

    // Filter to 4-player games only and toggle player count
    await tester.tap(find.text('Até 4P (4)'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Ludo'), findsOneWidget);
    expect(find.text('Dominó'), findsOneWidget);
    expect(find.text('Pontos e Caixas'), findsOneWidget);
    expect(find.text('Memória'), findsOneWidget);
    expect(find.text('Pong'), findsNothing);

    await tester.ensureVisible(find.text('3P'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('3P'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.localPlayerCount, 3);

    // Toggle dark mode cleanly
    await tester.ensureVisible(find.byTooltip('Modo escuro'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Modo escuro'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.darkMode, isTrue);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Lobby 4P Simulator connects 4 seats, toggles ready, and prepares match cleanly',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(() async {
      await session.closeTransport(notify: false);
      session.dispose();
    });

    await tester.pumpWidget(RetroLinkApp(session: session));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Via Wi-Fi / Roteador'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Jogar Juntos'), findsOneWidget);

    await tester.tap(find.text('Simulador'));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Conectar Simulador (4 P)'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    expect(session.isConnected, isTrue);
    expect(session.roomPlayers.length, 4);
    expect(find.text('Sala (4/4 • Simulador)'), findsOneWidget);
    expect(find.text('Robô Bia'), findsOneWidget);
    expect(find.text('Robô Léo'), findsOneWidget);
    expect(find.text('Robô Mel'), findsOneWidget);
    expect(find.text('Ranking da Sala • Ludo'), findsOneWidget);
    expect(find.text('Estou Pronto'), findsOneWidget);
    expect(find.text('Começar Jogo'), findsOneWidget);

    await tester.ensureVisible(find.text('Estou Pronto'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Estou Pronto'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pronto ✓'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('All 9 classic games render and interact cleanly at 390x844',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(session.dispose);

    // 1. Batalha Naval
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.battleship, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Batalha Naval'), findsOneWidget);
    await tester.tap(find.text('Auto'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Pronto!'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Radar Inimigo'), findsOneWidget);

    // 2. Damas
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.checkers, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Damas'), findsOneWidget);

    // 3. Jogo da Velha
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.tictactoe, PlayMode.local2P),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Jogo da Velha'), findsOneWidget);

    // 4. Ligue 4
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.connect4, PlayMode.local2P),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Ligue 4'), findsOneWidget);

    // 5. Pong
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.pong, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Pong'), findsOneWidget);

    // 6. Ludo (4P)
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(
          GameId.ludo,
          PlayMode.local2P,
          playerCount: 4,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Ludo'), findsOneWidget);
    expect(find.text('Rolar Dado'), findsOneWidget);

    // 7. Dominó (4P)
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(
          GameId.domino,
          PlayMode.local2P,
          playerCount: 4,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Dominó'), findsOneWidget);
    await tester.tap(find.text('Mostrar minhas pedras'));
    await tester.pump(const Duration(milliseconds: 100));

    // 8. Pontos e Caixas (4P)
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(
          GameId.dotsAndBoxes,
          PlayMode.local2P,
          playerCount: 4,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pontos e Caixas'), findsOneWidget);

    // 9. Memória (4P)
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(
          GameId.memory,
          PlayMode.local2P,
          playerCount: 4,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Memória'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'RankingScreen opens from Home, creates Maria, and renders all 3 tabs cleanly at 390x844',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController(
      rankingPersistence: InMemoryRankingPersistence(),
    );
    addTearDown(session.dispose);

    await tester.pumpWidget(RetroLinkApp(session: session));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Ranking & Amigos (1)'), findsOneWidget);
    await tester.tap(find.text('Ranking & Amigos (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Ranking e Jogadores'), findsOneWidget);
    expect(find.text('Classificação'), findsOneWidget);
    expect(find.text('Confrontos'), findsOneWidget);
    expect(find.text('Jogadores'), findsOneWidget);

    // Switch to Jogadores tab and add Maria
    await tester.tap(find.text('Jogadores'));
    await tester.pumpAndSettle();
    expect(find.text('+ Novo Jogador'), findsOneWidget);

    await tester.tap(find.text('+ Novo Jogador'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Maria');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(find.text('Maria'), findsOneWidget);

    // Check Confrontos tab renders Player A vs Player B cleanly at 390x844
    await tester.tap(find.text('Confrontos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Placar Direto'), findsOneWidget);

    // Return to Classificação tab and check Game filter bar + both players
    await tester.tap(find.text('Classificação'));
    await tester.pumpAndSettle();
    expect(find.text('Maria'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Completing local TicTacToe match records result, shows Salvo no Ranking, and updates H2H',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController(
      rankingPersistence: InMemoryRankingPersistence(),
    );
    session.setPlayerName('Lucas');
    final maria = session.rankingStore.createOrUpdatePlayer(
      name: 'Maria',
      colorValue: 0xFFE11D48,
    );
    session.rankingStore.setLocalSeatPlayer(1, maria.id);
    addTearDown(session.dispose);

    final config =
        session.buildLocalMatchConfig(GameId.tictactoe, PlayMode.local2P);
    await tester.pumpWidget(MaterialApp(
      home: buildGameScreen(session, config),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    // P1 plays (0, 1, 2) top row while P2 plays (3, 4)
    await tester.tap(find.byKey(const ValueKey<String>('ttt_cell_0')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const ValueKey<String>('ttt_cell_3')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const ValueKey<String>('ttt_cell_1')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const ValueKey<String>('ttt_cell_4')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const ValueKey<String>('ttt_cell_2')));
    await tester.pumpAndSettle();

    expect(find.text('Salvo no Ranking'), findsOneWidget);
    expect(
      session.rankingStore.playerById('lucas')!.statsFor(GameId.tictactoe).wins,
      1,
    );
    expect(
      session.rankingStore.playerById('maria')!.statsFor(GameId.tictactoe).losses,
      1,
    );
    final h2h = session.rankingStore.headToHeadBetween('lucas', 'maria')!;
    expect(h2h.winsFor('lucas', game: GameId.tictactoe), 1);
    expect(tester.takeException(), isNull);
  });
}

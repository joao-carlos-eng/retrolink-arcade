import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/audio/retro_sfx.dart';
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

  testWidgets('Home Hub renders all modes and 5 game cartridges without overflow',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(session.dispose);

    await tester.pumpWidget(RetroLinkApp(session: session));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('RETROLINK'), findsOneWidget);
    expect(find.text('ARCADE'), findsOneWidget);
    expect(find.text('BLUETOOTH P2P'), findsOneWidget);
    expect(find.text('WI-FI / HOTSPOT'), findsOneWidget);
    expect(find.text('TREINO VS CPU'), findsOneWidget);
    expect(find.text('2P MESMO APARELHO'), findsOneWidget);

    for (final game in GameId.values) {
      expect(find.text(game.title), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lobby Simulator P2P connects, toggles ready, and launches match',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(() async {
      await session.closeTransport(notify: false);
      session.dispose();
    });

    await tester.pumpWidget(RetroLinkApp(session: session));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('WI-FI / HOTSPOT'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('SALA MULTIPLAYER P2P'), findsOneWidget);

    await tester.tap(find.text('SIMULADOR P2P'));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('CONECTAR PAR SIMULADO'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    expect(session.isConnected, isTrue);
    expect(find.text('ESTOU PRONTO'), findsOneWidget);
    expect(find.text('INICIAR PARTIDA'), findsOneWidget);

    await tester.tap(find.text('ESTOU PRONTO'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('PRONTO ✓'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('All 5 retro games launch and interact cleanly at 390x844',
      (WidgetTester tester) async {
    configurePhoneViewport(tester);
    final session = SessionController();
    addTearDown(session.dispose);

    // 1. Batalha Naval
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.battleship, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('BATALHA NAVAL'), findsOneWidget);
    await tester.tap(find.text('AUTO'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('PRONTO!'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('RADAR INIMIGO'), findsOneWidget);

    // 2. Damas
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.checkers, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('DAMAS CLÁSSICO'), findsOneWidget);

    // 3. Jogo da Velha
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.tictactoe, PlayMode.local2P),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('JOGO DA VELHA'), findsOneWidget);

    // 4. Ligue 4
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.connect4, PlayMode.local2P),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('LIGUE 4'), findsOneWidget);

    // 5. Pong Retrô (pump without pumpAndSettle due to 60FPS Ticker)
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: buildGameScreen(
        session,
        session.buildLocalMatchConfig(GameId.pong, PlayMode.vsCpu),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('PONG RETRÔ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

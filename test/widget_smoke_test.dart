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

  testWidgets('Home Hub renders clean Light Mode and toggles Dark Mode without overflow',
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
    expect(find.text('2 no Mesmo Celular'), findsOneWidget);

    for (final game in GameId.values) {
      expect(find.text(game.title), findsOneWidget);
    }

    // Toggle dark mode cleanly
    await tester.tap(find.byTooltip('Modo escuro'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.darkMode, isTrue);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Lobby Simulator connects, toggles ready, and prepares match cleanly',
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

    await tester.tap(find.text('Conectar Simulador'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    expect(session.isConnected, isTrue);
    expect(find.text('Estou Pronto'), findsOneWidget);
    expect(find.text('Começar Jogo'), findsOneWidget);

    await tester.tap(find.text('Estou Pronto'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pronto ✓'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('All 5 classic games render and interact cleanly at 390x844',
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
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/audio/chiptune_synth.dart';
import 'package:retrolink_arcade/core/audio/retro_sfx.dart';
import 'package:retrolink_arcade/core/session/session_controller.dart';
import 'package:retrolink_arcade/core/transport/bluetooth_transport.dart';
import 'package:retrolink_arcade/core/transport/game_transport.dart';
import 'package:retrolink_arcade/core/transport/lan_transport.dart';
import 'package:retrolink_arcade/core/transport/loopback_transport.dart';
import 'package:retrolink_arcade/core/transport/protocol.dart';
import 'package:retrolink_arcade/core/transport/room_code.dart';

void main() {
  setUpAll(() {
    RetroSfx.testMode = true;
  });

  group('ProtocolMessage', () {
    test('encodes and decodes every message type cleanly', () {
      for (final type in MessageType.values) {
        final msg = ProtocolMessage.create(
          type: type,
          seq: 42,
          payload: <String, dynamic>{'sample': 'valor', 'num': 7},
        );
        final decoded = ProtocolMessage.tryDecode(msg.encode());
        expect(decoded, isNotNull);
        expect(decoded!.v, ProtocolMessage.currentVersion);
        expect(decoded.type, type);
        expect(decoded.seq, 42);
        expect(decoded.payload['sample'], 'valor');
        expect(decoded.payload['num'], 7);
      }
    });

    test('returns null on malformed or unknown wire strings', () {
      expect(ProtocolMessage.tryDecode(''), isNull);
      expect(ProtocolMessage.tryDecode('{not valid json'), isNull);
      expect(ProtocolMessage.tryDecode('{"type": "unknown_op"}'), isNull);
      expect(ProtocolMessage.tryDecode('[]'), isNull);
    });
  });

  group('RoomCodeCodec', () {
    test('encodes and parses default and custom ports and URIs', () {
      final code = RoomCodeCodec.encode('192.168.43.1');
      expect(code, 'RL-C0A8-2B01');
      expect(
        RoomCodeCodec.parse(code),
        const ParsedRoomTarget(host: '192.168.43.1', port: 45455),
      );
      expect(
        RoomCodeCodec.parse('rl-c0a8-2b01:46000'),
        const ParsedRoomTarget(host: '192.168.43.1', port: 46000),
      );
      expect(
        RoomCodeCodec.parse('10.0.0.25'),
        const ParsedRoomTarget(host: '10.0.0.25', port: 45455),
      );
      expect(
        RoomCodeCodec.parse('retrolink://192.168.0.15:45500'),
        const ParsedRoomTarget(host: '192.168.0.15', port: 45500),
      );
      expect(RoomCodeCodec.parse('999.1.2.3'), isNull);
      expect(RoomCodeCodec.parse('RL-ZZZZ-0000'), isNull);
    });
  });

  group('ChiptuneSynth', () {
    test('generates valid RIFF WAVE buffers for all retro sounds', () {
      for (final s in RetroSound.values) {
        final wav = ChiptuneSynth.generateWav(s);
        expect(wav.length, greaterThan(44));
        expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      }
    });
  });

  group('LanTransport TCP loopback', () {
    test('connects host and client on 127.0.0.1 and exchanges framed messages', () async {
      final host = LanTransport(
        tcpPort: 0,
        enableUdpDiscovery: false,
        bindIp: '127.0.0.1',
      );
      final client = LanTransport(
        tcpPort: 0,
        enableUdpDiscovery: false,
      );
      addTearDown(() async {
        await client.dispose();
        await host.dispose();
      });

      final hostReceived = <String>[];
      final clientReceived = <String>[];
      final sub1 = host.incomingMessages.listen(hostReceived.add);
      final sub2 = client.incomingMessages.listen(clientReceived.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      await host.startHosting(playerName: 'Host', gameTitle: 'Damas');
      final port = host.boundPort;
      expect(port, isNotNull);
      expect(port, greaterThan(0));

      final hostConnected = host.connectionStateStream
          .firstWhere((s) => s == TransportConnectionState.connected);

      await client.connectByAddress('127.0.0.1', port: port);
      await hostConnected;

      final msg1 = ProtocolMessage.create(
        type: MessageType.hello,
        seq: 1,
        payload: const <String, dynamic>{'name': 'Cliente_BR'},
      ).encode();
      final msg2 = ProtocolMessage.create(
        type: MessageType.move,
        seq: 2,
        payload: const <String, dynamic>{'index': 4},
      ).encode();

      await client.send(msg1);
      await host.send(msg2);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(hostReceived, contains(msg1));
      expect(clientReceived, contains(msg2));
    });
  });

  group('SessionController P2P handshake & match sync', () {
    test('completes handshake, game select, ready, and startMatch over LoopbackTransport', () async {
      final pair = LoopbackTransport.createPair(latency: Duration.zero);
      final hostSession = SessionController()..setPlayerName('Host_P1');
      final guestSession = SessionController()..setPlayerName('Guest_P2');
      addTearDown(() async {
        await hostSession.closeTransport(notify: false);
        await guestSession.closeTransport(notify: false);
        hostSession.dispose();
        guestSession.dispose();
      });

      await hostSession.attachTransport(pair.host, role: PlayMode.multiplayerHost);
      await guestSession.attachTransport(pair.client, role: PlayMode.multiplayerClient);

      pair.client.connectImmediate();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(hostSession.isConnected, isTrue);
      expect(guestSession.isConnected, isTrue);
      expect(hostSession.remotePlayerName, 'Guest_P2');
      expect(guestSession.remotePlayerName, 'Host_P1');

      hostSession.setSelectedGame(GameId.connect4, broadcast: true);
      guestSession.toggleReady();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(guestSession.selectedGame, GameId.connect4);
      expect(hostSession.remoteReady, isTrue);

      final guestStartFuture = guestSession.matchStartStream.first;
      final hostConfig = await hostSession.startMultiplayerMatch();
      final guestConfig = await guestStartFuture;

      expect(guestConfig.gameId, GameId.connect4);
      expect(guestConfig.seed, hostConfig.seed);
      expect(guestConfig.localSide, PlayerSide.p2);
    });
  });

  group('BluetoothTransport & SessionController Bluetooth P2P', () {
    const btMethodChannel = MethodChannel('com.retrolink.arcade/bluetooth');
    const btEventChannel =
        MethodChannel('com.retrolink.arcade/bluetooth_events');

    test(
        'refreshEnvironmentStatus and idle dispose never invoke disconnect, and local name is populated',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];

      messenger.setMockMethodCallHandler(btMethodChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'isAvailable':
            return true;
          case 'isEnabled':
            return true;
          case 'getLocalName':
            return 'Galaxy A54';
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(btMethodChannel, null));

      final session = SessionController();
      addTearDown(session.dispose);

      await session.refreshEnvironmentStatus();

      expect(session.bluetoothAvailable, isTrue);
      expect(session.bluetoothEnabled, isTrue);
      expect(session.bluetoothLocalName, 'Galaxy A54');
      expect(calls, containsAll(<String>['isAvailable', 'isEnabled', 'getLocalName']));
      expect(calls, isNot(contains('disconnect')));

      final idleBt = BluetoothTransport();
      await idleBt.dispose();
      expect(calls, isNot(contains('disconnect')));
    });

    test(
        'startBluetoothDiscovery loads bonded devices, sorts peers, and routes native errors to lastTransportError',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];

      messenger.setMockMethodCallHandler(btEventChannel, (call) async => null);
      messenger.setMockMethodCallHandler(btMethodChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'isAvailable':
          case 'requestPermissions':
          case 'isEnabled':
          case 'startDiscovery':
          case 'stopDiscovery':
          case 'disconnect':
            return true;
          case 'getLocalName':
            return 'Pixel Amigo';
          case 'getBondedDevices':
            return <Map<String, dynamic>>[
              <String, dynamic>{
                'id': '11:22:33:44:55:66',
                'name': 'Moto G Pareado',
                'address': '11:22:33:44:55:66',
                'bonded': true,
              },
            ];
          default:
            return null;
        }
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(btMethodChannel, null);
        messenger.setMockMethodCallHandler(btEventChannel, null);
      });

      final session = SessionController();
      addTearDown(() async {
        await session.closeTransport(notify: false);
        session.dispose();
      });

      await session.startBluetoothDiscovery();

      expect(calls, containsAll(<String>['getBondedDevices', 'startDiscovery']));
      expect(session.discoveredPeers.length, 1);
      expect(session.discoveredPeers.first.name, 'Moto G Pareado');
      expect(session.discoveredPeers.first.bonded, isTrue);

      const codec = StandardMethodCodec();
      await messenger.handlePlatformMessage(
        'com.retrolink.arcade/bluetooth_events',
        codec.encodeSuccessEnvelope(<String, dynamic>{
          'event': 'peer_found',
          'id': 'AA:BB:CC:DD:EE:01',
          'name': 'AA:BB:CC:DD:EE:01',
          'address': 'AA:BB:CC:DD:EE:01',
          'bonded': false,
        }),
        (_) {},
      );
      await messenger.handlePlatformMessage(
        'com.retrolink.arcade/bluetooth_events',
        codec.encodeSuccessEnvelope(<String, dynamic>{
          'event': 'peer_found',
          'id': 'AA:BB:CC:DD:EE:02',
          'name': 'Redmi Note',
          'address': 'AA:BB:CC:DD:EE:02',
          'bonded': false,
        }),
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        session.discoveredPeers.map((p) => p.name).toList(),
        <String>['Moto G Pareado', 'Redmi Note', 'AA:BB:CC:DD:EE:01'],
      );

      await messenger.handlePlatformMessage(
        'com.retrolink.arcade/bluetooth_events',
        codec.encodeSuccessEnvelope(<String, dynamic>{
          'event': 'error',
          'message': 'Falha ao conectar em Redmi Note.',
        }),
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(session.lastTransportError, 'Falha ao conectar em Redmi Note.');
      session.clearError();
      expect(session.lastTransportError, isNull);
    });
  });

  group('4-player Star-Topology LAN & SessionController Hub', () {
    test('LanTransport hosts 3 simultaneous TCP clients with broadcast and targeted send', () async {
      final host = LanTransport(
        tcpPort: 0,
        enableUdpDiscovery: false,
        bindIp: '127.0.0.1',
      );
      final clients = List<LanTransport>.generate(
        3,
        (_) => LanTransport(tcpPort: 0, enableUdpDiscovery: false),
      );
      addTearDown(() async {
        for (final c in clients) {
          await c.dispose();
        }
        await host.dispose();
      });

      final hostInbox = <IncomingPeerMessage>[];
      final clientInboxes = List<List<String>>.generate(3, (_) => <String>[]);
      final subHost = host.incomingPeerMessages.listen(hostInbox.add);
      final subClients = <dynamic>[
        for (var i = 0; i < 3; i++)
          clients[i].incomingMessages.listen(clientInboxes[i].add),
      ];
      addTearDown(() async {
        await subHost.cancel();
        for (final s in subClients) {
          await s.cancel();
        }
      });

      await host.startHosting(playerName: 'Host', gameTitle: 'Ludo');
      final port = host.boundPort!;
      for (final c in clients) {
        await c.connectByAddress('127.0.0.1', port: port);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(host.connectedPeerCount, 3);

      // Broadcast reaches all 3 clients
      await host.send('broadcast_ping');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      for (var i = 0; i < 3; i++) {
        expect(clientInboxes[i], contains('broadcast_ping'));
      }

      // Each client sends a unique tag so we know its assigned host peerId
      for (var i = 0; i < 3; i++) {
        await clients[i].send('from_c$i');
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(hostInbox.length, 3);

      final c1Msg = hostInbox.firstWhere((m) => m.data == 'from_c1');
      await host.sendExceptPeer(c1Msg.peerId, 'relay_except_c1');
      await host.sendToPeer(c1Msg.peerId, 'only_c1');
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(clientInboxes[0], contains('relay_except_c1'));
      expect(clientInboxes[2], contains('relay_except_c1'));
      expect(clientInboxes[1], isNot(contains('relay_except_c1')));
      expect(clientInboxes[1], contains('only_c1'));

      // Disconnecting one guest keeps remaining 2 active
      await clients[2].disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(host.connectedPeerCount, 2);
      expect(host.currentState, TransportConnectionState.connected);
    });

    test('SessionController synchronizes 4 players, roomState, startMatch, and relays moves via star hub', () async {
      final hub = LoopbackTransport.createHub(
        guestCount: 3,
        latency: Duration.zero,
      );
      final host = SessionController()..setPlayerName('Ana');
      final guests = List<SessionController>.generate(
        3,
        (i) => SessionController()..setPlayerName('Jog${i + 2}'),
      );
      addTearDown(() async {
        await host.closeTransport(notify: false);
        for (final g in guests) {
          await g.closeTransport(notify: false);
          g.dispose();
        }
        host.dispose();
      });

      await host.attachTransport(hub.host, role: PlayMode.multiplayerHost);
      for (var i = 0; i < 3; i++) {
        await guests[i].attachTransport(
          hub.guests[i],
          role: PlayMode.multiplayerClient,
        );
      }

      for (final g in hub.guests) {
        g.connectImmediate();
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(host.roomPlayers.length, 4);
      expect(host.selectedGame, GameId.ludo); // Auto-switched to 4P game!
      expect(guests[0].localSide, PlayerSide.p2);
      expect(guests[1].localSide, PlayerSide.p3);
      expect(guests[2].localSide, PlayerSide.p4);

      host.setSelectedGame(GameId.domino, broadcast: true);
      for (final g in guests) {
        g.toggleReady();
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));

      for (final g in guests) {
        expect(g.selectedGame, GameId.domino);
        expect(g.roomPlayers.length, 4);
      }
      expect(host.roomPlayers.where((p) => p.ready).length, 3);

      final matchFutures = guests.map((g) => g.matchStartStream.first).toList();
      final hostCfg = await host.startMultiplayerMatch();
      final guestCfgs = await Future.wait(matchFutures);

      expect(hostCfg.playerCount, 4);
      for (var i = 0; i < 3; i++) {
        expect(guestCfgs[i].gameId, GameId.domino);
        expect(guestCfgs[i].playerCount, 4);
        expect(guestCfgs[i].seed, hostCfg.seed);
      }

      // Move sent by P3 (guests[1]) relays to Host, P2, and P4 cleanly
      final hostMoves = <ProtocolMessage>[];
      final p2Moves = <ProtocolMessage>[];
      final p4Moves = <ProtocolMessage>[];
      final s1 = host.messageStream.listen(hostMoves.add);
      final s2 = guests[0].messageStream.listen(p2Moves.add);
      final s3 = guests[2].messageStream.listen(p4Moves.add);
      addTearDown(() async {
        await s1.cancel();
        await s2.cancel();
        await s3.cancel();
      });

      await guests[1].sendMessage(
        MessageType.move,
        payload: const <String, dynamic>{'action': 'play', 'tileId': '6_6'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(hostMoves.length, 1);
      expect(p2Moves.length, 1);
      expect(p4Moves.length, 1);
      expect(p4Moves.first.payload['tileId'], '6_6');
    });
  });
}

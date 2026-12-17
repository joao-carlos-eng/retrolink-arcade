import 'package:flutter_test/flutter_test.dart';
import 'package:retrolink_arcade/core/audio/chiptune_synth.dart';
import 'package:retrolink_arcade/core/audio/retro_sfx.dart';
import 'package:retrolink_arcade/core/session/session_controller.dart';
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
}

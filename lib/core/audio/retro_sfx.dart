import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import 'chiptune_synth.dart';

class RetroSfx {
  RetroSfx._();

  static bool testMode = false;
  static bool enabled = true;

  static final Map<RetroSound, Uint8List> _cache = <RetroSound, Uint8List>{};
  static AudioPlayer? _player;
  static AudioPlayer? _secondaryPlayer;
  static bool _useSecondary = false;

  static void play(RetroSound sound) {
    if (!enabled || testMode) return;
    try {
      final bytes = _cache.putIfAbsent(sound, () => ChiptuneSynth.generateWav(sound));
      final player = _nextPlayer();
      if (player == null) return;
      player.play(BytesSource(bytes, mimeType: 'audio/wav'), volume: 0.65);
    } catch (_) {
      // Ignore platform audio failures safely so gameplay never stalls.
    }
  }

  static AudioPlayer? _nextPlayer() {
    try {
      _player ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      _secondaryPlayer ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      _useSecondary = !_useSecondary;
      return _useSecondary ? _secondaryPlayer : _player;
    } catch (_) {
      return null;
    }
  }

  static Future<void> dispose() async {
    try {
      await _player?.dispose();
      await _secondaryPlayer?.dispose();
    } catch (_) {}
    _player = null;
    _secondaryPlayer = null;
  }
}

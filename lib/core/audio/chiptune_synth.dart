import 'dart:math' as math;
import 'dart:typed_data';

enum RetroSound {
  tap,
  move,
  drop,
  hit,
  splash,
  sunk,
  capture,
  king,
  paddle,
  wall,
  score,
  win,
  lose,
  connect,
}

enum _WaveType { square, triangle, noise }

class _ToneStep {
  final double freq;
  final double durationSec;
  final _WaveType wave;
  final double volume;
  final double slideToFreq;

  const _ToneStep(
    this.freq,
    this.durationSec, {
    this.wave = _WaveType.square,
    this.volume = 0.35,
    this.slideToFreq = 0,
  });
}

class ChiptuneSynth {
  ChiptuneSynth._();

  static const int sampleRate = 22050;

  static Uint8List generateWav(RetroSound sound) {
    final steps = _stepsFor(sound);
    final pcmSamples = _synthesize(steps);
    return _encodeWav(pcmSamples);
  }

  static List<_ToneStep> _stepsFor(RetroSound sound) {
    switch (sound) {
      case RetroSound.tap:
        return const [_ToneStep(720, 0.045, volume: 0.22)];
      case RetroSound.move:
        return const [_ToneStep(440, 0.055, wave: _WaveType.triangle, volume: 0.26)];
      case RetroSound.drop:
        return const [
          _ToneStep(520, 0.07, slideToFreq: 210, wave: _WaveType.triangle, volume: 0.3),
        ];
      case RetroSound.hit:
        return const [
          _ToneStep(280, 0.08, wave: _WaveType.noise, volume: 0.4),
          _ToneStep(160, 0.12, slideToFreq: 75, volume: 0.35),
        ];
      case RetroSound.splash:
        return const [
          _ToneStep(320, 0.09, wave: _WaveType.noise, volume: 0.22),
          _ToneStep(210, 0.07, wave: _WaveType.triangle, volume: 0.18),
        ];
      case RetroSound.sunk:
        return const [
          _ToneStep(320, 0.10, wave: _WaveType.noise, volume: 0.42),
          _ToneStep(220, 0.09, volume: 0.34),
          _ToneStep(150, 0.16, slideToFreq: 65, volume: 0.38),
        ];
      case RetroSound.capture:
        return const [
          _ToneStep(360, 0.06, volume: 0.3),
          _ToneStep(580, 0.08, volume: 0.32),
        ];
      case RetroSound.king:
        return const [
          _ToneStep(523.25, 0.07, volume: 0.3),
          _ToneStep(659.25, 0.07, volume: 0.3),
          _ToneStep(783.99, 0.08, volume: 0.32),
          _ToneStep(1046.5, 0.14, volume: 0.34),
        ];
      case RetroSound.paddle:
        return const [_ToneStep(587.33, 0.045, volume: 0.28)];
      case RetroSound.wall:
        return const [_ToneStep(330, 0.04, wave: _WaveType.triangle, volume: 0.25)];
      case RetroSound.score:
        return const [
          _ToneStep(440, 0.08, volume: 0.3),
          _ToneStep(660, 0.11, volume: 0.32),
        ];
      case RetroSound.win:
        return const [
          _ToneStep(523.25, 0.09, volume: 0.32),
          _ToneStep(659.25, 0.09, volume: 0.32),
          _ToneStep(783.99, 0.09, volume: 0.32),
          _ToneStep(1046.5, 0.22, volume: 0.36),
        ];
      case RetroSound.lose:
        return const [
          _ToneStep(392.0, 0.11, volume: 0.3),
          _ToneStep(349.23, 0.11, volume: 0.3),
          _ToneStep(311.13, 0.12, volume: 0.3),
          _ToneStep(261.63, 0.24, slideToFreq: 196.0, volume: 0.32),
        ];
      case RetroSound.connect:
        return const [
          _ToneStep(440, 0.06, volume: 0.26),
          _ToneStep(554.37, 0.06, volume: 0.28),
          _ToneStep(880, 0.12, volume: 0.3),
        ];
    }
  }

  static Int16List _synthesize(List<_ToneStep> steps) {
    final totalSamples = steps.fold<int>(
      0,
      (sum, step) => sum + math.max(1, (step.durationSec * sampleRate).round()),
    );
    final buffer = Int16List(totalSamples);
    final rng = math.Random(42);
    var cursor = 0;

    for (final step in steps) {
      final count = math.max(1, (step.durationSec * sampleRate).round());
      final endFreq = step.slideToFreq > 0 ? step.slideToFreq : step.freq;
      double phase = 0;

      for (var i = 0; i < count; i++) {
        final t = i / count;
        final freq = step.freq + (endFreq - step.freq) * t;
        phase += freq / sampleRate;
        final frac = phase - phase.floorToDouble();

        final double sampleVal;
        switch (step.wave) {
          case _WaveType.square:
            sampleVal = frac < 0.5 ? 1.0 : -1.0;
          case _WaveType.triangle:
            sampleVal = 1.0 - 4.0 * (frac - 0.5).abs();
          case _WaveType.noise:
            sampleVal = rng.nextDouble() * 2.0 - 1.0;
        }

        final attack = t < 0.06 ? (t / 0.06) : 1.0;
        final decay = math.pow(1.0 - t, 0.85).toDouble();
        final amp = step.volume * attack * decay * 32767.0;
        buffer[cursor++] = (sampleVal * amp).round().clamp(-32767, 32767);
      }
    }
    return buffer;
  }

  static Uint8List _encodeWav(Int16List samples) {
    final dataLength = samples.length * 2;
    final byteData = ByteData(44 + dataLength);

    void writeAscii(int offset, String text) {
      for (var i = 0; i < text.length; i++) {
        byteData.setUint8(offset + i, text.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    byteData.setUint32(4, 36 + dataLength, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little); // PCM header size
    byteData.setUint16(20, 1, Endian.little); // PCM format
    byteData.setUint16(22, 1, Endian.little); // Mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
    byteData.setUint16(32, 2, Endian.little); // Block align
    byteData.setUint16(34, 16, Endian.little); // Bits per sample
    writeAscii(36, 'data');
    byteData.setUint32(40, dataLength, Endian.little);

    for (var i = 0; i < samples.length; i++) {
      byteData.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return byteData.buffer.asUint8List();
  }
}

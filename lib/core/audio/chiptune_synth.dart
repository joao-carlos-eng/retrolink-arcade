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

enum _WaveType { sine, triangle, softNoise }

class _ToneStep {
  final double freq;
  final double durationSec;
  final _WaveType wave;
  final double volume;
  final double slideToFreq;

  const _ToneStep(
    this.freq,
    this.durationSec, {
    this.wave = _WaveType.sine,
    this.volume = 0.28,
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
        return const [_ToneStep(680, 0.035, wave: _WaveType.sine, volume: 0.18)];
      case RetroSound.move:
        return const [_ToneStep(460, 0.055, wave: _WaveType.triangle, volume: 0.22)];
      case RetroSound.drop:
        return const [
          _ToneStep(520, 0.075, slideToFreq: 260, wave: _WaveType.sine, volume: 0.26),
        ];
      case RetroSound.hit:
        return const [
          _ToneStep(240, 0.07, wave: _WaveType.softNoise, volume: 0.30),
          _ToneStep(160, 0.11, slideToFreq: 90, wave: _WaveType.triangle, volume: 0.28),
        ];
      case RetroSound.splash:
        return const [
          _ToneStep(340, 0.08, wave: _WaveType.softNoise, volume: 0.18),
          _ToneStep(240, 0.07, wave: _WaveType.sine, volume: 0.15),
        ];
      case RetroSound.sunk:
        return const [
          _ToneStep(260, 0.09, wave: _WaveType.softNoise, volume: 0.30),
          _ToneStep(220, 0.09, wave: _WaveType.triangle, volume: 0.28),
          _ToneStep(140, 0.16, slideToFreq: 80, wave: _WaveType.sine, volume: 0.28),
        ];
      case RetroSound.capture:
        return const [
          _ToneStep(440, 0.05, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(659.25, 0.075, wave: _WaveType.sine, volume: 0.26),
        ];
      case RetroSound.king:
        return const [
          _ToneStep(523.25, 0.065, wave: _WaveType.sine, volume: 0.25),
          _ToneStep(659.25, 0.065, wave: _WaveType.sine, volume: 0.25),
          _ToneStep(783.99, 0.075, wave: _WaveType.sine, volume: 0.26),
          _ToneStep(1046.5, 0.14, wave: _WaveType.sine, volume: 0.28),
        ];
      case RetroSound.paddle:
        return const [_ToneStep(620, 0.04, wave: _WaveType.sine, volume: 0.22)];
      case RetroSound.wall:
        return const [_ToneStep(360, 0.035, wave: _WaveType.triangle, volume: 0.2)];
      case RetroSound.score:
        return const [
          _ToneStep(523.25, 0.075, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(783.99, 0.11, wave: _WaveType.sine, volume: 0.26),
        ];
      case RetroSound.win:
        return const [
          _ToneStep(523.25, 0.085, wave: _WaveType.sine, volume: 0.26),
          _ToneStep(659.25, 0.085, wave: _WaveType.sine, volume: 0.26),
          _ToneStep(783.99, 0.085, wave: _WaveType.sine, volume: 0.28),
          _ToneStep(1046.5, 0.22, wave: _WaveType.sine, volume: 0.30),
        ];
      case RetroSound.lose:
        return const [
          _ToneStep(392.0, 0.10, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(349.23, 0.10, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(311.13, 0.11, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(261.63, 0.22, slideToFreq: 220.0, wave: _WaveType.sine, volume: 0.24),
        ];
      case RetroSound.connect:
        return const [
          _ToneStep(523.25, 0.055, wave: _WaveType.sine, volume: 0.22),
          _ToneStep(659.25, 0.055, wave: _WaveType.sine, volume: 0.24),
          _ToneStep(783.99, 0.11, wave: _WaveType.sine, volume: 0.26),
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
    double lowPass = 0;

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
          case _WaveType.sine:
            sampleVal = math.sin(frac * 2 * math.pi);
          case _WaveType.triangle:
            sampleVal = 1.0 - 4.0 * (frac - 0.5).abs();
          case _WaveType.softNoise:
            final rawNoise = rng.nextDouble() * 2.0 - 1.0;
            lowPass = lowPass * 0.72 + rawNoise * 0.28;
            sampleVal = lowPass;
        }

        final attack = t < 0.08 ? (t / 0.08) : 1.0;
        final decay = math.pow(1.0 - t, 1.1).toDouble();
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
    byteData.setUint32(16, 16, Endian.little);
    byteData.setUint16(20, 1, Endian.little);
    byteData.setUint16(22, 1, Endian.little);
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little);
    byteData.setUint16(32, 2, Endian.little);
    byteData.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    byteData.setUint32(40, dataLength, Endian.little);

    for (var i = 0; i < samples.length; i++) {
      byteData.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return byteData.buffer.asUint8List();
  }
}

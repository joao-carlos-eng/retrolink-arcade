class ParsedRoomTarget {
  final String host;
  final int port;

  const ParsedRoomTarget({required this.host, required this.port});

  @override
  bool operator ==(Object other) {
    return other is ParsedRoomTarget && other.host == host && other.port == port;
  }

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

class RoomCodeCodec {
  RoomCodeCodec._();

  static const int defaultPort = 45455;

  static String encode(String ipv4, {int port = defaultPort}) {
    final parts = ipv4.trim().split('.');
    if (parts.length != 4) return ipv4;
    final octets = <int>[];
    for (final p in parts) {
      final value = int.tryParse(p);
      if (value == null || value < 0 || value > 255) {
        return ipv4;
      }
      octets.add(value);
    }
    String hexByte(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();
    final hi = '${hexByte(octets[0])}${hexByte(octets[1])}';
    final lo = '${hexByte(octets[2])}${hexByte(octets[3])}';
    if (port == defaultPort) {
      return 'RL-$hi-$lo';
    }
    return 'RL-$hi-$lo:$port';
  }

  static ParsedRoomTarget? parse(String input, {int defaultPort = defaultPort}) {
    var text = input.trim();
    if (text.isEmpty) return null;

    if (text.toLowerCase().startsWith('retrolink://')) {
      final uri = Uri.tryParse(text);
      if (uri != null && uri.host.isNotEmpty) {
        final p = uri.hasPort ? uri.port : defaultPort;
        if (_isValidIpv4(uri.host)) {
          return ParsedRoomTarget(host: uri.host, port: p);
        }
      }
    }

    int port = defaultPort;
    final colonIdx = text.lastIndexOf(':');
    if (colonIdx > 0) {
      final maybePort = int.tryParse(text.substring(colonIdx + 1).trim());
      if (maybePort == null || maybePort < 1 || maybePort > 65535) {
        return null;
      }
      port = maybePort;
      text = text.substring(0, colonIdx).trim();
    }

    final upper = text.toUpperCase();
    final codeRegex = RegExp(r'^RL-([0-9A-F]{4})-([0-9A-F]{4})$');
    final match = codeRegex.firstMatch(upper);
    if (match != null) {
      final hi = match.group(1)!;
      final lo = match.group(2)!;
      final a = int.parse(hi.substring(0, 2), radix: 16);
      final b = int.parse(hi.substring(2, 4), radix: 16);
      final c = int.parse(lo.substring(0, 2), radix: 16);
      final d = int.parse(lo.substring(2, 4), radix: 16);
      return ParsedRoomTarget(host: '$a.$b.$c.$d', port: port);
    }

    if (_isValidIpv4(text)) {
      return ParsedRoomTarget(host: text, port: port);
    }
    return null;
  }

  static bool _isValidIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }
}

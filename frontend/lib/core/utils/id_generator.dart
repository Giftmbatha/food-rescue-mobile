import 'dart:math';

final Random _random = Random.secure();

/// Generate a random RFC 4122 version 4 UUID without extra dependencies.
String generateUuidV4() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int value) => value.toRadixString(16).padLeft(2, '0');

  final buffer = StringBuffer();
  for (var i = 0; i < bytes.length; i++) {
    if (i == 4 || i == 6 || i == 8 || i == 10) {
      buffer.write('-');
    }
    buffer.write(hex(bytes[i]));
  }

  return buffer.toString();
}

/// Generate a local identifier that cannot collide with server UUIDs.
String generateLocalId(String prefix) {
  final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final suffix = _random.nextInt(1 << 32).toRadixString(36);

  return '$prefix-$micros-$suffix';
}

bool isLocalId(String? value) {
  return value != null && value.startsWith('local-');
}

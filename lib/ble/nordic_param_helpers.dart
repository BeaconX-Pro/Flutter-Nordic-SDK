String hexString(List<int> bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString().toUpperCase();
}

List<int> hexToBytes(String hex) {
  final normalized = hex.replaceAll(':', '').replaceAll(' ', '');
  final bytes = <int>[];
  for (var i = 0; i < normalized.length; i += 2) {
    bytes.add(int.parse(normalized.substring(i, i + 2), radix: 16));
  }
  return bytes;
}

int bytesToInt(List<int> bytes) {
  var value = 0;
  for (final byte in bytes) {
    value = (value << 8) | (byte & 0xFF);
  }
  return value;
}

String formatMacAddress(String mac) {
  final normalized = mac.replaceAll(':', '').toUpperCase();
  if (normalized.length != 12) {
    return mac;
  }
  final parts = <String>[];
  for (var i = 0; i < 12; i += 2) {
    parts.add(normalized.substring(i, i + 2));
  }
  return parts.join(':');
}

String bytesToAscii(List<int> bytes) {
  return String.fromCharCodes(bytes.where((b) => b != 0)).trim();
}

List<int> passwordToBytes(String password) {
  final bytes = List<int>.filled(16, 0xFF);
  final source = password.codeUnits;
  for (var i = 0; i < source.length && i < 16; i++) {
    bytes[i] = source[i];
  }
  return bytes;
}

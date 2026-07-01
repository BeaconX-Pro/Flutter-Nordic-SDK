import 'dart:io';

Future<String> prepareDfuZipPath(String sourcePath) async {
  final file = File(sourcePath);
  if (!await file.exists()) {
    throw Exception('Firmware file not found');
  }
  return file.path;
}

String dfuAddressFromMac(String mac) {
  return mac;
}

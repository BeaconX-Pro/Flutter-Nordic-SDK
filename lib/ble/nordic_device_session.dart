import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/beaconx_info.dart';
import 'nordic_ble_client.dart';
import 'nordic_constants.dart';
import 'nordic_param_helpers.dart';
import 'nordic_params_key.dart';

class NordicDeviceInfo {
  const NordicDeviceInfo({
    this.manufacturer = '',
    this.model = '',
    this.productDate = '',
    this.hardwareVersion = '',
    this.firmwareVersion = '',
    this.softwareVersion = '',
    this.batteryMv = 0,
    this.mac = '',
    this.connectable = false,
    this.deviceType = 0,
    this.slotTypes = const [],
    this.lockStateHex = '',
  });

  final String manufacturer;
  final String model;
  final String productDate;
  final String hardwareVersion;
  final String firmwareVersion;
  final String softwareVersion;
  final int batteryMv;
  final String mac;
  final bool connectable;
  final int deviceType;
  final List<SlotFrameType?> slotTypes;
  final String lockStateHex;
}

class NordicDeviceSession {
  NordicDeviceSession._({
    required this.beaconInfo,
    required this.client,
    required this.deviceInfo,
    this.password = '',
  });

  final BeaconXInfo beaconInfo;
  final NordicBleClient client;
  final NordicDeviceInfo deviceInfo;
  final String password;

  static NordicDeviceSession? _active;

  static NordicDeviceSession? get active => _active;

  static Future<NordicDeviceSession> connect({
    required BeaconXInfo beaconInfo,
    String? password,
  }) async {
    final mac = beaconInfo.mac;
    final isOta = beaconInfo.isOta;
    final bluetoothDevice = BluetoothDevice.fromId(mac);
    final client = NordicBleClient();
    await client.connectWithRetry(bluetoothDevice, isOta: isOta);

    if (!isOta) {
      final lockState = await client.readLockStateHex();
      if (lockState == '00') {
        if (password == null || password.isEmpty) {
          await client.disconnect();
          throw NordicProtocolException('Password required');
        }
        await client.unlockWithPassword(password);
      }
    }

    final deviceInfo = isOta ? const NordicDeviceInfo() : await _loadDeviceInfo(client);

    final session = NordicDeviceSession._(
      beaconInfo: beaconInfo,
      client: client,
      deviceInfo: deviceInfo,
      password: password ?? '',
    );
    _active = session;
    return session;
  }

  static Future<NordicDeviceInfo> _loadDeviceInfo(NordicBleClient client) async {
    final isNew = client.isNewVersion;
    late final String manufacturer;
    late final String model;
    late final String productDate;
    late final String hardware;
    late final String firmware;
    late final String software;

    if (isNew) {
      manufacturer = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewManufacturerName)).data,
      );
      model = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewProductMode)).data,
      );
      productDate = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewProductDate)).data,
      );
      hardware = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewHardwareVersion)).data,
      );
      firmware = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewFirmwareVersion)).data,
      );
      software = bytesToAscii(
        (await client.readParam(NordicParamsKey.getNewSoftwareVersion)).data,
      );
    } else {
      manufacturer = await client.readDeviceInfoString(NordicUuids.manufacturerName);
      model = await client.readDeviceInfoString(NordicUuids.modelNumber);
      productDate = await client.readDeviceInfoString(NordicUuids.serialNumber);
      hardware = await client.readDeviceInfoString(NordicUuids.hardwareRevision);
      firmware = await client.readDeviceInfoString(NordicUuids.firmwareRevision);
      software = await client.readDeviceInfoString(NordicUuids.softwareRevision);
    }

    final macBytes = (await client.readParam(NordicParamsKey.getDeviceMac)).data;
    final mac = formatMacAddress(hexString(macBytes));
    final connectableBytes = await client.readCharacteristicRaw(NordicUuids.connectable);
    final slotTypeBytes = await client.readSlotTypes();
    final slotTypes = slotTypeBytes
        .map((b) => SlotFrameType.fromCode(b & 0xFF))
        .toList(growable: false);

    return NordicDeviceInfo(
      manufacturer: manufacturer,
      model: model,
      productDate: productDate,
      hardwareVersion: hardware,
      firmwareVersion: firmware,
      softwareVersion: software,
      batteryMv: await client.readBatteryMv(),
      mac: mac,
      connectable: connectableBytes.isNotEmpty && connectableBytes[0] == 1,
      deviceType: await client.readDeviceType(),
      slotTypes: slotTypes,
      lockStateHex: await client.readLockStateHex(),
    );
  }

  Future<void> disconnect() async {
    await client.disconnect();
    clearActiveIfMatches(this);
  }

  static void clearActiveIfMatches(NordicDeviceSession session) {
    if (_active == session) {
      _active = null;
    }
  }
}

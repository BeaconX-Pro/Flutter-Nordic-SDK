import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'nordic_constants.dart';
import 'nordic_crypto.dart';
import 'nordic_disconnect_event.dart';
import 'nordic_param_helpers.dart';
import 'nordic_params_key.dart';
import 'nordic_protocol_codec.dart';
import 'nordic_slot_codec.dart';
import '../models/slot_data.dart';

enum NordicOrderType { read, write, writeNoResponse }

class NordicBleClient {
  final Map<String, BluetoothCharacteristic> _characteristics = {};
  final Map<String, StreamSubscription<List<int>>> _notifySubscriptions = {};
  final Map<String, Completer<List<int>>> _pendingRequests = {};
  final _disconnectController = StreamController<NordicDisconnectEvent>.broadcast();
  final _lockTimeoutController = StreamController<NordicLockTimeoutEvent>.broadcast();
  final _thNotifyController = StreamController<List<int>>.broadcast();
  final _storeNotifyController = StreamController<List<int>>.broadcast();
  final _axisNotifyController = StreamController<List<int>>.broadcast();
  final _lightNotifyController = StreamController<List<int>>.broadcast();
  final _lightCurrentController = StreamController<List<int>>.broadcast();
  StreamSubscription<BluetoothConnectionState>? _connectionStateSubscription;
  Future<void> _requestChain = Future<void>.value();

  BluetoothDevice? _device;
  bool _isOtaMode = false;

  Stream<NordicDisconnectEvent> get disconnectEvents => _disconnectController.stream;
  Stream<NordicLockTimeoutEvent> get lockTimeoutEvents => _lockTimeoutController.stream;
  Stream<List<int>> get thNotifyEvents => _thNotifyController.stream;
  Stream<List<int>> get storeNotifyEvents => _storeNotifyController.stream;
  Stream<List<int>> get axisNotifyEvents => _axisNotifyController.stream;
  Stream<List<int>> get lightNotifyEvents => _lightNotifyController.stream;
  Stream<List<int>> get lightCurrentEvents => _lightCurrentController.stream;

  BluetoothDevice? get device => _device;
  bool get isConnected => _device?.isConnected ?? false;
  bool get isOtaMode => _isOtaMode;
  bool get isNewVersion => _characteristics[NordicUuids.modelNumber] == null;

  Future<void> connectWithRetry(BluetoothDevice device, {bool isOta = false}) async {
    _device = device;
    _isOtaMode = isOta;
    final deadline = DateTime.now().add(NordicProtocolConstants.connectTotalTimeout);
    Object? lastError;

    for (var attempt = 0; attempt < NordicProtocolConstants.connectMaxAttempts; attempt++) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException(
          'Connection timed out after ${NordicProtocolConstants.connectTotalTimeout.inSeconds}s',
        );
      }

      try {
        if (device.isConnected) {
          await device.disconnect();
        }
        await device.connect(timeout: remaining, autoConnect: false);
        if (Platform.isAndroid) {
          await device.requestMtu(247);
        }
        await _discoverServices(device);
        if (!_isOtaMode) {
          await _enableCoreNotifications();
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        _listenConnectionState(device);
        return;
      } catch (error) {
        lastError = error;
        debugPrint('[BXP-Nordic] connect attempt ${attempt + 1} failed: $error');
        if (attempt < NordicProtocolConstants.connectMaxAttempts - 1) {
          await Future<void>.delayed(
            const Duration(milliseconds: NordicProtocolConstants.connectRetryDelayMs),
          );
        }
      }
    }

    throw lastError ?? Exception('Connection failed');
  }

  Future<void> disconnect() async {
    await _clearSubscriptions();
    final device = _device;
    _device = null;
    _characteristics.clear();
    if (device != null && device.isConnected) {
      await device.disconnect();
    }
  }

  Future<String> readLockStateHex() async {
    final value = await _readCharacteristic(NordicUuids.lockState);
    return hexString(value);
  }

  Future<int> readLockState() async {
    final value = await _readCharacteristic(NordicUuids.lockState);
    return value.isEmpty ? 0 : value[0] & 0xFF;
  }

  Future<void> setPasswordVerification(bool enabled) async {
    await _writeCharacteristic(NordicUuids.lockState, [enabled ? 1 : 2]);
  }

  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    final oldBytes = passwordToBytes(oldPassword);
    final newBytes = passwordToBytes(newPassword);
    final encrypted = nordicAesEncrypt(newBytes, oldBytes);
    await _writeCharacteristic(NordicUuids.lockState, [0x00, ...encrypted]);
  }

  Future<List<int>> readUnlockChallenge() async {
    return _readCharacteristic(NordicUuids.unlock);
  }

  Future<void> writeUnlock(List<int> encrypted) async {
    await _writeCharacteristic(NordicUuids.unlock, encrypted);
  }

  Future<void> unlockWithPassword(String password) async {
    final challenge = await readUnlockChallenge();
    final passwordBytes = passwordToBytes(password);
    final encrypted = nordicAesEncrypt(challenge, passwordBytes);
    await writeUnlock(encrypted);
    final lockState = await readLockStateHex();
    if (lockState == '00') {
      throw NordicProtocolException('Password incorrect');
    }
  }

  Future<NordicParamResponse> readParam(NordicParamsKey key) async {
    final response = await _sendParamsFrame(
      NordicProtocolCodec.buildReadFrame(key),
      key.code,
    );
    final parsed = NordicProtocolCodec.parseResponse(response);
    if (parsed == null) {
      throw NordicProtocolException('Invalid read response for 0x${key.code.toRadixString(16)}');
    }
    return parsed;
  }

  Future<bool> writeParam({
    required NordicParamsKey key,
    required List<int> data,
  }) async {
    final response = await _sendParamsFrame(
      NordicProtocolCodec.buildWriteFrame(key: key, data: data),
      key.code,
    );
    return NordicProtocolCodec.isWriteSuccess(response, key.code);
  }

  Future<List<int>> readCharacteristicRaw(String uuid) => _readCharacteristic(uuid);

  Future<void> writeCharacteristicRaw(String uuid, List<int> data) =>
      _writeCharacteristic(uuid, data);

  Future<String> readDeviceInfoString(String uuid) async {
    final value = await _readCharacteristic(uuid);
    return bytesToAscii(value);
  }

  Future<List<int>> readSlotTypes() => _readCharacteristic(NordicUuids.slotType);

  Future<int> readDeviceType() {
    return _readCharacteristic(NordicUuids.deviceType).then((v) => v.isEmpty ? 0 : v[0]);
  }

  Future<int> readBatteryMv() {
    return _readCharacteristic(NordicUuids.battery).then(bytesToInt);
  }

  Future<void> selectSlot(NordicSlot slot) async {
    await _writeCharacteristic(NordicUuids.advSlot, [slot.slotNumber]);
  }

  Future<void> factoryReset() async {
    await _writeCharacteristic(NordicUuids.resetDevice, [0x00]);
  }

  Future<void> saveSlotData(SlotData data) async {
    await selectSlot(data.slot);
    await writeCharacteristicRaw(NordicUuids.advSlotData, NordicSlotCodec.buildSlotPayload(data));
    await writeCharacteristicRaw(NordicUuids.radioTxPower, [data.txPower < 0 ? 256 + data.txPower : data.txPower]);
    final rssi = data.isIBeacon ? data.rssi1m : data.rssi0m;
    await writeCharacteristicRaw(NordicUuids.advTxPower, [rssi < 0 ? 256 + rssi : rssi]);
    await writeCharacteristicRaw(
      NordicUuids.advInterval,
      NordicSlotCodec.buildAdvIntervalBytes(data.advIntervalDisplay),
    );
  }

  Future<void> writeTriggerFrame(List<int> frame) async {
    await _writeCharacteristic(NordicUuids.params, frame);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  Future<void> enableThNotify() => _enableOptionalNotify(NordicUuids.thNotify, _thNotifyController);
  Future<void> disableThNotify() => _disableOptionalNotify(NordicUuids.thNotify);
  Future<void> enableStoreNotify() => _enableOptionalNotify(NordicUuids.storeNotify, _storeNotifyController);
  Future<void> disableStoreNotify() => _disableOptionalNotify(NordicUuids.storeNotify);
  Future<void> enableAxisNotify() => _enableOptionalNotify(NordicUuids.threeAxisNotify, _axisNotifyController);
  Future<void> disableAxisNotify() => _disableOptionalNotify(NordicUuids.threeAxisNotify);
  Future<void> enableLightNotify() => _enableOptionalNotify(NordicUuids.lightSensorNotify, _lightNotifyController);
  Future<void> disableLightNotify() => _disableOptionalNotify(NordicUuids.lightSensorNotify);
  Future<void> enableLightCurrentNotify() => _enableOptionalNotify(NordicUuids.lightSensorCurrent, _lightCurrentController);
  Future<void> disableLightCurrentNotify() => _disableOptionalNotify(NordicUuids.lightSensorCurrent);

  Future<void> _enableOptionalNotify(
    String uuid,
    StreamController<List<int>> controller,
  ) async {
    if (!_characteristics.containsKey(uuid)) return;
    await _subscribe(uuid, controller.add);
  }

  Future<void> _disableOptionalNotify(String uuid) async {
    final characteristic = _characteristics[uuid];
    if (characteristic == null) return;
    await _notifySubscriptions[uuid]?.cancel();
    _notifySubscriptions.remove(uuid);
    await characteristic.setNotifyValue(false);
  }

  Future<void> _discoverServices(BluetoothDevice device) async {
    _characteristics.clear();
    final services = await device.discoverServices();

    final deviceInfo = _findService(services, NordicUuids.deviceInfoService);
    if (deviceInfo != null) {
      _putChar(deviceInfo, NordicUuids.modelNumber);
      _putChar(deviceInfo, NordicUuids.serialNumber);
      _putChar(deviceInfo, NordicUuids.firmwareRevision);
      _putChar(deviceInfo, NordicUuids.hardwareRevision);
      _putChar(deviceInfo, NordicUuids.softwareRevision);
      _putChar(deviceInfo, NordicUuids.manufacturerName);
    }

    final custom = _findService(services, NordicUuids.customService);
    if (custom != null) {
      for (final uuid in [
        NordicUuids.params,
        NordicUuids.lockedNotify,
        NordicUuids.deviceType,
        NordicUuids.slotType,
        NordicUuids.battery,
        NordicUuids.disconnect,
        NordicUuids.threeAxisNotify,
        NordicUuids.thNotify,
        NordicUuids.storeNotify,
        NordicUuids.lightSensorNotify,
        NordicUuids.lightSensorCurrent,
      ]) {
        _putChar(custom, uuid);
      }
    }

    final eddystone = _findService(services, NordicUuids.eddystoneService);
    if (eddystone != null) {
      for (final uuid in [
        NordicUuids.advSlot,
        NordicUuids.advInterval,
        NordicUuids.radioTxPower,
        NordicUuids.advTxPower,
        NordicUuids.lockState,
        NordicUuids.unlock,
        NordicUuids.advSlotData,
        NordicUuids.resetDevice,
        NordicUuids.connectable,
      ]) {
        _putChar(eddystone, uuid);
      }
    }

    final ota = _findService(services, NordicUuids.otaService);
    if (ota != null && custom == null) {
      _isOtaMode = true;
      return;
    }

    if (!_isOtaMode &&
        (_characteristics[NordicUuids.disconnect] == null ||
            _characteristics[NordicUuids.lockedNotify] == null)) {
      throw NordicProtocolException('Required characteristics not found');
    }
  }

  Future<void> _enableCoreNotifications() async {
    await _subscribe(NordicUuids.disconnect, _handleDisconnectNotify);
    await _subscribe(NordicUuids.lockedNotify, _handleLockedNotify);
    await _subscribe(NordicUuids.params, _handleParamsNotify);
  }

  void _handleDisconnectNotify(List<int> value) {
    final event = NordicDisconnectEvent.fromNotificationBytes(value);
    if (event != null) {
      _disconnectController.add(event);
    }
  }

  void _handleLockedNotify(List<int> value) {
    if (value.length >= 2 && (value[1] & 0xFF) == 0x63) {
      _lockTimeoutController.add(const NordicLockTimeoutEvent());
    }
  }

  void _handleParamsNotify(List<int> value) {
    if (value.isEmpty || value[0] != NordicProtocolConstants.frameHeader) {
      return;
    }
    final key = (value[1] & 0xFF).toRadixString(16);
    _completeRequest(key, value);
  }

  Future<List<int>> _sendParamsFrame(List<int> payload, int key) {
    return _enqueueRequest(() async {
      final requestKey = key.toRadixString(16);
      final completer = Completer<List<int>>();
      _pendingRequests[requestKey] = completer;
      try {
        await _writeCharacteristic(NordicUuids.params, payload);
        return await completer.future.timeout(
          NordicProtocolConstants.requestTimeout,
          onTimeout: () => throw NordicProtocolTimeoutException(requestKey),
        );
      } finally {
        _pendingRequests.remove(requestKey);
      }
    });
  }

  Future<List<int>> _readCharacteristic(String uuid) {
    return _enqueueRequest(() async {
      final characteristic = _require(uuid);
      final value = await characteristic.read();
      return value;
    });
  }

  Future<void> _writeCharacteristic(String uuid, List<int> data) {
    return _enqueueRequest(() async {
      final characteristic = _require(uuid);
      final withoutResponse = !characteristic.properties.write &&
          characteristic.properties.writeWithoutResponse;
      await characteristic.write(data, withoutResponse: withoutResponse);
    });
  }

  Future<void> _subscribe(String uuid, void Function(List<int>) onData) async {
    final characteristic = _require(uuid);
    await characteristic.setNotifyValue(true);
    await _notifySubscriptions[uuid]?.cancel();
    _notifySubscriptions[uuid] = characteristic.onValueReceived.listen(onData);
  }

  Future<T> _enqueueRequest<T>(Future<T> Function() action) {
    final task = _requestChain.then((_) => action());
    _requestChain = task.then((_) {}, onError: (_) {});
    return task;
  }

  void _completeRequest(String requestKey, List<int> value) {
    final completer = _pendingRequests[requestKey];
    if (completer != null && !completer.isCompleted) {
      completer.complete(value);
    }
  }

  void _putChar(BluetoothService service, String uuid) {
    final characteristic = _findCharacteristic(service, uuid);
    if (characteristic != null) {
      _characteristics[uuid] = characteristic;
    }
  }

  BluetoothCharacteristic _require(String uuid) {
    final characteristic = _characteristics[uuid];
    if (characteristic == null) {
      throw NordicProtocolException('Characteristic $uuid unavailable');
    }
    return characteristic;
  }

  BluetoothService? _findService(List<BluetoothService> services, String uuid) {
    final target = Guid(uuid);
    for (final service in services) {
      if (service.uuid == target) {
        return service;
      }
    }
    return null;
  }

  BluetoothCharacteristic? _findCharacteristic(BluetoothService service, String uuid) {
    final target = Guid(uuid);
    for (final characteristic in service.characteristics) {
      if (characteristic.uuid == target) {
        return characteristic;
      }
    }
    return null;
  }

  void _listenConnectionState(BluetoothDevice device) {
    _connectionStateSubscription?.cancel();
    _connectionStateSubscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        _disconnectController.add(NordicDisconnectEvent.generic);
      }
    });
  }

  Future<void> _clearSubscriptions() async {
    await _connectionStateSubscription?.cancel();
    _connectionStateSubscription = null;
    for (final subscription in _notifySubscriptions.values) {
      await subscription.cancel();
    }
    _notifySubscriptions.clear();
    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) {
        completer.completeError(NordicProtocolException('Connection closed'));
      }
    }
    _pendingRequests.clear();
  }
}

class NordicProtocolException implements Exception {
  NordicProtocolException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NordicProtocolTimeoutException extends TimeoutException {
  NordicProtocolTimeoutException(String requestKey)
      : super(requestKey, NordicProtocolConstants.requestTimeout);
}

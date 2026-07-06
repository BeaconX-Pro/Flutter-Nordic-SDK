# MOKO BXP-Nordic Flutter

Flutter client for **BXP-Nordic** devices, Supports BLE scanning and advertisement parsing (Eddystone, BeaconX Pro, iBeacon, OTA), password-protected connection, 6-slot broadcast configuration, device information, sensor data export, remote reminders, and Nordic DFU firmware updates.

Native Android reference project: [Android-Nordic-SDK](https://github.com/BeaconX-Pro/01-Android-Nordic-SDK)

---

## Requirements

| Item | Description |
|------|-------------|
| Flutter | ^3.12.0 |
| Device | Physical device required (emulators do not support BLE) |
| iOS | Run `pod install` in `ios/` before the first build |
| Android | `minSdk 26` (required by MKBleLib) |

---

## Quick Start

```bash
flutter pub get
flutter run
```

1. Grant Bluetooth and location permissions (location is required for BLE scan on Android).
2. The scan page starts automatically and lists recognized BXP-Nordic devices.
3. Tap **CONNECT** on a device; enter the password if the device is locked.
4. Device detail has three tabs: **SLOT** → **SETTING** → **DEVICE** (only SLOT loads on entry; other tabs load lazily on first switch).
5. Firmware update: **SETTING** → **DFU** → select a `.zip` firmware file.

---

## Project Structure

```
lib/
├── main.dart
├── ble/                         # BXP-Nordic protocol layer
│   ├── nordic_ble_client.dart   # Low-level GATT / param channel
│   ├── nordic_device_session.dart
│   ├── nordic_protocol_codec.dart
│   ├── nordic_params_key.dart
│   ├── nordic_constants.dart
│   ├── beaconx_parser.dart      # Scan advertisement parsing
│   └── ...
├── dfu/                         # Firmware update
│   ├── nordic_dfu_service.dart  # Android native / iOS nordic_dfu
│   └── nordic_dfu_utils.dart
├── models/
│   └── beaconx_info.dart
├── viewmodels/
│   └── ble_scan_view_model.dart
└── ui/
    ├── pages/
    │   ├── ble_scan_page.dart
    │   ├── device_detail_page.dart
    │   └── device_detail/       # SLOT / SETTING / DEVICE sub-pages
    └── widgets/
```

---

## Scanning

### Advertisement Types

| Type | Service UUID | Description |
|------|--------------|-------------|
| Eddystone | `feaa` | UID / URL / TLM |
| BeaconX Pro | `feab` / `feac` | INFO, iBeacon, 3-Axis, T&H |
| Apple iBeacon | Manufacturer `0x004C` | 23-byte iBeacon |
| OTA mode | `eaff` + name `MK_OTA` | DFU entry point |


### iOS MAC Parsing

iOS cannot read the BLE MAC directly. Parse it from advertisement `ServiceData` instead:

| FEAB frame type | Parsing rule |
|-----------------|--------------|
| **0x40 (INFO)** | Last 8 bytes = 6-byte MAC + 2-byte firmware version |
| **Other frames** | Last 6 bytes = MAC |

The parsed address is stored in `BeaconXInfo.mac`; connections use `BeaconXInfo.deviceId` (platform UUID).

### Code Example

```dart
// Inside BleScanViewModel
_scanSubscription = FlutterBluePlus.onScanResults.listen((results) {
  for (final result in results) {
    final parsed = BeaconXParser.parse(result);
    if (parsed != null) {
      _devices[parsed.deviceId] = parsed; // cache only, no immediate UI refresh
    }
  }
});

// Refresh UI every 500 ms
_uiRefreshTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
  if (_isScanning) notifyListeners();
});
```

---

## Connection

### Flow

```
Select device from scan list
  → NordicDeviceSession.connect(beaconInfo, password?)
  → GATT connect (up to 5 retries, MTU 247)
  → Read lock_state (A3C87506)
      ├─ 0x00: locked → password dialog → AES unlock (A3C87507)
      ├─ 0x02: no password required
      └─ other: already unlocked
  → Open device detail page
```

### Code Example

```dart
final session = await NordicDeviceSession.connect(
  beaconInfo: device,
  password: password, // optional
);

// iOS uses deviceId; Android may use MAC as remoteId
final bluetoothDevice = BluetoothDevice.fromId(beaconInfo.deviceId);
await client.connectWithRetry(bluetoothDevice);
```

### Lock State

| `lock_state` | Meaning |
|--------------|---------|
| `00` | Locked, password required |
| `01` | Unlocked (password verification enabled) |
| `02` | Password verification not required |

---

## Reading / Writing Parameters

The protocol uses two channels, same as the native app:

1. **GATT characteristics** — direct read/write (slots, connectable, device type, etc.)
2. **Param channel `E62A0002`** — `0xEA` frame format via `NordicParamsKey`

### Param Frame Format

```
Read:  EA [key] 00 00
Write: EA [key] [len_hi] [len_lo] [data...]
Resp:  EB [key] [len_hi] [len_lo] [data...]
```

### Example 1: Read Device MAC (param channel)

```dart
final response = await client.readParam(NordicParamsKey.getDeviceMac);
final macHex = hexString(response.data);
// Take the last 12 hex digits and format as AA:BB:CC:DD:EE:FF
```

### Example 2: Read / Set Effective Click Interval (param channel)

```dart
// Read
final resp = await client.readParam(NordicParamsKey.getEffectiveClickInterval);
final interval = bytesToInt(resp.data); // milliseconds

// Write (2-byte big-endian)
await client.writeParam(
  key: NordicParamsKey.setEffectiveClickInterval,
  data: [(interval >> 8) & 0xFF, interval & 0xFF],
);
```

### Example 3: Read SLOT Data (GATT characteristics)

Each slot must be selected before reading data (matches native `SlotFragment`):

```dart
// 1. Select slot channel 0~5
await client.selectSlot(NordicSlot.slot1); // write A3C87502

// 2. Read advertisement data for that channel
final slotData = await client.readCharacteristicRaw(NordicUuids.advSlotData); // A3C8750A
final frameType = SlotFrameType.fromCode(slotData[0] & 0xFF);

// 3. Read adv interval and TX power
final interval = await client.readCharacteristicRaw(NordicUuids.advInterval);
final txPower  = await client.readCharacteristicRaw(NordicUuids.advTxPower);
```

### Example 4: Set Connectable (GATT characteristic)

```dart
// Read A3C8750C
final bytes = await client.readCharacteristicRaw(NordicUuids.connectable);
final connectable = bytes.isNotEmpty && bytes[0] == 1;

// Write
await client.writeCharacteristicRaw(NordicUuids.connectable, [connectable ? 1 : 0]);
```

### Example 5: Read Firmware Version (GATT 0x180A)

The SLOT tab reads `2A25` (product date) and `2A26` (firmware revision) to control Tamper detect, single-trigger, and related UI:

```dart
final productDate = await client.readDeviceInfoString(NordicUuids.serialNumber);    // 00002A25
final firmware    = await client.readDeviceInfoString(NordicUuids.firmwareRevision); // 00002A26
```

Newer firmware (2021+) may omit standard GATT characteristics; use `GET_NEW_*` param keys instead.

### Common GATT Characteristics

| UUID (short) | Purpose |
|--------------|---------|
| `E62A0004` | Device type |
| `E62A0005` | 6 slot types |
| `E62A0006` | Battery voltage |
| `A3C87502` | Select slot channel |
| `A3C8750A` | Slot advertisement data |
| `A3C87503` | Advertisement interval |
| `A3C87504` / `A3C87505` | Radio / adv TX power |
| `A3C87506` | Lock state |
| `A3C8750C` | Connectable |
| `A3C8750B` | Factory reset |

See `lib/ble/nordic_params_key.dart` for the full param key list.

---

## Firmware Update (DFU)

### Flow

```
SETTING → DFU → select .zip firmware
  → Keep BLE connected (matches native app; no explicit disconnect)
  → Start DFU
  → Show progress (Waiting / Connecting / Progress)
  → On success, prompt user to scan and reconnect
```

### Platform Differences

| Platform | Implementation | Connect address |
|----------|----------------|-----------------|
| **Android** | `MKBleLib` + MethodChannel (`MainActivity`) | MAC address |
| **iOS** | `nordic_dfu` plugin | `deviceId` (BLE UUID) |

### Disconnect-and-Retry Firmware

For firmware containing `BXP-DH01`, `BXP-DH_W7`, or `BXP-D04`, the device disconnects during DFU and re-advertises as `MK_OTA`. In that case, `onError` triggers an automatic **3-second retry** (`isUpgradeDisconnected` logic).

If connection attempts exceed 3, DFU aborts with `Error:DFU Failed`.

### Code Example

```dart
final address = dfuConnectAddress(
  mac: session.deviceInfo.mac,            // Android
  deviceId: session.beaconInfo.deviceId, // iOS
);

await NordicDfuService.start(
  address: address,
  filePath: zipPath,
  deviceName: session.beaconInfo.name,
  isUpgradeDisconnected: session.deviceInfo.isUpgradeDisconnected,
  onStatus: (status) => print(status),
  onProgress: (percent) => print('$percent%'),
);
```

---

## Device Detail Tab Loading

| Tab | When loaded | Main data |
|-----|-------------|-----------|
| **SLOT** | On page entry | Device type, slot types, per-channel frameType, `2A25`/`2A26` |
| **SETTING** | First switch to SETTING | Connectable, lock_state |
| **DEVICE** | First switch to DEVICE | MAC, manufacturer/model/versions, battery |

---

## Permissions

| Platform | Permissions |
|----------|-------------|
| Android 12+ | `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, location |
| Android 6–11 | Location (required for BLE scan) |
| iOS | `NSBluetoothAlwaysUsageDescription` in Info.plist |

---

## Dependencies

| Package | Purpose |
|---------|---------|
| `flutter_blue_plus` | BLE scan and GATT |
| `nordic_dfu` | iOS DFU |
| `permission_handler` / `geolocator` | Permissions and location services |
| `file_picker` | Select firmware `.zip` |
| `encrypt` | AES password encryption |

Android DFU uses JitPack dependency `MKBleLib:1.0.0-beacon`; see `android/app/build.gradle.kts`.

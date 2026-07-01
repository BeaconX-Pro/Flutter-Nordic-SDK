# MOKO BXP-Nordic Flutter

Flutter client for **BXP-Nordic** devices. Supports BLE scanning and advertisement parsing (Eddystone UID/URL/TLM, iBeacon, T&H, 3-Axis), connection with optional password lock, 6-slot broadcast configuration read/write, device information, connectable toggle, factory reset, and Nordic DFU firmware updates.

Native reference: [BXP_Nordic](../BXP_Nordic) Android SDK.

---

## Requirements

| Item | Description |
|------|-------------|
| Flutter | ^3.12.0 |
| Device | Physical device required (emulators do not support BLE) |
| iOS | Run `pod install` in `ios/` before first build |

---

## Quick Start

```bash
flutter pub get
flutter run
```

1. Grant Bluetooth and location permissions when prompted.
2. The scan page lists recognized BXP-Nordic advertisements.
3. Tap **CONNECT** on a device. Enter password if the device is locked.
4. Use **SLOT**, **DEVICE**, and **SETTING** tabs to read/write parameters.
5. DFU: **SETTING** tab → **DFU** → select `.zip` firmware file.

---

## Project Structure

```
lib/
├── main.dart
├── ble/                    # BXP-Nordic protocol layer
│   ├── nordic_ble_client.dart
│   ├── nordic_device_session.dart
│   ├── beaconx_parser.dart
│   └── ...
├── dfu/                    # Nordic DFU
├── models/
│   └── beaconx_info.dart
├── viewmodels/
│   └── ble_scan_view_model.dart
└── ui/
    ├── pages/
    │   ├── ble_scan_page.dart
    │   ├── about_page.dart
    │   └── device_detail_page.dart
    └── widgets/
```

---

## Features

### Scanning
- Parses Eddystone (feaa), BeaconX Pro (feab/feac), Apple iBeacon, and OTA (MK_OTA) frames
- RSSI and keyword filter
- Deduplicates devices by MAC

### Connection
- GATT connect with MTU 247
- AES password unlock (Eddystone config service)
- Lock state: `00` = locked, `02` = no password

### Parameters
- Protocol channel `CHAR_PARAMS` (`E62A0002-...`) with `0xEA` frames
- Direct GATT characteristics for slots, intervals, TX power, connectable, etc.
- Device info via GATT 0x180A or new protocol keys

### DFU
- Nordic DFU via `nordic_dfu` package
- Select `.zip` firmware, disconnect GATT, upgrade, return to scan list

---

## Permissions

| Platform | Permissions |
|----------|-------------|
| Android 12+ | `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, location |
| Android 6–11 | Location (required for BLE scan) |
| iOS | Bluetooth usage description in Info.plist |

---

## Version

App version: **1.1.5** (aligned with native BXP-Nordic Android demo)

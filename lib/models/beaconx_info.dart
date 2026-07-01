class BeaconXInfo {
  BeaconXInfo({
    required this.mac,
    required this.name,
    required this.rssi,
    this.batteryMv = -1,
    this.lockState = -1,
    this.ambientLightState = -1,
    this.tamperState = -1,
    this.isOta = false,
    this.connectable = false,
    this.txPower,
    this.rangingData,
    this.needParseData = -1,
    this.scanIntervalMs = 0,
    this.validData = const {},
  });

  final String mac;
  String name;
  int rssi;
  int batteryMv;
  int lockState;
  int ambientLightState;
  int tamperState;
  bool isOta;
  bool connectable;
  int? txPower;
  int? rangingData;
  int needParseData;
  int scanIntervalMs;
  final Map<String, BeaconXValidData> validData;

  bool get passwordLocked => lockState == 0;

  BeaconXInfo copyWith({
    String? name,
    int? rssi,
    int? batteryMv,
    int? lockState,
    int? ambientLightState,
    int? tamperState,
    bool? isOta,
    bool? connectable,
    int? txPower,
    int? rangingData,
    int? needParseData,
    int? scanIntervalMs,
    Map<String, BeaconXValidData>? validData,
  }) {
    return BeaconXInfo(
      mac: mac,
      name: name ?? this.name,
      rssi: rssi ?? this.rssi,
      batteryMv: batteryMv ?? this.batteryMv,
      lockState: lockState ?? this.lockState,
      ambientLightState: ambientLightState ?? this.ambientLightState,
      tamperState: tamperState ?? this.tamperState,
      isOta: isOta ?? this.isOta,
      connectable: connectable ?? this.connectable,
      txPower: txPower ?? this.txPower,
      rangingData: rangingData ?? this.rangingData,
      needParseData: needParseData ?? this.needParseData,
      scanIntervalMs: scanIntervalMs ?? this.scanIntervalMs,
      validData: validData ?? this.validData,
    );
  }
}

class BeaconXValidData {
  const BeaconXValidData({
    required this.type,
    required this.dataHex,
    this.txPower,
  });

  final int type;
  final String dataHex;
  final int? txPower;
}

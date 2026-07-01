import 'package:flutter/material.dart';

import '../../../../ble/nordic.dart';
import '../../widgets/ble_loading_overlay.dart';
import '../../widgets/device_detail/bottom_picker_dialog.dart';
import '../../widgets/device_detail/settings_widgets.dart';

class RemoteReminderPage extends StatefulWidget {
  const RemoteReminderPage({super.key, required this.session});

  final NordicDeviceSession session;

  @override
  State<RemoteReminderPage> createState() => _RemoteReminderPageState();
}

class _RemoteReminderPageState extends State<RemoteReminderPage> {
  var _ledColorIndex = 0;
  final _ledTimeController = TextEditingController(text: '3');
  final _ledIntervalController = TextEditingController(text: '10');
  final _buzzerTimeController = TextEditingController(text: '3');
  final _buzzerIntervalController = TextEditingController(text: '10');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    await runWithBleLoading(context, () async {
      final led = await widget.session.client.readParam(
        NordicParamsKey.getRemoteLedAlarmParams,
      );
      final buzzer = await widget.session.client.readParam(
        NordicParamsKey.getRemoteBuzzerAlarmParams,
      );
      if (!mounted) return;
      if (led.data.length >= 5) {
        _ledColorIndex = (led.data[0] - 3).clamp(0, 2);
        _ledIntervalController.text = bytesToInt(led.data.sublist(1, 3)).toString();
        _ledTimeController.text = (bytesToInt(led.data.sublist(3, 5)) / 10).round().toString();
      }
      if (buzzer.data.length >= 4) {
        _buzzerIntervalController.text = bytesToInt(buzzer.data.sublist(2, 4)).toString();
        _buzzerTimeController.text = (bytesToInt(buzzer.data.sublist(4, 6)) / 10).round().toString();
      }
      setState(() {});
    });
  }

  Future<void> _remindLed() async {
    final time = int.tryParse(_ledTimeController.text.trim());
    final interval = int.tryParse(_ledIntervalController.text.trim());
    if (time == null || interval == null || time < 1 || time > 600 || interval < 1 || interval > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid LED parameters')),
      );
      return;
    }
    await runWithBleLoading(context, () async {
      await widget.session.client.writeParam(
        key: NordicParamsKey.setRemoteLedAlarmParams,
        data: [
          _ledColorIndex + 3,
          (interval >> 8) & 0xFF,
          interval & 0xFF,
          (time * 10 >> 8) & 0xFF,
          (time * 10) & 0xFF,
        ],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('LED reminder sent')),
      );
    });
  }

  Future<void> _remindBuzzer() async {
    final time = int.tryParse(_buzzerTimeController.text.trim());
    final interval = int.tryParse(_buzzerIntervalController.text.trim());
    if (time == null || interval == null || time < 1 || time > 600 || interval < 1 || interval > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid buzzer parameters')),
      );
      return;
    }
    await runWithBleLoading(context, () async {
      await widget.session.client.writeParam(
        key: NordicParamsKey.setRemoteBuzzerAlarmParams,
        data: [
          0x0F,
          0xA0,
          (interval >> 8) & 0xFF,
          interval & 0xFF,
          (time * 10 >> 8) & 0xFF,
          (time * 10) & 0xFF,
        ],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buzzer reminder sent')),
      );
    });
  }

  @override
  void dispose() {
    _ledTimeController.dispose();
    _ledIntervalController.dispose();
    _buzzerTimeController.dispose();
    _buzzerIntervalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      title: 'Remote Reminder',
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SettingsCard(
            child: Column(
              children: [
                const Text('LED Notification', style: TextStyle(fontWeight: FontWeight.w700)),
                SettingsNavRow(
                  title: 'Color',
                  trailing: remoteLedColors[_ledColorIndex],
                  onTap: () async {
                    final picked = await showBottomPicker(
                      context: context,
                      options: remoteLedColors,
                      selectedIndex: _ledColorIndex,
                    );
                    if (picked != null && mounted) setState(() => _ledColorIndex = picked);
                  },
                ),
                SettingsLabelRow(
                  label: 'Blinking Time (s)',
                  child: SettingsTextField(controller: _ledTimeController, width: 80),
                ),
                SettingsLabelRow(
                  label: 'Blinking Interval',
                  child: SettingsTextField(controller: _ledIntervalController, width: 80),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: BlueValueButton(text: 'Remind', onTap: _remindLed),
                ),
              ],
            ),
          ),
          SettingsCard(
            child: Column(
              children: [
                const Text('Buzzer Notification', style: TextStyle(fontWeight: FontWeight.w700)),
                SettingsLabelRow(
                  label: 'Ringing Time (s)',
                  child: SettingsTextField(controller: _buzzerTimeController, width: 80),
                ),
                SettingsLabelRow(
                  label: 'Ringing Interval',
                  child: SettingsTextField(controller: _buzzerIntervalController, width: 80),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: BlueValueButton(text: 'Remind', onTap: _remindBuzzer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

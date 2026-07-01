import 'package:flutter/material.dart';

import '../../../../ble/nordic.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/device_detail_theme.dart';
import '../../../widgets/ble_loading_overlay.dart';
import '../slot_detail_page.dart';

class SlotTab extends StatefulWidget {
  const SlotTab({super.key, required this.session});

  final NordicDeviceSession session;

  @override
  State<SlotTab> createState() => SlotTabState();
}

class SlotTabState extends State<SlotTab> {
  Future<void> _openSlot(int slotIndex) async {
    final slotTypes = widget.session.deviceInfo.slotTypes;
    final frameType = slotIndex < slotTypes.length && slotTypes[slotIndex] != null
        ? slotTypes[slotIndex]!
        : SlotFrameType.noData;

    final refreshed = await Navigator.of(context).push<bool>(
      AppTheme.slidePageRoute(
        SlotDetailPage(
          session: widget.session,
          slotIndex: slotIndex,
          initialFrameType: frameType,
        ),
      ),
    );

    if (refreshed == true && mounted) {
      await _reloadSlotTypes();
    }
  }

  Future<void> _reloadSlotTypes() async {
    await runWithBleLoading(context, () async {
      await widget.session.client.readSlotTypes();
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final slotTypes = widget.session.deviceInfo.slotTypes;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (var i = 0; i < 6; i++)
          Card(
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                'SLOT ${i + 1}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                i < slotTypes.length && slotTypes[i] != null
                    ? slotTypes[i]!.label
                    : 'Unknown',
                style: TextStyle(color: DeviceDetailTheme.textSecondary),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openSlot(i),
            ),
          ),
      ],
    );
  }
}

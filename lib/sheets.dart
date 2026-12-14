import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'settings.dart';
import 'sync_service.dart';

/// Bottom sheet on phones, centered dialog on wide screens.
Future<void> showPanel(BuildContext context, WidgetBuilder builder) {
  if (MediaQuery.sizeOf(context).width >= 700) {
    return showDialog(
      context: context,
      builder: (c) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: builder(c)),
        ),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
      child: builder(c),
    ),
  );
}

Widget _label(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );

// ---------------------------------------------------------------- Devices

class DevicesPanel extends StatefulWidget {
  const DevicesPanel({super.key, required this.settings, required this.sync});
  final Settings settings;
  final Sync sync;

  @override
  State<DevicesPanel> createState() => _DevicesPanelState();
}

class _DevicesPanelState extends State<DevicesPanel> {
  bool _joining = false;
  bool _reveal = false;
  final _code = TextEditingController();
  final _addr = TextEditingController();

  Settings get s => widget.settings;
  Sync get sync => widget.sync;

  @override
  void dispose() {
    _code.dispose();
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([s, sync]),
      builder: (context, _) => s.code == null ? (_joining ? _joinForm(context) : _intro(context)) : _paired(context),
    );
  }

  Widget _intro(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sync devices', style: t.titleLarge),
        const SizedBox(height: 8),
        Text('Keep the same wallpaper on every device on your Wi‑Fi. Create a code on one device, then enter it on the others.',
            style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () async {
              await sync.createGroup();
              if (mounted) setState(() => _reveal = true);
            },
            child: const Text('Create a code'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(onPressed: () => setState(() => _joining = true), child: const Text('Join with a code')),
        ),
      ],
    );
  }

  Widget _joinForm(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          IconButton(onPressed: () => setState(() => _joining = false), icon: const Icon(Icons.arrow_back)),
          Text('Join with a code', style: t.titleLarge),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _code,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1.5),
          decoration: const InputDecoration(labelText: 'Pairing code', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _addr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Host address (optional)',
            helperText: 'Only needed if devices can’t find each other',
            border: OutlineInputBorder(),
          ),
        ),
        if (sync.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(sync.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => sync.join(_code.text, addr: _addr.text),
            child: const Text('Join'),
          ),
        ),
      ],
    );
  }

  Widget _paired(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final code = s.code!;
    final others = sync.peers.where((p) => p.id != s.id).toList();
    final status = switch (sync.link) {
      SyncLink.hosting => 'Hosting. Other devices join with the code below.',
      SyncLink.online => 'Connected.',
      SyncLink.connecting => 'Looking for the host on this network…',
      SyncLink.off => 'Not running.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sync devices', style: t.titleLarge),
        const SizedBox(height: 4),
        Text(status, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        if (sync.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(sync.error!, style: TextStyle(color: cs.error)),
          ),
        _label(context, 'Pairing code'),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Expanded(
              child: SelectableText(
                _reveal ? code : '•••••-•••••-•••••-•••••-•••••-•',
                style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1.2),
              ),
            ),
            IconButton(
              tooltip: _reveal ? 'Hide' : 'Show',
              icon: Icon(_reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _reveal = !_reveal),
            ),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('Code copied')));
              },
            ),
          ]),
        ),
        if (s.isHost) _Address(),
        _label(context, 'Devices'),
        _deviceTile(context, s.name, s.icon, 'This device', onEdit: () => editDevice(context, s, sync)),
        for (final p in others) _deviceTile(context, p.name, p.icon, p.host ? 'Host' : null),
        const SizedBox(height: 20),
        TextButton.icon(
          onPressed: () async {
            await sync.leave();
            if (context.mounted) setState(() => _joining = false);
          },
          style: TextButton.styleFrom(foregroundColor: cs.error),
          icon: const Icon(Icons.link_off),
          label: Text(s.isHost ? 'Stop hosting and delete code' : 'Leave'),
        ),
      ],
    );
  }

  Widget _deviceTile(BuildContext context, String name, int icon, String? sub, {VoidCallback? onEdit}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(deviceIcons[icon]),
      title: Text(name),
      subtitle: sub == null ? null : Text(sub),
      trailing: onEdit == null ? null : IconButton(icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
    );
  }
}

class _Address extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<NetworkInterface>>(
      future: NetworkInterface.list(type: InternetAddressType.IPv4),
      builder: (context, snap) {
        final ips = [
          for (final i in snap.data ?? const <NetworkInterface>[])
            for (final a in i.addresses)
              if (!a.isLoopback && !a.address.startsWith('169.254.')) a.address,
        ];
        if (ips.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Host address: ${ips.join(', ')}',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        );
      },
    );
  }
}

/// Rename this device and pick its icon.
Future<void> editDevice(BuildContext context, Settings s, Sync sync) {
  final name = TextEditingController(text: s.name);
  var icon = s.icon;
  return showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('This device'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                maxLength: 32,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < deviceIcons.length; i++)
                    IconButton.filledTonal(
                      isSelected: icon == i,
                      style: icon == i
                          ? null
                          : IconButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              foregroundColor: Theme.of(c).colorScheme.onSurfaceVariant),
                      icon: Icon(deviceIcons[i]),
                      onPressed: () => setState(() => icon = i),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              s.update(name: name.text, icon: icon);
              sync.announce();
              Navigator.pop(c);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------- Settings

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({super.key, required this.settings});
  final Settings settings;

  static const _intervals = [(0, 'Off'), (15, '15 min'), (60, '1 hour'), (360, '6 hours'), (1440, 'Daily')];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final s = settings;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Settings', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Set wallpaper automatically'),
              subtitle: const Text('Apply each new wallpaper on this device'),
              value: s.autoApply,
              onChanged: (v) => s.update(autoApply: v),
            ),
            if (Platform.isAndroid) ...[
              _label(context, 'Apply to'),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Both')),
                  ButtonSegment(value: 1, label: Text('Home')),
                  ButtonSegment(value: 2, label: Text('Lock')),
                ],
                selected: {s.target},
                onSelectionChanged: (v) => s.update(target: v.first),
              ),
            ],
            _label(context, 'Change automatically (while the app is open)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (min, text) in _intervals)
                  ChoiceChip(
                    label: Text(text),
                    selected: s.intervalMin == min,
                    onSelected: (_) => s.update(intervalMin: min),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

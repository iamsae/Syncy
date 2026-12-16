import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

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
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24), child: builder(c)),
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
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
      child: builder(c),
    ),
  );
}

Widget _label(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
  bool _withCode = false;
  bool _reveal = false;
  final _code = TextEditingController();
  final _addr = TextEditingController();

  Settings get s => widget.settings;
  Sync get sync => widget.sync;

  @override
  void initState() {
    super.initState();
    unawaited(_startDiscovery());
  }

  Future<void> _startDiscovery() async {
    try {
      await sync.discover();
    } on SocketException {
      // Sync exposes the discovery error to the panel.
    }
  }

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
      builder: (context, _) => s.code == null
          ? (_joining ? _joinForm(context) : _intro(context))
          : _paired(context),
    );
  }

  Widget _intro(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sync devices', style: t.titleLarge),
        const SizedBox(height: 8),
        Text(
            'Keep wallpapers in sync on your Wi‑Fi. Nearby devices can request to join; the host approves each new device.',
            style: t.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await sync.createGroup();
                if (mounted) setState(() => _reveal = true);
              } catch (e) {
                if (mounted) {
                  messenger.showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            child: const Text('Host this device'),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            setState(() {
              _joining = true;
              _withCode = false;
            });
            unawaited(_startDiscovery());
          },
          icon: const Icon(Icons.wifi_find),
          label: const Text('Find a nearby host'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () {
            setState(() {
              _joining = true;
              _withCode = true;
            });
            unawaited(_startDiscovery());
          },
          child: const Text('Join with a 6-digit code'),
        ),
      ],
    );
  }

  Widget _joinForm(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          IconButton(
            onPressed: () => setState(() => _joining = false),
            icon: const Icon(Icons.arrow_back),
          ),
          Text(_withCode ? 'Join with a code' : 'Nearby hosts',
              style: t.titleLarge),
        ]),
        if (_withCode) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: const TextStyle(fontFamily: 'monospace', letterSpacing: 4),
            decoration: const InputDecoration(
              labelText: 'Host code',
              helperText: 'The host code refreshes every 5 minutes.',
              border: OutlineInputBorder(),
              counterText: '',
            ),
          ),
        ],
        if (_withCode) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _addr,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Host address (optional)',
              helperText: 'Use only if the host is not listed below.',
              border: OutlineInputBorder(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () =>
                  sync.requestJoinAddress(_addr.text, code: _code.text),
              child: const Text('Connect to address'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          _withCode
              ? 'Choose the host that is showing this code. The host still needs to approve the request.'
              : 'Choose a host to send a join request. The host must approve it.',
          style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        if (sync.hosts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Column(
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text('Searching this network…', style: t.bodyMedium),
                  TextButton.icon(
                    onPressed: _startDiscovery,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Search again'),
                  ),
                ],
              ),
            ),
          )
        else
          for (final host in sync.hosts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(deviceIcons[host.icon]),
              title: Text(host.name),
              subtitle: Text(host.address),
              trailing: IconButton.filledTonal(
                tooltip: _withCode ? 'Join with code' : 'Request to join',
                onPressed: () => sync.requestJoin(
                  host,
                  code: _withCode ? _code.text : null,
                ),
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
        if (sync.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(sync.error!, style: TextStyle(color: cs.error)),
          ),
      ],
    );
  }

  Widget _paired(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final others = sync.peers.where((p) => p.id != s.id).toList();
    final status = switch (sync.link) {
      SyncLink.hosting => 'Hosting. New devices need your approval.',
      SyncLink.online => 'Connected.',
      SyncLink.connecting => 'Looking for the host or waiting for approval…',
      SyncLink.off => 'Not running.',
    };
    final remaining = sync.joinCodeExpiresAt?.difference(DateTime.now());
    final minutes = math.max(0, remaining?.inMinutes ?? 0);
    final seconds = math.max(0, (remaining?.inSeconds ?? 0) % 60);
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
        if (s.isHost) ...[
          _label(context, 'Join code'),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(
                child: SelectableText(
                  _reveal ? (sync.joinCode ?? '------') : '••••••',
                  style: const TextStyle(
                      fontFamily: 'monospace', letterSpacing: 4),
                ),
              ),
              IconButton(
                tooltip: _reveal ? 'Hide' : 'Show',
                icon: Icon(_reveal
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined),
                onPressed: () => setState(() => _reveal = !_reveal),
              ),
              IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy),
                onPressed: sync.joinCode == null
                    ? null
                    : () {
                        Clipboard.setData(ClipboardData(text: sync.joinCode!));
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                              const SnackBar(content: Text('Code copied')));
                      },
              ),
            ]),
          ),
          if (remaining != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Refreshes in ${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          if (sync.pendingRequests.isNotEmpty) ...[
            _label(context, 'Join requests'),
            for (final request in sync.pendingRequests)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(deviceIcons[request.icon]),
                title: Text(request.name),
                subtitle: Text(
                    '${request.address} · ${request.usingCode ? 'Code verified' : 'Nearby request'}'),
                trailing: Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Decline',
                      onPressed: () => sync.rejectRequest(request.id),
                      icon: Icon(Icons.close, color: cs.error),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Accept',
                      onPressed: () => sync.approveRequest(request.id),
                      icon: const Icon(Icons.check),
                    ),
                  ],
                ),
              ),
          ],
        ],
        _label(context, 'Devices'),
        _deviceTile(context, s.name, s.icon, 'This device',
            onEdit: () => editDevice(context, s, sync)),
        for (final p in others)
          _deviceTile(context, p.name, p.icon, p.host ? 'Host' : null),
        const SizedBox(height: 20),
        TextButton.icon(
          onPressed: () async {
            await sync.leave();
            if (context.mounted) {
              setState(() {
                _joining = false;
                _withCode = false;
              });
            }
          },
          style: TextButton.styleFrom(foregroundColor: cs.error),
          icon: const Icon(Icons.link_off),
          label: Text(s.isHost ? 'Stop hosting' : 'Leave'),
        ),
      ],
    );
  }

  Widget _deviceTile(BuildContext context, String name, int icon, String? sub,
      {VoidCallback? onEdit}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(deviceIcons[icon]),
      title: Text(name),
      subtitle: sub == null ? null : Text(sub),
      trailing: onEdit == null
          ? null
          : IconButton(
              icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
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
                decoration: const InputDecoration(
                    labelText: 'Name', border: OutlineInputBorder()),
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
                              foregroundColor:
                                  Theme.of(c).colorScheme.onSurfaceVariant),
                      icon: Icon(deviceIcons[i]),
                      onPressed: () => setState(() => icon = i),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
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

  static const _intervals = [
    (0, 'Off'),
    (15, '15 min'),
    (60, '1 hour'),
    (360, '6 hours'),
    (1440, 'Daily')
  ];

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

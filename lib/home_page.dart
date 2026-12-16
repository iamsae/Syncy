import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'sheets.dart';
import 'sync_service.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.settings,
    required this.sync,
    required this.wallpaper,
    required this.busy,
    required this.onNext,
    required this.onUpload,
    required this.onApply,
  });

  final Settings settings;
  final Sync sync;
  final Wallpaper? wallpaper;
  final bool busy;
  final VoidCallback onNext, onUpload;
  final VoidCallback? onApply;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _showingRequest = false;
  final _shownRequests = <String>{};

  Settings get settings => widget.settings;
  Sync get sync => widget.sync;
  Wallpaper? get wallpaper => widget.wallpaper;
  bool get busy => widget.busy;
  VoidCallback get onNext => widget.onNext;
  VoidCallback get onUpload => widget.onUpload;
  VoidCallback? get onApply => widget.onApply;

  @override
  void initState() {
    super.initState();
    sync.addListener(_showJoinRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showJoinRequest());
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sync != widget.sync) {
      oldWidget.sync.removeListener(_showJoinRequest);
      sync.addListener(_showJoinRequest);
    }
    _showJoinRequest();
  }

  @override
  void dispose() {
    sync.removeListener(_showJoinRequest);
    super.dispose();
  }

  void _showJoinRequest() {
    if (!mounted || _showingRequest || !settings.isHost) return;
    JoinRequest? next;
    for (final request in sync.pendingRequests) {
      if (!_shownRequests.contains(request.id)) {
        next = request;
        break;
      }
    }
    if (next == null) return;
    _showingRequest = true;
    _shownRequests.add(next.id);
    final request = next;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _showingRequest = false;
        return;
      }
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Device wants to join'),
          content: Text(
              '${request.name} (${request.address}) is requesting access to this sync group.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Decline'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Accept'),
            ),
          ],
        ),
      );
      if (accepted == true) {
        await sync.approveRequest(request.id);
      } else {
        await sync.rejectRequest(request.id);
      }
      _showingRequest = false;
      _showJoinRequest();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 380;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                children: [
                  _TopBar(settings: settings, sync: sync),
                  SizedBox(
                    height: 2,
                    child: busy ? const LinearProgressIndicator(minHeight: 2) : null,
                  ),
                  const SizedBox(height: 10),
                  Expanded(child: _Preview(wallpaper: wallpaper)),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(32),
                    ),
                    child: Row(
                      children: [
                        if (compact) ...[
                          IconButton(
                            tooltip: 'Upload',
                            onPressed: busy ? null : onUpload,
                            icon: const Icon(Icons.upload_outlined),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            onPressed: busy ? null : onNext,
                            icon: const Icon(Icons.shuffle),
                          ),
                        ] else ...[
                          TextButton.icon(
                            onPressed: busy ? null : onUpload,
                            icon: const Icon(Icons.upload_outlined),
                            label: const Text('Upload'),
                          ),
                          TextButton.icon(
                            onPressed: busy ? null : onNext,
                            icon: const Icon(Icons.shuffle),
                            label: const Text('Next'),
                          ),
                        ],
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: onApply,
                          icon: const Icon(Icons.check),
                          label: const Text('Apply'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.settings, required this.sync});
  final Settings settings;
  final Sync sync;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final n = sync.peers.length;
        final (label, dot) = switch (sync.link) {
          SyncLink.off => ('Not syncing', cs.outline),
          SyncLink.connecting => ('Searching…', cs.tertiary),
          SyncLink.hosting => (n > 1 ? 'Hosting · $n devices' : 'Hosting', cs.primary),
          SyncLink.online => ('Synced · $n devices', cs.primary),
        };
        return Row(
          children: [
            Text('Syncy', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const Spacer(),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => showPanel(context, (_) => DevicesPanel(settings: settings, sync: sync)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Text(label, style: Theme.of(context).textTheme.labelLarge),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.tune),
              onPressed: () => showPanel(context, (_) => SettingsPanel(settings: settings)),
            ),
          ],
        );
      },
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.wallpaper});
  final Wallpaper? wallpaper;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
        color: cs.surfaceContainerHigh,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: wallpaper == null
              ? Center(
                  key: const ValueKey('empty'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wallpaper_outlined, size: 40, color: cs.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text('No wallpaper yet', style: TextStyle(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text('Tap Next or Upload', style: TextStyle(color: cs.outline)),
                    ],
                  ),
                )
              : SizedBox.expand(
                  key: ValueKey(wallpaper!.ts),
                  child: Image.memory(
                    wallpaper!.bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 1400,
                    gaplessPlayback: true,
                  ),
                ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/photo_storage.dart';
import '../models/visit.dart';
import '../visits_controller.dart';
import '../widgets/sync_badge.dart';
import 'log_visit_screen.dart';

/// Screen 1: today's visits, each with its sync state.
class VisitsScreen extends StatefulWidget {
  const VisitsScreen({super.key, required this.controller});
  final VisitsController controller;

  @override
  State<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends State<VisitsScreen> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Redraw once a second so "retry in 8s" counts down.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.controller.unsyncedCount > 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _openForm() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LogVisitScreen(controller: widget.controller),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Visit saved on your phone. It will sync when it can.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Today's visits"),
                Text(
                  DateFormat('EEEE d MMMM').format(DateTime.now()),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Sync now',
                icon: const Icon(Icons.sync),
                onPressed: c.unsyncedCount == 0 ? null : c.retryNow,
              ),
            ],
          ),
          body: !c.loaded
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    if (c.canSimulateNetwork) _NetworkSwitch(controller: c),
                    _SummaryBar(controller: c),
                    Expanded(
                      child: c.today.isEmpty
                          ? const _EmptyState()
                          : RefreshIndicator(
                              onRefresh: c.retryNow,
                              child: ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  96,
                                ),
                                itemCount: c.today.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, i) => _VisitCard(
                                  visit: c.today[i],
                                  onRetry: c.retryNow,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _openForm,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Log visit'),
          ),
        );
      },
    );
  }
}

class _NetworkSwitch extends StatelessWidget {
  const _NetworkSwitch({required this.controller});
  final VisitsController controller;

  @override
  Widget build(BuildContext context) {
    final online = controller.simulatedOnline;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: online ? scheme.surfaceContainerHighest : scheme.errorContainer,
      child: SwitchListTile(
        dense: true,
        secondary: Icon(online ? Icons.wifi : Icons.wifi_off),
        title: Text(online ? 'Signal (simulated)' : 'No signal (simulated)'),
        subtitle: const Text('Demo switch for the stub sync endpoint'),
        value: online,
        onChanged: (v) => controller.simulatedOnline = v,
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  const _SummaryBar({required this.controller});
  final VisitsController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.today.isEmpty) return const SizedBox.shrink();
    final allDone = c.unsyncedCount == 0;
    final text = allDone
        ? 'All ${c.today.length} visits synced'
        : '${c.unsyncedCount} of ${c.today.length} waiting to sync. '
              'Safe on this phone.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Icon(
            allDone ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.storefront_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            const Text('No visits logged today'),
            const SizedBox(height: 4),
            Text(
              'Tap Log visit after each shop. It works without signal.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit, required this.onRetry});
  final Visit visit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final photo = PhotoStorage.fileFor(visit.photoPath);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: visit.syncStatus == SyncStatus.failed ? onRetry : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: photo != null
                      ? Image.file(photo, fit: BoxFit.cover, cacheWidth: 168)
                      : ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.storefront_outlined),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            visit.shopName,
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          DateFormat.jm().format(visit.createdAt),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      visit.outcome.label,
                      style: theme.textTheme.labelLarge,
                    ),
                    if (visit.note.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        visit.note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 8),
                    SyncBadge(visit: visit),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

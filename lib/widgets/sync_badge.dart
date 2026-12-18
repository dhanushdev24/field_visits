import 'package:flutter/material.dart';

import '../models/visit.dart';

/// Small label that says where a visit is in its trip to the server.
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.visit});
  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (
      IconData icon,
      String text,
      Color color,
    ) = switch (visit.syncStatus) {
      SyncStatus.synced => (Icons.cloud_done, 'Synced', Colors.green.shade700),
      SyncStatus.syncing => (Icons.cloud_upload, 'Syncing…', scheme.primary),
      SyncStatus.pending => (
        Icons.schedule,
        'Saved on phone, waiting to sync',
        scheme.outline,
      ),
      SyncStatus.failed => (Icons.cloud_off, _failedText(visit), scheme.error),
    };

    return Semantics(
      label: 'Sync status: $text',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (visit.syncStatus == SyncStatus.syncing)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  static String _failedText(Visit v) {
    final next = v.nextAttemptAt;
    final reason = v.lastError ?? 'Sync failed';
    if (next == null) return '$reason. Tap to retry';
    final secs = next.difference(DateTime.now()).inSeconds;
    if (secs <= 0) return '$reason. Retrying…';
    final wait = secs < 60 ? '${secs}s' : '${(secs / 60).ceil()}m';
    return '$reason. Retry in $wait (try ${v.attempts})';
  }
}

import 'dart:async';
import 'dart:math';

import '../data/visit_api.dart';
import '../data/visit_store.dart';
import '../models/visit.dart';

typedef Clock = DateTime Function();

/// Result of one pass over the outbox.
class SyncReport {
  const SyncReport({this.synced = 0, this.failed = 0, this.skipped = 0});
  final int synced;
  final int failed;

  /// Not yet due for retry.
  final int skipped;

  @override
  String toString() =>
      'SyncReport(synced: $synced, failed: $failed, skipped: $skipped)';
}

/// Pushes unsynced visits to the [VisitApi], one at a time, oldest first.
///
/// Rules:
/// * Every state change is written to the [VisitStore] first, so a crash or
///   kill mid-sync loses nothing. A visit left in `syncing` after a crash is
///   simply tried again.
/// * A failed upload is retried with exponential backoff:
///   [baseDelay] * 2^(attempts-1), capped at [maxDelay], with optional jitter.
/// * Errors marked not retryable stay `failed` with no next attempt until
///   the user retries by hand ([syncNow] with `force: true`).
/// * Only one pass runs at a time. A call made during a pass schedules
///   another pass right after it.
class SyncService {
  SyncService({
    required this.store,
    required this.api,
    Clock? clock,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
    this.heartbeat = const Duration(seconds: 30),
    bool jitter = true,
    Random? random,
    this.onChange,
  }) : _clock = clock ?? DateTime.now,
       _jitter = jitter,
       _random = random ?? Random();

  final VisitStore store;
  final VisitApi api;
  final Duration baseDelay;
  final Duration maxDelay;

  /// How often to try anyway, to notice the network coming back.
  final Duration heartbeat;

  /// Called after every stored change, so the UI can refresh.
  void Function()? onChange;

  final Clock _clock;
  final bool _jitter;
  final Random _random;

  Future<SyncReport>? _running;
  bool _rerunRequested = false;
  bool _rerunForce = false;
  Timer? _retryTimer;
  Timer? _heartbeatTimer;

  bool get isRunning => _running != null;

  /// Delay before the next try, after [attempts] failed tries (1-based).
  Duration backoffFor(int attempts) {
    final exp = max(0, attempts - 1);
    final ms = baseDelay.inMilliseconds * pow(2, min(exp, 20));
    var capped = min(ms.toDouble(), maxDelay.inMilliseconds.toDouble());
    if (_jitter) {
      // +/- 20% so a fleet of phones does not retry in lockstep.
      capped *= 0.8 + _random.nextDouble() * 0.4;
    }
    return Duration(milliseconds: capped.round());
  }

  /// Starts the heartbeat and runs a first pass.
  void start() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeat, (_) => syncNow());
    syncNow();
  }

  void dispose() {
    _heartbeatTimer?.cancel();
    _retryTimer?.cancel();
  }

  /// Uploads every unsynced visit that is due. With [force], ignores
  /// backoff and tries every unsynced visit now.
  Future<SyncReport> syncNow({bool force = false}) {
    final running = _running;
    if (running != null) {
      _rerunRequested = true;
      _rerunForce = _rerunForce || force;
      return running;
    }
    final run = _runLoop(force);
    _running = run;
    return run;
  }

  Future<SyncReport> _runLoop(bool force) async {
    var synced = 0, failed = 0, skipped = 0;
    try {
      var currentForce = force;
      do {
        _rerunRequested = false;
        _rerunForce = false;
        final r = await _pass(currentForce);
        synced += r.synced;
        failed += r.failed;
        skipped = r.skipped;
        currentForce = _rerunForce;
      } while (_rerunRequested);
    } finally {
      _running = null;
    }
    await _scheduleNextRetry();
    return SyncReport(synced: synced, failed: failed, skipped: skipped);
  }

  Future<SyncReport> _pass(bool force) async {
    var synced = 0, failed = 0, skipped = 0;
    final pending = await store.unsynced();
    for (final visit in pending) {
      final now = _clock();
      final due = visit.nextAttemptAt == null
          ? visit.syncStatus !=
                SyncStatus
                    .failed // failed + no next = manual
          : !visit.nextAttemptAt!.isAfter(now);
      if (!force && !due) {
        skipped++;
        continue;
      }

      await _save(visit.copyWith(syncStatus: SyncStatus.syncing));
      try {
        await api.upload(visit);
        await _save(
          visit.copyWith(
            syncStatus: SyncStatus.synced,
            syncedAt: _clock(),
            clearNextAttemptAt: true,
            clearLastError: true,
          ),
        );
        synced++;
      } catch (e) {
        final attempts = visit.attempts + 1;
        final retryable = e is! SyncException || e.retryable;
        await _save(
          visit.copyWith(
            syncStatus: SyncStatus.failed,
            attempts: attempts,
            lastError: e.toString(),
            nextAttemptAt: retryable
                ? _clock().add(backoffFor(attempts))
                : null,
            clearNextAttemptAt: !retryable,
          ),
        );
        failed++;
      }
    }
    return SyncReport(synced: synced, failed: failed, skipped: skipped);
  }

  Future<void> _save(Visit v) async {
    await store.update(v);
    onChange?.call();
  }

  /// Sets one timer for the soonest scheduled retry.
  Future<void> _scheduleNextRetry() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    final soonest = await nextRetryAt();
    if (soonest == null) return;
    var wait = soonest.difference(_clock());
    if (wait.isNegative) wait = Duration.zero;
    _retryTimer = Timer(wait, syncNow);
  }

  /// Time of the soonest scheduled retry, for display.
  Future<DateTime?> nextRetryAt() async {
    DateTime? soonest;
    for (final v in await store.unsynced()) {
      final next = v.nextAttemptAt;
      if (next != null && (soonest == null || next.isBefore(soonest))) {
        soonest = next;
      }
    }
    return soonest;
  }
}

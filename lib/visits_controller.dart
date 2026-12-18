import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'data/visit_api.dart';
import 'data/visit_store.dart';
import 'models/visit.dart';
import 'sync/sync_service.dart';

/// App state for the two screens. Holds today's visits and drives sync.
class VisitsController extends ChangeNotifier {
  VisitsController({
    required this.store,
    required this.api,
    SyncService? sync,
    Clock? clock,
    this.onSimulatedOnlineChanged,
  }) : _clock = clock ?? DateTime.now {
    this.sync = sync ?? SyncService(store: store, api: api, clock: _clock);
    this.sync.onChange = _reload;
  }

  final VisitStore store;
  final VisitApi api;
  final void Function(bool online)? onSimulatedOnlineChanged;
  late final SyncService sync;
  final Clock _clock;
  final _uuid = const Uuid();

  List<Visit> _today = [];
  List<Visit> get today => _today;
  bool _loaded = false;
  bool get loaded => _loaded;

  int get syncedCount => _today.where((v) => v.isSynced).length;
  int get unsyncedCount => _today.length - syncedCount;

  /// Only meaningful with the [FakeVisitApi] stub: a switch to play with
  /// the network in the demo.
  bool get simulatedOnline =>
      api is FakeVisitApi ? (api as FakeVisitApi).online : true;
  bool get canSimulateNetwork => api is FakeVisitApi;

  set simulatedOnline(bool value) {
    final a = api;
    if (a is! FakeVisitApi) return;
    a.online = value;
    onSimulatedOnlineChanged?.call(value);
    notifyListeners();
    if (value) sync.syncNow(force: true);
  }

  Future<void> start() async {
    await _reload();
    sync.start();
  }

  Future<void> _reload() async {
    final now = _clock();
    final midnight = DateTime(now.year, now.month, now.day);
    _today = await store.createdSince(midnight);
    _loaded = true;
    notifyListeners();
  }

  Future<void> refresh() => _reload();

  /// Saves a visit on the phone first, then tries to sync it.
  /// Returns once it is safely stored; the upload runs in the background.
  Future<Visit> logVisit({
    required String shopName,
    required VisitOutcome outcome,
    required String note,
    String? photoPath,
    String? id,
  }) async {
    final visit = Visit(
      id: id ?? _uuid.v4(),
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      createdAt: _clock(),
      photoPath: photoPath,
    );
    await store.insert(visit);
    await _reload();
    sync.syncNow();
    return visit;
  }

  String newId() => _uuid.v4();

  Future<void> retryNow() => sync.syncNow(force: true);

  @override
  void dispose() {
    sync.dispose();
    super.dispose();
  }
}

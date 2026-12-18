import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/visit.dart';

/// Local, durable storage for visits. The phone is the source of truth:
/// a visit is written here before any network call is attempted.
abstract class VisitStore {
  Future<void> insert(Visit visit);
  Future<void> update(Visit visit);
  Future<Visit?> byId(String id);

  /// Visits created on or after [since], newest first.
  Future<List<Visit>> createdSince(DateTime since);

  /// Every visit not yet on the server, oldest first.
  Future<List<Visit>> unsynced();
}

class SqliteVisitStore implements VisitStore {
  SqliteVisitStore._(this._db, this._factory, this._fixedPath);

  Database _db;
  final DatabaseFactory _factory;
  final String? _fixedPath;

  static const _table = 'visits';

  /// Opens (or creates) the database. Pass [factory] and [path] in tests to
  /// use an in-memory FFI database.
  static Future<SqliteVisitStore> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final f = factory ?? databaseFactory;
    return SqliteVisitStore._(await _openDb(f, path), f, path);
  }

  static Future<Database> _openDb(DatabaseFactory f, String? path) async {
    // Resolve the folder on every open: on iOS the app's data folder can
    // move (e.g. after an app update), and the old path then points nowhere.
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'visits.db');
    return f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE $_table (
              id TEXT PRIMARY KEY,
              shop_name TEXT NOT NULL,
              outcome TEXT NOT NULL,
              note TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              photo_path TEXT,
              sync_status TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              next_attempt_at INTEGER,
              last_error TEXT,
              synced_at INTEGER
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_visits_created ON $_table(created_at)',
          );
          await db.execute(
            'CREATE INDEX idx_visits_status ON $_table(sync_status)',
          );
        },
      ),
    );
  }

  /// Runs [op]. If SQLite says the file became read-only or was moved
  /// under us (SQLITE_READONLY_DBMOVED, code 1032), reopens the database at
  /// its current location and tries once more, so a save is not lost.
  Future<T> _run<T>(Future<T> Function(Database db) op) async {
    try {
      return await op(_db);
    } on DatabaseException catch (e) {
      if (!e.isReadOnlyError()) rethrow;
      try {
        await _db.close();
      } catch (_) {}
      _db = await _openDb(_factory, _fixedPath);
      return op(_db);
    }
  }

  @override
  Future<void> insert(Visit visit) => _run(
    (db) => db.insert(
      _table,
      visit.toRow(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    ),
  );

  @override
  Future<void> update(Visit visit) => _run(
    (db) => db.update(
      _table,
      visit.toRow(),
      where: 'id = ?',
      whereArgs: [visit.id],
    ),
  );

  @override
  Future<Visit?> byId(String id) async {
    final rows = await _run(
      (db) => db.query(_table, where: 'id = ?', whereArgs: [id]),
    );
    return rows.isEmpty ? null : Visit.fromRow(rows.first);
  }

  @override
  Future<List<Visit>> createdSince(DateTime since) async {
    final rows = await _run(
      (db) => db.query(
        _table,
        where: 'created_at >= ?',
        whereArgs: [since.millisecondsSinceEpoch],
        orderBy: 'created_at DESC',
      ),
    );
    return rows.map(Visit.fromRow).toList();
  }

  @override
  Future<List<Visit>> unsynced() async {
    final rows = await _run(
      (db) => db.query(
        _table,
        where: 'sync_status != ?',
        whereArgs: [SyncStatus.synced.name],
        orderBy: 'created_at ASC',
      ),
    );
    return rows.map(Visit.fromRow).toList();
  }

  Future<void> close() => _db.close();
}

/// Plain in-memory store. Used by tests; not durable.
class InMemoryVisitStore implements VisitStore {
  final Map<String, Visit> _visits = {};

  @override
  Future<void> insert(Visit visit) async {
    if (_visits.containsKey(visit.id)) {
      throw StateError('Duplicate visit ${visit.id}');
    }
    _visits[visit.id] = visit;
  }

  @override
  Future<void> update(Visit visit) async => _visits[visit.id] = visit;

  @override
  Future<Visit?> byId(String id) async => _visits[id];

  @override
  Future<List<Visit>> createdSince(DateTime since) async =>
      _visits.values.where((v) => !v.createdAt.isBefore(since)).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<List<Visit>> unsynced() async =>
      _visits.values.where((v) => !v.isSynced).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

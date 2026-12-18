/// What happened at the shop.
enum VisitOutcome {
  orderPlaced('Order placed'),
  followUp('Follow-up needed'),
  notInterested('Not interested'),
  shopClosed('Shop closed');

  const VisitOutcome(this.label);
  final String label;

  static VisitOutcome fromName(String name) => VisitOutcome.values.firstWhere(
    (o) => o.name == name,
    orElse: () => VisitOutcome.followUp,
  );
}

/// Where a visit is in its trip to the server.
enum SyncStatus {
  /// Saved on the phone, never tried or waiting for its next try.
  pending,

  /// An upload is in flight right now.
  syncing,

  /// The server has it. Nothing more to do.
  synced,

  /// The last try failed. It will be retried at [Visit.nextAttemptAt].
  failed;

  static SyncStatus fromName(String name) => SyncStatus.values.firstWhere(
    (s) => s.name == name,
    orElse: () => SyncStatus.pending,
  );
}

class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    this.photoPath,
    this.syncStatus = SyncStatus.pending,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
    this.syncedAt,
  });

  /// Client-generated UUID. Also used as the idempotency key on the server,
  /// so a retry after a lost response never creates a duplicate.
  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final DateTime createdAt;
  final String? photoPath;

  final SyncStatus syncStatus;
  final int attempts;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final DateTime? syncedAt;

  bool get isSynced => syncStatus == SyncStatus.synced;

  Visit copyWith({
    SyncStatus? syncStatus,
    int? attempts,
    DateTime? nextAttemptAt,
    bool clearNextAttemptAt = false,
    String? lastError,
    bool clearLastError = false,
    DateTime? syncedAt,
  }) {
    return Visit(
      id: id,
      shopName: shopName,
      outcome: outcome,
      note: note,
      createdAt: createdAt,
      photoPath: photoPath,
      syncStatus: syncStatus ?? this.syncStatus,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: clearNextAttemptAt
          ? null
          : (nextAttemptAt ?? this.nextAttemptAt),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  Map<String, Object?> toRow() => {
    'id': id,
    'shop_name': shopName,
    'outcome': outcome.name,
    'note': note,
    'created_at': createdAt.millisecondsSinceEpoch,
    'photo_path': photoPath,
    'sync_status': syncStatus.name,
    'attempts': attempts,
    'next_attempt_at': nextAttemptAt?.millisecondsSinceEpoch,
    'last_error': lastError,
    'synced_at': syncedAt?.millisecondsSinceEpoch,
  };

  factory Visit.fromRow(Map<String, Object?> row) {
    DateTime? ms(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);
    return Visit(
      id: row['id'] as String,
      shopName: row['shop_name'] as String,
      outcome: VisitOutcome.fromName(row['outcome'] as String),
      note: row['note'] as String,
      createdAt: ms(row['created_at'])!,
      photoPath: row['photo_path'] as String?,
      syncStatus: SyncStatus.fromName(row['sync_status'] as String),
      attempts: row['attempts'] as int,
      nextAttemptAt: ms(row['next_attempt_at']),
      lastError: row['last_error'] as String?,
      syncedAt: ms(row['synced_at']),
    );
  }

  /// What gets sent to the server. Sync bookkeeping stays on the phone.
  Map<String, Object?> toPayload() => {
    'id': id,
    'shop_name': shopName,
    'outcome': outcome.name,
    'note': note,
    'created_at': createdAt.toUtc().toIso8601String(),
    'has_photo': photoPath != null,
  };
}

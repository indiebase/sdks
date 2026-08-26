import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:indiebase/indiebase.dart';

abstract interface class DriftSyncCollectionAdapter {
  /// Runs inside the host database transaction used to advance the cursor.
  Future<void> applyRemote(SyncScope scope, SyncChange change);
}

class DriftSyncConflict {
  const DriftSyncConflict({
    required this.scope,
    required this.collection,
    required this.recordId,
    required this.mutationId,
    required this.remote,
  });

  final SyncScope scope;
  final String collection;
  final String recordId;
  final String mutationId;
  final SyncChange remote;
}

class DriftBlockedMutation {
  const DriftBlockedMutation({
    required this.mutation,
    required this.code,
    required this.message,
  });

  final SyncMutation mutation;
  final String code;
  final String message;
}

typedef SyncBusinessWrite = Future<void> Function();

class DriftSyncStore implements SyncStoreAdapter {
  DriftSyncStore(
    this.database, {
    required Map<String, DriftSyncCollectionAdapter> collections,
    Random? random,
  }) : _collections = Map.unmodifiable(collections),
       _random = random ?? Random.secure();

  final DatabaseConnectionUser database;
  final Map<String, DriftSyncCollectionAdapter> _collections;
  final Random _random;

  Future<void> initialize() async {
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS _indiebase_sync_state (
        project_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        collection TEXT NOT NULL,
        cursor TEXT,
        PRIMARY KEY (project_id, user_id, collection)
      ) STRICT
    ''');
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS _indiebase_sync_revisions (
        project_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        collection TEXT NOT NULL,
        record_id TEXT NOT NULL,
        revision INTEGER NOT NULL CHECK (revision > 0),
        PRIMARY KEY (project_id, user_id, collection, record_id)
      ) STRICT
    ''');
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS _indiebase_sync_outbox (
        project_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        collection TEXT NOT NULL,
        mutation_id TEXT NOT NULL,
        record_id TEXT NOT NULL,
        operation TEXT NOT NULL CHECK (operation IN ('put', 'delete')),
        base_revision INTEGER NOT NULL CHECK (base_revision >= 0),
        payload TEXT CHECK (payload IS NULL OR json_valid(payload)),
        state TEXT NOT NULL CHECK (state IN ('pending', 'sending', 'blocked')),
        error_code TEXT,
        error_message TEXT,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (project_id, user_id, collection, mutation_id)
      ) STRICT
    ''');
    await database.customStatement('''
      CREATE INDEX IF NOT EXISTS _indiebase_sync_outbox_batch
      ON _indiebase_sync_outbox (project_id, user_id, collection, state, created_at, mutation_id)
    ''');
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS _indiebase_sync_conflicts (
        project_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        collection TEXT NOT NULL,
        record_id TEXT NOT NULL,
        mutation_id TEXT NOT NULL,
        remote_revision INTEGER NOT NULL,
        remote_deleted INTEGER NOT NULL CHECK (remote_deleted IN (0, 1)),
        remote_updated_at INTEGER NOT NULL,
        remote_payload TEXT CHECK (remote_payload IS NULL OR json_valid(remote_payload)),
        PRIMARY KEY (project_id, user_id, collection, record_id)
      ) STRICT
    ''');
  }

  Future<void> put(
    SyncScope scope,
    String collection,
    String recordId,
    JsonObject payload, {
    required SyncBusinessWrite writeBusiness,
  }) => _write(
    scope,
    collection,
    recordId,
    SyncMutationOperation.put,
    payload,
    writeBusiness,
  );

  Future<void> delete(
    SyncScope scope,
    String collection,
    String recordId, {
    required SyncBusinessWrite writeBusiness,
  }) => _write(
    scope,
    collection,
    recordId,
    SyncMutationOperation.delete,
    null,
    writeBusiness,
  );

  Future<void> _write(
    SyncScope scope,
    String collection,
    String recordId,
    SyncMutationOperation operation,
    JsonObject? payload,
    SyncBusinessWrite writeBusiness,
  ) async {
    _adapter(collection);
    await database.transaction(() async {
      await writeBusiness();
      final existing = await _select(
        '''SELECT mutation_id FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ? AND state = 'pending'
           ORDER BY created_at DESC LIMIT 1''',
        [scope.projectId, scope.userId, collection, recordId],
      );
      final payloadText = payload == null ? null : jsonEncode(payload);
      if (existing.isNotEmpty) {
        await database.customStatement(
          '''UPDATE _indiebase_sync_outbox SET operation = ?, payload = ?
             WHERE project_id = ? AND user_id = ? AND collection = ? AND mutation_id = ?''',
          [
            operation.name,
            payloadText,
            scope.projectId,
            scope.userId,
            collection,
            existing.single.data['mutation_id'],
          ],
        );
        return;
      }
      final revision = await _knownRevision(scope, collection, recordId);
      await database.customStatement(
        '''INSERT INTO _indiebase_sync_outbox
           (project_id, user_id, collection, mutation_id, record_id, operation, base_revision, payload, state, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?)''',
        [
          scope.projectId,
          scope.userId,
          collection,
          _mutationId(),
          recordId,
          operation.name,
          revision,
          payloadText,
          DateTime.now().millisecondsSinceEpoch,
        ],
      );
    });
  }

  @override
  Future<SyncStoreBatch> readBatch(
    SyncScope scope,
    String collection, {
    required int maxMutations,
  }) async {
    _adapter(collection);
    return database.transaction(() async {
      final cursorRows = await _select(
        '''SELECT cursor FROM _indiebase_sync_state
           WHERE project_id = ? AND user_id = ? AND collection = ?''',
        [scope.projectId, scope.userId, collection],
      );
      var rows = await _outboxRows(scope, collection, 'sending', maxMutations);
      if (rows.isEmpty) {
        rows = await _select(
          '''SELECT mutation_id, record_id, operation, base_revision, payload
             FROM _indiebase_sync_outbox candidate
             WHERE project_id = ? AND user_id = ? AND collection = ? AND state = 'pending'
             AND NOT EXISTS (
               SELECT 1 FROM _indiebase_sync_outbox blocked
               WHERE blocked.project_id = candidate.project_id AND blocked.user_id = candidate.user_id
               AND blocked.collection = candidate.collection AND blocked.record_id = candidate.record_id
               AND blocked.state IN ('sending', 'blocked')
             )
             ORDER BY created_at, mutation_id LIMIT ?''',
          [scope.projectId, scope.userId, collection, maxMutations],
        );
        for (final row in rows) {
          await database.customStatement(
            '''UPDATE _indiebase_sync_outbox SET state = 'sending'
               WHERE project_id = ? AND user_id = ? AND collection = ? AND mutation_id = ? AND state = 'pending' ''',
            [
              scope.projectId,
              scope.userId,
              collection,
              row.data['mutation_id'],
            ],
          );
        }
      }
      return SyncStoreBatch(
        cursor: cursorRows.isEmpty
            ? null
            : cursorRows.single.data['cursor'] as String?,
        mutations: rows.map(_mutationFromRow).toList(growable: false),
      );
    });
  }

  @override
  Future<void> applyExchange(
    SyncScope scope,
    String collection,
    SyncStoreBatch sent,
    SyncExchangeResponse response,
  ) async {
    final adapter = _adapter(collection);
    await database.transaction(() async {
      for (final result in response.mutationResults) {
        final mutation = sent.mutations
            .where((value) => value.mutationId == result.mutationId)
            .firstOrNull;
        if (mutation == null) throw StateError('Unknown sync mutation result');
        switch (result.status) {
          case SyncMutationStatus.applied:
          case SyncMutationStatus.duplicate:
            await _deleteOutbox(scope, collection, result.mutationId);
            await _deleteConflictByRecord(scope, collection, mutation.recordId);
            if (result.record != null) {
              await _saveRevision(scope, collection, result.record!);
              await database.customStatement(
                '''UPDATE _indiebase_sync_outbox SET base_revision = ?
                   WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ? AND state = 'pending' ''',
                [
                  result.record!.revision,
                  scope.projectId,
                  scope.userId,
                  collection,
                  mutation.recordId,
                ],
              );
            }
          case SyncMutationStatus.conflict:
            await _blockOutbox(
              scope,
              collection,
              result.mutationId,
              result.error?.code ?? 'sync_conflict',
              result.error?.message ?? 'Remote revision does not match',
            );
            if (result.record != null) {
              await _saveConflict(
                scope,
                collection,
                result.mutationId,
                result.record!,
              );
            }
          case SyncMutationStatus.rejected:
            await _blockOutbox(
              scope,
              collection,
              result.mutationId,
              result.error?.code ?? 'sync_rejected',
              result.error?.message ?? 'Mutation was rejected',
            );
        }
      }
      for (final change in response.changes) {
        final knownRevision = await _knownRevision(
          scope,
          collection,
          change.recordId,
        );
        if (change.revision <= knownRevision) continue;
        final pending = await _select(
          '''SELECT mutation_id FROM _indiebase_sync_outbox
             WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ? LIMIT 1''',
          [scope.projectId, scope.userId, collection, change.recordId],
        );
        if (pending.isEmpty) {
          await adapter.applyRemote(scope, change);
        } else {
          await _saveConflict(
            scope,
            collection,
            pending.single.data['mutation_id']! as String,
            change,
          );
        }
        await _saveRevision(scope, collection, change);
      }
      await database.customStatement(
        '''INSERT INTO _indiebase_sync_state (project_id, user_id, collection, cursor)
           VALUES (?, ?, ?, ?)
           ON CONFLICT(project_id, user_id, collection) DO UPDATE SET cursor = excluded.cursor''',
        [scope.projectId, scope.userId, collection, response.nextCursor],
      );
    });
  }

  Future<List<DriftSyncConflict>> conflicts(
    SyncScope scope,
    String collection,
  ) async {
    _adapter(collection);
    final rows = await _select(
      '''SELECT record_id, mutation_id, remote_revision, remote_deleted, remote_updated_at, remote_payload
         FROM _indiebase_sync_conflicts
         WHERE project_id = ? AND user_id = ? AND collection = ? ORDER BY record_id''',
      [scope.projectId, scope.userId, collection],
    );
    return rows
        .map((row) {
          final data = row.data;
          return DriftSyncConflict(
            scope: scope,
            collection: collection,
            recordId: data['record_id']! as String,
            mutationId: data['mutation_id']! as String,
            remote: SyncChange(
              recordId: data['record_id']! as String,
              revision: data['remote_revision']! as int,
              deleted: data['remote_deleted'] == 1,
              updatedAt: data['remote_updated_at']! as int,
              payload: data['remote_payload'] == null
                  ? null
                  : _parseMap(jsonDecode(data['remote_payload']! as String)),
            ),
          );
        })
        .toList(growable: false);
  }

  Future<List<DriftBlockedMutation>> blockedMutations(
    SyncScope scope,
    String collection,
  ) async {
    _adapter(collection);
    final rows = await _select(
      '''SELECT mutation_id, record_id, operation, base_revision, payload, error_code, error_message
         FROM _indiebase_sync_outbox
         WHERE project_id = ? AND user_id = ? AND collection = ? AND state = 'blocked'
         ORDER BY created_at, mutation_id''',
      [scope.projectId, scope.userId, collection],
    );
    return rows
        .map(
          (row) => DriftBlockedMutation(
            mutation: _mutationFromRow(row),
            code: row.data['error_code']! as String,
            message: row.data['error_message']! as String,
          ),
        )
        .toList(growable: false);
  }

  Future<void> acceptRemote(DriftSyncConflict conflict) async {
    final adapter = _adapter(conflict.collection);
    await database.transaction(() async {
      await adapter.applyRemote(conflict.scope, conflict.remote);
      await _saveRevision(conflict.scope, conflict.collection, conflict.remote);
      await database.customStatement(
        '''DELETE FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ?''',
        [
          conflict.scope.projectId,
          conflict.scope.userId,
          conflict.collection,
          conflict.recordId,
        ],
      );
      await _deleteConflict(conflict);
    });
  }

  Future<void> retryLocal(
    DriftSyncConflict conflict, {
    JsonObject? mergedPayload,
    SyncBusinessWrite? writeBusiness,
  }) async {
    if (conflict.remote.deleted) {
      throw StateError('A tombstoned recordId cannot be reused');
    }
    await database.transaction(() async {
      if (writeBusiness != null) await writeBusiness();
      final rows = await _select(
        '''SELECT operation, payload FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ?
           AND state IN ('pending', 'blocked')
           ORDER BY CASE state WHEN 'pending' THEN 0 ELSE 1 END, created_at DESC, mutation_id DESC LIMIT 1''',
        [
          conflict.scope.projectId,
          conflict.scope.userId,
          conflict.collection,
          conflict.recordId,
        ],
      );
      if (rows.isEmpty) throw StateError('Sync conflict is no longer pending');
      final row = rows.single.data;
      final payload = mergedPayload == null
          ? row['payload'] as String?
          : jsonEncode(mergedPayload);
      await database.customStatement(
        '''DELETE FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ?''',
        [
          conflict.scope.projectId,
          conflict.scope.userId,
          conflict.collection,
          conflict.recordId,
        ],
      );
      await database.customStatement(
        '''INSERT INTO _indiebase_sync_outbox
           (project_id, user_id, collection, mutation_id, record_id, operation, base_revision, payload, state, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?)''',
        [
          conflict.scope.projectId,
          conflict.scope.userId,
          conflict.collection,
          _mutationId(),
          conflict.recordId,
          row['operation'],
          conflict.remote.revision,
          payload,
          DateTime.now().millisecondsSinceEpoch,
        ],
      );
      await _deleteConflict(conflict);
    });
  }

  Future<void> discardMutation(
    SyncScope scope,
    String collection,
    String mutationId,
  ) async {
    _adapter(collection);
    await database.transaction(() async {
      await _deleteOutbox(scope, collection, mutationId);
      await database.customStatement(
        '''DELETE FROM _indiebase_sync_conflicts
           WHERE project_id = ? AND user_id = ? AND collection = ? AND mutation_id = ?''',
        [scope.projectId, scope.userId, collection, mutationId],
      );
    });
  }

  Future<List<QueryRow>> _outboxRows(
    SyncScope scope,
    String collection,
    String state,
    int limit,
  ) => _select(
    '''SELECT mutation_id, record_id, operation, base_revision, payload
           FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND state = ?
           ORDER BY created_at, mutation_id LIMIT ?''',
    [scope.projectId, scope.userId, collection, state, limit],
  );

  SyncMutation _mutationFromRow(QueryRow row) {
    final data = row.data;
    return SyncMutation(
      mutationId: data['mutation_id']! as String,
      recordId: data['record_id']! as String,
      operation: SyncMutationOperation.values.byName(
        data['operation']! as String,
      ),
      baseRevision: data['base_revision']! as int,
      payload: data['payload'] == null
          ? null
          : _parseMap(jsonDecode(data['payload']! as String)),
    );
  }

  Future<int> _knownRevision(
    SyncScope scope,
    String collection,
    String recordId,
  ) async {
    final rows = await _select(
      '''SELECT revision FROM _indiebase_sync_revisions
         WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ?''',
      [scope.projectId, scope.userId, collection, recordId],
    );
    return rows.isEmpty ? 0 : rows.single.data['revision']! as int;
  }

  Future<void> _saveRevision(
    SyncScope scope,
    String collection,
    SyncChange record,
  ) => database.customStatement(
    '''INSERT INTO _indiebase_sync_revisions
           (project_id, user_id, collection, record_id, revision) VALUES (?, ?, ?, ?, ?)
           ON CONFLICT(project_id, user_id, collection, record_id)
           DO UPDATE SET revision = excluded.revision
           WHERE excluded.revision >= revision''',
    [
      scope.projectId,
      scope.userId,
      collection,
      record.recordId,
      record.revision,
    ],
  );

  Future<void> _saveConflict(
    SyncScope scope,
    String collection,
    String mutationId,
    SyncChange remote,
  ) => database.customStatement(
    '''INSERT INTO _indiebase_sync_conflicts
           (project_id, user_id, collection, record_id, mutation_id, remote_revision,
            remote_deleted, remote_updated_at, remote_payload)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT(project_id, user_id, collection, record_id) DO UPDATE SET
             mutation_id = excluded.mutation_id,
             remote_revision = excluded.remote_revision,
             remote_deleted = excluded.remote_deleted,
             remote_updated_at = excluded.remote_updated_at,
             remote_payload = excluded.remote_payload''',
    [
      scope.projectId,
      scope.userId,
      collection,
      remote.recordId,
      mutationId,
      remote.revision,
      remote.deleted ? 1 : 0,
      remote.updatedAt,
      remote.payload == null ? null : jsonEncode(remote.payload),
    ],
  );

  Future<void> _deleteOutbox(
    SyncScope scope,
    String collection,
    String mutationId,
  ) => database.customStatement(
    '''DELETE FROM _indiebase_sync_outbox
           WHERE project_id = ? AND user_id = ? AND collection = ? AND mutation_id = ?''',
    [scope.projectId, scope.userId, collection, mutationId],
  );

  Future<void> _blockOutbox(
    SyncScope scope,
    String collection,
    String mutationId,
    String code,
    String message,
  ) => database.customStatement(
    '''UPDATE _indiebase_sync_outbox SET state = 'blocked', error_code = ?, error_message = ?
           WHERE project_id = ? AND user_id = ? AND collection = ? AND mutation_id = ?''',
    [code, message, scope.projectId, scope.userId, collection, mutationId],
  );

  Future<void> _deleteConflict(DriftSyncConflict conflict) =>
      _deleteConflictByRecord(
        conflict.scope,
        conflict.collection,
        conflict.recordId,
      );

  Future<void> _deleteConflictByRecord(
    SyncScope scope,
    String collection,
    String recordId,
  ) => database.customStatement(
    '''DELETE FROM _indiebase_sync_conflicts
           WHERE project_id = ? AND user_id = ? AND collection = ? AND record_id = ?''',
    [scope.projectId, scope.userId, collection, recordId],
  );

  DriftSyncCollectionAdapter _adapter(String collection) {
    final adapter = _collections[collection];
    if (adapter == null) {
      throw ArgumentError.value(
        collection,
        'collection',
        'No Drift sync collection adapter is registered',
      );
    }
    return adapter;
  }

  Future<List<QueryRow>> _select(String sql, List<Object?> variables) =>
      database
          .customSelect(
            sql,
            variables: variables.map(Variable<Object>.new).toList(),
          )
          .get();

  String _mutationId() {
    final bytes = List<int>.generate(24, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceFirst(RegExp(r'=+$'), '');
  }
}

JsonObject _parseMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  throw const FormatException('Expected a JSON object');
}

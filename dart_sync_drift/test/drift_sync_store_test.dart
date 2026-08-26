import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:indiebase/indiebase.dart';
import 'package:indiebase_sync_drift/indiebase_sync_drift.dart';
import 'package:test/test.dart';

class TestDatabase extends GeneratedDatabase {
  TestDatabase() : super(NativeDatabase.memory());

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  int get schemaVersion => 1;
}

class TripsAdapter implements DriftSyncCollectionAdapter {
  TripsAdapter(this.database);

  final TestDatabase database;
  bool fail = false;

  @override
  Future<void> applyRemote(SyncScope scope, SyncChange change) async {
    if (change.deleted) {
      await database.customStatement(
        'DELETE FROM trips WHERE owner = ? AND id = ?',
        [scope.userId, change.recordId],
      );
    } else {
      await database.customStatement(
        '''INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)
           ON CONFLICT(owner, id) DO UPDATE SET place = excluded.place''',
        [scope.userId, change.recordId, change.payload!['place']],
      );
    }
    if (fail) throw StateError('business adapter failed');
  }
}

const scope = SyncScope(projectId: 'project-1', userId: 'user-1');
const otherScope = SyncScope(projectId: 'project-1', userId: 'user-2');

Future<List<QueryRow>> select(
  TestDatabase database,
  String sql, [
  List<Variable> variables = const [],
]) => database.customSelect(sql, variables: variables).get();

void main() {
  late TestDatabase database;
  late TripsAdapter trips;
  late DriftSyncStore store;

  setUp(() async {
    database = TestDatabase();
    await database.customStatement('''
      CREATE TABLE trips (
        owner TEXT NOT NULL,
        id TEXT NOT NULL,
        place TEXT NOT NULL,
        PRIMARY KEY (owner, id)
      ) STRICT
    ''');
    trips = TripsAdapter(database);
    store = DriftSyncStore(database, collections: {'trips': trips});
    await store.initialize();
  });

  tearDown(() => database.close());

  test('commits the business write and outbox intent together', () async {
    await store.put(
      scope,
      'trips',
      'trip-1',
      {'place': 'Shanghai'},
      writeBusiness: () => database.customStatement(
        'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
        [scope.userId, 'trip-1', 'Shanghai'],
      ),
    );

    expect(
      (await select(database, 'SELECT place FROM trips')).single.data['place'],
      'Shanghai',
    );
    final batch = await store.readBatch(scope, 'trips', maxMutations: 6);
    expect(batch.cursor, isNull);
    expect(batch.mutations.single, isA<SyncMutation>());
    expect(batch.mutations.single.payload, {'place': 'Shanghai'});
    expect(
      (await store.readBatch(otherScope, 'trips', maxMutations: 6)).mutations,
      isEmpty,
    );
  });

  test(
    'does not reapply a revision acknowledged by the same exchange',
    () async {
      await store.put(
        scope,
        'trips',
        'trip-1',
        {'place': 'Local'},
        writeBusiness: () => database.customStatement(
          'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
          [scope.userId, 'trip-1', 'Local'],
        ),
      );
      final sent = await store.readBatch(scope, 'trips', maxMutations: 6);
      const canonical = SyncChange(
        recordId: 'trip-1',
        revision: 1,
        deleted: false,
        updatedAt: 100,
        payload: {'place': 'Canonical'},
      );
      await store.applyExchange(
        scope,
        'trips',
        sent,
        SyncExchangeResponse(
          mutationResults: [
            SyncMutationResult(
              mutationId: sent.mutations.single.mutationId,
              status: SyncMutationStatus.applied,
              record: canonical,
            ),
          ],
          changes: const [canonical],
          nextCursor: 'opaque-cursor',
          hasMore: false,
          idempotencyWindowSeconds: 2592000,
        ),
      );

      expect(
        (await select(
          database,
          'SELECT place FROM trips',
        )).single.data['place'],
        'Local',
      );
      expect(
        (await store.readBatch(scope, 'trips', maxMutations: 6)).cursor,
        'opaque-cursor',
      );
    },
  );

  test(
    'rolls back the business row and cursor when applying a page fails',
    () async {
      trips.fail = true;
      const change = SyncChange(
        recordId: 'trip-2',
        revision: 1,
        deleted: false,
        updatedAt: 100,
        payload: {'place': 'Suzhou'},
      );

      await expectLater(
        store.applyExchange(
          scope,
          'trips',
          const SyncStoreBatch(cursor: null, mutations: []),
          const SyncExchangeResponse(
            mutationResults: [],
            changes: [change],
            nextCursor: 'must-not-commit',
            hasMore: false,
            idempotencyWindowSeconds: 2592000,
          ),
        ),
        throwsStateError,
      );
      expect(await select(database, 'SELECT * FROM trips'), isEmpty);
      expect(
        (await store.readBatch(scope, 'trips', maxMutations: 6)).cursor,
        isNull,
      );
    },
  );

  test('persists conflicts without overwriting local data', () async {
    await store.put(
      scope,
      'trips',
      'trip-1',
      {'place': 'Local'},
      writeBusiness: () => database.customStatement(
        'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
        [scope.userId, 'trip-1', 'Local'],
      ),
    );
    await store.readBatch(scope, 'trips', maxMutations: 6);
    const remote = SyncChange(
      recordId: 'trip-1',
      revision: 2,
      deleted: false,
      updatedAt: 200,
      payload: {'place': 'Remote'},
    );
    await store.applyExchange(
      scope,
      'trips',
      const SyncStoreBatch(cursor: null, mutations: []),
      const SyncExchangeResponse(
        mutationResults: [],
        changes: [remote],
        nextCursor: 'conflict-cursor',
        hasMore: false,
        idempotencyWindowSeconds: 2592000,
      ),
    );

    expect(
      (await select(database, 'SELECT place FROM trips')).single.data['place'],
      'Local',
    );
    final conflict = (await store.conflicts(scope, 'trips')).single;
    expect(conflict.remote.payload, {'place': 'Remote'});
    expect(
      (await store.readBatch(scope, 'trips', maxMutations: 6)).cursor,
      'conflict-cursor',
    );

    await store.acceptRemote(conflict);
    expect(
      (await select(database, 'SELECT place FROM trips')).single.data['place'],
      'Remote',
    );
    expect(await store.conflicts(scope, 'trips'), isEmpty);
  });

  test(
    'keeps rejected mutations until the application discards them',
    () async {
      await store.put(
        scope,
        'trips',
        'trip-1',
        {'place': 'Local'},
        writeBusiness: () => database.customStatement(
          'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
          [scope.userId, 'trip-1', 'Local'],
        ),
      );
      final sent = await store.readBatch(scope, 'trips', maxMutations: 6);
      await store.applyExchange(
        scope,
        'trips',
        sent,
        SyncExchangeResponse(
          mutationResults: [
            SyncMutationResult(
              mutationId: sent.mutations.single.mutationId,
              status: SyncMutationStatus.rejected,
              error: const SyncMutationError(
                code: 'sync_quota_exceeded',
                message: 'Collection quota exceeded',
              ),
            ),
          ],
          changes: const [],
          nextCursor: 'rejected-cursor',
          hasMore: false,
          idempotencyWindowSeconds: 2592000,
        ),
      );

      final blocked = (await store.blockedMutations(scope, 'trips')).single;
      expect(blocked.code, 'sync_quota_exceeded');
      expect(blocked.mutation.recordId, 'trip-1');
      await store.discardMutation(scope, 'trips', blocked.mutation.mutationId);
      expect(await store.blockedMutations(scope, 'trips'), isEmpty);
    },
  );

  test(
    'coalesces unsent edits and chains edits made during transport',
    () async {
      await store.put(
        scope,
        'trips',
        'trip-1',
        {'place': 'First'},
        writeBusiness: () => database.customStatement(
          'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
          [scope.userId, 'trip-1', 'First'],
        ),
      );
      await store.put(
        scope,
        'trips',
        'trip-1',
        {'place': 'Before send'},
        writeBusiness: () => database.customStatement(
          'UPDATE trips SET place = ? WHERE owner = ? AND id = ?',
          ['Before send', scope.userId, 'trip-1'],
        ),
      );
      final first = await store.readBatch(scope, 'trips', maxMutations: 6);
      expect(first.mutations, hasLength(1));
      expect(first.mutations.single.payload, {'place': 'Before send'});

      await store.put(
        scope,
        'trips',
        'trip-1',
        {'place': 'During send'},
        writeBusiness: () => database.customStatement(
          'UPDATE trips SET place = ? WHERE owner = ? AND id = ?',
          ['During send', scope.userId, 'trip-1'],
        ),
      );
      const firstRemote = SyncChange(
        recordId: 'trip-1',
        revision: 1,
        deleted: false,
        updatedAt: 100,
        payload: {'place': 'Before send'},
      );
      await store.applyExchange(
        scope,
        'trips',
        first,
        SyncExchangeResponse(
          mutationResults: [
            SyncMutationResult(
              mutationId: first.mutations.single.mutationId,
              status: SyncMutationStatus.applied,
              record: firstRemote,
            ),
          ],
          changes: const [firstRemote],
          nextCursor: 'cursor-1',
          hasMore: false,
          idempotencyWindowSeconds: 2592000,
        ),
      );

      final second = await store.readBatch(scope, 'trips', maxMutations: 6);
      expect(second.mutations, hasLength(1));
      expect(
        second.mutations.single.mutationId,
        isNot(first.mutations.single.mutationId),
      );
      expect(second.mutations.single.baseRevision, 1);
      expect(second.mutations.single.payload, {'place': 'During send'});
      expect(await store.conflicts(scope, 'trips'), isEmpty);
    },
  );

  test('conflict retry coalesces an edit made during transport', () async {
    await store.put(
      scope,
      'trips',
      'trip-1',
      {'place': 'First'},
      writeBusiness: () => database.customStatement(
        'INSERT INTO trips (owner, id, place) VALUES (?, ?, ?)',
        [scope.userId, 'trip-1', 'First'],
      ),
    );
    final sent = await store.readBatch(scope, 'trips', maxMutations: 6);
    await store.put(
      scope,
      'trips',
      'trip-1',
      {'place': 'During send'},
      writeBusiness: () => database.customStatement(
        'UPDATE trips SET place = ? WHERE owner = ? AND id = ?',
        ['During send', scope.userId, 'trip-1'],
      ),
    );
    const remote = SyncChange(
      recordId: 'trip-1',
      revision: 1,
      deleted: false,
      updatedAt: 100,
      payload: {'place': 'Remote'},
    );
    await store.applyExchange(
      scope,
      'trips',
      sent,
      SyncExchangeResponse(
        mutationResults: [
          SyncMutationResult(
            mutationId: sent.mutations.single.mutationId,
            status: SyncMutationStatus.conflict,
            record: remote,
          ),
        ],
        changes: const [remote],
        nextCursor: 'conflict-cursor',
        hasMore: false,
        idempotencyWindowSeconds: 2592000,
      ),
    );

    final conflict = (await store.conflicts(scope, 'trips')).single;
    await store.retryLocal(conflict);
    final retry = await store.readBatch(scope, 'trips', maxMutations: 6);

    expect(retry.mutations, hasLength(1));
    expect(retry.mutations.single.baseRevision, 1);
    expect(retry.mutations.single.payload, {'place': 'During send'});
    expect(await store.conflicts(scope, 'trips'), isEmpty);
  });
}

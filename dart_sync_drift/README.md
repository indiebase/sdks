# Indiebase Drift Sync Adapter

`indiebase_sync_drift` is an optional local storage adapter for the `indiebase` Dart SDK. It uses
your existing `AppDatabase` and adds tables for sync cursors, revisions, the outbox, and conflicts.
Business data stays in your application's Drift tables.

Your app owns its Drift schema, migrations, indexes, full-text search, and RTree indexes. Query
the business tables directly for local searches and filters. The adapter stores only sync
metadata alongside those tables and uses the same SQLite database.

## Install

In your app's `pubspec.yaml`, replace both instances of `<SDK_COMMIT_SHA>` with the same commit SHA
from this repository. Pub resolves the adapter's relative dependency on the Dart SDK to that
commit, so both Git dependencies must use the commit SHA instead of a branch name.

```yaml
dependencies:
  indiebase:
    git:
      url: https://github.com/indiebase/sdks.git
      ref: <SDK_COMMIT_SHA>
      path: dart
  indiebase_sync_drift:
    git:
      url: https://github.com/indiebase/sdks.git
      ref: <SDK_COMMIT_SHA>
      path: dart_sync_drift
```

Run `flutter pub get` for a Flutter app or `dart pub get` for a Dart app, then import both packages.

```dart
import 'package:indiebase/indiebase.dart';
import 'package:indiebase_sync_drift/indiebase_sync_drift.dart';
```

## 1. Implement an adapter for each collection

`applyRemote` runs inside the same Drift transaction that advances the cursor. Scope every
business row to `scope.userId` and handle remote deletions.

```dart
class TripsSyncAdapter implements DriftSyncCollectionAdapter {
  TripsSyncAdapter(this.database);

  final AppDatabase database;

  @override
  Future<void> applyRemote(SyncScope scope, SyncChange change) async {
    if (change.deleted) {
      await database.deleteTrip(scope.userId, change.recordId);
      return;
    }

    await database.upsertRemoteTrip(
      ownerId: scope.userId,
      recordId: change.recordId,
      payload: change.payload!,
    );
  }
}
```

For searches such as location lookups, query your application's `trips` table and use the indexes
it needs, such as full-text or RTree indexes.

## 2. Create and initialize the store

```dart
final syncStore = DriftSyncStore(
  appDatabase,
  collections: {
    'trips': TripsSyncAdapter(appDatabase),
    'settings': SettingsSyncAdapter(appDatabase),
  },
);

await syncStore.initialize();
```

Call `initialize()` after your database finishes its migrations and before the first sync or
business write. It uses `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`, so you can
call it each time the database opens.

## 3. Create the user scope and sync engine

```dart
final me = await indiebase.auth.me();
final scope = SyncScope(
  projectId: 'project-id-from-console',
  userId: me.user.id,
);

final engine = SyncEngine(
  api: indiebase.sync,
  store: syncStore,
  scopeGuard: (candidate) =>
      activeUserId == candidate.userId &&
      candidate.projectId == scope.projectId,
);
```

`projectId` and `userId` isolate local sync state. The Runtime derives the data owner from the
opaque session. Create a new `SyncScope` when the user switches accounts.

## 4. Write local data through the store

Use `put` or `delete` for every local write destined for sync. The store commits the
`writeBusiness` operation and its outbox entry in the same Drift transaction.

```dart
await syncStore.put(
  scope,
  'trips',
  trip.id,
  trip.toSyncJson(),
  writeBusiness: () => appDatabase.saveTrip(
    ownerId: scope.userId,
    trip: trip,
  ),
);

await syncStore.delete(
  scope,
  'trips',
  trip.id,
  writeBusiness: () => appDatabase.deleteTrip(scope.userId, trip.id),
);
```

Keeping both writes in one transaction preserves the sync intent if the process exits during a
write.

## 5. Trigger sync

```dart
final result = await engine.syncNow(scope, 'trips');
```

Typical triggers include restoring a session, reconnecting to the network, returning to the
foreground, refreshing manually, and completing a local write. The engine batches uploads,
fetches pages until `hasMore` is false, and combines concurrent calls for the same user and
collection.

## 6. Handle conflicts and rejected mutations

When a remote change and a local mutation affect the same record, the store preserves the local
business row and records the conflict.

```dart
final conflicts = await syncStore.conflicts(scope, 'trips');
for (final conflict in conflicts) {
  // Option A: replace the local row with the remote version.
  await syncStore.acceptRemote(conflict);

  // Option B: merge in the app, then retry against the remote revision.
  // await syncStore.retryLocal(
  //   conflict,
  //   mergedPayload: mergedTrip.toSyncJson(),
  //   writeBusiness: () => appDatabase.saveTrip(
  //     ownerId: scope.userId,
  //     trip: mergedTrip,
  //   ),
  // );
}
```

Choose one resolution per conflict. A remote tombstone permanently reserves its `recordId`.
Accept the remote deletion or create a new business record with a new `recordId`.

Mutations rejected by the Runtime for reasons such as invalid format or quota stay blocked.

```dart
final blocked = await syncStore.blockedMutations(scope, 'trips');
for (final item in blocked) {
  logger.warning('${item.code}: ${item.message}');
  await syncStore.discardMutation(
    scope,
    'trips',
    item.mutation.mutationId,
  );
}
```

Call `discardMutation` only once the application has decided to drop that mutation. To upload a
corrected payload, discard the blocked mutation first. Then call `put` or `delete` to store the
corrected business data and queue a new mutation.

`410 sync_collection_gone` means a Project administrator permanently deleted the remote
collection. Stop automatic sync for that collection. Apply your app's account and privacy
policies when deciding whether to clear local business rows, unsent mutations, and sync metadata.
Manage remote collections in the Console.

## Local data ownership

| Data or operation | Owner |
| --- | --- |
| Trips, settings, location fields, and business indexes | Application's Drift schema |
| Local writes and deletions | `DriftSyncStore.put` or `DriftSyncStore.delete` wrapping application writes |
| Remote business changes | `DriftSyncCollectionAdapter.applyRemote` |
| Cursors, revisions, outbox, and conflicts | `DriftSyncStore` metadata tables |
| Sync triggers and signed-in user lifecycle | Application |

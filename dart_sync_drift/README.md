# Indiebase Drift Sync Adapter

`indiebase_sync_drift` 是 `indiebase` Dart SDK 的可选 Drift 本地存储实现。它复用应用
已有的 `AppDatabase`，只增加 cursor、revision、Outbox 和 conflict 元数据表；业务数据
继续存放在应用自己的 Drift 表中。

它不会：

- 打开第二个 SQLite 文件；
- 把业务 payload 复制到隐藏查询表；
- 接管应用的 Drift schema、migration、index、FTS 或 RTree；
- 提供远程条件查询。

## 安装

两个 package 必须固定到同一个 commit SHA。不要在这里使用分支名；Pub 会把本 package
内部的同仓库路径依赖固定到具体 commit，并拒绝与分支引用混用：

```yaml
dependencies:
  indiebase:
    git:
      url: https://github.com/han9088/indiebase3.git
      ref: f9dfb0db4326973ec9e3ebda8d0a6f10d67c898e
      path: sdks/dart
  indiebase_sync_drift:
    git:
      url: https://github.com/han9088/indiebase3.git
      ref: f9dfb0db4326973ec9e3ebda8d0a6f10d67c898e
      path: sdks/dart_sync_drift
```

```dart
import 'package:indiebase/indiebase.dart';
import 'package:indiebase_sync_drift/indiebase_sync_drift.dart';
```

## 1. 为每个 collection 实现业务表适配

`applyRemote` 在推进 cursor 的同一个 Drift transaction 内运行。必须按 `scope.userId`
隔离业务行，并处理远端删除：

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

地点搜索等查询仍直接针对应用的 `trips` 表建立普通 index、FTS 或 RTree；不要查询
Indiebase 元数据表。

## 2. 创建并初始化 Store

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

在数据库完成自身 migration 后、第一次同步或业务写入前调用 `initialize()`。该方法使用
`CREATE TABLE/INDEX IF NOT EXISTS`，可以在每次数据库启动时调用。

## 3. 建立用户 Scope 和 Engine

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

`projectId` 和 `userId` 只用于隔离本地同步状态；Runtime 的数据所有者始终从 opaque
session 推导。不要在切换账号后复用旧用户的 `SyncScope`。

## 4. 通过 Store 写本地业务数据

所有需要同步的本地写入都必须经过 `put` 或 `delete`。`writeBusiness` 与 Outbox intent
会在同一个 Drift transaction 中提交：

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

不要先直接更新业务表、再单独补写 Outbox；进程在两步之间退出会永久丢失同步意图。

## 5. 触发同步

```dart
final result = await engine.syncNow(scope, 'trips');
```

应用通常在登录恢复、网络恢复、前台 resume、用户手动刷新和本地写入后调用。Engine 会
自动分批上传、拉完 `hasMore` 分页并合并同一用户/collection 的并发调用，不需要额外锁。

## 6. 处理冲突和拒绝

远端变更遇到同一记录的本地 mutation 时，Store 保留本地业务行并记录冲突：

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

每个冲突只能选择一种策略。远端 Tombstone 的 `recordId` 不可重用，因此不能调用
`retryLocal`；接受远端删除，或为新的业务记录生成新 `recordId`。

格式、配额等原因被 Runtime 拒绝的 mutation 会保持 blocked：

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

只有应用确认不再上传该修改时才调用 `discardMutation`。需要修复 payload 后继续同步时，
先丢弃对应 blocked mutation，再通过 `put` 或 `delete` 写入修复后的业务数据和新 mutation。

Runtime 返回 `410 sync_collection_gone` 时，表示 Project 管理员已永久删除远端 collection。
停止该 collection 的自动同步；是否清理本地业务行、Outbox 和同步元数据属于应用的账号与
隐私生命周期。该适配器不会远程删除或重新创建 collection。

## 本地表职责

| 数据 | 负责人 |
| --- | --- |
| 行车记录、设置、地点字段和业务 index | 应用的 Drift schema |
| 本地写入与删除 | `DriftSyncStore.put/delete` 包裹应用写入 |
| 远端业务变更 | `DriftSyncCollectionAdapter.applyRemote` |
| Cursor、revision、Outbox、conflict | `DriftSyncStore` 元数据表 |
| 触发时机和登录用户生命周期 | 应用 |

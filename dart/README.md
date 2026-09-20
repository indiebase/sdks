# Indiebase Dart / Flutter SDK

`indiebase` 调用 Indiebase Project Runtime `/v1` API，提供认证、用户数据同步、IAP、
在线支付、私有文件、Tesla Fleet 和自定义业务路由。SDK 使用 opaque Bearer session，
不解析或假设 JWT。

> 当前 package 尚未发布到 pub.dev。Git 安装需要开发者拥有私有仓库访问权限。

## 安装

```yaml
dependencies:
  indiebase:
    git:
      url: https://github.com/han9088/indiebase3.git
      ref: worker
      path: sdks/dart
```

仓库内开发使用本地路径：

```yaml
dependencies:
  indiebase:
    path: ../indiebase/sdks/dart
```

## 创建 Client

从 Project 概览复制 `baseUrl`，并在 **Settings → API Keys** 创建 Project API Key。
不要把 Control Plane 的 `PROJECT_ADMIN_TOKEN` 交给客户端。

```dart
import 'package:indiebase/indiebase.dart';

final indiebase = IndiebaseClient(
  baseUrl: 'https://your-project.example.com',
  apiKey: 'ib_pk_…',
  sessionToken: await secureStorage.read(key: 'indiebase_session'),
);

final health = await indiebase.health();
```

认证成功后，SDK 默认异步上报系统 Locale 地区、设备类型和操作系统，用于内置用户报表；不读取
IP 地区、GPS 或设备 ID。创建 Client 时传入 `collectClientContext: false` 可关闭。

如果传入了自有 `http.Client`，生命周期由应用管理；否则在不再使用 SDK 时调用
`indiebase.close()`。

## 登录与 Session

```dart
final result = await indiebase.auth.login(
  email: 'you@example.com',
  password: 'a-strong-password',
);

final token = result.sessionToken;
if (token != null) {
  await secureStorage.write(key: 'indiebase_session', value: token);
}

final currentUser = await indiebase.auth.me();
```

注册、登录、Magic Link、密码重置和 Provider 换票成功后，SDK 会自动更新当前 Client
内存中的 Session。应用仍负责使用 Keychain、Keystore 等平台安全存储持久化 Token。
不要把 Session 写入日志或普通偏好设置。

登出时同时撤销远端 Session 并清除应用保存的 Token：

```dart
await indiebase.auth.logout();
await secureStorage.delete(key: 'indiebase_session');
```

### Provider 登录

Hosted 登录由 Runtime 管理 state、nonce、PKCE 和 Provider callback：

```dart
final url = indiebase.auth.authorizationUrl(AuthProvider.google);
// Open url, then read the one-time code from the configured app return URL.
final session = await indiebase.auth.exchangeHandoff(
  AuthProvider.google,
  handoffCode,
);
```

Native 登录由应用创建并校验完整 Provider authorization transaction，再提交 Provider
返回的 code：

```dart
final session = await indiebase.auth.exchangeAuthorizationCode(
  AuthProvider.google,
  code: providerCode,
  codeVerifier: codeVerifier,
  nonce: nonce,
);
```

Tesla 需要同时传入选择的 Fleet API region。所有 Provider 登录都在 `auth` 下；
`tesla` namespace 只包含 Tesla Fleet API 调用。

### Provider Token 刷新

```dart
final result = await indiebase.auth.refreshProviderTokens(AuthProvider.tesla);
if (result.providerAccessToken != null) {
  await secureStorage.write(key: 'tesla_access_token', value: result.providerAccessToken);
}
if (result.providerRefreshToken != null) {
  await secureStorage.write(key: 'tesla_refresh_token', value: result.providerRefreshToken);
}
```

支持 Apple、Google、GitHub、X 和 Tesla。使用当前 Indiebase Session 调用
`POST /v1/auth/:provider/refresh`，无需上传 Provider refresh token。
Runtime 先保存刷新后的凭据，再按对应 Provider 的 `returnAccessToken`、`returnRefreshToken`
独立开关返回 token 副本；均关闭时只有 `refreshed: true`，token 字段为 `null`。
此操作不续期 Indiebase Session。App 直连 Fleet 时自行更新内存和安全存储中的 token，
SDK 不自动调度刷新。缺少或失效的 refresh token 返回 `401 provider_reauthorization_required`；Tesla 保留
`tesla_reauthorization_required` / `tesla_authorization_required` 错误码。需重新完成 Provider 授权。
社交 Provider 临时故障返回 `502 provider_refresh_failed`，保留现有 Grant，允许重试。
Google 授权需 `access_type=offline`，X 需 `offline.access`；Hosted Flow 自动请求，Native Flow 由 App 请求。
GitHub 需使用会签发 refresh token 的应用配置。旧授权没有 refresh token 时，须重新取得离线授权
（Google 可能需要 `prompt=consent`）。此接口需要部署包含本改动的 Project Runtime。

## 用户数据同步

同步前必须在 Console 的 Project **Sync** 页面启用模块并创建 collection，例如
`trips` 或 `settings`。collection 名称必须匹配 `[a-z][a-z0-9_-]{0,62}`。

同步边界如下：

- Runtime 只同步当前已登录 End User 的 JSON object、revision 和 Tombstone。
- `cursor` 按 Project、End User 和 collection 独立保存，并被当作服务端不透明令牌。
- SDK 不提供远程条件查询。地点、时间、FTS、RTree 和组合条件都查询应用自己的本地表。
- 一次 exchange 最多上传 6 条 mutation；`SyncEngine` 会自动分批并拉完所有分页。
- `recordId` 标识长期记录；`mutationId` 标识一次可幂等重试的写入，重试时不能重新生成。

### 推荐：使用现有本地数据库

`SyncEngine` 不绑定 Drift 或 SQLite。应用提供 `SyncStoreAdapter`，负责读取 Outbox，
并在一个本地 transaction 中完成业务表更新、mutation 结果、revision、冲突和 cursor
提交：

```dart
final me = await indiebase.auth.me();
final scope = SyncScope(
  projectId: 'project-id-from-console',
  userId: me.user.id,
);

final engine = SyncEngine(
  api: indiebase.sync,
  store: mySyncStoreAdapter,
  scopeGuard: (candidate) =>
      activeUserId == candidate.userId &&
      candidate.projectId == scope.projectId,
);

final result = await engine.syncNow(scope, 'trips');
```

同一 scope 和 collection 的并发 `syncNow` 会合并为 single-flight；同步期间再次调用会
安排一次补偿同步。`429` 和 `5xx` 默认最多尝试 3 次。用户登出或切换账号后，
`scopeGuard` 应立即返回 `false`，此时会抛出 `SyncScopeInactive`。Runtime 返回
`Retry-After` 时 Engine 会优先按服务端秒数等待，不会立即耗尽有限重试次数。

Drift 应用直接使用可选的 [`indiebase_sync_drift`](../dart_sync_drift/README.md)；它复用
应用已有数据库，不打开第二个 SQLite 文件。`sqflite`、原生 SQLite、Isar 或其他本地库
实现相同的两个 `SyncStoreAdapter` 方法即可。

### 不使用 SyncEngine：直接 exchange

应用也可以直接控制 Outbox 和 transaction：

```dart
final response = await indiebase.sync.exchange(
  'trips',
  cursor: savedOpaqueCursor,
  mutations: pendingMutations.take(6).toList(),
);

await localDatabase.transaction(() async {
  await applyMutationResults(response.mutationResults);
  await applyRemoteChanges(response.changes);
  await saveOpaqueCursor(response.nextCursor);
});

if (response.hasMore) {
  // Continue with response.nextCursor until hasMore is false.
}
```

只有整个响应成功写入本地后才能保存 `nextCursor`。如果 transaction 失败，保留旧 cursor
和原 mutation，使用相同 `mutationId` 重试。

## 错误处理

Runtime 失败统一抛出 `IndiebaseError`：

```dart
try {
  await engine.syncNow(scope, 'trips');
} on IndiebaseError catch (error) {
  if (error.code == 'module_disabled' ||
      error.code == 'sync_collection_not_found' ||
      error.code == 'sync_collection_gone') {
    // Configuration error: do not retry in a loop.
  } else {
    // Preserve error.code, error.status, and error.message for diagnosis.
  }
}
```

业务冲突不是 transport 异常。Store 应保留本地数据和远端版本，由应用明确选择接受远端、
合并后重试本地，或丢弃被拒绝的 mutation。

`sync_collection_gone` 表示 Project 管理员已永久删除该 collection。应用应停止自动同步并
决定清理还是迁移本地业务数据和 Outbox。Dart Client SDK 不提供 collection 管理或删除方法。

## API 领域

| 领域 | 用途 |
| --- | --- |
| `auth` | 注册、登录、Session、邮箱验证、Magic Link、密码重置和 Provider 登录 |
| `sync` | 用户数据增量交换与数据库无关的 `SyncEngine` |
| `storage` | 用户私有文件上传、列表、下载和删除 |
| `iap` | IAP catalog 与购买校验接口 |
| `payments` | 在线支付接口 |
| `tesla` | Tesla Fleet API 调用，不包含 Tesla 登录 |
| `plugin(slug)` | 调用已安装插件的 `/v1/plugins/:slug/*` 路由 |
| `extension` | 调用 Code Project 自定义 `/v1/app/*` 业务路由 |

Project Runtime 同时在 `/docs` 提供交互式 API Reference，并在 `/openapi.json` 提供
OpenAPI 3.1 文档。

## 插件 API

```dart
final plugin = indiebase.plugin('expo-updates');
final response = await plugin.fetch(
  '/manifest',
  headers: {
    'expo-platform': 'android',
    'expo-runtime-version': '1.0.0',
    'expo-protocol-version': '1',
  },
);
```

`plugin.json<T>()` 用于 JSON 接口，`plugin.fetch()` 用于二进制或自定义响应。SDK 复用当前
Client 的 API Key、Session 和错误边界，并拒绝非法 Plugin slug 与父目录路径。App 只访问
Project Runtime，不保存 Plugin Worker 地址。安装和管理流程见[插件文档](../../docs/plugins.md)。

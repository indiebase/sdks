# Indiebase TypeScript SDK

`@indiebase/sdk` 调用 Project Runtime `/v1` API。当前 package 为 monorepo 私有包，尚未
发布到 npm；仓库内使用 `"@indiebase/sdk": "workspace:*"`。

## 创建 Client

```ts
import { IndiebaseClient } from "@indiebase/sdk";

const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
});

await indiebase.health();
```

浏览器中认证成功后，SDK 默认异步上报设备 Locale 地区、设备类型和操作系统，用于内置用户报表；
不读取 IP 地区、GPS 或设备 ID。传入 `collectClientContext: false` 可关闭，服务端 Node.js 不会上报。

浏览器默认使用 Cookie session。需要 Bearer session 时显式指定，并从安全存储恢复
opaque Token：

```ts
const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
  sessionTransport: "bearer",
  sessionToken: (await secureStorage.get("indiebase_session")) ?? undefined,
});

const result = await indiebase.auth.login({ email, password });
if (result.sessionToken) {
  await secureStorage.set("indiebase_session", result.sessionToken);
}
```

## React Native

React Native 复用同一个 `@indiebase/sdk`，不需要独立 SDK，也不会引入 `react-native` 依赖。
标准 RN Runtime 会默认选择 Bearer Session；仍建议显式设置，并用 App 已有的 Keychain / Keystore
封装持久化 opaque Token：

```ts
import { Platform } from "react-native";
import { IndiebaseClient } from "@indiebase/sdk";

const indiebase = new IndiebaseClient({
  baseUrl: "https://your-project.example.com",
  apiKey: "ib_pk_…",
  sessionTransport: "bearer",
  sessionToken: (await secureStorage.get("indiebase_session")) ?? undefined,
  clientContext: {
    deviceType: Platform.isPad ? "tablet" : "mobile",
    operatingSystem: Platform.OS,
  },
});
```

SDK 使用 RN 提供的全局 `fetch`、`Headers` 和 `URL`。`clientContext` 可省略；如果传入，SDK
会补上 `sdk: "javascript"`。Hosted OAuth 用 `Linking.openURL()` 打开授权地址，再从 Universal Link /
App Link 接收 Indiebase handoff code；App 自己处理 Provider OAuth、PKCE 和 state 时，调用
`auth.exchangeAuthorizationCode()`。

Paddle.js Overlay 仅支持浏览器 UI。React Native 中的 Apple / Google 商店购买由应用的 StoreKit /
Play Billing 适配层发起，再调用 `iap.verifyApple()` / `iap.verifyGoogle()` 验证。

## Provider Token 刷新

```ts
const result = await indiebase.auth.refreshProviderTokens("tesla");
if (result.providerAccessToken) {
  await secureStorage.set("tesla_access_token", result.providerAccessToken);
}
if (result.providerRefreshToken) {
  await secureStorage.set("tesla_refresh_token", result.providerRefreshToken);
}
```

支持 Apple、Google、GitHub、X 和 Tesla。使用当前 Indiebase Session 调用
`POST /v1/auth/:provider/refresh`，无需上传 Provider refresh token。
Runtime 先保存刷新后的凭据，再按对应 Provider 的 `returnAccessToken`、`returnRefreshToken`
独立开关返回 token 副本；均关闭时只返回 `{ refreshed: true }`。此操作不续期 Indiebase Session。
App 直连 Fleet 时自行更新内存和安全存储中的 token，SDK 不自动调度刷新。
缺少或失效的 refresh token 返回 `401 provider_reauthorization_required`；Tesla 保留
`tesla_reauthorization_required` / `tesla_authorization_required` 错误码。需重新完成 Provider 授权。
社交 Provider 临时故障返回 `502 provider_refresh_failed`，保留现有 Grant，允许重试。
Google 授权需 `access_type=offline`，X 需 `offline.access`；Hosted Flow 自动请求，Native Flow 由 App 请求。
GitHub 需使用会签发 refresh token 的应用配置。旧授权没有 refresh token 时，须重新取得离线授权
（Google 可能需要 `prompt=consent`）。此接口需要部署包含本改动的 Project Runtime。

## 用户数据同步

TypeScript SDK 提供轻量的 exchange contract，不接管应用数据库或同步调度：

```ts
const response = await indiebase.sync.exchange("trips", {
  cursor: savedOpaqueCursor,
  mutations: [
    {
      mutationId: stableMutationId,
      recordId: trip.id,
      operation: "put",
      baseRevision: knownRemoteRevision,
      payload: trip.toSyncJson(),
    },
  ],
});

await localDatabase.transaction(async () => {
  await applyMutationResults(response.mutationResults);
  await applyRemoteChanges(response.changes);
  await saveOpaqueCursor(response.nextCursor);
});
```

必须遵守以下规则：

- 初次同步传 `cursor: null`；之后按 Project、End User 和 collection 独立保存
  `nextCursor`，不要解析或拼接 cursor。
- 一次最多上传 6 条 mutation；`hasMore` 为 `true` 时使用新的 cursor 继续拉取。
- 只有整个本地 transaction 成功后才能推进 cursor。
- 失败重试保留相同 `mutationId`；`recordId` 在记录生命周期内保持不变。
- 同一记录存在本地 mutation 和远端 change 时，不要静默覆盖，交给业务冲突策略处理。
- 地点、时间、全文和组合条件在同步完成后查询本地业务表；Sync API 不提供远程 query。
- `410 sync_collection_gone` 表示管理员已永久删除该 collection。停止自动重试并清理或迁移
  对应的本地 Outbox；Client SDK 不提供创建、配置或删除 collection 的管理方法。

## 错误处理

```ts
import { IndiebaseError } from "@indiebase/sdk";

try {
  await indiebase.sync.exchange("trips", { cursor: null, mutations: [] });
} catch (error) {
if (error instanceof IndiebaseError) {
    console.error(error.code, error.status, error.retryAfterSeconds, error.message);
  }
}
```

`retryAfterSeconds` 来自 Runtime 的 `Retry-After` 秒数；只对 `429` 或可重试的临时故障安排
有限重试。`sync_collection_gone` 等终态错误不应重试。

`auth`、`iap`、`payments`、`storage`、`sync` 和 `tesla` 是 Core 领域；Code Project 的
自定义业务接口通过 `extension` 调用。完整交互式 API Reference 位于对应 Project 的
`/docs`，OpenAPI 3.1 文档位于 `/openapi.json`。

## 插件 API

安装到 Project 的插件通过固定 Runtime 网关调用，不需要在 App 中保存 Plugin Worker 地址：

```ts
const plugin = indiebase.plugin("expo-updates");
const response = await plugin.fetch("/manifest", {
  headers: {
    "expo-platform": "ios",
    "expo-runtime-version": "1.0.0",
    "expo-protocol-version": "1",
  },
});
```

`plugin.json<T>()` 用于 JSON 接口，`plugin.fetch()` 用于二进制或自定义响应。二者复用当前
Client 的 API Key、Session 和错误边界，并拒绝非法 Plugin slug 与父目录路径。安装和管理仍在
Console 完成，详见 [插件文档](../../docs/plugins.md)。

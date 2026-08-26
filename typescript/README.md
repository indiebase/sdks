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

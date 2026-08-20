# AGENTS.md — `@indiebase/sdk`

本文件补充仓库根目录的 `AGENTS.md`。

## 用途

应用代码调用 Project Worker 的 TypeScript 客户端，按领域封装认证、IAP、在线支付、
opaque session、Tesla、对象存储，并为 Code Project 业务路由提供共享 transport。

## 边界

- 只调用 Project Runtime `/v1` API，不调用 Control Plane 管理 API。
- 复用 `@indiebase/contracts` 的 wire type，并在需要时验证不可信响应结构。
- 保留 cookie 和 bearer 两种 opaque-session transport，不引入 JWT 假设。
- 保留可注入的 `fetch`，用于非浏览器 Runtime 和测试。
- Code Project 的业务 contract 留在业务仓库；SDK 只提供 `extension` 请求入口。

## 检查

运行 `pnpm --filter @indiebase/sdk typecheck` 和
`pnpm --filter @indiebase/sdk test`。

# AGENTS.md — `@indiebase/contracts`

## 用途

Console、Worker 和 SDK 共用的传输 contract，包含稳定的请求、响应、错误、
健康状态、session 和 Runtime artifact 类型，不包含 Runtime 实现代码。

## 边界

- 本包保持无依赖且可移植。
- 只添加跨 package 或网络边界的类型；局部 model 类型留在其所属 package。
- 公开 contract 不暴露 Provider 专属内部信息或 secret。
- 公开认证 contract 使用 opaque session，不使用 JWT。

## 检查

运行 `pnpm --filter @indiebase/contracts typecheck`。

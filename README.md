# Indiebase SDKs

Indiebase Project Runtime 客户端 SDK 与共享 HTTP contract。

- [TypeScript / JavaScript](./typescript/README.md)
- [Dart / Flutter](./dart/README.md)
- [Dart Drift 同步适配器](./dart_sync_drift/README.md)
- [共享 HTTP contract](./contracts/AGENTS.md)

从本仓库根目录运行 TypeScript SDK 和 contract 检查：

```sh
pnpm install --frozen-lockfile
pnpm --filter @indiebase/contracts typecheck
pnpm --filter @indiebase/sdk typecheck
pnpm --filter @indiebase/sdk test
```

分别进入 `dart/` 和 `dart_sync_drift/`，执行 `dart pub get`、`dart analyze` 和 `dart test`。

Indiebase 主仓库在 `sdks/` 引用本仓库。更新主仓库前，先推送这里的提交，再更新主仓库的 submodule 指针。

# Indiebase SDKs

Client SDKs and shared HTTP contracts for the Indiebase Project Runtime.

- [TypeScript / JavaScript](./typescript/README.md)
- [Dart / Flutter](./dart/README.md)
- [Drift sync adapter for Dart](./dart_sync_drift/README.md)
- [Shared HTTP contracts](./contracts/)

## Development

Run the TypeScript SDK and contract checks from the repository root.

```sh
pnpm install --frozen-lockfile
pnpm --filter @indiebase/contracts typecheck
pnpm --filter @indiebase/sdk typecheck
pnpm --filter @indiebase/sdk test
```

Run `dart pub get`, `dart analyze`, and `dart test` in both `dart/` and `dart_sync_drift/`.

The main Indiebase repository pins this repository as a Git submodule at `sdks/`. Push SDK changes
here before updating the submodule reference in the main repository.

# yielder Monorepo

Generator-driven state and UI library for Flutter, organized as a Dart Pub Workspace.

## Packages

| Package | Path | Description |
| --- | --- | --- |
| `yielder` | [`packages/yielder`](packages/yielder/) | Zero-dependency Flutter library replacing `StatefulWidget`/`InheritedWidget` boilerplate with `sync*` generators. |
| `yielder_lint` | [`packages/yielder_lint`](packages/yielder_lint/) | Native Dart analyzer plugin with lint rules and IDE/`dart fix` quick fixes for `yielder`. |
| `yielder_example` | [`packages/yielder/example`](packages/yielder/example/) | Interactive gallery demonstrating every `yielder` pattern (see [`packages/yielder/example/README.md`](packages/yielder/example/README.md)). |

## Quick Commands

```bash
# Resolve workspace dependencies
flutter pub get

# Run yielder unit & widget tests
cd packages/yielder && flutter test

# Run yielder_lint rule & quick-fix tests
cd packages/yielder_lint && dart test
```

## License

MIT — see [LICENSE](LICENSE).

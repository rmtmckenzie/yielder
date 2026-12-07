# yielder Monorepo

Generator-driven state and UI library for Flutter, organized as a Dart Pub Workspace.

## Packages

| Package | Path | Description |
| --- | --- | --- |
| `yielder` | [`yielder/`](yielder/) | Zero-dependency Flutter library replacing `StatefulWidget`/`InheritedWidget` boilerplate with `sync*` generators. |
| `yielder_lint` | [`yielder_lint/`](yielder_lint/) | Native Dart analyzer plugin with lint rules and IDE/`dart fix` quick fixes for `yielder`. |
| `yielder_riverpod` | [`yielder_riverpod/`](yielder_riverpod/) | Riverpod 3 adapter pairing `yielder` local UI state & controllers with `flutter_riverpod`. |
| `yielder_example` | [`yielder/example/`](yielder/example/) | Interactive gallery demonstrating every `yielder` pattern (see [`yielder/example/README.md`](yielder/example/README.md)). |

## Quick Commands

```bash
# Resolve workspace dependencies
flutter pub get

# Run yielder unit & widget tests
cd yielder && flutter test

# Run yielder_lint rule & quick-fix tests
cd yielder_lint && dart test   # (or flutter test)
```

## License

MIT — see [LICENSE](LICENSE).

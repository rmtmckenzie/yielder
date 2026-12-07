import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

class _UserCacheState extends YieldState {
  late final users = own(
    AsyncPool<String, String>(
      autoEvict: true,
      keepAlive: const Duration(milliseconds: 250),
      maxEntries: 2,
      debugLabel: 'users',
    ),
  );

  int fetchCount = 0;

  Future<void> loadUser(String id) {
    return users.run(id, (token) async {
      fetchCount++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return 'User $id (fetch #$fetchCount)';
    });
  }
}

/// Demonstrates `AsyncPool` with `autoEvict`, `keepAlive` grace period, and
/// `maxEntries` LRU capping.
class AsyncPoolEvictionExample extends StatelessWidget {
  const AsyncPoolEvictionExample({super.key});

  @override
  Widget build(BuildContext context) {
    return YieldScope(
      providers: [
        Provide.create<_UserCacheState>((_) => _UserCacheState()),
      ],
      child: const DemoCard(
        title: 'AsyncPool Auto-Evict, Keep-Alive & LRU',
        subtitle:
            'Mounted viewers keep their slot alive; unmounting evicts after '
            '250ms keepAlive, and maxEntries: 2 evicts the oldest inactive key.',
        child: _PoolDemoBody(),
      ),
    );
  }
}

class _PoolDemoBody extends YieldWidget<_PoolDemoBody> {
  const _PoolDemoBody();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cache = context.read<_UserCacheState>();
    yield listen(cache.users);

    String? mountedUserId = 'u1';
    cache.loadUser('u1');

    yield* build((context, widget) {
      final activeKeys = cache.users.keys.toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cached keys (${activeKeys.length}): '
            '${activeKeys.isEmpty ? '(none)' : activeKeys.join(', ')}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in const ['u1', 'u2', 'u3'])
                DemoButton(
                  label: 'View $id',
                  active: mountedUserId == id,
                  onPressed: () {
                    setState(() => mountedUserId = id);
                    if (!cache.users.containsKey(id)) {
                      cache.loadUser(id);
                    }
                  },
                ),
              DemoButton(
                label: 'Unmount Viewer',
                active: mountedUserId == null,
                onPressed: () => setState(() => mountedUserId = null),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (mountedUserId != null)
            _UserSlotViewer(
              key: ValueKey<String>(mountedUserId!),
              userId: mountedUserId!,
            )
          else
            const Text(
              'Viewer unmounted (slot will auto-evict after 250ms)',
              style: TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
            ),
        ],
      );
    });
  }
}

class const _UserSlotViewer({super.key, required final String userId})
    extends YieldWidget<_UserSlotViewer> {

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cache = context.read<_UserCacheState>();
    final slot = cache.users.slot(userId);
    yield listen(slot);

    yield* build((context, widget) {
      final text = switch (slot.state) {
        AsyncLoading() => 'Loading ${widget.userId}...',
        AsyncData(:final value) => 'Loaded: $value',
        AsyncError(:final error) => 'Error: $error',
      };
      return Text(text, style: const TextStyle(fontSize: 14));
    });
  }
}

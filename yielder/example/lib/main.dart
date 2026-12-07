import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import 'demo_widgets.dart';
import 'examples/animation_example.dart';
import 'examples/async_and_scoped_computed_example.dart';
import 'examples/async_pool_eviction_example.dart';
import 'examples/async_slot_example.dart';
import 'examples/counter_example.dart';
import 'examples/observer_and_store_example.dart';
import 'examples/widget_and_lifecycle_example.dart';
import 'examples/reactive_graph_example.dart';
import 'examples/scope_and_state_example.dart';

void main() {
  runApp(const YielderExampleApp());
}

class const _ExampleEntry({
  required final String title,
  required final WidgetBuilder builder,
});

final _examples = <_ExampleEntry>[
  _ExampleEntry(
    title: 'Counter & Builder',
    builder: (_) => const CounterExample(),
  ),
  _ExampleEntry(
    title: 'Widget & Lifecycle',
    builder: (_) => const WidgetAndLifecycleExample(),
  ),
  _ExampleEntry(
    title: 'Scope & State',
    builder: (_) => const ScopeAndStateExample(),
  ),
  _ExampleEntry(
    title: 'Reactive Graph',
    builder: (_) => const ReactiveGraphExample(),
  ),
  _ExampleEntry(
    title: 'AsyncSlot',
    builder: (_) => const AsyncSlotExample(),
  ),
  _ExampleEntry(
    title: 'Async & Computed',
    builder: (_) => const AsyncAndScopedComputedExample(),
  ),
  _ExampleEntry(
    title: 'Observer & Store',
    builder: (_) => const ObserverAndStoreExample(),
  ),
  _ExampleEntry(
    title: 'Pool Eviction',
    builder: (_) => const AsyncPoolEvictionExample(),
  ),
  _ExampleEntry(
    title: 'Animation',
    builder: (_) => const AnimationExample(),
  ),
];

/// Base example application showcasing every `yielder` usage pattern in
/// separate navigable sections.
class YielderExampleApp extends StatelessWidget {
  const YielderExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'yielder Examples',
      color: const Color(0xFF2563EB),
      home: const _ExampleGallery(),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        );
      },
    );
  }
}

class _ExampleGallery extends YieldWidget<_ExampleGallery> {
  const _ExampleGallery();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var selectedIndex = 0;

    yield* build((context, widget) {
      final active = _examples[selectedIndex];

      return ColoredBox(
        color: const Color(0xFFF3F4F6),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFFFFF),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE5E7EB)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'yielder Examples',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _examples.length; i++)
                          DemoButton(
                            label: _examples[i].title,
                            active: i == selectedIndex,
                            onPressed: () => setState(() => selectedIndex = i),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: KeyedSubtree(
                    key: ValueKey(active.title),
                    child: active.builder(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

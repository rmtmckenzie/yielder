import 'dart:convert';
import 'dart:math' as math;

import 'package:devtools_app_shared/ui.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'devtools_controller.dart';
import 'models.dart';

class YielderExtensionScreen extends StatefulWidget {
  const YielderExtensionScreen({super.key, this.controller});

  final YielderDevToolsController? controller;

  @override
  State<YielderExtensionScreen> createState() => _YielderExtensionScreenState();
}

class _YielderExtensionScreenState extends State<YielderExtensionScreen> {
  late final YielderDevToolsController _controller;
  late final bool _ownsController;
  final TextEditingController _searchController = TextEditingController();

  String _search = '';
  bool _scopesOnly = false;
  int _rightTabIndex = 0; // 0: Inspector, 1: Graph, 2: Snapshot
  String? _eventKindFilter;
  String? _selectedEventKey;
  final Set<String> _knownEventKeys = <String>{};
  final Set<String> _freshEventKeys = <String>{};
  bool _seededInitialEvents = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? YielderDevToolsController();
    _controller.addListener(_onChanged);
    _controller.init();
  }

  void _onChanged() {
    if (!mounted) return;
    if (!_seededInitialEvents && _controller.events.isNotEmpty) {
      _seededInitialEvents = true;
      for (final e in _controller.events) {
        _knownEventKeys.add(e.stableKey);
      }
    } else if (_seededInitialEvents) {
      for (final e in _controller.events) {
        if (_knownEventKeys.add(e.stableKey)) {
          _freshEventKeys.add(e.stableKey);
        }
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(denseSpacing),
        child: Column(
          children: [
            _buildToolbar(theme),
            const SizedBox(height: denseSpacing),
            Expanded(
              child: SplitPane(
                axis: Axis.vertical,
                initialFractions: const [0.68, 0.32],
                children: [
                  SplitPane(
                    axis: Axis.horizontal,
                    initialFractions: const [0.42, 0.58],
                    children: [
                      _buildScopeTreePane(theme),
                      _buildRightPane(theme),
                    ],
                  ),
                  _buildTimelinePane(theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(ThemeData theme) {
    return Row(
      children: [
        DevToolsButton(
          icon: Icons.refresh,
          label: 'Refresh',
          onPressed: _controller.loading ? null : () => _controller.refresh(),
        ),
        const SizedBox(width: denseSpacing),
        DevToolsButton(
          icon: Icons.copy,
          label: 'Copy Snapshot JSON',
          onPressed: () {
            final encoded = const JsonEncoder.withIndent('  ')
                .convert(_controller.snapshot);
            Clipboard.setData(ClipboardData(text: encoded));
          },
        ),
        const SizedBox(width: defaultSpacing),
        _TabChip(
          label: 'All Widgets',
          selected: !_scopesOnly,
          onTap: () => setState(() => _scopesOnly = false),
        ),
        const SizedBox(width: 4),
        _TabChip(
          label: 'Scopes Only',
          selected: _scopesOnly,
          onTap: () => setState(() => _scopesOnly = true),
        ),
        const Spacer(),
        if (_controller.error != null)
          Flexible(
            child: Text(
              'Error: ${_controller.error}',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildScopeTreePane(ThemeData theme) {
    final visibleScopes = _scopesOnly
        ? _controller.scopes
            .where((s) => s.isScopeOrProviderHost)
            .toList(growable: false)
        : _controller.scopes;
    final depthById = _computeDepths(visibleScopes);
    final query = _search.toLowerCase();

    return RoundedOutlinedBorder(
      clip: true,
      child: Column(
        children: [
          const AreaPaneHeader(
            title: Text('Scope & Widget Tree'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              denseSpacing,
              denseSpacing,
              denseSpacing,
              0,
            ),
            child: SizedBox(
              height: 32,
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _search = v),
                style: theme.textTheme.bodySmall,
                decoration: InputDecoration(
                  hintText: 'Filter scopes, widgets, or providers...',
                  prefixIcon: const Icon(Icons.search, size: 16),
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 14),
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _search = '');
                          },
                        ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ),
          Expanded(
            child: visibleScopes.isEmpty
                ? Center(
                    child: Text(
                      'No active YieldScope, YieldWidget, or YieldContainer found.\n'
                      'Ensure the app is running in debug mode.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(denseSpacing),
                    children: [
                      for (final scope in visibleScopes) ...[
                        if (query.isEmpty ||
                            scope.label.toLowerCase().contains(query) ||
                            scope.providers.any(
                              (p) =>
                                  p.key.toLowerCase().contains(query) ||
                                  p.kind.toLowerCase().contains(query),
                            ))
                          _ScopeHeaderRow(
                            scope: scope,
                            depth: depthById[scope.id] ?? 0,
                            selected: scope.id == _controller.selectedScopeId,
                            onTap: () => _controller.selectScope(scope.id),
                          ),
                        for (final provider in scope.providers)
                          if (query.isEmpty ||
                              provider.key.toLowerCase().contains(query) ||
                              provider.kind.toLowerCase().contains(query))
                            _ProviderRow(
                              provider: provider,
                              depth: (depthById[scope.id] ?? 0) + 1,
                              selected:
                                  provider.id == _controller.selectedProviderId,
                              onTap: () =>
                                  _controller.selectProvider(provider.id),
                            ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightPane(ThemeData theme) {
    return RoundedOutlinedBorder(
      clip: true,
      child: Column(
        children: [
          AreaPaneHeader(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TabChip(
                  label: 'Inspector',
                  selected: _rightTabIndex == 0,
                  onTap: () => setState(() => _rightTabIndex = 0),
                ),
                const SizedBox(width: 6),
                _TabChip(
                  label: 'Dependency Graph (${_controller.edges.length})',
                  selected: _rightTabIndex == 1,
                  onTap: () => setState(() => _rightTabIndex = 1),
                ),
                const SizedBox(width: 6),
                _TabChip(
                  label: 'Snapshot JSON',
                  selected: _rightTabIndex == 2,
                  onTap: () => setState(() => _rightTabIndex = 2),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_rightTabIndex) {
              0 => _buildInspectorBody(theme),
              1 => _DependencyGraphView(
                  scopes: _controller.scopes,
                  edges: _controller.edges,
                ),
              _ => Padding(
                  padding: const EdgeInsets.all(denseSpacing),
                  child: FormattedJson(json: _controller.snapshot),
                ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInspectorBody(ThemeData theme) {
    final provider = _controller.selectedProvider;
    if (provider != null) {
      return _buildProviderInspector(theme, provider);
    }
    final scope = _controller.selectedScope;
    if (scope != null) {
      return _buildScopeInspector(theme, scope);
    }
    return Center(
      child: Text(
        'Select a widget, scope, or provider from the tree to inspect it.',
        style: theme.textTheme.bodySmall,
      ),
    );
  }

  Widget _buildScopeInspector(ThemeData theme, ScopeNode scope) {
    return ListView(
      padding: const EdgeInsets.all(defaultSpacing),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${scope.label} (#${scope.id})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            Chip(
              label: Text(scope.kind),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        if (scope.buildCount != null)
          _KeyValueRow(label: 'buildCount', value: '${scope.buildCount}'),
        if (scope.listens.isNotEmpty) ...[
          const Divider(height: 20),
          Text('Listens (${scope.listens.length})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final l in scope.listens)
            _KeyValueRow(
              label: l.hasSelect ? '${l.label} [select]' : l.label,
              value: l.value ?? l.type,
            ),
        ],
        if (scope.effects.isNotEmpty) ...[
          const Divider(height: 20),
          Text('Effects (${scope.effects.length})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final e in scope.effects)
            _KeyValueRow(
              label: e.hasSelect ? '${e.label} [select]' : e.label,
              value: e.value ?? e.type,
            ),
        ],
        if (scope.watches.isNotEmpty) ...[
          const Divider(height: 20),
          Text('context.watch (${scope.watches.length})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final w in scope.watches)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                w,
                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
              ),
            ),
        ],
        if (scope.reads.isNotEmpty) ...[
          const Divider(height: 20),
          Text('context.read (${scope.reads.length})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final r in scope.reads)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                r,
                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
              ),
            ),
        ],
        ..._buildVmFieldsSection(theme, hasObjectId: scope.widgetObjectId != null),
      ],
    );
  }

  Widget _buildProviderInspector(ThemeData theme, ProviderEntry provider) {
    return ListView(
      padding: const EdgeInsets.all(defaultSpacing),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                provider.key,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            Chip(
              label: Text(provider.kind),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: denseSpacing),
        for (final entry in provider.details.entries)
          _KeyValueRow(
            label: entry.key,
            value: entry.value is Map || entry.value is List
                ? jsonEncode(entry.value)
                : '${entry.value}',
          ),
        if (provider.owned.isNotEmpty) ...[
          const Divider(height: 24),
          Text(
            'Owned Resources (${provider.owned.length})',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: denseSpacing),
          for (final res in provider.owned)
            _KeyValueRow(
              label: res.label,
              value: res.value,
            ),
        ],
        if (provider.kind == 'AsyncPool') ...[
          const Divider(height: 24),
          Row(
            children: [
              Text('Pool Slots', style: theme.textTheme.titleSmall),
              const Spacer(),
              DevToolsButton(
                icon: Icons.delete_sweep,
                label: 'Clear Pool',
                onPressed: provider.poolSlots.isEmpty
                    ? null
                    : () => _controller.evictPoolKey(
                          scopeId: provider.scopeId,
                          providerKey: provider.key,
                          clearAll: true,
                        ),
              ),
            ],
          ),
          const SizedBox(height: denseSpacing),
          if (provider.poolSlots.isEmpty)
            Text('No cached slots.', style: theme.textTheme.bodySmall)
          else
            for (final slot in provider.poolSlots)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${slot.key}: ${slot.state}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _controller.evictPoolKey(
                        scopeId: provider.scopeId,
                        providerKey: provider.key,
                        poolKey: slot.key,
                      ),
                      child: const Text('Evict'),
                    ),
                  ],
                ),
              ),
        ],
        ..._buildVmFieldsSection(theme, hasObjectId: provider.objectId != null),
      ],
    );
  }

  List<Widget> _buildVmFieldsSection(
    ThemeData theme, {
    required bool hasObjectId,
  }) {
    if (!hasObjectId) {
      return [
        const Divider(height: 24),
        Text(
          'Live Dart fields via VM Service are available on desktop/mobile '
          'debug targets (Web targets display owned resources & toSnapshot()).',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }
    return [
      const Divider(height: 24),
      Text('Live Dart Fields (VM)', style: theme.textTheme.titleSmall),
      const SizedBox(height: denseSpacing),
      if (_controller.loadingVmFields)
        Text('Inspecting object...', style: theme.textTheme.bodySmall)
      else if (_controller.vmFields.isEmpty)
        Text('No user fields found.', style: theme.textTheme.bodySmall)
      else
        for (final field in _controller.vmFields)
          _KeyValueRow(
            label: field.name,
            value: field.type.isEmpty
                ? field.value
                : '${field.value} (${field.type})',
          ),
    ];
  }

  void _jumpToEventTarget(YieldDevToolsEvent event) {
    final nodeId = event.nodeId;
    if (nodeId != null) {
      _controller.selectProvider(nodeId);
      setState(() => _rightTabIndex = 0);
      return;
    }
    final scopeId = event.scopeId;
    if (scopeId != null) {
      _controller.selectScope(scopeId);
      setState(() {
        _scopesOnly = false;
        _rightTabIndex = 0;
      });
    }
  }

  Widget _buildTimelinePane(ThemeData theme) {
    const kinds = ['mount', 'dispose', 'state', 'store', 'value', 'async', 'error'];
    final filtered = _eventKindFilter == null
        ? _controller.events
        : _controller.events
            .where((e) => e.kind == _eventKindFilter)
            .toList(growable: false);

    return RoundedOutlinedBorder(
      clip: true,
      child: Column(
        children: [
          AreaPaneHeader(
            title: Text('Live YieldObserver Timeline (${filtered.length})'),
            actions: [
              for (final k in kinds)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _TabChip(
                    label: k,
                    selected: _eventKindFilter == k,
                    onTap: () => setState(
                      () => _eventKindFilter = _eventKindFilter == k ? null : k,
                    ),
                  ),
                ),
              DevToolsTooltip(
                message: 'Clear timeline',
                child: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  onPressed: () {
                    setState(() {
                      _selectedEventKey = null;
                      _knownEventKeys.clear();
                      _freshEventKeys.clear();
                    });
                    _controller.clearEvents();
                  },
                ),
              ),
            ],
          ),
          Expanded(
            child: SplitPane(
              axis: Axis.horizontal,
              initialFractions: const [0.62, 0.38],
              children: [
                filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No events recorded yet.',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : ListView.builder(
                        itemExtent: 30,
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final event = filtered[filtered.length - 1 - index];
                          final eventKey = event.stableKey;
                          final isSelected = eventKey == _selectedEventKey;
                          final isFresh = _freshEventKeys.contains(eventKey);
                          final isAlt = index.isOdd;
                          final kindColor = event.kind == 'error'
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary;
                          final canJump =
                              event.nodeId != null || event.scopeId != null;

                          final baseBg = isSelected
                              ? theme.colorScheme.primaryContainer
                                  .withValues(alpha: 0.45)
                              : (isAlt
                                  ? theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.25)
                                  : Colors.transparent);

                          return _TimelineEventRow(
                            key: ValueKey<String>(eventKey),
                            event: event,
                            baseBg: baseBg,
                            kindColor: kindColor,
                            canJump: canJump,
                            animateEntrance: isFresh,
                            onEntranceComplete: () =>
                                _freshEventKeys.remove(eventKey),
                            onTap: () =>
                                setState(() => _selectedEventKey = eventKey),
                            onJump: () => _jumpToEventTarget(event),
                          );
                        },
                      ),
                _buildEventDetailsPane(theme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  YieldDevToolsEvent? get _selectedEvent {
    final key = _selectedEventKey;
    if (key == null) return null;
    for (final e in _controller.events) {
      if (e.stableKey == key) return e;
    }
    return null;
  }

  Widget _buildEventDetailsPane(ThemeData theme) {
    final event = _selectedEvent;
    if (event == null) {
      return Center(
        child: Text(
          'Select an event to inspect details.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final canJump = event.nodeId != null || event.scopeId != null;
    return ListView(
      padding: const EdgeInsets.all(denseSpacing),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                event.target,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            if (canJump)
              TextButton.icon(
                onPressed: () => _jumpToEventTarget(event),
                icon: const Icon(Icons.my_location, size: 14),
                label: const Text('Jump to Tree'),
              ),
          ],
        ),
        _KeyValueRow(label: 'kind', value: event.kind),
        _KeyValueRow(label: 'timestamp', value: event.timestamp),
        _KeyValueRow(label: 'detail', value: event.detail),
        if (event.nodeId != null)
          _KeyValueRow(label: 'nodeId', value: event.nodeId!),
        for (final entry in event.metadata.entries)
          _KeyValueRow(
            label: entry.key,
            value: entry.value is Map || entry.value is List
                ? jsonEncode(entry.value)
                : '${entry.value}',
          ),
      ],
    );
  }

  Map<int, int> _computeDepths(List<ScopeNode> scopes) {
    final byId = <int, ScopeNode>{for (final s in scopes) s.id: s};
    final depths = <int, int>{};
    int depthOf(int id) {
      if (depths.containsKey(id)) return depths[id]!;
      final node = byId[id];
      final parentId = node?.parentId;
      final d = (parentId != null && byId.containsKey(parentId))
          ? depthOf(parentId) + 1
          : 0;
      depths[id] = d;
      return d;
    }

    for (final s in scopes) {
      depthOf(s.id);
    }
    return depths;
  }
}

class _TimelineEventRow extends StatelessWidget {
  const _TimelineEventRow({
    super.key,
    required this.event,
    required this.baseBg,
    required this.kindColor,
    required this.canJump,
    required this.animateEntrance,
    required this.onEntranceComplete,
    required this.onTap,
    required this.onJump,
  });

  final YieldDevToolsEvent event;
  final Color baseBg;
  final Color kindColor;
  final bool canJump;
  final bool animateEntrance;
  final VoidCallback onEntranceComplete;
  final VoidCallback onTap;
  final VoidCallback onJump;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            event.shortTime,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            event.kind.toUpperCase(),
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
              color: kindColor,
            ),
          ),
        ),
        SizedBox(
          width: 170,
          child: Text(
            event.target,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            event.detail,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
            ),
          ),
        ),
        SizedBox(
          width: 24,
          height: 24,
          child: canJump
              ? DevToolsTooltip(
                  message: 'Select in Scope Tree',
                  child: IconButton(
                    icon: const Icon(Icons.open_in_new, size: 14),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 24,
                    ),
                    onPressed: onJump,
                  ),
                )
              : null,
        ),
      ],
    );

    if (!animateEntrance) {
      return InkWell(
        onTap: onTap,
        child: Container(
          height: 30,
          color: baseBg,
          padding: const EdgeInsets.symmetric(horizontal: denseSpacing),
          child: rowContent,
        ),
      );
    }

    final flashBg = theme.colorScheme.primary.withValues(alpha: 0.22);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      onEnd: onEntranceComplete,
      builder: (context, t, child) {
        return Opacity(
          opacity: 0.35 + 0.65 * t,
          child: InkWell(
            onTap: onTap,
            child: Container(
              height: 30,
              color: Color.lerp(flashBg, baseBg, t),
              padding: const EdgeInsets.symmetric(horizontal: denseSpacing),
              child: child,
            ),
          ),
        );
      },
      child: rowContent,
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScopeHeaderRow extends StatelessWidget {
  const _ScopeHeaderRow({
    required this.scope,
    required this.depth,
    required this.selected,
    required this.onTap,
  });

  final ScopeNode scope;
  final int depth;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = <String>[
      if (scope.buildCount != null) 'builds:${scope.buildCount}',
      if (scope.listens.isNotEmpty) 'listens:${scope.listens.length}',
      if (scope.providers.isNotEmpty) 'provides:${scope.providers.length}',
    ].join(' ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: EdgeInsets.only(
          left: depth * 14.0 + 4,
          right: 8,
          top: 5,
          bottom: 5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
              : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '▾ ${scope.label} (#${scope.id})',
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (meta.isNotEmpty)
              Text(
                meta,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.provider,
    required this.depth,
    required this.selected,
    required this.onTap,
  });

  final ProviderEntry provider;
  final int depth;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: EdgeInsets.only(
          left: depth * 14.0 + 4,
          right: 8,
          top: 5,
          bottom: 5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
              : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Text(
              '[${provider.kind}] ',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Expanded(
              child: Text(
                provider.key,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              provider.summary,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

class _DependencyGraphView extends StatelessWidget {
  const _DependencyGraphView({
    required this.scopes,
    required this.edges,
  });

  final List<ScopeNode> scopes;
  final List<DepEdge> edges;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (edges.isEmpty) {
      return Center(
        child: Text(
          'No scoped computed dependency edges recorded yet.\n'
          'Use Provide.computed / Provide.asyncComputed to populate the graph.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      );
    }

    final providersById = <String, ProviderEntry>{
      for (final s in scopes)
        for (final p in s.providers) p.id: p,
    };
    final activeIds = <String>{
      for (final e in edges) ...[e.from, e.to],
    }.toList(growable: false);

    final incoming = <String, Set<String>>{
      for (final id in activeIds) id: <String>{},
    };
    for (final e in edges) {
      incoming[e.to]?.add(e.from);
    }
    final layerOf = <String, int>{};
    int resolveLayer(String id, Set<String> visiting) {
      if (layerOf.containsKey(id)) return layerOf[id]!;
      if (!visiting.add(id)) return 0;
      var maxParent = -1;
      for (final p in incoming[id] ?? const <String>{}) {
        maxParent = math.max(maxParent, resolveLayer(p, visiting));
      }
      visiting.remove(id);
      return layerOf[id] = maxParent + 1;
    }

    for (final id in activeIds) {
      resolveLayer(id, <String>{});
    }

    final layers = <int, List<String>>{};
    for (final id in activeIds) {
      (layers[layerOf[id]!] ??= <String>[]).add(id);
    }

    const nodeW = 180.0;
    const nodeH = 54.0;
    const hGap = 64.0;
    const vGap = 24.0;
    const pad = 24.0;

    final positions = <String, Offset>{};
    var maxW = 400.0;
    var maxH = 220.0;
    for (final entry in layers.entries) {
      final col = entry.key;
      final ids = entry.value;
      for (var row = 0; row < ids.length; row++) {
        final x = pad + col * (nodeW + hGap);
        final y = pad + row * (nodeH + vGap);
        positions[ids[row]] = Offset(x, y);
        maxW = math.max(maxW, x + nodeW + pad);
        maxH = math.max(maxH, y + nodeH + pad);
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: SizedBox(
          width: maxW,
          height: maxH,
          child: CustomPaint(
            painter: _EdgesPainter(
              edges: edges,
              positions: positions,
              nodeSize: const Size(nodeW, nodeH),
              color: theme.colorScheme.outline,
            ),
            child: Stack(
              children: [
                for (final id in activeIds)
                  Positioned(
                    left: positions[id]!.dx,
                    top: positions[id]!.dy,
                    width: nodeW,
                    height: nodeH,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        border: Border.all(color: theme.colorScheme.primary),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            providersById[id]?.key ?? id,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            providersById[id]?.summary ?? '',
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EdgesPainter extends CustomPainter {
  const _EdgesPainter({
    required this.edges,
    required this.positions,
    required this.nodeSize,
    required this.color,
  });

  final List<DepEdge> edges;
  final Map<String, Offset> positions;
  final Size nodeSize;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (final e in edges) {
      final fromPos = positions[e.from];
      final toPos = positions[e.to];
      if (fromPos == null || toPos == null) continue;
      final start = Offset(
        fromPos.dx + nodeSize.width,
        fromPos.dy + nodeSize.height / 2,
      );
      final end = Offset(
        toPos.dx,
        toPos.dy + nodeSize.height / 2,
      );
      final midX = (start.dx + end.dx) / 2;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(midX, start.dy, midX, end.dy, end.dx, end.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgesPainter oldDelegate) =>
      oldDelegate.edges != edges || oldDelegate.color != color;
}

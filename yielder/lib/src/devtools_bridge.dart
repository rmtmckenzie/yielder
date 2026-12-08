part of '../yielder.dart';

final class _DebugScopeRecord {
  _DebugScopeRecord({
    required this.id,
    required this.parentId,
    required this.label,
    required this.kind,
    required this.provided,
    this.valueNotifiers,
    this.element,
  });

  final int id;
  final int? parentId;
  final String label;
  final String kind; // 'YieldScope', 'YieldWidget', or 'YieldContainer'
  final Map<(Type, Object?), Object> provided;
  final Map<(Type, Object?), YieldValue<Object>>? valueNotifiers;
  final _YieldElement<dynamic>? element;
}

final class _DevToolsYieldObserver extends YieldObserver {
  const _DevToolsYieldObserver();

  @override
  void onMount(YieldState state, {Object? tag}) {
    _DevToolsBridge._recordEvent(
      kind: 'mount',
      target: '${state.runtimeType}',
      detail: tag == null ? 'mounted' : 'tag: $tag',
      source: state,
      metadata: <String, Object?>{
        'type': '${state.runtimeType}',
        if (tag != null) 'tag': '$tag',
        'snapshot': _jsonSafe(state.toSnapshot()),
      },
    );
  }

  @override
  void onDispose(YieldState state, {Object? tag}) {
    _DevToolsBridge._recordEvent(
      kind: 'dispose',
      target: '${state.runtimeType}',
      detail: tag == null ? 'disposed' : 'tag: $tag',
      source: state,
      metadata: <String, Object?>{
        'type': '${state.runtimeType}',
        if (tag != null) 'tag': '$tag',
      },
    );
  }

  @override
  void onStateChange(YieldState state, {String? action}) {
    final target = action == null
        ? '${state.runtimeType}'
        : '${state.runtimeType}.$action';
    final snap = state.toSnapshot();
    _DevToolsBridge._recordEvent(
      kind: 'state',
      target: target,
      detail: _safeString(snap),
      source: state,
      metadata: <String, Object?>{
        'type': '${state.runtimeType}',
        if (action != null) 'action': action,
        'snapshot': _jsonSafe(snap),
      },
    );
  }

  @override
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) {
    final target = action == null
        ? '${store.runtimeType}'
        : '${store.runtimeType}.$action';
    _DevToolsBridge._recordEvent(
      kind: 'store',
      target: target,
      detail: '${_safeString(previous)} -> ${_safeString(next)}',
      source: store,
      metadata: <String, Object?>{
        'type': '${store.runtimeType}',
        if (action != null) 'action': action,
        'previous': _jsonSafe(previous),
        'next': _jsonSafe(next),
      },
    );
  }

  @override
  void onValueChange<T>(YieldValue<T> value, T previous, T next) {
    _DevToolsBridge._recordEvent(
      kind: 'value',
      target: value.debugLabel ?? 'YieldValue<$T>',
      detail: '${_safeString(previous)} -> ${_safeString(next)}',
      source: value,
      metadata: <String, Object?>{
        'type': '${value.runtimeType}',
        if (value.debugLabel != null) 'debugLabel': value.debugLabel,
        'previous': _jsonSafe(previous),
        'next': _jsonSafe(next),
      },
    );
  }

  @override
  void onAsyncChange<T>(
    AsyncSlot<T> slot,
    AsyncState<T> previous,
    AsyncState<T> next,
  ) {
    final prevDesc = _describeAsyncState(previous);
    final nextDesc = _describeAsyncState(next);
    _DevToolsBridge._recordEvent(
      kind: 'async',
      target: slot.debugLabel ?? 'AsyncSlot<$T>',
      detail: '$prevDesc -> $nextDesc',
      source: slot,
      metadata: <String, Object?>{
        'type': '${slot.runtimeType}',
        if (slot.debugLabel != null) 'debugLabel': slot.debugLabel,
        'previous': prevDesc,
        'next': nextDesc,
      },
    );
  }

  @override
  void onError(Object source, Object error, StackTrace stackTrace) {
    _DevToolsBridge._recordEvent(
      kind: 'error',
      target: '${source.runtimeType}',
      detail: '$error',
      source: source,
      metadata: <String, Object?>{
        'source': '${source.runtimeType}',
        'error': '$error',
        'stackTrace': '$stackTrace',
      },
    );
  }
}

/// Internal `kDebugMode`-only bridge connecting `yielder` scopes, containers,
/// dependency graphs, and observer events to the Flutter DevTools extension via
/// `dart:developer`.
final class _DevToolsBridge {
  static const int _maxEvents = 200;
  static const YieldObserver observer = _DevToolsYieldObserver();

  static bool _extensionsRegistered = false;
  static int _nextScopeId = 1;
  static final Map<int, _DebugScopeRecord> _scopes = <int, _DebugScopeRecord>{};
  static final Expando<int> _ownerToId = Expando<int>('yielder_scope_id');
  static final List<Map<String, Object?>> _events = <Map<String, Object?>>[];

  static void _ensureExtensionsRegistered() {
    if (!kDebugMode || _extensionsRegistered) return;
    _extensionsRegistered = true;

    try {
      developer.registerExtension('ext.yielder.getTree', (method, params) async {
        return developer.ServiceExtensionResponse.result(
          jsonEncode(_buildTreePayload()),
        );
      });
      developer.registerExtension('ext.yielder.getSnapshot',
          (method, params) async {
        return developer.ServiceExtensionResponse.result(
          jsonEncode(_buildSnapshotPayload()),
        );
      });
      developer.registerExtension('ext.yielder.evictPoolKey',
          (method, params) async {
        final scopeId = int.tryParse(params['scopeId'] ?? '');
        final providerKey = params['providerKey'];
        final poolKey = params['poolKey'];
        final clearAll = params['clear'] == 'true';
        final ok = _evictPoolKey(
          scopeId: scopeId,
          providerKey: providerKey,
          poolKey: poolKey,
          clearAll: clearAll,
        );
        return developer.ServiceExtensionResponse.result(
          jsonEncode(<String, Object?>{'ok': ok}),
        );
      });
      developer.registerExtension('ext.yielder.clearEvents',
          (method, params) async {
        _events.clear();
        return developer.ServiceExtensionResponse.result(
          jsonEncode(<String, Object?>{'ok': true}),
        );
      });
    } catch (_) {
      // Ignore duplicate registration across hot restarts or test isolates.
    }
  }

  static int? registerScope({
    required Object owner,
    Object? parentOwner,
    required String label,
    required String kind,
    required Map<(Type, Object?), Object> provided,
    Map<(Type, Object?), YieldValue<Object>>? valueNotifiers,
    _YieldElement<dynamic>? element,
  }) {
    if (!kDebugMode) return null;
    _ensureExtensionsRegistered();
    final existing = _ownerToId[owner];
    if (existing != null) return existing;

    final id = _nextScopeId++;
    final parentId = parentOwner == null ? null : _ownerToId[parentOwner];
    _ownerToId[owner] = id;
    _scopes[id] = _DebugScopeRecord(
      id: id,
      parentId: parentId,
      label: label,
      kind: kind,
      provided: provided,
      valueNotifiers: valueNotifiers,
      element: element,
    );
    _postTreeChanged();
    return id;
  }

  static void unregisterScope(Object owner) {
    if (!kDebugMode) return;
    final id = _ownerToId[owner];
    if (id == null) return;
    _scopes.remove(id);
    _postTreeChanged();
  }

  static void _postTreeChanged() {
    if (!kDebugMode) return;
    try {
      developer.postEvent('yielder.treeChanged', <String, Object?>{
        'timestamp': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  static ({int scopeId, String nodeId})? _findNodeForSource(Object source) {
    for (final record in _scopes.values) {
      for (final entry in record.provided.entries) {
        final raw = entry.value;
        if (identical(raw, source)) {
          return (
            scopeId: record.id,
            nodeId: '${record.id}:${_formatRegistryKey(entry.key)}',
          );
        }
        if (raw is _ScopedAsyncComputed && identical(raw._slot, source)) {
          return (
            scopeId: record.id,
            nodeId: '${record.id}:${_formatRegistryKey(entry.key)}',
          );
        }
        if (raw is YieldState) {
          final owned = raw._debugOwned;
          if (owned != null && owned.any((o) => identical(o, source))) {
            return (
              scopeId: record.id,
              nodeId: '${record.id}:${_formatRegistryKey(entry.key)}',
            );
          }
        }
      }
    }
    return null;
  }

  static void _recordEvent({
    required String kind,
    required String target,
    required String detail,
    Object? source,
    Map<String, Object?>? metadata,
  }) {
    if (!kDebugMode) return;
    final linked = source == null ? null : _findNodeForSource(source);
    final event = <String, Object?>{
      'timestamp': DateTime.now().toIso8601String(),
      'kind': kind,
      'target': target,
      'detail': detail,
      if (linked != null) 'scopeId': linked.scopeId,
      if (linked != null) 'nodeId': linked.nodeId,
      if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
    };
    _events.add(event);
    if (_events.length > _maxEvents) {
      _events.removeAt(0);
    }
    try {
      developer.postEvent('yielder.event', event);
    } catch (_) {}
  }

  static Map<String, Object?> _buildTreePayload() {
    final objectToNodeId = <Object, String>{};
    final scopesJson = <Map<String, Object?>>[];

    for (final record in _scopes.values) {
      final providersJson = <Map<String, Object?>>[];
      for (final entry in record.provided.entries) {
        final keyStr = _formatRegistryKey(entry.key);
        final nodeId = '${record.id}:$keyStr';
        final raw = entry.value;
        objectToNodeId[raw] = nodeId;
        final notifier = record.valueNotifiers?[entry.key];
        if (notifier != null) {
          objectToNodeId[notifier] = nodeId;
        }
        providersJson.add(_describeProvider(
          nodeId: nodeId,
          scopeId: record.id,
          keyStr: keyStr,
          raw: raw,
        ));
      }
      final el = record.element;
      final listensJson = el?._debugListens
          ?.map((item) => _describeListenableEntry(item.listenable, item.hasSelect))
          .toList(growable: false);
      final effectsJson = el?._debugEffects
          ?.map((item) => _describeListenableEntry(item.listenable, item.hasSelect))
          .toList(growable: false);
      final widgetObjectId =
          el != null && el.mounted ? _tryGetObjectId(el.widget) : null;

      scopesJson.add(<String, Object?>{
        'id': record.id,
        'parentId': record.parentId,
        'label': record.label,
        'kind': record.kind,
        'providers': providersJson,
        if (el != null) 'buildCount': el._debugBuildCount,
        if (listensJson != null && listensJson.isNotEmpty)
          'listens': listensJson,
        if (effectsJson != null && effectsJson.isNotEmpty)
          'effects': effectsJson,
        if (el?._debugReads != null && el!._debugReads!.isNotEmpty)
          'reads': el._debugReads!.toList(growable: false),
        if (el?._debugWatches != null && el!._debugWatches!.isNotEmpty)
          'watches': el._debugWatches!.toList(growable: false),
        if (widgetObjectId != null) 'widgetObjectId': widgetObjectId,
      });
    }

    final edgesJson = <Map<String, Object?>>[];
    for (final record in _scopes.values) {
      for (final entry in record.provided.entries) {
        final raw = entry.value;
        final toId = '${record.id}:${_formatRegistryKey(entry.key)}';
        Iterable<Listenable>? deps;
        if (raw is _ScopedComputed) {
          deps = raw._deps;
        } else if (raw is _ScopedAsyncComputed) {
          deps = raw._deps;
        } else if (raw is Computed) {
          deps = raw._dependencies;
        }
        if (deps != null) {
          for (final dep in deps) {
            final fromId = objectToNodeId[dep];
            if (fromId != null && fromId != toId) {
              edgesJson.add(<String, Object?>{
                'from': fromId,
                'to': toId,
              });
            }
          }
        }
      }
    }

    return <String, Object?>{
      'scopes': scopesJson,
      'edges': edgesJson,
      'events': List<Map<String, Object?>>.from(_events),
    };
  }

  static Map<String, Object?> _describeProvider({
    required String nodeId,
    required int scopeId,
    required String keyStr,
    required Object raw,
  }) {
    String kind;
    String summary;
    Object? details;
    List<Map<String, Object?>>? poolSlots;
    List<Map<String, Object?>>? ownedResources;
    final objectId = _tryGetObjectId(raw);

    if (raw is _ScopedAsyncComputed) {
      kind = 'AsyncComputed';
      summary = _describeAsyncState(raw.currentValue);
      details = <String, Object?>{
        'state': summary,
        'dependencies': raw._deps.length,
      };
    } else if (raw is _ScopedComputed) {
      kind = 'Computed';
      final val = raw.currentValue;
      summary = val is AsyncState
          ? _describeAsyncState(val)
          : _safeString(val);
      details = <String, Object?>{
        'value': _jsonSafe(val is AsyncState ? _describeAsyncState(val) : val),
        'dependencies': raw._deps.length,
      };
    } else if (raw is AsyncPool) {
      kind = 'AsyncPool';
      final keys = raw.keys.toList(growable: false);
      summary = '${keys.length} slot${keys.length == 1 ? '' : 's'}';
      poolSlots = <Map<String, Object?>>[
        for (final k in keys)
          <String, Object?>{
            'key': '$k',
            'state': _describeAsyncState(raw.stateOf(k)!),
          },
      ];
      details = <String, Object?>{
        'slotCount': keys.length,
        'autoEvict': raw.autoEvict,
        if (raw.keepAlive != null) 'keepAliveMs': raw.keepAlive!.inMilliseconds,
        if (raw.maxEntries != null) 'maxEntries': raw.maxEntries,
        'slots': _jsonSafe(raw.toSnapshot()),
      };
    } else if (raw is AsyncSlot) {
      kind = 'AsyncSlot';
      summary = _describeAsyncState(raw.state);
      details = <String, Object?>{
        'state': summary,
        'isRunning': raw.isRunning,
        if (raw.debugLabel != null) 'debugLabel': raw.debugLabel,
      };
    } else if (raw is YieldStore) {
      kind = 'YieldStore';
      summary = _safeString(raw.value);
      details = <String, Object?>{
        'type': '${raw.runtimeType}',
        'value': _jsonSafe(raw.toSnapshot()),
      };
    } else if (raw is YieldState) {
      kind = 'YieldState';
      final snap = raw.toSnapshot();
      summary = _safeString(snap);
      final debugOwned = raw._debugOwned;
      if (debugOwned != null && debugOwned.isNotEmpty) {
        ownedResources = <Map<String, Object?>>[
          for (final r in debugOwned) _describeOwnedResource(r),
        ];
      }
      details = <String, Object?>{
        'type': '${raw.runtimeType}',
        'snapshot': _jsonSafe(snap),
        if (raw._ownedDisposers != null)
          'ownedResources': raw._ownedDisposers!.length,
      };
    } else if (raw is YieldValue) {
      kind = 'YieldValue';
      summary = _safeString(raw.value);
      details = <String, Object?>{
        'value': _jsonSafe(raw.value),
        if (raw.debugLabel != null) 'debugLabel': raw.debugLabel,
      };
    } else if (raw is Computed) {
      kind = 'Computed';
      summary = _safeString(raw.value);
      details = <String, Object?>{
        'value': _jsonSafe(raw.value),
        'attached': raw.isAttached,
        'dependencies': raw._dependencies.length,
      };
    } else {
      kind = 'Value';
      summary = _safeString(raw);
      details = <String, Object?>{
        'type': '${raw.runtimeType}',
        'value': _jsonSafe(raw),
      };
    }

    return <String, Object?>{
      'id': nodeId,
      'scopeId': scopeId,
      'key': keyStr,
      'kind': kind,
      'summary': summary,
      'details': details,
      if (objectId != null) 'objectId': objectId,
      if (poolSlots != null) 'poolSlots': poolSlots,
      if (ownedResources != null) 'owned': ownedResources,
    };
  }

  static Map<String, Object?> _describeOwnedResource(Object resource) {
    final objId = _tryGetObjectId(resource);
    if (resource is YieldValue) {
      return <String, Object?>{
        'label': resource.debugLabel ?? '${resource.runtimeType}',
        'type': '${resource.runtimeType}',
        'value': _safeString(resource.value),
        if (objId != null) 'objectId': objId,
      };
    }
    if (resource is AsyncSlot) {
      return <String, Object?>{
        'label': resource.debugLabel ?? '${resource.runtimeType}',
        'type': '${resource.runtimeType}',
        'value': _describeAsyncState(resource.state),
        if (objId != null) 'objectId': objId,
      };
    }
    if (resource is AsyncPool) {
      return <String, Object?>{
        'label': resource.debugLabel ?? '${resource.runtimeType}',
        'type': '${resource.runtimeType}',
        'value': _safeString(resource.toSnapshot()),
        if (objId != null) 'objectId': objId,
      };
    }
    if (resource is ValueListenable) {
      return <String, Object?>{
        'label': '${resource.runtimeType}',
        'type': '${resource.runtimeType}',
        'value': _safeString(resource.value),
        if (objId != null) 'objectId': objId,
      };
    }
    return <String, Object?>{
      'label': '${resource.runtimeType}',
      'type': '${resource.runtimeType}',
      'value': _safeString(resource),
      if (objId != null) 'objectId': objId,
    };
  }

  static Map<String, Object?> _describeListenableEntry(
    Listenable listenable,
    bool hasSelect,
  ) {
    final objId = _tryGetObjectId(listenable);
    String label = '${listenable.runtimeType}';
    String? value;
    if (listenable is YieldValue) {
      if (listenable.debugLabel != null) label = listenable.debugLabel!;
      value = _safeString(listenable.value);
    } else if (listenable is Computed) {
      if (listenable.debugLabel != null) label = listenable.debugLabel!;
      value = listenable.isAttached ? _safeString(listenable.value) : '(detached)';
    } else if (listenable is AsyncSlot) {
      if (listenable.debugLabel != null) label = listenable.debugLabel!;
      value = _describeAsyncState(listenable.state);
    } else if (listenable is AsyncPool) {
      if (listenable.debugLabel != null) label = listenable.debugLabel!;
      value = '${listenable.keys.length} slots';
    } else if (listenable is YieldStore) {
      value = _safeString(listenable.value);
    } else if (listenable is YieldState) {
      value = _safeString(listenable.toSnapshot());
    } else if (listenable is ValueListenable) {
      value = _safeString(listenable.value);
    }
    return <String, Object?>{
      'label': label,
      'type': '${listenable.runtimeType}',
      if (value != null) 'value': value,
      'hasSelect': hasSelect,
      if (objId != null) 'objectId': objId,
    };
  }

  static String? _tryGetObjectId(Object object) {
    if (!kDebugMode) return null;
    try {
      return developer.Service.getObjectId(object);
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> _buildSnapshotPayload() {
    final result = <String, Object?>{};
    for (final record in _scopes.values) {
      final scopeSnap = <String, Object?>{};
      for (final entry in record.provided.entries) {
        scopeSnap[_formatRegistryKey(entry.key)] =
            _jsonSafe(_snapshotEntry(entry.value));
      }
      result['${record.label}#${record.id}'] = scopeSnap;
    }
    return result;
  }

  static bool _evictPoolKey({
    required int? scopeId,
    required String? providerKey,
    required String? poolKey,
    required bool clearAll,
  }) {
    if (!kDebugMode || scopeId == null || providerKey == null) return false;
    final record = _scopes[scopeId];
    if (record == null) return false;

    for (final entry in record.provided.entries) {
      if (_formatRegistryKey(entry.key) != providerKey) continue;
      final raw = entry.value;
      if (raw is! AsyncPool) return false;
      if (clearAll) {
        raw.clear();
        _postTreeChanged();
        return true;
      }
      if (poolKey == null) return false;
      for (final k in raw.keys.toList(growable: false)) {
        if ('$k' == poolKey) {
          raw.evict(k);
          _postTreeChanged();
          return true;
        }
      }
      return false;
    }
    return false;
  }

  static void _resetForTest() {
    _scopes.clear();
    _events.clear();
    _nextScopeId = 1;
  }
}

String _describeListenableTarget(Listenable listenable) {
  if (listenable is YieldValue) {
    final label = listenable.debugLabel ?? '${listenable.runtimeType}';
    return '$label=${_safeString(listenable.value)}';
  }
  if (listenable is Computed) {
    final label = listenable.debugLabel ?? '${listenable.runtimeType}';
    final val = listenable.isAttached ? _safeString(listenable.value) : 'detached';
    return '$label=$val';
  }
  if (listenable is AsyncSlot) {
    final label = listenable.debugLabel ?? '${listenable.runtimeType}';
    return '$label=${_describeAsyncState(listenable.state)}';
  }
  if (listenable is ValueListenable) {
    return '${listenable.runtimeType}=${_safeString(listenable.value)}';
  }
  return '${listenable.runtimeType}';
}

String _safeString(Object? value) {
  final str = '$value';
  if (str.length <= 80) return str;
  return '${str.substring(0, 77)}...';
}

Object? _jsonSafe(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  if (value is Map) {
    return <String, Object?>{
      for (final e in value.entries) '${e.key}': _jsonSafe(e.value),
    };
  }
  if (value is Iterable) {
    return <Object?>[for (final e in value) _jsonSafe(e)];
  }
  return '$value';
}

/// Testing hooks for inspecting the `kDebugMode` DevTools bridge payloads
/// directly without a live VM Service connection.
@visibleForTesting
abstract final class YielderDevToolsBridge {
  static Map<String, Object?> getTreePayload() =>
      _DevToolsBridge._buildTreePayload();

  static Map<String, Object?> getSnapshotPayload() =>
      _DevToolsBridge._buildSnapshotPayload();

  static bool evictPoolKey({
    required int scopeId,
    required String providerKey,
    String? poolKey,
    bool clearAll = false,
  }) =>
      _DevToolsBridge._evictPoolKey(
        scopeId: scopeId,
        providerKey: providerKey,
        poolKey: poolKey,
        clearAll: clearAll,
      );

  static void clearEvents() => _DevToolsBridge._events.clear();

  static void resetForTest() => _DevToolsBridge._resetForTest();
}

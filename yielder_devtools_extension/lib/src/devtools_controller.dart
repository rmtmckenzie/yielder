import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Platform-agnostic transport abstraction so [YielderDevToolsController] and
/// [YielderExtensionScreen] can be widget-tested on the Dart VM without
/// importing web-only `package:devtools_extensions`.
abstract interface class YielderServiceClient {
  /// Ensures the underlying VM Service connection and `Extension` event stream
  /// are ready before querying or listening.
  Future<void> ensureConnected();

  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, Object?>? args,
  });

  /// Inspects a live Dart object's fields via VM Service `getObject` (returns
  /// empty list on Web targets where `Service.getObjectId` is unavailable).
  Future<List<VmFieldEntry>> inspectObject(String objectId);

  Stream<YieldDevToolsEvent> get events;
  Stream<void> get treeChanges;
}

/// Controller bridging the connected Flutter app's `ext.yielder.*` VM Service
/// extensions and `yielder.event` / `yielder.treeChanged` streams to the UI.
class YielderDevToolsController extends ChangeNotifier {
  YielderDevToolsController({YielderServiceClient? client})
      : _client = client,
        _vmFieldsOverride = null;

  /// Creates a controller pre-populated with static fixture data for widget
  /// testing without a live VM Service connection.
  YielderDevToolsController.forTest({
    required YieldTreePayload payload,
    Map<String, Object?> snapshot = const <String, Object?>{},
    Map<String, List<VmFieldEntry>> vmFieldsByObjectId =
        const <String, List<VmFieldEntry>>{},
    Future<void> Function(
      int scopeId,
      String providerKey, {
      String? poolKey,
      bool clearAll,
    })?
        onEvict,
  })  : _client = null,
        _onEvictOverride = onEvict,
        _vmFieldsOverride = vmFieldsByObjectId {
    _scopes = payload.scopes;
    _edges = payload.edges;
    _events = List<YieldDevToolsEvent>.from(payload.events);
    _snapshot = snapshot;
    final firstProvider = _firstProviderId(_scopes);
    if (firstProvider != null) {
      _selectedProviderId = firstProvider;
      _loadVmFieldsForSelection();
    } else if (_scopes.isNotEmpty) {
      _selectedScopeId = _scopes.first.id;
      _loadVmFieldsForSelection();
    }
  }

  final YielderServiceClient? _client;
  final Map<String, List<VmFieldEntry>>? _vmFieldsOverride;
  Future<void> Function(
    int scopeId,
    String providerKey, {
    String? poolKey,
    bool clearAll,
  })? _onEvictOverride;

  List<ScopeNode> _scopes = const <ScopeNode>[];
  List<DepEdge> _edges = const <DepEdge>[];
  List<YieldDevToolsEvent> _events = <YieldDevToolsEvent>[];
  Map<String, Object?> _snapshot = const <String, Object?>{};
  String? _selectedProviderId;
  int? _selectedScopeId;
  List<VmFieldEntry> _vmFields = const <VmFieldEntry>[];
  bool _loadingVmFields = false;
  bool _loading = false;
  String? _error;

  StreamSubscription<YieldDevToolsEvent>? _eventSub;
  StreamSubscription<void>? _treeSub;
  Timer? _refreshDebounce;
  bool _disposed = false;

  List<ScopeNode> get scopes => _scopes;
  List<DepEdge> get edges => _edges;
  List<YieldDevToolsEvent> get events => _events;
  Map<String, Object?> get snapshot => _snapshot;
  String? get selectedProviderId => _selectedProviderId;
  int? get selectedScopeId => _selectedScopeId;
  List<VmFieldEntry> get vmFields => _vmFields;
  bool get loadingVmFields => _loadingVmFields;
  bool get loading => _loading;
  String? get error => _error;

  ProviderEntry? get selectedProvider {
    final id = _selectedProviderId;
    if (id == null) return null;
    for (final scope in _scopes) {
      for (final provider in scope.providers) {
        if (provider.id == id) return provider;
      }
    }
    return null;
  }

  ScopeNode? get selectedScope {
    final id = _selectedScopeId;
    if (id == null) return null;
    for (final scope in _scopes) {
      if (scope.id == id) return scope;
    }
    return null;
  }

  void selectProvider(String? id) {
    if (_selectedProviderId == id && _selectedScopeId == null) return;
    _selectedProviderId = id;
    _selectedScopeId = null;
    _loadVmFieldsForSelection();
    notifyListeners();
  }

  void selectScope(int? id) {
    if (_selectedScopeId == id && _selectedProviderId == null) return;
    _selectedScopeId = id;
    _selectedProviderId = null;
    _loadVmFieldsForSelection();
    notifyListeners();
  }

  void _loadVmFieldsForSelection() {
    final objectId =
        selectedProvider?.objectId ?? selectedScope?.widgetObjectId;
    if (objectId == null) {
      _vmFields = const <VmFieldEntry>[];
      _loadingVmFields = false;
      return;
    }
    final override = _vmFieldsOverride;
    if (override != null) {
      _vmFields = override[objectId] ?? const <VmFieldEntry>[];
      _loadingVmFields = false;
      return;
    }
    final client = _client;
    if (client == null) {
      _vmFields = const <VmFieldEntry>[];
      _loadingVmFields = false;
      return;
    }
    _loadingVmFields = true;
    unawaited(
      client.inspectObject(objectId).then((fields) {
        if (_disposed) return;
        final currentId =
            selectedProvider?.objectId ?? selectedScope?.widgetObjectId;
        if (currentId == objectId) {
          _vmFields = fields;
          _loadingVmFields = false;
          notifyListeners();
        }
      }).catchError((_) {
        if (_disposed) return;
        _vmFields = const <VmFieldEntry>[];
        _loadingVmFields = false;
        notifyListeners();
      }),
    );
  }

  Future<void> init() async {
    final client = _client;
    if (client == null) return;
    await client.ensureConnected();
    if (_disposed) return;
    _eventSub?.cancel();
    _treeSub?.cancel();
    _eventSub = client.events.listen((event) {
      if (_disposed) return;
      _events.add(event);
      if (_events.length > 200) {
        _events.removeAt(0);
      }
      notifyListeners();
      _scheduleRefresh();
    });
    _treeSub = client.treeChanges.listen((_) {
      if (!_disposed) _scheduleRefresh();
    });
    await refresh();
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!_disposed) {
        unawaited(refresh(silent: true));
      }
    });
  }

  Future<void> refresh({bool silent = false}) async {
    final client = _client;
    if (client == null || _disposed) return;
    if (!silent) {
      _loading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final treeJson = await client.callExtension('ext.yielder.getTree');
      final snapJson = await client.callExtension('ext.yielder.getSnapshot');
      if (_disposed) return;

      final parsed = YieldTreePayload.fromJson(treeJson);
      _scopes = parsed.scopes;
      _edges = parsed.edges;
      _events = List<YieldDevToolsEvent>.from(parsed.events);
      _snapshot = snapJson;

      if (selectedProvider == null && selectedScope == null) {
        _selectedProviderId = _firstProviderId(_scopes);
        if (_selectedProviderId == null && _scopes.isNotEmpty) {
          _selectedScopeId = _scopes.first.id;
        }
      }
      _loadVmFieldsForSelection();
      _error = null;
    } catch (e) {
      _error = '$e';
    } finally {
      _loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> evictPoolKey({
    required int scopeId,
    required String providerKey,
    String? poolKey,
    bool clearAll = false,
  }) async {
    final override = _onEvictOverride;
    if (override != null) {
      await override(scopeId, providerKey, poolKey: poolKey, clearAll: clearAll);
      return;
    }
    final client = _client;
    if (client == null) return;
    await client.callExtension(
      'ext.yielder.evictPoolKey',
      args: <String, Object?>{
        'scopeId': '$scopeId',
        'providerKey': providerKey,
        'poolKey': ?poolKey,
        'clear': '$clearAll',
      },
    );
    await refresh(silent: true);
  }

  Future<void> clearEvents() async {
    _events.clear();
    notifyListeners();
    final client = _client;
    if (client == null) return;
    try {
      await client.callExtension('ext.yielder.clearEvents');
    } catch (_) {}
  }

  static String? _firstProviderId(List<ScopeNode> scopes) {
    for (final s in scopes) {
      if (s.providers.isNotEmpty) return s.providers.first.id;
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshDebounce?.cancel();
    _eventSub?.cancel();
    _treeSub?.cancel();
    super.dispose();
  }
}

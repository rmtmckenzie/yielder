import 'package:flutter/foundation.dart';

@immutable
class PoolSlotEntry {
  const PoolSlotEntry({required this.key, required this.state});

  factory PoolSlotEntry.fromJson(Map<String, Object?> json) => PoolSlotEntry(
        key: '${json['key'] ?? ''}',
        state: '${json['state'] ?? ''}',
      );

  final String key;
  final String state;
}

@immutable
class OwnedResourceEntry {
  const OwnedResourceEntry({
    required this.label,
    required this.type,
    required this.value,
    this.objectId,
  });

  factory OwnedResourceEntry.fromJson(Map<String, Object?> json) =>
      OwnedResourceEntry(
        label: '${json['label'] ?? ''}',
        type: '${json['type'] ?? ''}',
        value: '${json['value'] ?? ''}',
        objectId: json['objectId'] as String?,
      );

  final String label;
  final String type;
  final String value;
  final String? objectId;
}

@immutable
class ListenableEntry {
  const ListenableEntry({
    required this.label,
    required this.type,
    this.value,
    this.hasSelect = false,
    this.objectId,
  });

  factory ListenableEntry.fromJson(Map<String, Object?> json) =>
      ListenableEntry(
        label: '${json['label'] ?? ''}',
        type: '${json['type'] ?? ''}',
        value: json['value'] as String?,
        hasSelect: json['hasSelect'] == true,
        objectId: json['objectId'] as String?,
      );

  final String label;
  final String type;
  final String? value;
  final bool hasSelect;
  final String? objectId;
}

@immutable
class VmFieldEntry {
  const VmFieldEntry({
    required this.name,
    required this.type,
    required this.value,
  });

  final String name;
  final String type;
  final String value;
}

@immutable
class ProviderEntry {
  const ProviderEntry({
    required this.id,
    required this.scopeId,
    required this.key,
    required this.kind,
    required this.summary,
    required this.details,
    this.objectId,
    this.poolSlots = const <PoolSlotEntry>[],
    this.owned = const <OwnedResourceEntry>[],
  });

  factory ProviderEntry.fromJson(Map<String, Object?> json) {
    final rawSlots = json['poolSlots'];
    final rawOwned = json['owned'];
    return ProviderEntry(
      id: '${json['id'] ?? ''}',
      scopeId: (json['scopeId'] as num?)?.toInt() ?? 0,
      key: '${json['key'] ?? ''}',
      kind: '${json['kind'] ?? 'Value'}',
      summary: '${json['summary'] ?? ''}',
      details: (json['details'] as Map?)?.cast<String, Object?>() ??
          const <String, Object?>{},
      objectId: json['objectId'] as String?,
      poolSlots: rawSlots is List
          ? rawSlots
              .whereType<Map>()
              .map((m) => PoolSlotEntry.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <PoolSlotEntry>[],
      owned: rawOwned is List
          ? rawOwned
              .whereType<Map>()
              .map((m) => OwnedResourceEntry.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <OwnedResourceEntry>[],
    );
  }

  final String id;
  final int scopeId;
  final String key;
  final String kind;
  final String summary;
  final Map<String, Object?> details;
  final String? objectId;
  final List<PoolSlotEntry> poolSlots;
  final List<OwnedResourceEntry> owned;
}

@immutable
class ScopeNode {
  const ScopeNode({
    required this.id,
    required this.parentId,
    required this.label,
    required this.kind,
    required this.providers,
    this.buildCount,
    this.listens = const <ListenableEntry>[],
    this.effects = const <ListenableEntry>[],
    this.reads = const <String>[],
    this.watches = const <String>[],
    this.widgetObjectId,
  });

  factory ScopeNode.fromJson(Map<String, Object?> json) {
    final rawProviders = json['providers'];
    final rawListens = json['listens'];
    final rawEffects = json['effects'];
    final rawReads = json['reads'];
    final rawWatches = json['watches'];
    return ScopeNode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      parentId: (json['parentId'] as num?)?.toInt(),
      label: '${json['label'] ?? ''}',
      kind: '${json['kind'] ?? 'YieldScope'}',
      providers: rawProviders is List
          ? rawProviders
              .whereType<Map>()
              .map((m) => ProviderEntry.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <ProviderEntry>[],
      buildCount: (json['buildCount'] as num?)?.toInt(),
      listens: rawListens is List
          ? rawListens
              .whereType<Map>()
              .map((m) => ListenableEntry.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <ListenableEntry>[],
      effects: rawEffects is List
          ? rawEffects
              .whereType<Map>()
              .map((m) => ListenableEntry.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <ListenableEntry>[],
      reads: rawReads is List
          ? rawReads.map((e) => '$e').toList(growable: false)
          : const <String>[],
      watches: rawWatches is List
          ? rawWatches.map((e) => '$e').toList(growable: false)
          : const <String>[],
      widgetObjectId: json['widgetObjectId'] as String?,
    );
  }

  final int id;
  final int? parentId;
  final String label;
  final String kind;
  final List<ProviderEntry> providers;
  final int? buildCount;
  final List<ListenableEntry> listens;
  final List<ListenableEntry> effects;
  final List<String> reads;
  final List<String> watches;
  final String? widgetObjectId;

  bool get isScopeOrProviderHost =>
      kind == 'YieldScope' || kind == 'YieldContainer' || providers.isNotEmpty;
}

@immutable
class DepEdge {
  const DepEdge({required this.from, required this.to});

  factory DepEdge.fromJson(Map<String, Object?> json) => DepEdge(
        from: '${json['from'] ?? ''}',
        to: '${json['to'] ?? ''}',
      );

  final String from;
  final String to;
}

@immutable
class YieldDevToolsEvent {
  const YieldDevToolsEvent({
    required this.timestamp,
    required this.kind,
    required this.target,
    required this.detail,
    this.scopeId,
    this.nodeId,
    this.metadata = const <String, Object?>{},
  });

  factory YieldDevToolsEvent.fromJson(Map<String, Object?> json) =>
      YieldDevToolsEvent(
        timestamp: '${json['timestamp'] ?? ''}',
        kind: '${json['kind'] ?? 'state'}',
        target: '${json['target'] ?? ''}',
        detail: '${json['detail'] ?? ''}',
        scopeId: (json['scopeId'] as num?)?.toInt(),
        nodeId: json['nodeId'] as String?,
        metadata: (json['metadata'] as Map?)?.cast<String, Object?>() ??
            const <String, Object?>{},
      );

  final String timestamp;
  final String kind;
  final String target;
  final String detail;
  final int? scopeId;
  final String? nodeId;
  final Map<String, Object?> metadata;

  /// Stable identifier for keying timeline rows and preserving selection across
  /// background refreshes.
  String get stableKey => '$timestamp|$kind|$target|$detail';

  String get shortTime {
    final idx = timestamp.indexOf('T');
    if (idx == -1 || idx + 1 >= timestamp.length) return timestamp;
    final tail = timestamp.substring(idx + 1);
    return tail.length > 12 ? tail.substring(0, 12) : tail;
  }
}

@immutable
class YieldTreePayload {
  const YieldTreePayload({
    this.scopes = const <ScopeNode>[],
    this.edges = const <DepEdge>[],
    this.events = const <YieldDevToolsEvent>[],
  });

  factory YieldTreePayload.fromJson(Map<String, Object?> json) {
    final rawScopes = json['scopes'];
    final rawEdges = json['edges'];
    final rawEvents = json['events'];
    return YieldTreePayload(
      scopes: rawScopes is List
          ? rawScopes
              .whereType<Map>()
              .map((m) => ScopeNode.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <ScopeNode>[],
      edges: rawEdges is List
          ? rawEdges
              .whereType<Map>()
              .map((m) => DepEdge.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <DepEdge>[],
      events: rawEvents is List
          ? rawEvents
              .whereType<Map>()
              .map((m) => YieldDevToolsEvent.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <YieldDevToolsEvent>[],
    );
  }

  final List<ScopeNode> scopes;
  final List<DepEdge> edges;
  final List<YieldDevToolsEvent> events;
}

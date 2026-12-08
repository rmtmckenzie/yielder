import 'dart:async';

import 'package:devtools_extensions/devtools_extensions.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:vm_service/vm_service.dart';

import 'src/devtools_controller.dart';
import 'src/models.dart';
import 'src/yielder_extension_screen.dart';

void main() {
  runApp(const YielderDevToolsExtensionApp());
}

class YielderDevToolsExtensionApp extends StatelessWidget {
  const YielderDevToolsExtensionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return DevToolsExtension(
      child: YielderExtensionScreen(
        controller: YielderDevToolsController(
          client: _VmServiceYielderClient(),
        ),
      ),
    );
  }
}

final class _VmServiceYielderClient implements YielderServiceClient {
  final StreamController<YieldDevToolsEvent> _eventController =
      StreamController<YieldDevToolsEvent>.broadcast();
  final StreamController<void> _treeChangeController =
      StreamController<void>.broadcast();
  StreamSubscription<Event>? _rawExtensionSub;
  bool _initialized = false;

  @override
  Future<void> ensureConnected() async {
    if (_initialized) return;
    _initialized = true;

    await serviceManager.onServiceAvailable;
    await _subscribeToCurrentService();

    // Re-subscribe automatically if the target app reconnects or hot-restarts.
    serviceManager.connectedState.addListener(() {
      if (serviceManager.connectedState.value.connected) {
        unawaited(_subscribeToCurrentService());
      }
    });
  }

  Future<void> _subscribeToCurrentService() async {
    final service = serviceManager.service;
    if (service == null) return;
    try {
      await service.streamListen(EventStreams.kExtension);
    } catch (_) {
      // Stream may already be subscribed by the DevTools host.
    }
    await _rawExtensionSub?.cancel();
    _rawExtensionSub = service.onExtensionEvent.listen((event) {
      if (event.extensionKind == 'yielder.event') {
        final data = event.extensionData?.data;
        if (data != null) {
          _eventController.add(
            YieldDevToolsEvent.fromJson(data.cast<String, Object?>()),
          );
        }
      } else if (event.extensionKind == 'yielder.treeChanged') {
        _treeChangeController.add(null);
      }
    });
  }

  @override
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, Object?>? args,
  }) async {
    await serviceManager.onServiceAvailable;
    final response = await serviceManager.callServiceExtensionOnMainIsolate(
      method,
      args: args,
    );
    return response.json?.cast<String, Object?>() ?? const <String, Object?>{};
  }

  @override
  Future<List<VmFieldEntry>> inspectObject(String objectId) async {
    final service = serviceManager.service;
    final isolateId = serviceManager.isolateManager.mainIsolate.value?.id;
    if (service == null || isolateId == null) return const <VmFieldEntry>[];
    final obj = await service.getObject(isolateId, objectId);
    if (obj is! Instance || obj.fields == null) return const <VmFieldEntry>[];

    final result = <VmFieldEntry>[];
    for (final field in obj.fields!) {
      final name = field.decl?.name ?? field.name?.toString() ?? '';
      if (name.isEmpty) continue;
      if (name.startsWith('_listeners') ||
          name.startsWith('_owned') ||
          name.startsWith('_debug') ||
          name == '_observer' ||
          name == '_version' ||
          name == '_computedDependents' ||
          name == '_creationDispatched') {
        continue;
      }
      final val = field.value;
      String typeName = '';
      String display;
      if (val is InstanceRef) {
        typeName = val.classRef?.name ?? '';
        display = val.valueAsString ??
            (val.length != null ? '$typeName(length: ${val.length})' : typeName);
      } else if (val is Sentinel) {
        typeName = 'Sentinel';
        display = val.valueAsString ?? '<uninitialized>';
      } else {
        display = '$val';
      }
      result.add(VmFieldEntry(name: name, type: typeName, value: display));
    }
    return result;
  }

  @override
  Stream<YieldDevToolsEvent> get events => _eventController.stream;

  @override
  Stream<void> get treeChanges => _treeChangeController.stream;
}

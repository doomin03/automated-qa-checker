import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/android_inspector_service.dart';
import '../view_models/journey_recording_view_model.dart';

/// A visible device list shared by the project home and Android editor.
class ConnectedAndroidDevices extends StatefulWidget {
  const ConnectedAndroidDevices({
    super.key,
    this.heading,
    this.action,
    this.appiumConfig = '',
    this.onDevice,
  });

  final Widget? heading;
  final Widget? action;
  final String appiumConfig;
  final ValueChanged<AndroidDevice>? onDevice;

  @override
  State<ConnectedAndroidDevices> createState() =>
      _ConnectedAndroidDevicesState();
}

class _ConnectedAndroidDevicesState extends State<ConnectedAndroidDevices>
    with WidgetsBindingObserver {
  List<AndroidDevice> _devices = [];
  String? _error, _selected;
  bool _loading = false, _initialized = false;
  bool _readingSelection = false;
  Timer? _poll;
  AndroidDeviceScan? _scan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watch(WidgetsBinding.instance.lifecycleState);
    _refresh();
    _readSelection();
  }

  void _watch(AppLifecycleState? state) {
    _poll?.cancel();
    if (state == AppLifecycleState.resumed || state == null) {
      _poll = Timer.periodic(const Duration(seconds: 10), (_) {
        if (ModalRoute.of(context)?.isCurrent != false) _refresh();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _watch(state);
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void didUpdateWidget(ConnectedAndroidDevices oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appiumConfig != widget.appiumConfig) _readSelection();
  }

  Future<void> _readSelection() async {
    final config = widget.appiumConfig;
    String? serial;
    _readingSelection = config.isNotEmpty;
    if (config.isNotEmpty) {
      try {
        serial = await JourneyRecordingViewModel.configuredSerial(config);
      } on FileSystemException {
        // The saved configuration can be local to a different computer.
      } on FormatException {
        // A remote Appium configuration may omit a local device identifier.
      }
    }
    if (mounted &&
        widget.appiumConfig == config &&
        (_readingSelection || _selected != serial)) {
      setState(() {
        _selected = serial;
        _readingSelection = false;
      });
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    final scan = _scan = AndroidDeviceScan();
    var devices = <AndroidDevice>[];
    String? error;
    try {
      devices = await context.read<AndroidInspectorService>().devices(
        scan: scan,
      );
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Android SDK 및 기기 연결을 확인하세요.';
    } finally {
      _loading = false;
      _scan = null;
    }
    if (!mounted) return;
    if (!_initialized || !listEquals(_devices, devices) || error != _error) {
      setState(() {
        _initialized = true;
        _devices = devices;
        _error = error;
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _scan?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = !_initialized
        ? '기기 확인 중…'
        : _error != null
        ? '기기 조회 실패'
        : '연결된 기기 없음';
    final missing =
        _selected != null &&
        _initialized &&
        _error == null &&
        !_devices.any((d) => d.serial == _selected);
    return Row(
      children: [
        widget.heading ??
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('Android 기기'),
            ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (missing) const Text('선택 기기 연결 끊김  '),
                if (_devices.isEmpty)
                  Tooltip(
                    message: _error ?? summary,
                    child: Text(summary, style: theme.textTheme.bodySmall),
                  ),
                for (final device in _devices) _device(context, device),
              ],
            ),
          ),
        ),
        if (widget.action != null) widget.action!,
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '연결 기기 다시 검색',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh, size: 16),
        ),
      ],
    );
  }

  Widget _device(BuildContext context, AndroidDevice device) {
    final emulator = device.serial.startsWith('emulator-');
    final model = device.model.replaceAll('_', ' ');
    final ambiguous = _devices.where((d) => d.model == device.model).length > 1;
    final name = model.isEmpty
        ? device.serial
        : ambiguous
        ? '$model (${device.serial})'
        : model;
    final selected = device.serial == _selected;
    final status = switch (device.state) {
      'device' => selected ? '선택됨' : '연결됨',
      'offline' => '오프라인',
      'unauthorized' => 'USB 승인 필요',
      _ => device.state,
    };
    final label = "${emulator ? '에뮬레이터' : '실기기'} · $name · $status";
    final onDevice = widget.onDevice;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          disabledForegroundColor: Theme.of(context)
              .colorScheme
              .onSurfaceVariant,
          visualDensity: VisualDensity.compact,
        ),
        icon: Icon(
          selected
              ? Icons.check
              : emulator
              ? Icons.computer
              : Icons.smartphone,
          size: 15,
        ),
        label: Text(label),
        onPressed:
            onDevice != null &&
                device.state == 'device' &&
                !selected &&
                !_readingSelection
            ? () => onDevice(device)
            : null,
      ),
    );
  }
}

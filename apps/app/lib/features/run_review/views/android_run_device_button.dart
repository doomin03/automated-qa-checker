import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/workbench/view_models/desktop_workspace_view_model.dart';
import '../services/android_inspector_service.dart';
import '../view_models/android_inspector_view_model.dart';
import '../view_models/journey_recording_view_model.dart';
import 'android_inspector_dialog.dart';

class AndroidRunDeviceButton extends StatelessWidget {
  const AndroidRunDeviceButton({
    super.key,
    required this.desktop,
    this.blocked = false,
    this.onSelected,
  });

  final DesktopWorkspaceViewModel desktop;
  final bool blocked;
  final VoidCallback? onSelected;

  Future<void> _choose(BuildContext context) async {
    final owner = desktop.stamp;
    final workspace = desktop.workspace;
    final project = workspace.projectId;
    if (project == null) return;
    final inspector = AndroidInspectorViewModel(
      context.read<AndroidInspectorService>(),
      workspace.repository,
      project,
    );
    try {
      final config = desktop.work.settings.execution.appiumConfig;
      String? previous;
      if (config.isNotEmpty) {
        try {
          previous = await JourneyRecordingViewModel.configuredSerial(config);
        } on FormatException {
          // A missing or remote configuration can be replaced by a local device.
        } on FileSystemException {
          // The previous configuration may have moved.
        }
      }
      if (!context.mounted || desktop.stamp != owner) return;
      inspector.chooseDevice(previous);
      unawaited(inspector.refresh());
      final serial = await chooseAndroidRunDevice(context, inspector);
      if (!context.mounted || serial == null) return;
      if (serial == previous) {
        onSelected?.call();
        return;
      }
      final selected = inspector.devices
          .where((d) => d.serial == serial && d.state == 'device')
          .firstOrNull;
      if (selected == null ||
          !await desktop.selectAndroidRunDevice(serial, owner) ||
          !context.mounted) {
        return;
      }
      final name = selected.model.isEmpty ? serial : selected.model;
      onSelected?.call();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$name 선택 · 검증 후 실행하세요.')));
    } finally {
      inspector.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('android-run-device'),
    onPressed: blocked || desktop.busy || desktop.journeys?.occupied == true
        ? null
        : () => _choose(context),
    icon: const Icon(Icons.devices_outlined, size: 17),
    label: const Text('실행 기기'),
  );
}

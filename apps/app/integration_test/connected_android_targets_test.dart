import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const output = String.fromEnvironment('QA_DEVICE_UI_EVIDENCE');
  testWidgets(
    'a connected Android device is visible on home and selectable in the editor',
    (tester) async {
      final folder = await Directory(output).createTemp('device-ui-');
      final scratch = await Directory.systemTemp.createTemp('qa-usb-');
      addTearDown(() => scratch.delete(recursive: true));
      const runEngine = bool.fromEnvironment('QA_RUN_CONNECTED_ENGINE');
      const previewPackage = String.fromEnvironment('QA_LIVE_PREVIEW_PACKAGE');
      Future<bool> serverListening() async {
        try {
          final socket = await Socket.connect(
            '127.0.0.1',
            4723,
            timeout: const Duration(seconds: 1),
          );
          socket.destroy();
          return true;
        } on SocketException {
          return false;
        }
      }

      final alreadyRunning = runEngine && await serverListening();
      final boundary = GlobalKey();
      late DesktopWorkspaceViewModel desktop;
      Future<void> waitFor(bool Function() ready, {int seconds = 30}) async {
        final end = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(end)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          ready(),
          isTrue,
          reason:
              desktop.error ??
              desktop.workspace.error ??
              desktop.work.run.error,
        );
      }

      Finder online(String status) => find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data?.startsWith('실기기 · ') == true ||
                widget.data?.startsWith('에뮬레이터 · ') == true) &&
            widget.data!.endsWith(' · $status'),
      );
      Future<void> capture(String name) async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${folder.path}/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      }

      await tester.pumpWidget(
        AppProviders(
          workspaceFileService: WorkspaceFileService(
            directory: Directory('${scratch.path}/workspace'),
          ),
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              return RepaintBoundary(key: boundary, child: const QaApp());
            },
          ),
        ),
      );
      await waitFor(
        () => desktop.initialized && online('연결됨').evaluate().isNotEmpty,
      );
      await capture('01-project-home');
      var destination = scratch;
      if (const bool.fromEnvironment('QA_LONG_PROJECT_PATH')) {
        while (destination.path.length < 170) {
          destination = await Directory(
            '${destination.path}/device-lab-workspace',
          ).create();
        }
      }
      await desktop.createProject('Android QA', parent: destination.path);
      expect(
        desktop.workspace.projectId,
        isNotNull,
        reason: desktop.workspace.error,
      );
      final source = {
        'schemaVersion': 'qa.blueprint/v1',
        'id': 'device-review',
        'name': '연결 기기 확인',
        'target': {
          'schemaVersion': 'qa.target/v1',
          'id': 'device',
          'environment': 'local',
          'platform': 'android',
          'launchTargets': {
            'app': previewPackage.isEmpty ? 'org.example.qa' : previewPackage,
          },
        },
        'flow': {
          'schemaVersion': 'qa.flow/v1',
          'id': 'device-flow',
          'entryNode': 'begin',
          'variables': <String, dynamic>{},
          'nodes': [
            {'id': 'begin', 'type': 'start'},
            {'id': 'end', 'type': 'end'},
          ],
          'edges': [
            {'from': 'begin', 'to': 'end'},
          ],
        },
        'selectors': {
          'schemaVersion': 'qa.selectors/v1',
          'id': 'device-selectors',
          'selectors': <String, dynamic>{},
        },
      };
      expect(
        await desktop.createQaFromSource(
          '연결 기기 확인',
          const JsonEncoder.withIndent('  ').convert(source),
        ),
        isTrue,
        reason: desktop.error ?? desktop.workspace.error,
      );
      await waitFor(
        () =>
            find.byKey(const Key('android-run-device')).evaluate().isNotEmpty &&
            online('연결됨').evaluate().isNotEmpty,
      );
      if (runEngine) expect(online('연결됨'), findsOneWidget);
      await tester.tap(online('연결됨').first);
      await waitFor(() => online('선택됨').evaluate().isNotEmpty);
      final viewport = find.byKey(const Key('android-preview-viewport'));
      await waitFor(() => viewport.evaluate().isNotEmpty);
      var maskedFrames = 0;
      if (previewPackage.isNotEmpty) {
        final liveFrame = find.byKey(const Key('android-preview-frame'));
        ui.Image? previous;
        await waitFor(() {
          if (liveFrame.evaluate().isEmpty) return false;
          final frame = tester.widget<RawImage>(liveFrame).image;
          if (frame != null && !identical(frame, previous)) {
            expect(find.text('실시간'), findsOneWidget);
            expect(find.byTooltip('모자이크 해제'), findsOneWidget);
            expect(frame.width, lessThanOrEqualTo(384));
            expect(frame.height, lessThanOrEqualTo(384));
            previous = frame;
            maskedFrames++;
          }
          return maskedFrames >= 3;
        }, seconds: 50);
      }
      final frame = tester.getRect(viewport);
      final canvas = tester.getRect(find.byKey(boundary));
      await File('${folder.path}/preview-layout.json').writeAsString(
        jsonEncode({
          'canvas': [canvas.width, canvas.height],
          'viewport': [
            frame.left - canvas.left,
            frame.top - canvas.top,
            frame.width,
            frame.height,
          ],
          'source': 'native Checker UI; live or waiting for the explicitly selected target',
        }),
      );
      await capture('02-android-editor');
      expect(desktop.work.settings.execution.appiumConfig, isNotEmpty);
      expect(await desktop.save(), isTrue);
      String? runId;
      if (runEngine) {
        await tester.tap(find.byKey(const Key('workspace-validate')));
        await waitFor(() => desktop.work.canUsePlan);
        await tester.tap(find.byKey(const Key('workspace-run')));
        await waitFor(
          () =>
              !desktop.busy &&
              (desktop.work.run.result != null ||
                  desktop.work.run.error != null ||
                  desktop.error != null),
          seconds: 230,
        );
        final result = desktop.work.run.result;
        expect(
          result?['outcome'],
          'passed',
          reason: desktop.work.run.error ?? desktop.error,
        );
        runId = result!['runId'] as String;
        await capture('03-engine-result');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      if (runEngine && !alreadyRunning) {
        final end = DateTime.now().add(const Duration(seconds: 10));
        while (await serverListening() && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        expect(await serverListening(), isFalse);
      }
      await File('${folder.path}/verification.json').writeAsString(
        jsonEncode({
          'homeDeviceVisible': true,
          'editorSelectionPersisted': true,
          'distinctMaskedFrames': maskedFrames,
          'runId': runId,
          'appiumAlreadyRunning': alreadyRunning,
          'ownedServerClosed': runEngine && !alreadyRunning,
        }),
      );
    },
    skip: output.isEmpty,
  );
}

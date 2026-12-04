import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_journey_recorder.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/run_review/services/journey_report_media.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/journey_recording_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/views/journey_media_dialog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show FakeDefaults, WorkspaceEngine;

class _Receipt extends Fake implements AndroidJourneyReceipt {
  @override
  List<String> get issues => [];
}

class _Engine extends WorkspaceEngine {
  @override
  Future<PreparedScenario> prepare(
    EngineSettings settings,
    String source,
  ) async {
    final value = await super.prepare(settings, source);
    value.plan['blueprintSnapshotHash'] = sha256
        .convert(utf8.encode(source))
        .toString();
    return value;
  }
}

class _Session extends Fake implements AndroidJourneySession {
  final _finished = Completer<void>();
  @override
  bool get active => !_finished.isCompleted;
  @override
  Future<void> get captureEnded => _finished.future;
  final closes = <({String result, String? run, bool photo})>[];
  @override
  Future<AndroidJourneyReceipt> finish({
    String outcome = 'completed',
    String? runId,
    String? phase,
    bool captureFailure = false,
  }) async {
    _finished.complete();
    closes.add((result: outcome, run: runId, photo: captureFailure));
    return _Receipt();
  }
}

class _Recorder extends Fake implements AndroidJourneyRecorder {
  final starts = <JourneyTarget>[];
  final sessions = <_Session>[];
  Completer<void>? pending;
  @override
  Future<AndroidJourneySession> start({
    required String projectRoot,
    required String projectId,
    required String serial,
    required String package,
    String? qaId,
    String phase = 'journey',
  }) async {
    starts.add((
      projectRoot: projectRoot,
      projectId: projectId,
      serial: serial,
      package: package,
      qaId: qaId,
    ));
    await pending?.future;
    final session = _Session();
    sessions.add(session);
    return session;
  }

  @override
  Future<List<AndroidJourneyReceipt>> list({
    required String projectRoot,
    required String projectId,
    String? qaId,
  }) async => [];
}

void main() {
  test('preview binds JSON and XML to one non-sensitive Android app', () {
    const package = 'org.example.preview';
    final target = {
      'platform': 'android',
      'launchTargets': {'app': package},
    };
    String? read(String input) =>
        JourneyRecordingViewModel.packageFromSource(input);
    expect(read(jsonEncode({'target': target})), package);
    expect(
      read('<blueprint><target>${jsonEncode(target)}</target></blueprint>'),
      package,
    );
    expect(read('<blueprint/>'), isNull);
    expect(read('{'), isNull);
    expect(
      read(
        jsonEncode({
          'target': {...target, 'platform': 'web'},
        }),
      ),
      isNull,
    );
    expect(
      read(
        jsonEncode({
          'target': {
            ...target,
            'profile': {'sensitive': true},
          },
        }),
      ),
      isNull,
    );
    expect(
      read(
        '<blueprint><target>${jsonEncode(target)}</target><flow><variables>{"pw":{"from":"secret"}}</variables></flow></blueprint>',
      ),
      isNull,
    );
    expect(
      read(
        jsonEncode({
          'target': {
            ...target,
            'launchTargets': {'a': package, 'b': 'org.example.other'},
          },
        }),
      ),
      isNull,
    );
  });
  test('local report reopens only media of the same run and verifies content on every read', () async {
    final root = await Directory.systemTemp.createTemp('checker-media-');
    addTearDown(() => root.delete(recursive: true));
    const png = [137, 80, 78, 71];
    const clip = [1, 2, 3, 4, 5];
    await File('${root.path}/screen.png').writeAsBytes(png);
    await File('${root.path}/trip.webm').writeAsBytes(clip);
    final manifest = {
      'schemaVersion': 'qa.result/v1',
      'runId': 'run1',
      'outcome': 'failed',
      'executed': {'blueprintSnapshotHash': 'hash1'},
      'artifacts': [
        for (final (path, type, bytes) in [
          ('screen.png', 'image/png', png),
          ('trip.webm', 'video/webm', clip),
        ])
          {
            'path': path,
            'size': bytes.length,
            'contentType': type,
            'sha256': sha256.convert(bytes).toString(),
          },
      ],
    };
    final file = File('${root.path}/result.json');
    await file.writeAsString(jsonEncode(manifest));
    final run = LastRun(
      runId: 'run1',
      outcome: 'failed',
      snapshotHash: 'hash1',
      reportDirectory: root.path,
    );
    final report = await JourneyReportMedia.read(run);
    expect(await report.png(report.files.first), png);
    expect(
      File(await report.verifiedPath(report.files.last)).readAsBytesSync(),
      clip,
    );
    await File('${root.path}/screen.png').writeAsBytes([4, 3, 2, 1]);
    await expectLater(report.png(report.files.first), throwsFormatException);
    await file.writeAsString(jsonEncode({...manifest, 'runId': 'different'}));
    await expectLater(JourneyReportMedia.read(run), throwsFormatException);
    await file.writeAsString(
      jsonEncode({
        ...manifest,
        'artifacts': [
          {
            'path': '../screen.png',
            'contentType': 'image/png',
            'size': 4,
            'sha256': sha256.convert(png).toString(),
          },
        ],
      }),
    );
    final unsafe = await JourneyReportMedia.read(run);
    await expectLater(unsafe.png(unsafe.files.single), throwsFormatException);
  });

  test('binding excludes wrong application, web and protected JSON/XML and joins stop during launch', () async {
    final blueprint = {
      'target': {
        'platform': 'android',
        'launchTargets': {'app': 'org.example.travel'},
      },
      'flow': {
        'variables': {
          'pin': {'from': 'secret'},
        },
      },
    };
    expect(
      JourneyRecordingViewModel.canLinkManual(
        jsonEncode(blueprint),
        'org.example.travel',
      ),
      false,
    );
    final xml =
        '<blueprint><target><![CDATA[${jsonEncode(blueprint['target'])}]]></target><flow><variables><![CDATA[{"pin":{"from":"secret"}}]]></variables></flow></blueprint>';
    expect(
      JourneyRecordingViewModel.canLinkManual(xml, 'org.example.travel'),
      false,
    );
    expect(
      JourneyRecordingViewModel.canLinkManual(
        jsonEncode({'target': blueprint['target']}),
        'org.other.travel',
      ),
      false,
    );
    expect(
      JourneyRecordingViewModel.canLinkManual(
        jsonEncode({'target': blueprint['target']}),
        'org.example.travel',
      ),
      true,
    );
    final recorder = _Recorder()..pending = Completer<void>();
    final vm = JourneyRecordingViewModel(recorder);
    final start = vm.startManual((
      projectRoot: 'root',
      projectId: 'p',
      qaId: 'q',
      serial: 'emulator-test',
      package: 'org.example.travel',
    ));
    final closing = vm.close();
    recorder.pending!.complete();
    await start;
    await closing;
    expect(recorder.sessions.single.closes, [
      (result: 'cancelled', run: null, photo: false),
    ]);
    expect(vm.occupied, false);
    vm.dispose();
  });

  testWidgets(
    'the gallery arms the selected Android QA once, normal execution records run ID and manual bug capture finishes separately',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-journey-ui-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final recorder = _Recorder(), engine = _Engine();
      late DesktopWorkspaceViewModel desktop;
      late XmlBlockWorkbenchViewModel blocks;
      late JourneyTarget target;
      await tester.pumpWidget(
        AppProviders(
          journeyRecorder: recorder,
          engineService: engine,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: WorkspaceFileService(directory: dir),
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                blocks = context.read<XmlBlockWorkbenchViewModel>();
                return Scaffold(
                  body: Column(
                    children: [
                      TextButton(
                        onPressed: () => showJourneyMedia(
                          context,
                          projectId: desktop.workspace.projectId!,
                          qa: desktop.workspace.qa,
                        ),
                        child: const Text('미디어 열기'),
                      ),
                      TextButton(
                        onPressed: () => showJourneyMedia(
                          context,
                          projectId: desktop.workspace.projectId!,
                          manual: target,
                          returnToInspector: true,
                        ),
                        child: const Text('수동 점검'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      unawaited(desktop.initialize());
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 150 && !ready(); i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(ready(), true);
      }

      await until(() => desktop.initialized);
      await tester.runAsync(() async {
        await desktop.createProject('여행 서비스', parent: dir.path);
        final project = desktop.workspace.projectId!,
            config = await desktop.workspace.repository.androidConfig(
              'emulator-test',
            );
        final template = jsonDecode(
          await File('assets/desktop-engine-contract.json').readAsString(),
        )['example'];
        template['target'] = {
          'schemaVersion': 'qa.target/v1',
          'id': 'travel',
          'environment': 'local',
          'platform': 'android',
          'launchTargets': {'app': 'org.example.travel'},
        };
        expect(
          await desktop.createQaFromSource(
            '검색 QA',
            jsonEncode(template),
            appiumConfig: config,
          ),
          true,
        );
        expect(
          await blocks.useSavedSource(project, desktop.workspace.qaId!),
          true,
        );
        await blocks.validateDocument();
        expect(desktop.work.canUsePlan, true);
        target = (
          projectRoot: desktop.workspace.repository.projectPath(project)!,
          projectId: project,
          qaId: null,
          serial: 'emulator-test',
          package: 'org.example.travel',
        );
      });
      await tester.tap(find.text('미디어 열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('다음 기능 실행 녹화'));
      await until(() => find.text('다음 실행을 녹화할까요?').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.text('다음 실행 녹화'));
      await tester.pumpAndSettle();
      expect(desktop.journeys!.armed?.qaId, desktop.workspace.qaId);
      await tester.tap(find.text('닫기'));
      await tester.pumpAndSettle();
      await tester.runAsync(blocks.executeDocument);
      expect(engine.runs, 1);
      expect(recorder.starts.single.serial, 'emulator-test');
      expect(recorder.sessions.single.closes, [
        (result: 'passed', run: 'fixture-run', photo: false),
      ]);
      expect(desktop.journeys!.armed, isNull);
      await tester.runAsync(blocks.executeDocument);
      expect(recorder.starts, hasLength(1));
      await tester.tap(find.text('수동 점검'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('수동 녹화 시작'));
      await tester.pumpAndSettle();
      expect(find.text('녹화 중'), findsOneWidget);
      await tester.tap(find.text('녹화하면서 검사'));
      await tester.pumpAndSettle();
      expect(desktop.journeys!.capturing, isTrue);
      await tester.tap(find.text('수동 점검'));
      await tester.pumpAndSettle();
      expect(find.text('녹화 종료'), findsOneWidget);
      await tester.tap(find.text('버그 사진과 종료'));
      await tester.pumpAndSettle();
      expect(recorder.sessions.last.closes, [
        (result: 'failed', run: null, photo: true),
      ]);
      expect(desktop.workspace.qa!.lastRun!.outcome, 'passed');
      await tester.tap(find.text('닫기'));
      await tester.pumpAndSettle();
    },
  );
}

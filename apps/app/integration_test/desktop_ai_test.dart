import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Windows project QA real Codex proposal explicit apply and actual Engine results',
    (tester) async {
      const root = String.fromEnvironment('QA_REPO');
      if (root.isEmpty) throw StateError('QA_REPO is required');
      final output = await Directory('$root/artifacts/windows-desktop-ai')
          .create(recursive: true);
      final session = await output.createTemp('run-');
      final workspaceRoot = await Directory.systemTemp.createTemp('qa-chat-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<input data-testid="username"><button data-testid="submit" onclick="document.querySelector(\'[data-testid=greeting]\').textContent=\'Welcome \'+document.querySelector(\'input\').value">Go</button><h1 data-testid="greeting"></h1>',
        );
        await request.response.close();
      });
      final origin = 'http://127.0.0.1:${server.port}';
      final receipt = jsonDecode(
        await File('$root/apps/app/assets/desktop-installation.json')
            .readAsString(),
      );
      final manifest = jsonDecode(
        await File('$root/apps/app/assets/desktop-engine-runtime.json')
            .readAsString(),
      ) as Map<String, dynamic>;
      final contract = jsonDecode(
        await File('$root/apps/app/assets/desktop-engine-contract.json')
            .readAsString(),
      );
      final blueprint = contract['example'] as Map<String, dynamic>;
      blueprint['target']['allowedOrigins'] = [origin];
      for (final key in (blueprint['target']['launchTargets'] as Map).keys) {
        blueprint['target']['launchTargets'][key] = origin;
      }
      final service = LocalEngineCliService(loadManifest: () async => manifest);
      final settings = EngineSettings(
        nodePath: receipt['nodePath'],
        cliPath: receipt['cliPath'],
        reportRoot: '${session.path}/reports',
      );
      final xml = await service.exportXml(settings, jsonEncode(blueprint));
      late DesktopWorkspaceViewModel vm;
      late XmlBlockWorkbenchViewModel blocks;
      late String projectId, qaId;

      final evidence = <String, dynamic>{
        'engineVersion': manifest['engineVersion'],
        'archiveSha256': manifest['sha256'],
        'target': 'synthetic-loopback-web',
        'uiPath': 'editor message -> proposal review -> explicit apply -> validate -> run -> verified PNG',
      };
      final boundaryKey = GlobalKey();
      Future<void> pumpUntil(bool Function() ready, {int seconds = 180}) async {
        final limit = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(limit)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          ready(),
          isTrue,
          reason:
              'UI deadline: AI ${vm.ai.status} ${vm.ai.error}; QA ${vm.work.run.status} ${vm.work.run.error}; storage ${vm.workspace.error}',
        );
        await tester.pump(const Duration(milliseconds: 200));
      }

      Future<void> capture(String name) async {
        await tester.pump(const Duration(milliseconds: 300));
        final boundary =
            boundaryKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('${session.path}/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      }

      Future<void> tap(Finder finder) async {
        await pumpUntil(() => finder.evaluate().isNotEmpty, seconds: 25);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
      }

      Future<void> editor() async {
        if (find
            .byKey(const Key('workspace-validate'))
            .hitTestable()
            .evaluate()
            .isEmpty) {
          await tap(find.byKey(const Key('toggle-qa-agent')));
        }
      }

      Future<void> validate() async {
        await tap(find.byKey(const Key('workspace-validate')));
        await pumpUntil(() => vm.work.canUsePlan && !vm.busy && !blocks.busy);
      }

      Future<void> finish(String? previous, String outcome) async {
        await pumpUntil(
          () =>
              !vm.busy &&
              !blocks.busy &&
              vm.workspace.qa?.lastRun?.runId != null &&
              vm.workspace.qa?.lastRun?.runId != previous,
        );
        expect(
          vm.work.run.result?['outcome'],
          outcome,
          reason: vm.work.run.error,
        );
        expect(vm.workspace.qa!.lastRun!.outcome, outcome);
      }

      Future<void> closeResults() async {
        final dialog = find.byType(Dialog);
        if (dialog.evaluate().isNotEmpty) {
          await tap(
            find
                .descendant(of: dialog.last, matching: find.text('결과 닫기'))
                .first,
          );
        } else if (find.text('결과 접기').evaluate().isNotEmpty) {
          await tap(find.text('결과 접기').first);
        }
      }

      try {
        await tester.pumpWidget(
          AppProviders(
            engineService: service,
            workspaceFileService: WorkspaceFileService(
              directory: workspaceRoot,
            ),
            child: Builder(
              builder: (context) {
                vm = context.read<DesktopWorkspaceViewModel>();
                blocks = context.read<XmlBlockWorkbenchViewModel>();
                return RepaintBoundary(key: boundaryKey, child: const QaApp());
              },
            ),
          ),
        );
        await pumpUntil(() => vm.initialized);
        // Assert actual install receipt initializes fields; only reports are test-isolated.
        expect(vm.work.settings.value.nodePath, settings.nodePath);
        expect(vm.work.settings.value.cliPath, settings.cliPath);
        vm.work.settings.update(settings);
        await capture('01-projects');
        final ws = vm.workspace;
        expect(
          await ws.createProject('합성 웹 프로젝트', agentProvider: 'codex'),
          isTrue,
          reason: ws.error,
        );
        projectId = ws.project!.id;
        expect(await ws.createQa('인사 표시 검사', xml), isTrue, reason: ws.error);
        qaId = ws.qa!.id;
        vm.select(projectId, qaId);
        blocks.setEnabled(false);
        vm.work.settings.update(settings);
        ws.editInstructions('원래 실행 대상과 기대 결과를 보존합니다.');
        ws.editPrompt('로컬 데모의 인사 문구와 캡처를 확인합니다.');
        expect(await vm.save(), isTrue);
        await tester.pumpAndSettle();
        final message = find.byKey(const Key('ai-request'));
        if (message.evaluate().isEmpty) {
          await tap(find.byKey(const Key('toggle-qa-agent')));
        }
        await pumpUntil(
          () =>
              message.evaluate().isNotEmpty &&
              !vm.ai.loadingConversation &&
              vm.ai.conversation?.qaId == qaId,
        );
        await tester.enterText(
          message,
          '기존 모든 노드와 target, selectors, variables를 그대로 보존하세요. end로 들어가는 유일 edge에 action screenshot 노드 id=ai_evidence를 하나 삽입하세요. params는 {"required":true}입니다. 나머지 변경 없이 전체 XML을 반환하세요.',
        );
        await capture('02-request');
        await tap(find.byKey(const Key('ai-generate')));
        await pumpUntil(
          () => vm.ai.turns.isNotEmpty && !vm.ai.busy && !vm.ai.sendingMessage,
        );
        expect(
          vm.work.source,
          xml,
          reason: 'A proposal must leave the editor unchanged.',
        );
        expect(vm.ai.status, 'review', reason: vm.ai.error);
        expect(
          vm.work.run.events,
          isEmpty,
          reason: 'AI creation must not execute QA',
        );
        final review = vm.ai.reviewTurn;
        expect(review?.status, 'proposal', reason: vm.ai.conversationError);
        evidence['changes'] = vm.ai.proposal!.changes;
        await tap(find.byKey(ValueKey('review-${review!.id}')));
        await pumpUntil(() => find.text('QA 변경 검토').evaluate().isNotEmpty);
        expect(vm.work.source, xml);
        await capture('03-proposal');
        await tap(find.byKey(const Key('qa-agent-apply')));
        await pumpUntil(
          () => vm.ai.turns.any(
            (turn) => turn.id == review.id && turn.status == 'applied',
          ),
        );
        expect(vm.work.source, contains('ai_evidence'));
        expect(vm.work.run.events, isEmpty);
        await editor();
        await tap(find.text('저장').first);
        await pumpUntil(() => !vm.workspace.busy && !vm.dirty);
        await validate();
        await tap(find.byKey(const Key('workspace-run')));
        await finish(null, 'passed');
        expect(vm.work.run.images, isNotEmpty);
        evidence['passRun'] = vm.workspace.qa!.lastRun!.runId;
        await tap(find.byKey(const Key('workspace-png')));
        await tester.pumpAndSettle();
        final images = vm.work.run.images;
        expect(
          find.byKey(ValueKey('evidence-preview-${images.first.path}')),
          findsOneWidget,
        );
        await capture('04-passed-png');
        if (images.length > 1) {
          await tap(find.byTooltip('다음 화면'));
          expect(
            find.byKey(ValueKey('evidence-preview-${images[1].path}')),
            findsOneWidget,
          );
        }
        await tap(find.widgetWithText(TextButton, '닫기'));
        await tester.pumpAndSettle();
        await closeResults();
        await tap(find.text('Flow').first);
        await tester.pumpAndSettle();
        final startBlock = find.byKey(const Key('blueprint-node-start'));
        await tester.ensureVisible(startBlock);
        await tester.tap(startBlock);
        await tester.pumpAndSettle();
        expect(vm.selectedNode, 'start');
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('blueprint-outcome-start')),
              )
              .data,
          'passed',
        );
        await capture('06-flow-passed');
        evidence['flowSelectionAndPassedBadge'] = true;
        await tap(find.text('XML 원문').first);
        await tester.pumpAndSettle();
        final failed = jsonDecode(
          jsonEncode(vm.work.run.plan!['blueprint']),
        ) as Map<String, dynamic>;
        final node = (failed['flow']['nodes'] as List).firstWhere(
          (n) => n['action'] == 'assertText',
        );
        node['params']['expected'] = 'INTENTIONAL_MISMATCH';
        node['timeoutMs'] = 800;
        await tester.enterText(
          find.byKey(const Key('workspace-source')),
          jsonEncode(failed),
        );
        await validate();
        final passedRun = vm.workspace.qa!.lastRun!.runId;
        await tap(find.byKey(const Key('workspace-run')));
        await finish(passedRun, 'failed');
        evidence['failedRun'] = vm.workspace.qa!.lastRun!.runId;
        await capture('05-failed');
        await closeResults();
        node['timeoutMs'] = 30000;
        await tester.enterText(
          find.byKey(const Key('workspace-source')),
          jsonEncode(failed),
        );
        await validate();
        final failedRun = vm.workspace.qa!.lastRun!.runId;
        await tap(find.byKey(const Key('workspace-run')));
        await pumpUntil(
          () =>
              vm.work.run.running &&
              vm.work.run.events.any(
                (e) => e['type'] == 'step.started' && e['nodeId'] == node['id'],
              ),
        );
        if (find.byType(Dialog).evaluate().isNotEmpty) await closeResults();
        await tap(find.text('취소').first);
        await finish(failedRun, 'cancelled');
        evidence['cancelledRun'] = vm.workspace.qa!.lastRun!.runId;
        final saved = await WorkspaceFileService(directory: workspaceRoot)
            .read();
        expect(
          saved.projects.single.documents.single.lastRun?.outcome,
          'cancelled',
        );
        expect(saved.projects.single.instructions, isNotEmpty);
        evidence['persistedLastRun'] =
            saved.projects.single.documents.single.lastRun?.runId;
        final savedSource = saved.projects.single.documents.single.source;
        final previousScope = vm;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          AppProviders(
            engineService: service,
            workspaceFileService: WorkspaceFileService(
              directory: workspaceRoot,
            ),
            child: Builder(
              builder: (context) {
                vm = context.read<DesktopWorkspaceViewModel>();
                blocks = context.read<XmlBlockWorkbenchViewModel>();
                return RepaintBoundary(key: boundaryKey, child: const QaApp());
              },
            ),
          ),
        );
        await pumpUntil(() => vm.initialized);
        expect(identical(vm, previousScope), isFalse);
        await tap(find.byKey(Key('home-project-$projectId')));
        await tap(
          find.descendant(
            of: find.byKey(Key('home-qa-$qaId')),
            matching: find.widgetWithText(TextButton, '열기'),
          ),
        );
        await pumpUntil(
          () => vm.workspace.qa?.id == qaId && vm.work.source == savedSource,
        );
        expect(vm.work.source, savedSource);
        expect(vm.workspace.instructions, saved.projects.single.instructions);
        expect(
          vm.workspace.prompt,
          saved.projects.single.documents.single.prompt,
        );
        expect(vm.workspace.qa!.lastRun!.outcome, 'cancelled');
        expect(vm.ai.request, isEmpty);
        if (message.evaluate().isEmpty) {
          await tap(find.byKey(const Key('toggle-qa-agent')));
        }
        await pumpUntil(
          () =>
              !vm.ai.loadingConversation &&
              vm.ai.turns.any(
                (turn) => turn.id == review.id && turn.status == 'applied',
              ),
        );
        await capture('07-restored');
        evidence['newProviderScopeRestore'] = true;
        evidence['status'] = 'passed';
        expect(tester.takeException(), isNull);
      } finally {
        await File(
          '${session.path}/verification.json',
        ).writeAsString(const JsonEncoder.withIndent('  ').convert(evidence));
        await File('${output.path}/latest.json').writeAsString(
          jsonEncode({
            'session': session.uri.pathSegments
                .where((part) => part.isNotEmpty)
                .last,
            'status': evidence['status'] ?? 'failed',
          }),
        );
        await tester.pumpWidget(const SizedBox());
        service.dispose();
        await server.close(force: true);
        await workspaceRoot.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}

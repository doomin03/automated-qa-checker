import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/project_home_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/receive_qa_dialog.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/repositories/qa_receipt_repository.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/services/qa_receipt_file_service.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/view_models/shared_view_model.dart';
import 'package:automated_qa_desktop/features/xml_blocks/repositories/xml_block_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'project_home_test.dart' show PendingReceipt, receiptContext;
import 'qa_receipt_test.dart' show version;

void main() {
  testWidgets(
    'receiving previews the exact new file, keeps local edits and rejects changed release identity',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-receive-review-');
      addTearDown(() => dir.deleteSync(recursive: true));
      late DesktopWorkspaceViewModel desktop;
      final child = ValueNotifier<Widget>(const SizedBox());
      addTearDown(child.dispose);
      await tester.pumpWidget(
        AppProviders(
          engineService: WorkspaceEngine(),
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: WorkspaceFileService(directory: dir),
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              return MaterialApp(
                home: Scaffold(
                  body: ValueListenableBuilder<Widget>(
                    valueListenable: child,
                    builder: (_, value, _) => value,
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        if (!desktop.workspace.ready) await desktop.workspace.initialize();
        await desktop.createProject('팀 저장소');
      });
      final id = desktop.workspace.projectId!;
      final repo = PendingReceipt()
        ..origin = 'http://localhost'
        ..project = 'remote';
      final shared = SharedViewModel(repo, desktop.work.run)
        ..connected = true
        ..projectContext = receiptContext()
        ..preview = version('<published/>', 'r1');
      final home = ProjectHomeViewModel(
        desktop,
        shared,
        desktop.work.auth,
        QaReceiptRepository(QaReceiptFileService(dir.path)),
        XmlBlockRepository(),
      )..serverProject = 'remote';
      addTearDown(() {
        home.dispose();
        shared.dispose();
        repo.dispose();
      });
      await tester.runAsync(() async {
        expect(await home.receive(id, '회귀'), isTrue);
        desktop.work.editor.edit('<locally-edited/>');
        expect(await home.receive(id, '회귀'), isFalse);
        expect(desktop.work.source, '<locally-edited/>');
        expect(await desktop.save(), isTrue);
      });
      final first = desktop.workspace.qa!;
      final firstPath = desktop.workspace.repository.sourcePath(id, first)!;
      final initial = home.receiptSource!;
      final second = version('<updated/>', 'r2')..['version'] = '2.0.0';
      shared.preview = second;
      final revised = home.receiptSource!;
      final localId = desktop.workspace.newReceiptId();
      expect(
        await home.receive(id, '회귀', reviewed: initial, localId: localId),
        isFalse,
      );
      child.value = ReceiveQaDialog(
        home: home,
        source: revised,
        localId: localId,
        title: '회귀',
        xml: '<updated/>',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('다른 버전 · 회귀 · 1.0.0 · 로컬 수정됨'),
        findsOneWidget,
      );
      expect(find.textContaining('같은 이름의 QA가 있습니다'), findsOneWidget);
      final savedPath = tester
          .widget<SelectableText>(find.byKey(const Key('home-receive-path')))
          .data!;
      expect(savedPath, contains(localId));
      expect(File(savedPath).existsSync(), isFalse);
      await tester.runAsync(() async {
        expect(
          await home.receive(id, '회귀', reviewed: revised, localId: localId),
          isTrue,
        );
      });
      expect(first.id, isNot(desktop.workspace.qaId));
      expect(File(firstPath).readAsStringSync(), '<locally-edited/>');
      expect(File(savedPath).readAsStringSync(), '<updated/>');
      expect(home.message, contains(savedPath));
      expect(home.packageCopies(revised, id).length, 2);
      final documents = desktop.workspace.project!.documents.length;
      shared.preview = version('<diverged/>', 'r2')..['version'] = '2.0.0';
      expect(home.receiptConflict(home.receiptSource!), isTrue);
      expect(await home.receive(id, '충돌'), isFalse);
      expect(desktop.workspace.project!.documents.length, documents);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

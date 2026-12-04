import 'dart:async';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/project_home_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/terminal_workbench_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/project_home.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/models/qa_receipt.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/repositories/qa_receipt_repository.dart';
import 'package:automated_qa_desktop/features/shared_scenarios/services/qa_receipt_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine;
import 'qa_receipt_test.dart' show version;
import 'terminal_workspace_test.dart' show FakeDefaults, FileCatalog;

class _CountingReceipts extends QaReceiptRepository {
  _CountingReceipts(super.files);
  int reads = 0;
  @override
  Future<QaReceipt?> read(String project, String qa) {
    reads++;
    return super.read(project, qa);
  }
}

void main() {
  testWidgets(
    'large project searches existing receipts and preserves a newer edit during save',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-large-project-');
      addTearDown(() => dir.deleteSync(recursive: true));
      Completer<void>? entered, release;
      final storage = WorkspaceFileService(
        directory: dir,
        beforeCommit: () async {
          entered?.complete();
          await release?.future;
        },
      );
      final receipts = _CountingReceipts(QaReceiptFileService(dir.path));
      final screen = ValueNotifier<Widget>(const SizedBox());
      addTearDown(screen.dispose);
      late DesktopWorkspaceViewModel desktop;
      late ProjectHomeViewModel home;
      await tester.pumpWidget(
        AppProviders(
          engineService: WorkspaceEngine(),
          blueprintCatalog: FileCatalog(),
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: storage,
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              context.read<TerminalWorkbenchViewModel>();
              final existing = context.read<ProjectHomeViewModel>();
              home = ProjectHomeViewModel(
                desktop,
                existing.shared,
                existing.auth,
                receipts,
                existing.blocks,
              );
              return MaterialApp(
                home: Scaffold(
                  body: ValueListenableBuilder<Widget>(
                    valueListenable: screen,
                    builder: (_, child, _) => child,
                  ),
                ),
              );
            },
          ),
        ),
      );
      addTearDown(home.dispose);
      final done = await tester.runAsync(() async {
        const size = 2000;
        final projectId = 'f' * 32;
        String id(int index) => index.toRadixString(16).padLeft(32, '0');
        final qaId = id(size - 1);
        await storage.write(
          Workspace(
            projects: [
              QaProject(
                id: projectId,
                name: 'Load test',
                documents: [
                  for (int i = 0; i < size; i++)
                    QaDocument(id: id(i), name: 'QA $i', source: '<qa/>'),
                ],
              ),
            ],
          ),
        );
        await receipts.write(
          QaReceipt(
            projectId: projectId,
            qaId: qaId,
            origin: 'http://localhost',
            serverProjectId: 'remote',
            version: version('<qa/>', 'v1'),
            receivedAt: '2026-12-03T00:00:00Z',
          ),
        );
        await desktop.initialize();
        final scan = Stopwatch()..start();
        await home.refreshReceipts();
        scan.stop();
        expect(home.receipt(projectId, qaId)?.versionId, 'v1');
        final reads = receipts.reads;
        desktop.select(projectId, qaId);
        expect(desktop.workspace.qaId, qaId);
        final editing = Stopwatch()..start();
        for (int i = 0; i < 200; i++) {
          desktop.work.editor.edit('Edit $i');
        }
        editing.stop();
        stdout.writeln(
          'projectQAs=$size, receiptReads=$reads, scanMs=${scan.elapsedMilliseconds}, 200EditorEditsMs=${editing.elapsedMilliseconds}',
        );
        desktop.work.editor.edit('<save/>');
        entered = Completer<void>();
        release = Completer<void>();
        final saving = desktop.save();
        await entered!.future;
        desktop.acceptExternalDocument('<newer/>', {
          'blueprint': desktop.contract!['example'],
        });
        release!.complete();
        final acknowledged = await saving;
        expect(desktop.work.source, '<newer/>');
        expect(desktop.workspace.qa!.source, '<save/>');
        expect(desktop.dirty, isTrue);
        expect(
          acknowledged,
          isFalse,
          reason: 'Save and navigate must keep the newer draft open.',
        );
        // Only existing receipts are opened; local documents have no sidecars.
        expect(reads, lessThanOrEqualTo(3));
        entered = null;
        release = null;
        expect(await desktop.save(), isTrue);
        expect(desktop.workspace.qa!.source, '<newer/>');
        expect(
          receipts.reads,
          reads,
          reason: 'Saving an existing QA must not rescan its immutable origin.',
        );
        desktop.select(projectId, null);
        return true;
      });
      expect(done, isTrue);
      String? openedQa;
      screen.value = ProjectHome(
        onStoryboard: () {},
        onCreate: (_) async {},
        onOpen: (_, qa) async {
          openedQa = qa;
        },
        onReceived: () {},
      );
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(
        find
            .ancestor(
              of: find.byKey(Key('home-qa-${'0' * 32}')),
              matching: find.byType(ListView),
            )
            .first,
      );
      expect(list.childrenDelegate, isA<SliverChildBuilderDelegate>());
      await tester.enterText(find.byType(TextField), 'QA 1999');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'QA 1999'), findsOneWidget);
      expect(find.text('QA 0'), findsNothing);
      final lastQa = 1999.toRadixString(16).padLeft(32, '0');
      await tester.tap(find.byKey(Key('home-qa-detail-$lastQa')));
      await tester.pumpAndSettle();
      expect(
        tester
            .element(find.byType(ProjectHome))
            .read<ProjectHomeViewModel>()
            .selectedLocalQa,
        lastQa,
      );
      expect(openedQa, isNull);
      await tester.tap(find.byKey(Key('home-qa-$lastQa')));
      expect(openedQa, lastQa);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

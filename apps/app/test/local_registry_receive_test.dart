import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/project_home_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;

// Enable real loopback HTTP only inside the explicitly selected fixture test.
class _FixtureHttp extends HttpOverrides {}

void main() {
  const identityFile = String.fromEnvironment('QA_REGISTRY_FIXTURE_IDENTITIES');
  testWidgets(
    'the W2 home receives an alpha.10 version from the local W3 registry',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('qa-live-receive-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final files = WorkspaceFileService(
        directory: Directory('${directory.path}/internal'),
      );
      late ProjectHomeViewModel home;
      await tester.pumpWidget(
        AppProviders(
          workspaceFileService: files,
          engineService: WorkspaceEngine(),
          desktopDefaultsService: FakeDefaults(),
          child: Builder(
            builder: (context) {
              home = context.read<ProjectHomeViewModel>();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(() async {
          final identities =
              jsonDecode(await File(identityFile).readAsString()) as Map;
          final token =
              (identities['users'] as List).singleWhere(
                    (user) => user['id'] == 'tester',
                  )['token']
                  as String;
          final workspace = home.desktop.workspace;
          if (!workspace.ready) await workspace.initialize();
          final app = await Directory('${directory.path}/app').create();
          await home.desktop.createProject('수신 인수', parent: app.path);
          final projectId = workspace.projectId!;
          await home.discover('http://127.0.0.1:4319', token: token);
          expect(home.error, isNull);
          await home.connectProject('demo');
          expect(home.shared.connected, isTrue, reason: home.shared.message);
          expect(
            home.shared.projectContext?.engine.engineVersion,
            '0.1.0-alpha.10',
          );
          final published = home.shared.versions.singleWhere(
            (item) =>
                item['packageId'] == 'manual-receive-example' &&
                item['version'] == '1.0.0',
          );
          await home.shared.select(published['id'] as String);
          final source = home.receiptSource!;
          final qaId = workspace.newReceiptId();
          expect(
            await home.receive(
              projectId,
              '수신 인수',
              reviewed: source,
              localId: qaId,
            ),
            isTrue,
            reason: home.error,
          );
          final path = workspace.repository.sourcePath(
            projectId,
            workspace.qa!,
          )!;
          final bytes = await File(path).readAsBytes();
          expect(sha256.convert(bytes).toString(), source.hash);
          expect(File(path).uri.pathSegments.last, 'scenario.xml');
          expect(home.receipt(projectId, qaId)?.versionId, published['id']);
          final pins = await home.shared.repository.client.pins('demo');
          expect(
            pins.items.any((pin) => pin.versionId == published['id']),
            isTrue,
          );
        }, _FixtureHttp()),
      );
      await tester.pumpWidget(const SizedBox());
    },
    skip: identityFile.isEmpty,
  );
}

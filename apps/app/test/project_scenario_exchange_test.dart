import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:automated_qa_desktop/features/scenario_editor/repositories/blueprint_catalog.dart';
import 'package:automated_qa_desktop/features/scenario_editor/services/scenario_file_picker.dart';
import 'package:automated_qa_desktop/features/scenario_editor/services/scenario_file_service.dart';
import 'package:automated_qa_desktop/features/xml_blocks/repositories/xml_block_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show FakeDefaults, WorkspaceEngine;

class _Contracts extends BlueprintCatalog {
  Future<Map<String, dynamic>> _asset(String name) async =>
      jsonDecode(await File('assets/$name.json').readAsString());
  @override
  Future<Map<String, dynamic>> load() => _asset('desktop-engine-contract');
  @override
  Future<Map<String, dynamic>> runtime() => _asset('desktop-engine-runtime');
  @override
  Future<Map<String, dynamic>> authoring() =>
      _asset('desktop-authoring-contract');
}

class _Picker implements ScenarioFilePicker {
  String? input, output, suggested;
  @override
  Future<String?> choose({bool allowJson = false}) async => input;
  @override
  Future<String?> saveXml(String suggestedName) async {
    suggested = suggestedName;
    return output;
  }
}

void main() {
  final receiptFile = File('assets/desktop-installation.json');
  final receipt = receiptFile.existsSync()
      ? jsonDecode(receiptFile.readAsStringSync()) as Map
      : {};
  final installed = [
    'nodePath',
    'cliPath',
  ].every((key) => receipt[key] is String && File(receipt[key]).existsSync());
  for (final real in [false, true]) {
    testWidgets(
      'project scenario exchange (${real ? 'pinned engine' : 'fixture'})',
      (tester) async {
        final root = Directory.systemTemp.createTempSync(
          'qa-scenario-exchange-',
        );
        final example =
            jsonDecode(
                  File('assets/desktop-engine-contract.json')
                      .readAsStringSync(),
                )['example']
                as Map<String, dynamic>;
        final contracts = _Contracts();
        final engine = real
            ? LocalEngineCliService(loadManifest: contracts.runtime)
            : (WorkspaceEngine()..blueprint = example);
        final picker = _Picker();
        late DesktopWorkspaceViewModel desktop;
        late XmlBlockWorkbenchViewModel blocks;
        addTearDown(() {
          engine.dispose();
          root.deleteSync(recursive: true);
        });
        await tester.pumpWidget(
          AppProviders(
            blueprintCatalog: contracts,
            engineService: engine,
            filePicker: picker,
            desktopDefaultsService: FakeDefaults(),
            workspaceFileService: WorkspaceFileService(directory: root),
            child: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                if (real) blocks = context.read<XmlBlockWorkbenchViewModel>();
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        if (!real) {
          blocks = XmlBlockWorkbenchViewModel(
            desktop,
            WorkspaceEngine()..blueprint = example,
            LocalScenarioFileService(),
            XmlBlockRepository(),
            picker,
          );
        }
        expect(
          await tester.runAsync(() async {
            await desktop.initialize();
            final settings = EngineSettings(
              nodePath: receipt['nodePath'] ?? 'node',
              cliPath: receipt['cliPath'] ?? 'cli',
              reportRoot: '${root.path}/reports',
            );
            desktop.work.settings.update(settings);
            await desktop.createProject('File exchange', parent: root.path);
            final project = desktop.workspace.projectId!;
            final source =
                '${await engine.exportXml(settings, jsonEncode(example))}\n<!-- keep comment -->\n';
            final input = File('${root.path}/login.xml')
              ..writeAsStringSync(source);
            final output = File('${root.path}/export.xml');
            expect(await blocks.chooseFile(allowJson: true), isNull);
            picker.input = input.path;
            expect(await blocks.chooseFile(allowJson: true), input.path);
            expect(
              await blocks.importProjectDocument(input.path),
              isTrue,
              reason: blocks.error,
            );
            final original = desktop.workspace.qa!;
            expect(original.name, 'login');
            expect(desktop.work.flow.nodes, isNotEmpty);
            expect(desktop.work.source, source);
            expect(
              File(desktop.workspace.repository.sourcePath(project, original)!)
                  .readAsStringSync(),
              source,
            );
            expect(await blocks.chooseXmlDestination(), isNull);
            expect(picker.suggested, 'login.xml');
            picker.output = output.path;
            expect(await blocks.chooseXmlDestination(), output.path);
            expect(
              await blocks.export(output.path),
              isTrue,
              reason: blocks.error,
            );
            expect(output.readAsStringSync(), source);
            desktop.select(project, null);
            expect(
              await blocks.importProjectDocument(input.path),
              isTrue,
              reason: blocks.error,
            );
            expect(desktop.workspace.qaId, original.id);
            expect(desktop.workspace.project!.documents, hasLength(1));
            input.writeAsStringSync('<invalid />');
            expect(await blocks.importProjectDocument(input.path), isFalse);
            expect(desktop.workspace.project!.documents, hasLength(1));
            expect(desktop.workspace.qaId, original.id);
            desktop.work.editor.edit('<invalid />');
            expect(await blocks.export(output.path), isFalse);
            expect(output.readAsStringSync(), source);
            desktop.select(project, null);
            final json = File('${root.path}/login.json')
              ..writeAsStringSync(jsonEncode(example));
            expect(
              await blocks.importProjectDocument(json.path),
              isTrue,
              reason: blocks.error,
            );
            expect(desktop.workspace.qa!.name, 'login (2)');
            expect(
              await blocks.export(output.path),
              isTrue,
              reason: blocks.error,
            );
            expect(output.readAsStringSync().trimLeft(), startsWith('<'));
            final checked = await engine.prepare(
              settings,
              output.readAsStringSync(),
            );
            expect(checked.plan['blueprint']['id'], example['id']);
            expect(desktop.work.source, json.readAsStringSync());
            if (real) {
              input.writeAsStringSync(source);
              expect(
                await blocks.importFile(input.path),
                isTrue,
                reason: blocks.error,
              );
              blocks.add(blocks.assets.single.id);
              expect(blocks.current, isFalse);
              expect(
                await blocks.export(output.path),
                isTrue,
                reason: blocks.error,
              );
              expect(blocks.current, isTrue);
              expect(output.readAsStringSync(), blocks.compiledXml);
              expect(blocks.sourceMap, isNotEmpty);
            }
            return true;
          }),
          isTrue,
        );
        if (!real) blocks.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      },
      skip: real && !installed,
    );
  }
}

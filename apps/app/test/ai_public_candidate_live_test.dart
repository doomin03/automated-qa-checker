import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/repositories/ai_repository.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:automated_qa_desktop/features/ai_authoring/view_models/ai_authoring_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/desktop_defaults_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_settings.dart';
import 'package:automated_qa_desktop/features/run_review/repositories/engine_repository.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:automated_qa_desktop/features/scenario_editor/repositories/blueprint_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'installed authoring provider returns an engine-validated proposal for the bundled public example',
    () async {
      final temp = await Directory.systemTemp.createTemp('aqa-ai-public-');
      addTearDown(() => temp.delete(recursive: true));
      final defaults = await DesktopDefaultsService().load();
      final engine = LocalEngineCliService(), ai = LocalAiCliService();
      final vm = AiAuthoringViewModel(
        AiRepository(ai),
        EngineRepository(engine),
      );
      addTearDown(engine.dispose);
      addTearDown(ai.dispose);
      addTearDown(vm.dispose);
      vm.configure(
        AiSettings(
          provider: defaults['aiProvider']!,
          executable: defaults['aiExecutable'] ?? '',
        ),
      );
      await vm.diagnose();
      expect(vm.error, isNull, reason: vm.error);
      final contract = await BlueprintCatalog().load();
      final source = jsonEncode(contract['example']);
      vm.editRequest(
        'Change only the Blueprint name to Public QA readiness and preserve the rest of the full XML.',
      );
      const stamp = AiStamp('public-example', 'public-qa', 1, 0, 0, 0, 0);
      await vm.generate(
        stamp: stamp,
        isCurrent: (s) => s == stamp,
        engineSettings: EngineSettings(
          nodePath: defaults['nodePath'] ?? '',
          cliPath: defaults['cliPath'] ?? '',
          reportRoot: temp.path,
        ),
        sessions: Directory('${temp.path}/sessions'),
        source: source,
        instructions: 'Use this bundled public example only.',
        qaPrompt: '',
        selectedNode: null,
        contract: contract,
      );
      expect(vm.status, 'review', reason: vm.error);
      expect(
        vm.proposal!.candidate.plan['blueprint']['name'],
        'Public QA readiness',
      );
      expect(
        vm.proposal!.original.plan['blueprint']['name'],
        isNot('Public QA readiness'),
      );
      expect(vm.proposal!.changes, ['name 변경']);
    },
    skip: !const bool.fromEnvironment('QA_PUBLIC_AI_SMOKE'),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

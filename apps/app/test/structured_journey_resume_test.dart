import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/storyboard_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart'
    show FakeAuthor, FakeDefaults, WorkspaceEngine;

const supportRef = 'plan.md';
const originalOrder = ['TC-B', 'TC-A'];

ProjectStorySources _inputs({required bool changed}) {
  final cases = <String, SourceTestCase>{};
  final docs = <String, StorySource>{};
  final checks = <String, List<String>>{};
  for (final id in originalOrder) {
    final ref = 'week.xlsx#journey/$id';
    final actions = [
      'Open $id',
      changed && id == 'TC-B' ? 'Update $id' : 'Confirm $id',
    ];
    final expected = ['Show $id', 'Save $id'];
    final cells = [id, 'Ready', ...actions, ...expected].join('\n');
    docs[ref] = StorySource('document', ref, cells);
    cases[ref] = SourceTestCase(
      id,
      ref,
      cells,
      'Ready',
      actions,
      expected.last,
    );
    checks[ref] = expected;
  }
  docs[supportRef] = StorySource(
    'document',
    supportRef,
    'The Fixture Screen is visible.',
  );
  return ProjectStorySources(
    'fixture',
    docs,
    [],
    tcReferences: cases.keys.toList(),
    structuredCases: cases,
    structuredStepExpectations: checks,
  );
}

class _Author extends FakeAuthor implements StructuredAiCliService {
  _Author({this.interrupt = false});
  final bool interrupt;
  final calls = <String>[];
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    if (settings.sessionReadinessProbe) return {'ready': true};
    expect(settings.sessionId, isNull);
    final body = jsonDecode(prompt) as Map;
    if (body.containsKey('inventory')) {
      calls.add('selection');
      return {
        'references': [supportRef],
      };
    }
    final ref = body['original']['reference'] as String;
    final id = ref.split('/').last;
    calls.add(id);
    expect((body['support'] as List).map((s) => s['reference']), [supportRef]);
    expect(prompt, isNot(contains(id == 'TC-A' ? 'TC-B' : 'TC-A')));
    if (interrupt && id == 'TC-A') {
      throw const AiFailure('Fixture generation deadline elapsed.');
    }
    return {
      'steps': [
        for (var i = 1; i <= 2; i++)
          {
            'number': i,
            'screen': 'Fixture Screen',
            'reference': supportRef,
            'quote': 'Fixture Screen is visible',
            'question': null,
          },
      ],
    };
  }
}

Future<DesktopWorkspaceViewModel> _open(
  WidgetTester tester,
  WorkspaceFileService files,
  _Author author,
) async {
  late DesktopWorkspaceViewModel desktop;
  await tester.pumpWidget(
    AppProviders(
      key: UniqueKey(),
      aiService: author,
      engineService: WorkspaceEngine(),
      desktopDefaultsService: FakeDefaults(),
      workspaceFileService: files,
      child: Builder(
        builder: (context) {
          desktop = context.read<DesktopWorkspaceViewModel>();
          return const SizedBox();
        },
      ),
    ),
  );
  return desktop;
}

void main() {
  for (final changed in [false, true]) {
    testWidgets(
      changed
          ? 'editing original source cells invalidates a previous AI checkpoint'
          : 'reopened session retries the interrupted journey and reuses the completed journey and selection',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'structured-tc-resume-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final files = WorkspaceFileService(directory: directory);
        final first = _Author(interrupt: true);
        var desktop = await _open(tester, files, first);
        late String projectId, sessionId;
        const goal = 'Verify the two original journeys';
        await tester.runAsync(() async {
          final ws = desktop.workspace;
          await ws.initialize();
          expect(await ws.createProject('Two cases'), isTrue);
          projectId = ws.projectId!;
          final vm = StoryboardAuthoring(desktop);
          await vm.createSession('codex', 'fixture');
          sessionId = vm.sessionId!;
          await expectLater(
            vm.draftProject(_inputs(changed: false), goal, () => true, (_) {}),
            throwsA(isA<AiFailure>()),
          );
          expect(first.calls, ['selection', ...originalOrder]);
          final project = (await files.read()).projects.single;
          expect(project.session(sessionId)!.board, isNull);
          expect(project.documents, isEmpty);
        });
        final retry = _Author();
        desktop = await _open(
          tester,
          WorkspaceFileService(directory: directory),
          retry,
        );
        await tester.runAsync(() async {
          final ws = desktop.workspace;
          await ws.initialize();
          ws.select(projectId, null);
          final vm = StoryboardAuthoring(desktop, sessionId: sessionId);
          final inputs = _inputs(changed: changed);
          await vm.draftProject(inputs, goal, () => true, (_) {});
          expect(
            retry.calls,
            changed ? ['selection', ...originalOrder] : ['TC-A'],
          );
          final project = (await files.read()).projects.single;
          expect(project.documents, isEmpty);
          final restored = project.session(sessionId)!;
          expect(restored.filteredEvidenceContext, isTrue);
          expect(restored.conversationId, isNot(sessionId));
          final board = restored.board!;
          expect(board.statesByKey, hasLength(4));
          expect(
            board.plan!.journeys.map((j) => j.sourceCase!.id),
            originalOrder,
          );
          for (final journey in board.plan!.journeys) {
            final tc = journey.sourceCase!;
            final original = inputs.structuredCases[tc.reference]!;
            expect(tc.toJson(), original.toJson());
            final rows = journey.steps.map((key) => board.statesByKey[key]!);
            expect(rows.map((r) => r.transition), original.procedure);
            expect(
              rows.map((r) => r.options.single.expected),
              inputs.structuredStepExpectations[tc.reference],
            );
            expect(
              rows.map((r) => r.mapping!.reference),
              everyElement(supportRef),
            );
            expect(
              rows.map((r) => r.options.single.reference),
              everyElement(tc.reference),
            );
          }
        });
      },
    );
  }

  test('worksheet line citations preserve the selected text and reject out-of-range coordinates', () {
    const ref = 'cases.xlsx#sheet3.xml';
    final source = StorySource(
      'document',
      ref,
      [
        'Header'.padRight(8200),
        'TC-12\tstart',
        '\topen  ',
        '',
        'expected\tvalue',
        'next',
      ].join('\n'),
    );
    final cases = {ref: source};
    dynamic resolve(String lines) =>
        resolveCaseLineExcerpt({'reference': ref, 'excerpt': lines}, cases);
    expect(
      resolve('@lines:2-5')['excerpt'],
      'TC-12\tstart\n\topen  \n\nexpected\tvalue',
    );
    for (final range in ['@lines:0-1', '@lines:3-2', '@lines:2-7']) {
      expect(() => resolve(range), throwsFormatException);
    }
    expect(resolve('literal citation')['excerpt'], 'literal citation');
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

import 'desktop_workspace_test.dart'
    show FakeAuthor, WorkspaceEngine, FakeDefaults;

List<StorySource> sources(String role) => [
  StorySource('plan', 'docs/confirm.md', 'Empty fields disable submit'),
  StorySource(role, 'design/frame', 'Show inline error'),
];
List<Map<String, dynamic>> rows(String role) => [
  for (final pair in [
    ('Login', 'empty'),
    ('Login', 'filled'),
    ('Settings', 'open'),
  ])
    {
      'screen': pair.$1,
      'state': pair.$2,
      'transition': 'Tap submit',
      'options': [
        {'expected': 'Disabled', 'role': 'plan', 'quote': 'disable submit'},
        {'expected': 'Error', 'role': role, 'quote': 'inline error'},
      ],
    },
];

class StoryAi extends FakeAuthor implements StructuredAiCliService {
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    final role = jsonDecode(prompt)['sources'][1]['role'] as String;
    return {'states': rows(role)};
  }

  int fail = 0;
  @override
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessions,
    String prompt,
    void Function(String) progress,
  ) async {
    requests++;
    payload = jsonDecode(prompt);
    if (requests == fail) throw StateError('interrupted');
    return const AiAnswer('fixture', '<fixture/>', 'fixture');
  }
}

void main() {
  test('selected source versions, quotes, conflict choices, scopes and legacy persistence', () {
    for (final role in ['mockup', 'figma']) {
      final board = Storyboard.parse(sources(role), rows(role));
      expect(board.states.first.choice, isNull);
      expect(board.scoped(StoryScope.state, board.states.first), hasLength(1));
      expect(board.scoped(StoryScope.screen, board.states.first), hasLength(2));
      expect(
        board.scoped(StoryScope.project, board.states.first),
        hasLength(3),
      );
      final decided = board.review(board.states.first.key, 1);
      final copy = Storyboard.read(jsonDecode(jsonEncode(decided.toJson())));
      expect(copy.states.first.options[copy.states.first.choice!].role, role);
      expect(
        copy.review(copy.states.first.key, null).states.first.choice,
        isNull,
      );
      final invalid = rows(role);
      invalid.first['options'][0]['quote'] = 'Missing';
      expect(
        () => Storyboard.parse(sources(role), invalid),
        throwsFormatException,
      );
    }
    expect(
      () => StorySource('figma', 'url', 'https://figma.com/design/example'),
      throwsFormatException,
    );
    final legacy = QaProject(id: 'p', name: 'old').toJson();
    expect(QaProject.fromJson(legacy).toJson(), legacy);
  });
  testWidgets(
    'generation uses selected evidence, saves atomically, rejects stale work, and survives reopening',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-storyboard-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = WorkspaceFileService(directory: dir),
          ai = StoryAi(),
          engine = WorkspaceEngine();
      engine.blueprint = {
        'target': {
          'platform': 'web',
          'launchTargets': {'open': 'https://qa.test'},
        },
        'flow': {
          'nodes': [
            {
              'type': 'action',
              'action': 'launch',
              'params': {'target': 'open'},
            },
            {'type': 'assertion', 'action': 'assertVisible'},
          ],
        },
      };
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: engine,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: file,
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        final ws = desktop.workspace;
        await ws.initialize();
        expect(await ws.createProject('Project'), isTrue);
        desktop.contract = {'schema': {}, 'example': {}};
        final vm = StoryboardAuthoring(desktop);
        await vm.draft(sources('figma'), () => true);
        await vm.review(vm.board!.states[0], 1, () => true);
        await vm.review(vm.board!.states[1], 0, () => true);
        final reviewed = vm.board!.states.first;
        for (final invalid in ['qa.test', 'https://', 'ftp://qa.test']) {
          final reason = vm.exclusion(reviewed, 'web', 'functional', invalid);
          expect(reason, contains('http 또는 https'));
          await expectLater(
            vm.generate(
              StoryScope.state,
              reviewed,
              'web',
              'functional',
              invalid,
              () => true,
            ),
            throwsA(
              isA<StateError>().having((error) => error.message, 'reason', reason),
            ),
          );
        }
        expect(ai.requests, 0);
        expect((await file.read()).projects.single.documents, isEmpty);
        for (final platform in ['android', 'ios']) {
          expect(
            vm.exclusion(reviewed, platform, 'functional', 'com.acme.app'),
            isNull,
          );
          expect(
            vm.exclusion(reviewed, platform, 'functional', ''),
            contains('앱 식별자'),
          );
        }
        expect(
          vm.exclusion(reviewed, 'web', 'functional', 'https://qa.test'),
          isNull,
        );
        Future<int> generate() => vm.generate(
          StoryScope.project,
          vm.board!.states.first,
          'web',
          'functional',
          ' https://qa.test ',
          () => true,
        );
        ai.fail = 2;
        await expectLater(generate(), throwsStateError);
        expect((await file.read()).projects.single.documents, isEmpty);
        expect(await generate(), 2);
        expect(await generate(), 0);
        final stored = (await file.read()).projects.single;
        expect(stored.storyboard!.states.first.choice, 1);
        for (final qa in stored.documents) {
          final path = file.folders.sourcePath(
            file.folders.location(stored.id)!,
            qa,
          );
          expect(await File(path).readAsString(), qa.source);
        }
        final evidence = jsonDecode(stored.documents.first.storyEvidence!);
        expect(evidence['target'], 'https://qa.test');
        expect(evidence['expected'], 'Error');
        expect(evidence['role'], 'figma');
        expect(evidence['version'], sources('figma')[1].version);
        expect(ai.payload!['acceptedEvidence']['expected'], 'Disabled');
        await expectLater(
          vm.review(vm.board!.states.first, 0, () => false),
          throwsStateError,
        );
        expect(
          (await file.read()).projects.single.storyboard!.states.first.choice,
          1,
        );
        final row = vm.board!.states.first;
        final oldId = storyDigest([
          stored.id,
          row.key,
          'web',
          'functional',
          'https://qa.test',
          row.options[row.choice!].toJson(),
        ]);
        expect(stored.documents.map((q) => q.id), contains(oldId));
        Future<int> addCheck(String request, {String kind = 'functional'}) =>
            vm.generate(
              StoryScope.state,
              row,
              'web',
              kind,
              'https://qa.test',
              () => true,
              request: request,
            );
        const firstCheck = '입력 직후\n오류 표시', secondCheck = '제출 후 오류 유지';
        expect(await addCheck(' \n  '), 0);
        expect(await addCheck(firstCheck), 1);
        expect(ai.payload!['requestedCheck'], firstCheck);
        expect(ai.payload!['acceptedEvidence']['expected'], 'Error');
        final requests = ai.requests;
        expect(await addCheck(' 입력 직후\r\n오류 표시 '), 0);
        expect(ai.requests, requests);
        expect(await addCheck(secondCheck), 1);
        await expectLater(
          addCheck(firstCheck, kind: 'design'),
          throwsStateError,
        );
        engine.blueprint['flow']['nodes'].last['action'] = 'assertLayout';
        expect(await addCheck(firstCheck, kind: 'design'), 1);
        expect(await addCheck(secondCheck, kind: 'design'), 1);
        final reopened = (await file.read()).projects.single;
        expect(reopened.documents.map((q) => q.id).toSet(), hasLength(6));
        expect(
          reopened.documents.firstWhere((q) => q.id == oldId).source,
          stored.documents.firstWhere((q) => q.id == oldId).source,
        );
        final additions = reopened.documents.skip(stored.documents.length);
        for (final doc in additions) {
          expect(doc.hasStoryboardState(row.key), isTrue);
          expect(doc.hasStoryboardState(vm.board!.states[1].key), isFalse);
        }
        expect(
          additions.map((doc) => jsonDecode(doc.storyEvidence!)['qaRequest']),
          [firstCheck, secondCheck, firstCheck, secondCheck],
        );
        expect(additions.first.name, contains('입력 직후 오류 표시'));
        final refreshed = Storyboard.parse([
          sources('figma').first,
          StorySource('figma', 'design/frame', 'Show inline error (revised)'),
        ], rows('figma')).review(row.key, 1);
        expect(
          await ws.saveStoryboard(
            stored.id,
            ws.workspace.revision,
            refreshed,
            isCurrent: () => true,
          ),
          isTrue,
        );
        final oldDoc = vm.documents.singleWhere((doc) => doc.id == oldId);
        expect(oldDoc.evidenceStatus(refreshed), QaEvidenceStatus.previous);
        expect(await addCheck(''), 1);
        expect(await addCheck(''), 0);
        final saved = (await file.read()).projects.single;
        expect(saved.documents, hasLength(7));
        expect(saved.documents.last.id, isNot(oldId));
        expect(
          saved.documents.last.evidenceStatus(refreshed),
          QaEvidenceStatus.current,
        );
        expect(
          saved.documents.singleWhere((doc) => doc.id == oldId).toJson(),
          oldDoc.toJson(),
        );
      });
    },
  );
}

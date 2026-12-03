import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi;

const original =
    'TC-101\nSigned out\nTap login\nChoose account\nWelcome visible';
const codeRef = 'lib/login.dart',
    planRef = 'plan.md',
    viewRef = 'mockup.html',
    tcRef = 'tc.csv';
const code = "Key('sign-in')";
Map<String, dynamic> sourceCase() => {
  'id': 'TC-101',
  'reference': tcRef,
  'excerpt': original,
  'precondition': 'Signed out',
  'procedure': ['Tap login', 'Choose account'],
  'expected': 'Welcome visible',
};
final tc = StorySource(
  'document',
  tcRef,
  '$original\nTC-102\nCancel authentication',
);

class TcAuthor extends StoryAi {
  bool dropOriginal = false;
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    final body = jsonDecode(prompt);
    expect(body['goal'], 'Android 로그인 흐름');
    if (body['inventory'] != null) {
      expect(body['inputTCs'].single['content'], tc.content);
      return {
        'references': [codeRef, planRef, viewRef],
      };
    }
    expect(body['inputTCReferences'], [tcRef]);
    expect(body['sources'].map((s) => s['reference']), contains(tcRef));
    return {
      'states': [
        for (final name in ['Open', 'Choose'])
          {
            'screen': name,
            'state': 'Ready',
            'transition': name,
            'nextScreen': null,
            'mapping': {
              'reference': planRef,
              'feature': 'AUTH-1',
              'quote': 'AUTH-1 login',
              'uncertain': false,
            },
            'options': [
              {'reference': viewRef, 'quote': 'Welcome', 'expected': 'Welcome'},
            ],
          },
      ],
      'journeys': [
        {
          'name': 'Login',
          'sourceCase': dropOriginal ? null : sourceCase(),
          'evidence': [
            {'reference': codeRef, 'quote': code},
          ],
          'steps': [
            for (final name in ['Open', 'Choose'])
              {'screen': name, 'state': 'Ready'},
          ],
        },
      ],
      'questions': [
        if (body['revisionRequest'] != null) body['revisionRequest'],
      ],
    };
  }
}

void main() {
  test('original TC must match imported source, in procedure order', () {
    final docs = {tcRef: tc};
    for (final override in [
      {'id': 'TC-1'},
      {
        'procedure': ['Choose account', 'Tap login'],
      },
      {'expected': 'Not present'},
      {'reference': 'other.md'},
      {'precondition': 'Signed in'},
      {
        'procedure': ['Tap login'],
      },
    ]) {
      expect(
        () => SourceTestCase.read(
          {...sourceCase(), ...override},
          docs,
          [tcRef],
          2,
        ),
        throwsFormatException,
      );
    }
    expect(
      () =>
          JourneyEvidence.read({'reference': tcRef, 'quote': 'invented'}, docs),
      throwsFormatException,
    );
  });
  testWidgets(
    'pins original TC, surfaces unlinked rows, sends the cited implementation to XML authoring',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('tc-chain-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = WorkspaceFileService(directory: dir),
          ai = TcAuthor(),
          engine = WorkspaceEngine();
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: engine,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: file,
          child: Builder(
            builder: (ctx) {
              desktop = ctx.read<DesktopWorkspaceViewModel>();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        final ws = desktop.workspace;
        await ws.initialize();
        await ws.createProject('TC');
        final bundle = ProjectStorySources(
          dir.path,
          {
            tcRef: tc,
            codeRef: StorySource('document', codeRef, code),
            planRef: StorySource('document', planRef, 'AUTH-1 login'),
            viewRef: StorySource('document', viewRef, 'Welcome!'),
          },
          [],
          tcReferences: [tcRef],
        );
        desktop.contract = {'schema': {}, 'example': {}};
        final vm = StoryboardAuthoring(desktop);
        await vm.draftProject(bundle, 'Android 로그인 흐름', () => true, (_) {});
        await vm.review(vm.board!.states.first, 0, () => true);
        const revision = '취소 시 복귀 화면 확인';
        ai.dropOriginal = true;
        await expectLater(
          vm.reviseProject(revision, () => true, (_) {}),
          throwsFormatException,
        );
        expect(
          (await file.read()).projects.single.storyboard!.plan!.questions,
          isEmpty,
        );
        ai.dropOriginal = false;
        await vm.reviseProject(revision, () => true, (_) {});
        final stored = (await file.read()).projects.single.storyboard!;
        expect(stored.plan!.questions, [revision]);
        expect(stored.states.first.choice, 0);
        final journey = stored.plan!.journeys.single;
        expect(journey.sourceCase!.procedure, ['Tap login', 'Choose account']);
        expect(stored.plan!.categories[codeRef], 'code');
        expect(stored.plan!.unlinkedTcLines(tc).values, [
          'TC-102',
          'Cancel authentication',
        ]);
        final order = ['start', 'launch', 'step1', 'step2', 'end'];
        engine.blueprint = {
          'target': {
            'platform': 'android',
            'launchTargets': {'app': 'org.fixture'},
          },
          'flow': {
            'entryNode': 'start',
            'nodes': [
              {'id': 'start', 'type': 'start'},
              {
                'id': 'launch',
                'type': 'action',
                'action': 'launch',
                'params': {'target': 'app'},
              },
              for (final id in ['step1', 'step2'])
                {'id': id, 'type': 'assertion', 'action': 'assertVisible'},
              {'id': 'end', 'type': 'end'},
            ],
            'edges': [
              for (var i = 1; i < order.length; i++)
                {'from': order[i - 1], 'to': order[i]},
            ],
          },
        };
        await vm.generateJourney(journey, 'android', 'org.fixture', () => true);
        await expectLater(
          vm.reviseProject(revision, () => true, (_) {}),
          throwsStateError,
        );
        expect(ai.payload!['journey']['sourceCase']['id'], 'TC-101');
        expect(
          (ai.payload!['sources'] as List).any(
            (s) => s['reference'] == codeRef && s['content'] == code,
          ),
          true,
        );
        expect(
          jsonDecode(
            (await file.read()).projects.single.documents.single.storyEvidence!,
          )['sourceCase']['expected'],
          'Welcome visible',
        );
      });
    },
  );
}

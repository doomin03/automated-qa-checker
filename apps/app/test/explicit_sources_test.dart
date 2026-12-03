import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi;

const sourceUrl = 'https://example.org/mockup#screen-1',
    referenceUrl = 'https://example.org/repo';

class ExplicitSourceAi extends StoryAi {
  bool selected = false;
  List<dynamic> provided = [];
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    final request = jsonDecode(prompt);
    if (request['inventory'] != null) {
      selected = true;
      expect(
        request['alreadyIncludedReferences'],
        unorderedEquals(['direct.md', sourceUrl]),
      );
      expect(request['additionalSlots'], 46);
      return {'references': []};
    }
    provided = (request['sources'] as List).map((s) => s['reference']).toList();
    expect(request['referenceLinks'], hasLength(2));
    return {
      'states': [
        {
          'screen': 'Sign in',
          'state': 'Ready',
          'transition': 'Open',
          'mapping': {
            'reference': 'direct.md',
            'feature': 'AUTH',
            'quote': 'AUTH',
            'uncertain': false,
          },
          'options': [
            {
              'expected': 'Continue visible',
              'quote': 'Continue',
              'reference': sourceUrl,
            },
          ],
        },
      ],
      'journeys': [
        {
          'name': 'Start',
          'steps': [
            {'screen': 'Sign in', 'state': 'Ready'},
          ],
        },
      ],
      'questions': [],
    };
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('qa-direct-source-'));
  tearDown(() => dir.deleteSync(recursive: true));
  File put(String name, String text) {
    final file = File('${dir.path}/$name');
    file.createSync(recursive: true);
    file.writeAsStringSync(text);
    return file;
  }

  test('direct files need no TC or folder, duplicate basenames remain distinguishable and roles survive', () async {
    final first = put('first/screen.md', 'Sign in'),
        second = put('second/screen.md', 'Confirm');
    final source = put('page.dart', 'final home = Home();');
    final result = await ProjectStorySources.collect(
      files: {first.path: 'plan', second.path: 'mockup', source.path: 'auto'},
    );
    expect(result.roots, isEmpty);
    expect(result.documents, hasLength(3));
    expect(result.documents['file:first/screen.md']!.content, 'Sign in');
    expect(result.documents['file:second/screen.md']!.content, 'Confirm');
    expect(result.categoryCounts, {'tc': 0, 'plan': 1, 'mockup': 1, 'code': 1});
    expect(result.requiredReferences, result.documents.keys.toSet());
    expect(result.tcReferences, isEmpty);
  });

  test('reference links never fetch, merge duplicate href and validate the user-provided evidence', () async {
    final only = await ProjectStorySources.collect(
      links: const [StoryLinkInput(referenceUrl)],
    );
    expect(only.documents, isEmpty);
    expect(only.links.single.hasExcerpt, isFalse);
    final evidence = await ProjectStorySources.collect(
      links: const [
        StoryLinkInput(sourceUrl, category: 'mockup'),
        StoryLinkInput(
          sourceUrl,
          category: 'mockup',
          excerpt: '  Continue\n  ',
        ),
        StoryLinkInput(referenceUrl, category: 'code'),
      ],
    );
    expect(evidence.links, hasLength(2));
    expect(evidence.requiredReferences, {sourceUrl});
    expect(evidence.documents[sourceUrl]!.content, '  Continue\n  ');
    await expectLater(
      ProjectStorySources.collect(
        links: const [StoryLinkInput('file:///secrets')],
      ),
      throwsFormatException,
    );
    await expectLater(
      ProjectStorySources.collect(
        links: const [
          StoryLinkInput(sourceUrl, excerpt: 'one'),
          StoryLinkInput(sourceUrl, excerpt: 'two'),
        ],
      ),
      throwsFormatException,
    );
    await expectLater(
      ProjectStorySources.collect(
        files: {put('bad.png', 'binary').path: 'mockup'},
      ),
      throwsFormatException,
    );
  });

  testWidgets(
    'draft pins all direct evidence despite an empty AI selection and persists reference-only links across revision',
    (tester) async {
      final ai = ExplicitSourceAi();
      final workspaceFile = WorkspaceFileService(
        directory: Directory('${dir.path}/workspace'),
      );
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: WorkspaceEngine(),
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: workspaceFile,
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        await desktop.workspace.initialize();
        await desktop.workspace.createProject('sources');
        final vm = StoryboardAuthoring(desktop);
        final tooMany = await vm.collectSources(
          links: [
            for (var i = 0; i < 49; i++)
              StoryLinkInput('https://example.org/page/$i', excerpt: 'Page $i'),
          ],
        );
        await expectLater(
          vm.draftProject(tooMany, 'Sign in', () => true, (_) {}),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'reason',
              contains('49개'),
            ),
          ),
        );
        expect(ai.selected, isFalse);
        final file = put('project/direct.md', 'AUTH');
        put('project/other.md', 'unrelated');
        final snapshot = await vm.collectSources(
          files: {file.path: 'plan'},
          roots: [file.parent.path],
          links: const [
            StoryLinkInput(sourceUrl, category: 'mockup', excerpt: 'Continue'),
            StoryLinkInput(referenceUrl, category: 'code'),
          ],
        );
        expect(snapshot.documents, hasLength(3));
        expect(snapshot.requiredReferences, {'direct.md', sourceUrl});
        await vm.draftProject(snapshot, 'Sign in', () => true, (_) {});
        expect(ai.selected, isTrue);
        expect(ai.provided, unorderedEquals(['direct.md', sourceUrl]));
        await vm.reviseProject('Confirm sign in', () => true, (_) {});
        final board = (await workspaceFile.read()).projects.single.storyboard!;
        expect(
          board.sources.map((s) => s.reference),
          unorderedEquals(['direct.md', sourceUrl]),
        );
        expect(board.plan!.referenceLinks.map((l) => (l.url, l.hasExcerpt)), [
          (sourceUrl, true),
          (referenceUrl, false),
        ]);
      });
    },
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi, sources, rows;
import 'storyboard_diagram_test.dart' show boardWith, row;

class SessionAuthor extends StoryAi {
  final calls = <({AiSettings settings, String prompt})>[];
  Completer<bool>? handshake;
  Completer<void>? entered;

  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory root,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    calls.add((settings: settings, prompt: prompt));
    if ((schema['properties'] as Map).containsKey('ready')) {
      entered?.complete();
      return {'ready': await (handshake?.future ?? Future.value(true))};
    }
    return super.generateObject(settings, root, prompt, schema);
  }

  @override
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessions,
    String prompt,
    void Function(String) progress,
  ) async {
    calls.add((settings: settings, prompt: prompt));
    return super.generate(settings, sessions, prompt, progress);
  }
}

void main() {
  testWidgets(
    'prepares the selected agent before intake and isolates guidance, documents and legacy boards across restart',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-isolated-sessions-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = WorkspaceFileService(directory: dir),
          ai = SessionAuthor(),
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
          engineService: engine,
          aiService: ai,
          workspaceFileService: file,
          desktopDefaultsService: FakeDefaults(),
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
        expect(await ws.createProject('Private Account Screens'), isTrue);
        desktop.contract = {'schema': {}, 'example': {}};
        final legacy = Storyboard.parse(sources('mockup'), rows('mockup'));
        expect(
          await ws.saveStoryboard(
            ws.projectId!,
            ws.workspace.revision,
            legacy,
            isCurrent: () => true,
          ),
          isTrue,
        );
        final first = StoryboardAuthoring(desktop);
        await first.createSession('codex', 'first-model');
        expect(first.board, isNull);
        expect(first.session!.profile.model, 'first-model');
        expect(ai.calls.single.settings.sessionId, first.sessionId);
        expect(ai.calls.single.prompt, isNot(contains(ws.project!.name)));
        expect(ai.calls.single.prompt, isNot(contains(dir.path)));
        final ownFiles = {
          'file': 'internal.md',
          'links': ['https://qa.test/plan'],
        };
        await first.updateSessionInputs(ownFiles);
        await first.saveGuidance(
          'external',
          reference: 'company.md',
          content: 'Always cover both results.',
        );
        await first.draft(sources('mockup'), () => true);
        final firstPrompt = jsonDecode(ai.calls.last.prompt);
        expect(
          firstPrompt['sessionGuidance']['content'],
          'Always cover both results.',
        );
        await first.review(first.board!.states.first, 0, () => true);
        Future<int> generate(StoryboardAuthoring a) => a.generate(
          StoryScope.state,
          a.board!.states.first,
          'web',
          'functional',
          'https://qa.test',
          () => true,
        );
        expect(await generate(first), 1);
        final qa = first.documents.single;
        expect(qa.sessionId, first.sessionId);
        final second = StoryboardAuthoring(desktop);
        await second.createSession('claude', 'second-model');
        await second.saveGuidance('none');
        await second.draft(sources('mockup'), () => true);
        expect(ai.calls.last.settings.provider, 'claude');
        expect(jsonDecode(ai.calls.last.prompt)['sessionGuidance'], {
          'mode': 'none',
          'reference': '',
          'content': '',
        });
        expect(second.hasLinkedQa, isFalse);
        await second.review(second.board!.states.first, 0, () => true);
        expect(await generate(second), 1);
        expect(second.documents.single.id, isNot(qa.id));
        expect(await generate(second), 0);
        expect(StoryboardAuthoring(desktop).documents, isEmpty);
        final project = (await file.read()).projects.single;
        expect(project.storyboard!.states.first.choice, isNull);
        expect(project.session(first.sessionId!)!.inputs, ownFiles);
        expect(
          project.session(first.sessionId!)!.guidance.reference,
          'company.md',
        );
        expect(project.session(qa.sessionId!)!.board!.states.first.choice, 0);
        expect(project.session(second.sessionId!)!.profile.provider, 'claude');
        await expectLater(first.updateSessionInputs({}), throwsStateError);
        ai.handshake = Completer();
        ai.entered = Completer();
        final canceled = StoryboardAuthoring(desktop);
        final pending = canceled.createSession('claude', 'canceled');
        await ai.entered!.future;
        await expectLater(
          canceled.createSession('codex', 'duplicate'),
          throwsStateError,
        );
        final failure = expectLater(pending, throwsStateError);
        await canceled.cancelDraft();
        ai.handshake!.complete(true);
        await failure;
        expect(canceled.sessionId, isNull);
        expect((await file.read()).projects.single.sessions, hasLength(2));
        ai.entered = null;
        ai.handshake = Completer()..complete(false);
        await expectLater(
          canceled.createSession('claude', 'failed'),
          throwsStateError,
        );
        expect(ws.project!.sessions, hasLength(2));
        ai.handshake = null;
        final batch = StoryboardAuthoring(desktop);
        await batch.createSession('codex', 'batch');
        final needsReview = row('Confirm', 'Unclear');
        (needsReview['mapping'] as Map)['uncertain'] = true;
        final flow = boardWith(
          [row('A', 'Ready'), row('B', 'Ready'), needsReview],
          [
            [0],
            [1],
            [2],
          ],
        );
        expect(
          await ws.saveStoryboard(
            ws.projectId!,
            ws.workspace.revision,
            flow,
            sessionId: batch.sessionId,
            isCurrent: () => true,
          ),
          isTrue,
        );
        engine.blueprint = {
          'target': {
            'platform': 'web',
            'launchTargets': {'go': 'https://qa.test'},
          },
          'flow': {
            'entryNode': 'start',
            'nodes': [
              {'id': 'start', 'type': 'start'},
              {
                'id': 'launch',
                'action': 'launch',
                'params': {'target': 'go'},
              },
              {'id': 'step1', 'type': 'assertion'},
              {'id': 'end', 'type': 'end'},
            ],
            'edges': [
              {'from': 'start', 'to': 'launch'},
              {'from': 'launch', 'to': 'step1'},
              {'from': 'step1', 'to': 'end'},
            ],
          },
        };
        final waiting = await batch.generateReadyJourneys(
          'web',
          '',
          () => true,
          (_) {},
        );
        expect(waiting.generated, 0);
        expect(waiting.pending, hasLength(3));
        ai.fail = ai.requests + 2;
        final partial = await batch.generateReadyJourneys(
          'web',
          'https://qa.test',
          () => true,
          (_) {},
        );
        expect(partial.generated, 1);
        expect(partial.pending.keys, unorderedEquals(['path 1', 'path 2']));
        final reloaded = (await file.read()).projects.single.session(
          batch.sessionId!,
        )!;
        expect(reloaded.lastBatchReasons, partial.pending);
        expect(reloaded.inputs['executionTarget'], 'https://qa.test');
        final reopened = StoryboardAuthoring(
          desktop,
          sessionId: batch.sessionId,
        );
        await reopened.review(reopened.board!.states.last, 0, () => true);
        var allow = true;
        final paused = await reopened.generateReadyJourneys(
          'web',
          'https://qa.test',
          () => allow,
          (message) {
            if (message.contains('path 2')) allow = false;
          },
        );
        expect(paused.canceled, isTrue);
        expect(paused.generated, 1);
        expect(paused.existing, 1);
        expect(reopened.documents, hasLength(2));
        final done = await reopened.generateReadyJourneys(
          'web',
          'https://qa.test',
          () => true,
          (_) {},
        );
        expect(done.existing, 2);
        expect(done.generated, 1);
        expect(done.pending, isEmpty);
        expect(reopened.documents, hasLength(3));
      });
    },
  );
}

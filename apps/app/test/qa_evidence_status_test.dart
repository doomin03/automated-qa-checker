import 'dart:convert';

import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_inspector.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'storyboard_authoring_test.dart' show rows, sources;

class _Author extends Fake implements StoryboardAuthoring {}

QaDocument _document(String id, Map<String, dynamic> evidence) => QaDocument(
  id: id,
  name: 'Login · Android · 기능',
  source: '<scenario/>',
  storyEvidence: jsonEncode(evidence),
  lastRun: const LastRun(
    runId: 'recorded',
    snapshotHash: 'hash',
    reportDirectory: 'reports',
    outcome: 'passed',
  ),
);

Map<String, dynamic> _snapshot(Storyboard board, StoryState row, int index) {
  final option = row.options[index], source = board.sourceFor(option);
  return {
    'screen': row.screen,
    'state': row.state,
    'expected': option.expected,
    'role': source.role,
    'reference': source.reference,
    'quote': option.quote,
    'version': source.version,
    'transition': row.transition,
  };
}

void main() {
  final draft = Storyboard.parse(sources('figma'), rows('figma'));
  final state = draft.states.first;
  final board = draft.review(state.key, 0);
  final original = _snapshot(board, state, 0);
  test('only an unambiguous saved storyboard row supplies design defaults', () {
    final row = {'screen': '로그인', 'state': '오류'};
    final next = {'screen': '홈', 'state': '완료'};
    final expected = (screen: '로그인', state: '오류');
    expect(_document('row', row).singleStoryboardRow, expected);
    expect(
      _document('one-step', {...row, 'steps': [row]}).singleStoryboardRow,
      expected,
    );
    for (final evidence in [
      {...row, 'steps': [row, next]},
      {...row, 'steps': [next]},
      {...row, 'steps': 'old format'},
      {...row, 'journey': 'missing steps'},
      {'screen': '로그인', 'state': ' '},
    ]) {
      expect(_document('ambiguous', evidence).singleStoryboardRow, isNull);
    }
    const direct = QaDocument(id: 'direct', name: '직접 QA');
    const legacy = QaDocument(id: 'legacy', name: '이전 QA', storyEvidence: 'text');
    expect(direct.singleStoryboardRow, isNull);
    expect(legacy.singleStoryboardRow, isNull);
  });
  test(
    'compares the accepted snapshot and preserves historical XML and runs',
    () {
      final doc = _document('old', original);
      expect(doc.evidenceStatus(board), QaEvidenceStatus.current);
      for (final field in [
        'expected',
        'role',
        'reference',
        'quote',
        'version',
      ]) {
        expect(
          _document('mismatch', {
            ...original,
            field: 'changed',
          }).evidenceStatus(board),
          QaEvidenceStatus.previous,
          reason: field,
        );
        final incomplete = Map.of(original)..remove(field);
        expect(
          _document('legacy', incomplete).evidenceStatus(board),
          QaEvidenceStatus.unknown,
        );
      }
      expect(
        doc.evidenceStatus(board.review(state.key, 1)),
        QaEvidenceStatus.previous,
      );
      expect(
        doc.evidenceStatus(board.review(state.key, null)),
        QaEvidenceStatus.previous,
      );
      expect(
        QaDocument.fromJson(doc.toJson()).evidenceStatus(board),
        QaEvidenceStatus.current,
      );
      expect(doc.source, '<scenario/>');
      expect(doc.lastRun!.outcome, 'passed');
      expect(
        const QaDocument(
          id: 'raw',
          name: 'raw',
          storyEvidence: 'legacy',
        ).evidenceStatus(board),
        QaEvidenceStatus.unknown,
      );
    },
  );

  test('legacy project journeys infer document role and compare every repeated step', () {
    final source = StorySource(
      'document',
      'plan.md',
      'F01 login shows ready or error',
    );
    final journeyBoard = Storyboard.parse(
      [source],
      [
        for (final screen in ['Start', 'End'])
          {
            'screen': screen,
            'state': 'test',
            'transition': 'go',
            'mapping': {
              'feature': 'F01',
              'reference': 'plan.md',
              'quote': 'F01 login',
              'uncertain': false,
            },
            'options': [
              {
                'role': 'document',
                'reference': 'plan.md',
                'quote': 'ready',
                'expected': 'ready',
              },
              if (screen == 'End')
                {
                  'role': 'document',
                  'reference': 'plan.md',
                  'quote': 'error',
                  'expected': 'error',
                },
            ],
          },
      ],
      projectPlan: {
        'goal': 'Test login',
        'available': 1,
        'questions': [],
        'journeys': [
          {
            'name': 'test',
            'steps': [
              storyDigest(['Start', 'test']),
              storyDigest(['End', 'test']),
            ],
          },
        ],
      },
    );
    final reviewed = journeyBoard.review(journeyBoard.states.last.key, 0);
    final steps = [
      for (final row in reviewed.states)
        _snapshot(reviewed, row, 0)..remove('role'),
    ];
    final journey = _document('journey', {
      'steps': [steps.first, steps.last, steps.first],
    });
    expect(journey.evidenceStatus(reviewed), QaEvidenceStatus.current);
    expect(
      journey.evidenceStatus(reviewed.review(reviewed.states.last.key, 1)),
      QaEvidenceStatus.previous,
    );
    expect(
      _document('missing', {
        'steps': [
          {...steps.first},
          {'screen': 'End', 'state': 'test'},
        ],
      }).evidenceStatus(reviewed),
      QaEvidenceStatus.unknown,
    );
  });

  testWidgets(
    'sorts current QA ahead of previous and unknown QA with the same name',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(640, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final docs = [
        _document('previous', _snapshot(board, state, 1)),
        _document('unknown', {'screen': state.screen, 'state': state.state}),
        _document('current', original),
      ];
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardInspector(
              authoring: _Author(),
              board: board,
              state: board.states.first,
              documents: docs,
              navigation: const SizedBox(),
              onAddQa: (_) {},
              onClose: () {},
              onReview: (_) {},
              onConnect: (_) {},
              onJourney: (_) {},
              onOpenQa: (id) => opened = id,
            ),
          ),
        ),
      );
      final tiles = find.byWidgetPredicate(
        (w) =>
            w is ListTile &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('story-open-qa-'),
      );
      expect(
        tester
            .widgetList<ListTile>(tiles)
            .map((tile) => (tile.key! as ValueKey<String>).value),
        [
          'story-open-qa-current',
          'story-open-qa-previous',
          'story-open-qa-unknown',
        ],
      );
      expect(find.text('이전 근거로 생성됨'), findsOneWidget);
      expect(find.text('생성 근거 확인 불가'), findsOneWidget);
      expect(find.text('마지막 실행 · passed'), findsOneWidget);
      expect(find.text('과거 실행 · passed'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('story-open-qa-previous')));
      expect(opened, 'previous');
    },
  );
}

import 'package:automated_qa_desktop/app/workbench/views/storyboard_diagram.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_flow.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_review_path.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(String screen, String state, {String? next}) => {
  'screen': screen,
  'state': state,
  'transition': 'Open',
  'nextScreen': ?next,
  'options': [
    {
      'role': 'document',
      'reference': 'plan.md',
      'quote': 'REQ-1',
      'expected': 'Visible',
    },
  ],
  'mapping': {
    'feature': 'REQ-1',
    'reference': 'plan.md',
    'quote': 'REQ-1',
    'uncertain': false,
  },
};

Storyboard boardWith(
  List<Map<String, dynamic>> rows,
  List<List<int>> sequences,
) {
  return Storyboard.parse(
    [StorySource('document', 'plan.md', 'REQ-1: open')],
    rows,
    projectPlan: {
      'goal': 'Review',
      'available': 1,
      'questions': [],
      'journeys': [
        for (final (i, sequence) in sequences.indexed)
          {
            'name': 'path $i',
            'steps': [
              for (final n in sequence)
                storyDigest([rows[n]['screen'], rows[n]['state']]),
            ],
          },
      ],
    },
  );
}

void main() {
  test('continues through repeated TC steps and the next journey; review order leaves graph edges intact', () {
    final board = boardWith(
      [
        row('A', 'Ready'),
        row('B', 'Ready'),
        row('C', 'Ready'),
        row('D', 'Ready'),
      ],
      [
        [0, 1, 0, 2],
        [1],
      ],
    );
    final flow = StoryboardFlow.fromBoard(board);
    final journeys = board.plan!.journeys;
    StoryboardContinuation next(int state, {QaJourney? journey, int? step}) =>
        StoryboardContinuation.from(
          board,
          board.states[state],
          flow,
          journey: journey,
          step: step,
        );
    expect(next(0).positions.map((s) => s.key), [
      board.states[1].key,
      board.states[2].key,
    ]);
    expect(next(0, journey: journeys.first, step: 0).positions.single.step, 1);
    expect(
      next(0, journey: journeys.first, step: 2).positions.single.key,
      board.states[2].key,
    );
    expect(next(2, journey: journeys.first, step: 3).positions.single, (
      key: board.states[1].key,
      journey: journeys.last.name,
      step: 0,
    ));
    expect(next(1, journey: journeys.last, step: 0).positions, isEmpty);
    expect(next(2).label, '다음 검토 행');
    expect(next(2).positions.single.key, board.states[3].key);
    expect(flow.nextStates(board.states[2].key), isEmpty);
  });

  test('shares states across journeys, preserves branches and returns, keeps unlinked states separate', () {
    final board = boardWith(
      [
        row('Account', 'Ready', next: 'Home'),
        row('Home', 'Open'),
        row('Account', 'Failed'),
        row('Extra', 'Unlinked'),
        row('Settings', 'Focus', next: 'Account'),
        row('Another', 'Exit', next: 'Home'),
      ],
      [
        [0, 1],
        [0, 2, 0, 1],
        [1, 1],
      ],
    );
    final graph = StoryboardFlow.fromBoard(board);
    final keys = board.states.map((s) => s.key).toList();
    expect(graph.blocks, hasLength(7));
    expect(graph.successors[keys[0]], {keys[1], keys[2]});
    expect(graph.successors[keys[2]], {keys[0]});
    expect(graph.successors[keys[1]], {keys[1]});
    expect(graph.successors[keys[3]], isNull);
    expect(graph.predecessors[keys[3]], isNull);
    expect(graph.nextScreens(keys[4]), ['Account']);
    expect(graph.nextStates(keys[4]), isEmpty);
    expect(graph.nextStates(keys[5]), [board.states[1]]);

    final scoped = StoryboardFlow.fromBoard(
      board,
      journey: board.plan!.journeys.first,
    );
    expect(scoped.blocks.keys, unorderedEquals([keys[0], keys[1]]));
    expect(scoped.nextStates(keys[0]), [board.states[1]]);
    expect(scoped.nextStates(keys[1]), isEmpty);

    for (final vertical in [false, true]) {
      final layout = StoryFlowLayout(
        graph,
        vertical: vertical,
        blockSize: const Size(180, 80),
      );
      final boxes = layout.boxes.values.toList();
      final bounds = Offset.zero & layout.extent;
      for (var i = 0; i < boxes.length; i++) {
        expect(bounds.contains(boxes[i].topLeft), isTrue);
        expect(bounds.contains(boxes[i].bottomRight), isTrue);
        for (final other in boxes.skip(i + 1)) {
          expect(boxes[i].overlaps(other), isFalse);
        }
      }
    }
  });

  test('a full 128-state journey lays out in flow order regardless of source order', () {
    final rows = [for (var i = 0; i < 128; i++) row('Screen $i', 'Ready')];
    final order = [for (var i = 127; i >= 0; i--) i];
    final board = boardWith(rows, [order]);
    final graph = StoryboardFlow.fromBoard(board);
    final layout = StoryFlowLayout(
      graph,
      vertical: false,
      blockSize: const Size(200, 80),
    );
    for (final (i, n) in order.indexed) {
      expect(layout.layers[board.states[n].key], i);
    }
    expect(graph.nextStates(board.states.first.key), isEmpty);
  });

  testWidgets(
    'panel resize refits the overview, manual zoom persists and a clipped selection is centered',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final board = boardWith(
        [for (var i = 0; i < 4; i++) row('Screen $i', 'Ready')],
        [
          [0, 1, 2, 3],
        ],
      );
      StoryState? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Row(
                children: [
                  Expanded(
                    child: StoryboardDiagram(
                      board: board,
                      selected: selected,
                      onSelect: (s) => setState(() => selected = s),
                      onOpen: (_) {},
                    ),
                  ),
                  if (selected != null) const SizedBox(width: 380),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder card(int i) =>
          find.byKey(ValueKey('graph-state-${board.states[i].key}'));
      final viewer = find.byType(InteractiveViewer);
      final camera = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      await tester.tap(card(1));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(viewer);
      expect(viewport.width, 820);
      for (var i = 0; i < 4; i++) {
        final box = tester.getRect(card(i));
        expect(
          viewport.contains(box.topLeft) && viewport.contains(box.bottomRight),
          isTrue,
          reason:
              'block $i at $box in $viewport, scale ${camera.value.getMaxScaleOnAxis()}',
        );
      }
      final scale = camera.value.getMaxScaleOnAxis();
      await tester.tap(find.byTooltip('확대'));
      await tester.pumpAndSettle();
      final zoomed = camera.value.clone();
      expect(zoomed.getMaxScaleOnAxis(), closeTo(scale * 1.25, .0001));
      await tester.tap(card(2));
      await tester.pumpAndSettle();
      expect(camera.value, zoomed);
      final last = tester.getRect(card(3));
      expect(last.right, greaterThan(viewport.right));
      expect(viewport.contains(last.center), isTrue);
      await tester.tap(card(3));
      await tester.pumpAndSettle();
      expect(
        camera.value.getMaxScaleOnAxis(),
        closeTo(zoomed.getMaxScaleOnAxis(), .0001),
      );
      expect(
        (tester.getRect(card(3)).center - viewport.center).distance,
        lessThan(.1),
      );
    },
  );

  testWidgets(
    'finds a distant block on a narrow large-text display and opens its QA',
    (tester) async {
      tester.view.physicalSize = const Size(380, 650);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final board = boardWith(
        [
          for (var i = 0; i < 37; i++) row('화면 $i', '상태 $i'),
          {...row('화면 37', '1.38단계'), 'transition': '학습 완료 안내를 연다.'},
        ],
        [
          [for (var i = 0; i < 38; i++) i],
        ],
      );
      StoryState? selected, opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => StoryboardDiagram(
                board: board,
                selected: selected,
                onSelect: (s) => setState(() => selected = s),
                onOpen: (s) => opened = s,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('전체 보기'));
      await tester.pumpAndSettle();
      final camera = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      final fullScale = camera.value.getMaxScaleOnAxis();
      expect(fullScale, lessThan(1));
      await tester.tap(find.byTooltip('확대'));
      await tester.pumpAndSettle();
      expect(
        camera.value.getMaxScaleOnAxis(),
        closeTo(fullScale * 1.25, .0001),
      );
      await tester.tap(find.byTooltip('블록 찾기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '완료 안내');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, '학습 완료 안내를 연다.'), findsOneWidget);
      expect(find.text('화면 37 · 1.38단계'), findsOneWidget);
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(selected, board.states.last);
      expect(
        find.byKey(ValueKey('graph-state-${selected!.key}')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('상태 QA 열기'));
      await tester.pumpAndSettle();
      expect(opened, selected);
      expect(tester.takeException(), isNull);
    },
  );
}

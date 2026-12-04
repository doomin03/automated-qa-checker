import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/project_journeys.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const tcRef = 'tc.csv';
const original =
    'TC-101\nSigned out\nTap login\nChoose account\nWelcome visible';

class _Board extends Fake implements Storyboard {
  @override
  final sources = [
    StorySource('document', tcRef, '$original\nCancel authentication'),
  ];
  @override
  final states = [
    for (final step in ['Open', 'Choose'])
      StoryState(
        step,
        'Ready',
        step,
        const [StoryOption('Welcome', 'document', 'Welcome visible', tcRef)],
        0,
        null,
        const StoryMapping('Login', tcRef, 'Tap login', false),
      ),
  ];
  @override
  late final plan = ProjectFlowPlan(
    '로그인 테스트',
    1,
    [
      QaJourney(
        'Login',
        [for (final s in states) s.key],
        sourceCase: const SourceTestCase(
          'TC-101',
          tcRef,
          original,
          'Signed out',
          ['Tap login', 'Choose account'],
          'Welcome visible',
        ),
        evidence: const [JourneyEvidence(tcRef, 'Tap login')],
      ),
      QaJourney('Retry', [states.last.key]),
    ],
    ['로그인 수단을 확인하세요.'],
    tcReferences: [tcRef],
    categories: {tcRef: 'tc'},
  );
}

class _Author extends Fake implements StoryboardAuthoring {
  @override
  final documents = const [
    QaDocument(
      id: 'fixture',
      name: 'Login Android',
      source: '<qa/>',
      storyEvidence: '{"journey":"Login","steps":[{}]}',
    ),
    QaDocument(
      id: 'other',
      name: 'Login Web',
      source: '<qa/>',
      storyEvidence: '{"journey":"Login","steps":[{}]}',
    ),
  ];
  @override
  final _Board board = _Board();
  @override
  bool get hasLinkedQa => false;
  @override
  QaAuthoringSession? get session => null;
}

void main() {
  testWidgets(
    'journey evidence opens separately and preserves stage selection',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(380, 660);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final author = _Author();
      JourneySelection? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('여정 열기'),
                onPressed: () async {
                  result = await showDialog<JourneySelection>(
                    context: context,
                    builder: (_) => ProjectJourneys(author),
                  );
                },
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> dismissDetail() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('여정별 QA 현황'), findsOneWidget);
      }

      await tap('여정 열기');
      expect(find.text('XML 저장 1/2'), findsOneWidget);
      expect(find.text('실행 기록 0/2'), findsOneWidget);
      expect(find.text(original), findsNothing);
      await tap('AI에 초안 수정 요청');
      expect(find.text('어떻게 바꿀까요?'), findsOneWidget);
      await dismissDetail();
      await tap('사용한 자료 1 / 후보 1');
      expect(find.text(tcRef), findsOneWidget);
      await dismissDetail();
      await tap('검토할 항목');
      expect(find.textContaining('Cancel authentication'), findsOneWidget);
      await dismissDetail();
      await tap('원본 TC와 근거 보기');
      expect(find.text(original), findsOneWidget);
      expect(find.text('Welcome visible'), findsOneWidget);
      expect(find.text('Tap login'), findsOneWidget);
      await dismissDetail();
      await tap('여정 선택');
      await tap('Retry');
      expect(find.text('원본 TC와 근거 보기'), findsNothing);
      expect(find.text('Open / Ready'), findsNothing);
      await tap('Choose / Ready');
      expect(result?.state, author.board.states.last.key);
      expect(result?.document, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}

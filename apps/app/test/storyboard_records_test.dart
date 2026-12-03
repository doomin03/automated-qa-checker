import 'dart:convert';

import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_records.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'storyboard_authoring_test.dart' show rows, sources;

class _Editor extends Fake implements StoryboardAuthoring {
  @override
  String? sessionId;
  @override
  Storyboard board = Storyboard.parse(sources('mockup'), rows('mockup'));
  bool fail = false;

  @override
  Future<void> addPlanningNote(
    String text,
    bool Function() active, {
    StoryState? state,
    StorySource? source,
  }) async {
    if (fail) throw StateError('저장 실패');
    final record = StoryRecord.create(
      StoryRecordKind.note,
      text,
      block: state,
      source: source,
    );
    board = Storyboard.read(
      jsonDecode(
        jsonEncode(board.withRecords([...board.records, record]).toJson()),
      ),
    );
  }
}

void main() {
  test(
    'empty history is backwards compatible and damaged evidence is rejected',
    () {
      final board = _Editor().board;
      expect(Storyboard.read(board.toJson()).records, isEmpty);
      expect(board.toJson().containsKey('records'), isFalse);
      final record = StoryRecord.create(
        StoryRecordKind.note,
        '상태 결정',
        block: board.states.first,
        source: board.sources.first,
      );
      final loaded = StoryRecord.read(record.toJson());
      expect(loaded.toJson(), record.toJson());
      expect(loaded.at.isUtc, isTrue);
      for (final change in [
        {'version': 'invalid'},
        {'reference': null},
        {'screen': null},
        {'at': 'invalid'},
      ]) {
        expect(
          () => Storyboard.read({
            ...board.toJson(),
            'records': [
              {...record.toJson(), ...change},
            ],
          }),
          throwsFormatException,
        );
      }
    },
  );

  testWidgets(
    'block decisions can be recorded, retried and read from project history at narrow width',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final vm = _Editor();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showStoryboardRecords(
                      context,
                      vm,
                      state: vm.board.states.first,
                    ),
                    child: const Text('블록'),
                  ),
                  TextButton(
                    onPressed: () => showStoryboardRecords(context, vm),
                    child: const Text('전체'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      await tap('블록');
      await tap('기록 작성');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '기록 저장'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '앱 복귀 후 로그인 유지');
      await tester.tap(find.byType(DropdownButtonFormField<StorySource?>));
      await tester.pumpAndSettle();
      await tap('docs/confirm.md');
      vm.fail = true;
      await tap('기록 저장');
      expect(find.textContaining('저장 실패'), findsOneWidget);
      vm.fail = false;
      await tap('기록 저장');
      await tap('저장한 근거');
      expect(
        find.textContaining(vm.board.sources.first.version.substring(0, 12)),
        findsOneWidget,
      );
      expect(vm.board.records.single.stateKey, vm.board.states.first.key);
      final old = vm.board;
      vm.board = Storyboard.parse(
        old.sources,
        rows('mockup').sublist(1),
      ).withRecords(old.records);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await tap('전체');
      expect(find.text('프로젝트 기획 기록'), findsOneWidget);
      expect(find.text('앱 복귀 후 로그인 유지'), findsOneWidget);
      expect(find.textContaining('이전 블록'), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      vm.sessionId = 'session-for-history';
      await tap('전체');
      expect(find.text('세션 기획 기록'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'dart:async';

import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class IntakeAuthor extends Fake implements StoryboardAuthoring {
  @override
  String provider = 'codex';
  final requests = <String>[];
  String? lastTc;
  List<String> roots = [];

  @override
  Future<String?> chooseTcFile() async => 'checkout/tests/TC.csv';

  @override
  Future<ProjectStorySources> collectTcSources({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
  }) async {
    this.roots = List.of(roots);
    lastTc = tcText ?? tcFile;
    final source = StorySource('document', 'tc/input', 'TC-01 결제 성공');
    return ProjectStorySources(
      'checkout',
      {source.reference: source},
      [],
      roots: roots,
      tcReferences: [source.reference],
    );
  }

  @override
  Future<void> selectProvider(String value) async {
    provider = value;
  }

  @override
  Future<void> draftProject(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress,
  ) async {
    if (active()) requests.add(request);
  }
}

class DelayedIntakeAuthor extends IntakeAuthor {
  final file = Completer<String?>();
  final response = Completer<void>();
  int calls = 0, cancels = 0;

  @override
  Future<String?> chooseTcFile() => file.future;

  @override
  Future<void> cancelDraft() async {
    cancels++;
  }

  @override
  Future<void> draftProject(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress,
  ) async {
    if (++calls == 1) {
      await response.future;
      progress('늦게 도착한 이전 응답');
    }
    if (active()) requests.add(request);
  }
}

void main() {
  testWidgets(
    'cancel invalidates late drafts and keeps selected TC for retry',
    (tester) async {
      final vm = DelayedIntakeAuthor();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StoryboardSources(vm))),
      );
      Future<void> press(String text) async {
        final f = find.text(text);
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pump();
      }

      await press('TC 파일 선택');
      expect(find.text('생성 중단'), findsNothing);
      vm.file.complete('local/TC.csv');
      await tester.pumpAndSettle();
      await press('TC로 스토리보드 생성');
      await press('생성 중단');
      expect(vm.cancels, 1);
      vm.response.complete();
      await tester.pumpAndSettle();
      expect(vm.requests, isEmpty);
      expect(find.text('늦게 도착한 이전 응답'), findsNothing);
      expect(find.text('local/TC.csv'), findsOneWidget);
      await press('TC로 스토리보드 생성');
      await tester.pumpAndSettle();
      expect(vm.requests, hasLength(1));
      expect(vm.calls, 2);
    },
  );

  testWidgets(
    'TC-first preview and custom instructions use the selected local sources',
    (tester) async {
      final vm = IntakeAuthor();
      tester.view.physicalSize = const Size(560, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StoryboardSources(vm))),
      );
      Future<void> press(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('기존 TC로 시작'), findsOneWidget);
      await press(find.text('TC 파일 선택'));
      expect(vm.lastTc, 'checkout/tests/TC.csv');
      expect(find.textContaining('아직 찾지 못한 자료'), findsOneWidget);
      expect(vm.requests, isEmpty);

      await press(find.text('참조 폴더 추가'));
      await tester.enterText(
        find.byKey(const ValueKey('tc-root-path')),
        'checkout/repository',
      );
      await press(find.text('경로 추가'));
      expect(vm.roots, ['checkout/repository']);
      await press(find.text('TC 직접 입력'));
      await tester.enterText(
        find.byKey(const ValueKey('input-source-tc')),
        'TC-02 로그인 실패',
      );
      await press(find.text('자료 확인'));
      expect(vm.lastTc, 'TC-02 로그인 실패');
      await press(find.text('AI 작성 지시'));
      await tester.enterText(
        find.byKey(const ValueKey('tc-instructions')),
        '오류 복구 검증',
      );
      await press(find.byKey(const ValueKey('tc-provider-codex')));
      await press(find.text('Claude Code').last);
      await press(find.text('TC로 스토리보드 생성'));
      expect(vm.provider, 'claude');
      expect(vm.requests, ['오류 복구 검증']);
      expect(tester.takeException(), isNull);
    },
  );
}

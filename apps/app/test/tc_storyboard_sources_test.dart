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
  @override
  String model = '';
  @override
  Future<void> selectModel(String value) async => model = value;
  final requests = <String>[];
  final generatedModels = <String>[];
  String? lastTc;
  List<String> roots = [];
  Map<String, String> selectedFiles = {};
  List<StoryLinkInput> selectedLinks = [];

  @override
  Future<List<String>> chooseSourceFiles({String? category}) async => [
    'docs/plan.md',
    'design/form.html',
  ];
  @override
  Future<String?> chooseSourceRoot() async => 'repo';

  @override
  Future<String?> chooseTcFile() async => 'checkout/tests/TC.csv';

  @override
  Future<ProjectStorySources> collectSources({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
    Map<String, String> files = const {},
    List<StoryLinkInput> links = const [],
  }) async {
    this.roots = List.of(roots);
    selectedFiles = Map.of(files);
    selectedLinks = List.of(links);
    lastTc = tcText ?? tcFile;
    final source = StorySource('document', 'tc/input', 'TC-01 결제 성공');
    return ProjectStorySources(
      'checkout',
      lastTc == null &&
              files.isEmpty &&
              roots.isEmpty &&
              links.every((l) => l.excerpt.isEmpty)
          ? {}
          : {source.reference: source},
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
    if (active()) generatedModels.add('$provider/$model');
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
    'QA owner mixes files, folder, link and model before first draft without a TC',
    (tester) async {
      final vm = IntakeAuthor();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(560, 760);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StoryboardSources(vm))),
      );
      Future<void> press(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('QA 자료로 시작'), findsOneWidget);
      await press(find.text('링크 추가'));
      await tester.enterText(
        find.byKey(const ValueKey('story-link-url')),
        'https://example.test/frame',
      );
      await press(find.text('적용'));
      final create = find.widgetWithText(FilledButton, '스토리보드 생성');
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      expect(find.textContaining('링크에 발췌문'), findsOneWidget);
      await press(find.text('선택한 자료 1개'));
      await press(find.text('https://example.test/frame'));
      await tester.enterText(
        find.byKey(const ValueKey('story-link-excerpt')),
        '체크아웃 성공',
      );
      await press(find.text('적용'));
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      await press(find.text('파일 추가'));
      await press(find.text('폴더 추가'));
      expect(vm.selectedFiles, {
        'docs/plan.md': 'auto',
        'design/form.html': 'auto',
      });
      expect(vm.selectedLinks.single.excerpt, '체크아웃 성공');
      expect(vm.roots, ['repo']);
      expect(vm.lastTc, isNull);
      await press(find.byKey(const ValueKey('tc-provider-codex')));
      await press(find.text('Claude Code').last);
      await press(find.text('CLI 기본 모델'));
      await press(find.text('모델 ID 직접 입력').last);
      await tester.enterText(
        find.byKey(const ValueKey('story-model-input')),
        'team-model',
      );
      await press(create);
      expect(vm.generatedModels, ['claude/team-model']);
      expect(tester.takeException(), isNull);
    },
  );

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

      await press('원본 TC 또는 경로 직접 입력');
      await tester.pumpAndSettle();
      await press('TC 파일 선택');
      expect(find.text('생성 중단'), findsNothing);
      vm.file.complete('local/TC.csv');
      await tester.pumpAndSettle();
      await press('스토리보드 생성');
      await press('생성 중단');
      expect(vm.cancels, 1);
      vm.response.complete();
      await tester.pumpAndSettle();
      expect(vm.requests, isEmpty);
      expect(find.text('늦게 도착한 이전 응답'), findsNothing);
      expect(find.text('local/TC.csv'), findsOneWidget);
      await press('스토리보드 생성');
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

      expect(find.text('QA 자료로 시작'), findsOneWidget);
      await press(find.text('원본 TC 또는 경로 직접 입력'));
      await press(find.text('TC 파일 선택'));
      expect(vm.lastTc, 'checkout/tests/TC.csv');
      await press(find.text('AI에 제공할 자료 확인'));
      expect(find.textContaining('아직 찾지 못한 자료'), findsOneWidget);
      expect(vm.requests, isEmpty);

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
      await press(find.text('스토리보드 생성'));
      expect(vm.provider, 'claude');
      expect(vm.requests, ['오류 복구 검증']);
      expect(tester.takeException(), isNull);
    },
  );
}

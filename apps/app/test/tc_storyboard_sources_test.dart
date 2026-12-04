import 'dart:async';

import 'package:automated_qa_desktop/core/authoring_profile.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/qa_authoring_session.dart';

import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:flutter/material.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_session_setup.dart';
import 'package:flutter_test/flutter_test.dart';

class IntakeAuthor extends Fake implements StoryboardAuthoring {
  @override
  String provider = 'codex';
  @override
  String? get sessionId => session?.id;
  @override
  QaAuthoringSession? session;
  @override
  String model = '';
  @override
  Future<void> selectModel(String value) async => model = value;
  @override
  Future<void> createSession(String provider, String model) async {
    this.provider = provider;
    this.model = model;
    session = QaAuthoringSession(
      id: 'a' * 32,
      number: 1,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      profile: AuthoringProfile(provider, model),
    );
  }

  @override
  Future<(String, String)?> pickExternalGuidance() async =>
      ('external.md', '결제 실패를 포함한다.');
  @override
  Future<(String, String)?> readInternalGuidance() async =>
      ('PROJECT.md', '결제 성공을 확인한다.');
  @override
  Future<void> saveGuidance(
    String mode, {
    String reference = '',
    String content = '',
  }) async => session = session!.copyWith(
    guidance: SessionGuidance.read({
      'mode': mode,
      'reference': reference,
      'content': content,
    }),
  );
  @override
  Future<void> updateSessionInputs(Map<String, dynamic> draft) async =>
      session = session!.copyWith(inputs: draft);

  Future<void> openTerminal(ProjectStorySources folder, String request) async {
    terminalIntake = folder;
    requests.add(request);
    generatedModels.add('$provider/$model');
  }

  ProjectStorySources? terminalIntake;
  final requests = <String>[];
  final generatedModels = <String>[];
  String? lastTc;
  List<String> roots = [];
  Map<String, String> selectedFiles = {};
  List<StoryLinkInput> selectedLinks = [];
  bool includeTcProject = false, simulateFolderLimit = false;
  String pickedRoot = 'repo';
  bool rootUnavailable = false;

  @override
  Future<List<String>> chooseSourceFiles({String? category}) async => [
    'docs/plan.md',
    'design/form.html',
  ];
  @override
  Future<String?> chooseSourceRoot() async => pickedRoot;

  @override
  Future<String?> chooseTcFile() async => 'checkout/tests/TC.csv';

  @override
  Future<ProjectStorySources> collectSources({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
    Map<String, String> files = const {},
    List<StoryLinkInput> links = const [],
    bool discoverTcProject = true,
  }) async {
    this.roots = List.of(roots);
    selectedFiles = Map.of(files);
    selectedLinks = List.of(links);
    includeTcProject = discoverTcProject;
    if (rootUnavailable && roots.isNotEmpty) {
      throw const FormatException('자료 폴더를 찾을 수 없습니다.');
    }
    lastTc = tcText ?? tcFile;
    final source = StorySource('document', 'tc/input', tcText ?? 'TC-01 결제 성공');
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
      folderScanLimited:
          simulateFolderLimit && (roots.isNotEmpty || discoverTcProject),
      excludedAccountFiles: discoverTcProject ? ['계정_2_안드로이드.md'] : [],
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

class ConnectingIntakeAuthor extends IntakeAuthor {
  final gate = Completer<void>();
  int attempts = 0;
  @override
  Future<void> createSession(String provider, String model) async {
    if (++attempts == 1) await gate.future;
    await super.createSession(provider, model);
  }

  @override
  Future<void> cancelDraft() async =>
      gate.completeError(StateError('cancelled'));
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
    'cancel initial provider connection and retry with the same selected agent',
    (tester) async {
      final vm = ConnectingIntakeAuthor();
      var ready = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardSessionSetup(
              vm,
              onCreated: () => ready = true,
              onBusy: (_) {},
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('choose-agent-claude')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-agent-session')));
      await tester.pump();
      expect(find.text('파일 추가'), findsNothing);
      await tester.tap(find.text('연결 취소'));
      await tester.pumpAndSettle();
      expect(find.text('세션 연결을 취소했습니다.'), findsOneWidget);
      expect(ready, isFalse);
      await tester.tap(find.byKey(const ValueKey('create-agent-session')));
      await tester.pumpAndSettle();
      expect(ready, isTrue);
      expect(vm.provider, 'claude');
    },
  );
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
      bool created = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) => created
                  ? StoryboardSources(
                      vm,
                      sessionMode: true,
                      onGenerateProject: vm.openTerminal,
                    )
                  : StoryboardSessionSetup(
                      vm,
                      onCreated: () => setState(() => created = true),
                      onBusy: (_) {},
                    ),
            ),
          ),
        ),
      );
      Future<void> press(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('파일 추가'), findsNothing);
      await press(find.byKey(const ValueKey('choose-agent-claude')));
      await tester.enterText(
        find.byKey(const ValueKey('story-model-input')),
        'team-model',
      );
      await press(find.text('세션 만들기'));
      expect(find.text('QA 자료로 시작'), findsOneWidget);
      await press(find.text('외부 지침서 선택'));
      expect(find.text('결제 실패를 포함한다.'), findsOneWidget);
      await press(find.text('취소'));
      expect(vm.session!.guidance.mode, 'none');
      await press(find.text('외부 지침서 선택'));
      await press(find.text('이 지침 적용'));
      expect(vm.session!.guidance.reference, 'external.md');
      await press(find.text('프로젝트 지침'));
      await press(find.text('이 지침 적용'));
      expect(vm.session!.guidance.content, '결제 성공을 확인한다.');
      await press(find.text('링크 추가'));
      await tester.enterText(
        find.byKey(const ValueKey('story-link-url')),
        'https://www.figma.com/design/test/frame',
      );
      await tester.pump();
      expect(find.textContaining('Figma 링크는 출처로 저장됩니다'), findsOneWidget);
      await press(find.text('적용'));
      final create = find.widgetWithText(FilledButton, '스토리보드 생성');
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      expect(find.textContaining('링크에 발췌문'), findsOneWidget);
      expect(find.text('선택한 자료 1개'), findsOneWidget);
      await press(find.text('https://www.figma.com/design/test/frame'));
      await tester.enterText(
        find.byKey(const ValueKey('story-link-excerpt')),
        '체크아웃 성공',
      );
      await press(find.text('적용'));
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      await press(find.text('파일 추가'));
      expect(find.text('TC가 있는 프로젝트도 탐색'), findsNothing);
      await press(find.text('분류 변경').first);
      await press(find.widgetWithText(ListTile, '기획'));
      await press(find.text('폴더 추가'));
      expect(vm.selectedFiles, {
        'docs/plan.md': 'plan',
        'design/form.html': 'auto',
      });
      expect(vm.selectedLinks.single.excerpt, '체크아웃 성공');
      expect(vm.roots, ['repo']);
      expect(vm.lastTc, isNull);
      await press(create);
      expect(vm.generatedModels, ['claude/team-model']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pasted TC captures session target and instructions and generates with one click',
    (tester) async {
      final vm = IntakeAuthor();
      await vm.createSession('claude', 'team-model');
      final callbacks = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardSources(
              vm,
              sessionMode: true,
              onGenerateProject: (snapshot, goal) async {
                expect(snapshot.documents, isNotEmpty);
                callbacks.add(goal);
              },
            ),
          ),
        ),
      );
      Future<void> press(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.byKey(const ValueKey('input-source-tc')), findsOneWidget);
      expect(find.byKey(const ValueKey('tc-instructions')), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('input-source-tc')),
        'TC-123 로그인',
      );
      await press(find.text('테스트 실행 대상'));
      await tester.enterText(
        find.byKey(const ValueKey('session-execution-target')),
        'https://qa.example.test',
      );
      await press(find.text('저장'));
      await press(find.text('스토리보드 생성'));
      expect(vm.lastTc, 'TC-123 로그인');
      expect(vm.session!.inputs['executionTarget'], 'https://qa.example.test');
      expect(callbacks, hasLength(1));
      expect(find.text('자료 확인'), findsNothing);
    },
  );

  testWidgets(
    'folder replacement drops stale evidence and retries the selected path',
    (tester) async {
      final vm = IntakeAuthor()..simulateFolderLimit = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardSources(vm, onGenerateProject: vm.openTerminal),
          ),
        ),
      );
      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press(find.text('기획 폴더 · AI 자동 매핑'));
      final generate = find.widgetWithText(FilledButton, '스토리보드 생성');
      await press(find.text('기획 폴더 선택'));
      expect(find.textContaining('폴더 자료 일부만 확인'), findsOneWidget);
      expect(tester.widget<FilledButton>(generate).onPressed, isNotNull);
      vm.pickedRoot = 'other';
      vm.rootUnavailable = true;
      await press(find.text('다른 폴더 선택'));
      expect(find.text('자료 폴더를 찾을 수 없습니다.'), findsOneWidget);
      expect(tester.widget<FilledButton>(generate).onPressed, isNull);
      vm.rootUnavailable = false;
      await press(find.text('선택한 폴더 다시 읽기 · other'));
      expect(vm.roots, ['other']);
      expect(find.text('자료 폴더를 찾을 수 없습니다.'), findsNothing);
      expect(tester.widget<FilledButton>(generate).onPressed, isNotNull);
    },
  );

  testWidgets(
    'new TC uses only selected files and a limited optional project scan can still generate',
    (tester) async {
      final vm = IntakeAuthor()..simulateFolderLimit = true;
      await vm.createSession('codex', '');
      ProjectStorySources? generated;
      Widget intake(Key key) => MaterialApp(
        home: Scaffold(
          body: StoryboardSources(
            vm,
            key: key,
            sessionMode: true,
            onGenerateProject: (snapshot, _) async => generated = snapshot,
          ),
        ),
      );
      Future<void> press(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(intake(const ValueKey('new')));
      await press('TC 파일 선택');
      expect(vm.includeTcProject, isFalse);
      await press('스토리보드 생성');
      expect(generated!.tcReferences, isNotEmpty);
      expect(generated!.categoryCounts['code'], 0);

      await press('TC가 있는 프로젝트도 탐색');
      expect(vm.includeTcProject, isTrue);
      expect(
        find.textContaining('계정 자료는 AI 작성에서 제외했습니다. 계정_2_안드로이드.md'),
        findsOneWidget,
      );
      expect(find.textContaining('폴더 자료 일부만 확인'), findsOneWidget);
      await press('스토리보드 생성');
      expect(generated!.folderScanLimited, isTrue);
      expect(vm.session!.inputs['tc']['discoverTcProject'], isTrue);

      await tester.pumpWidget(intake(const ValueKey('reopen')));
      final setting = find.byKey(const ValueKey('discover-tc-project'));
      expect(tester.widget<CheckboxListTile>(setting).value, isTrue);
      await press('TC가 있는 프로젝트도 탐색');
      expect(vm.includeTcProject, isFalse);
      expect(find.textContaining('폴더 자료 일부만 확인'), findsNothing);
      await press('스토리보드 생성');
      expect(generated!.folderScanLimited, isFalse);
      expect(generated!.tcReferences, isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected TC persists across explicit terminal handoffs without a background request',
    (tester) async {
      final vm = DelayedIntakeAuthor();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardSources(vm, onGenerateProject: vm.openTerminal),
          ),
        ),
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
      expect(vm.requests, isEmpty);
      await press('스토리보드 생성');
      await tester.pumpAndSettle();
      expect(vm.requests, hasLength(1));
      expect(find.byTooltip('local/TC.csv'), findsOneWidget);
      expect(find.text('TC.csv'), findsOneWidget);
      await press('스토리보드 생성');
      await tester.pumpAndSettle();
      expect(vm.requests, hasLength(2));
      expect(vm.calls, 0);
      expect(vm.cancels, 0);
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
        MaterialApp(
          home: Scaffold(
            body: StoryboardSources(vm, onGenerateProject: vm.openTerminal),
          ),
        ),
      );
      Future<void> press(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('QA 자료로 시작'), findsOneWidget);
      expect(find.textContaining('앱 소스코드는 선택 사항'), findsOneWidget);
      await press(find.text('TC 파일 선택'));
      expect(vm.lastTc, 'checkout/tests/TC.csv');
      expect(vm.includeTcProject, isFalse);
      await press(find.text('AI에 제공할 자료 확인'));
      final inventory = find.byType(Dialog);
      expect(
        find.descendant(of: inventory, matching: find.text('자료 목록')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inventory, matching: find.text('tc/input')),
        findsOneWidget,
      );
      await press(
        find.descendant(of: inventory, matching: find.byTooltip('닫기')),
      );
      expect(inventory, findsNothing);
      expect(find.text('TC 1'), findsOneWidget);
      expect(find.text('코드 0'), findsOneWidget);
      expect(vm.requests, isEmpty);

      await press(find.text('폴더 경로 입력'));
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
      await tester.pumpAndSettle();
      expect(vm.requests, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('tc-instructions')),
        '오류 복구 검증',
      );
      await press(find.text('스토리보드 생성'));
      expect(vm.provider, 'codex');
      expect(vm.requests, ['오류 복구 검증']);
      expect(vm.lastTc, 'TC-02 로그인 실패');
      expect(vm.terminalIntake!.documents['tc/input']!.content, 'TC-02 로그인 실패');
      expect(tester.takeException(), isNull);
    },
  );
}

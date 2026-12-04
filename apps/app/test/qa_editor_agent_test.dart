import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/repositories/ai_repository.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/qa_editor_conversation.dart';
import 'package:automated_qa_desktop/features/ai_authoring/view_models/ai_authoring_view_model.dart';
import 'package:automated_qa_desktop/features/ai_authoring/views/qa_agent_panel.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/run_review/repositories/engine_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

class _Author extends Fake implements AiRepository {
  var calls = 0, stops = 0;
  AiSettings? settings;
  Map<String, dynamic> payload = {};
  AiAnswer answer = const AiAnswer('현재 QA는 홈 화면을 확인합니다.', '', '');
  Completer<AiAnswer>? hold;
  Completer<void>? reached;
  @override
  Future<AiAnswer> generate(
    AiSettings target,
    Directory root,
    String request,
    void Function(String) progress,
  ) async {
    calls++;
    settings = target;
    payload = jsonDecode(request);
    reached?.complete();
    return hold == null ? answer : hold!.future;
  }

  @override
  Future<void> cancel() async {
    stops++;
  }
}

class _Engine extends Fake implements EngineRepository {
  final checked = <String>[];
  @override
  Future<PreparedScenario> validate(EngineSettings s, String source) async {
    checked.add(source);
    if (source == 'broken') throw const EngineException('INVALID_DOCUMENT');
    return PreparedScenario(
      settings: s,
      inputPath: '',
      reportRoot: '',
      plan: {
        'blueprint': {
          'flow': {
            'nodes': [
              {'id': 'start', 'value': source},
            ],
            'edges': [],
          },
        },
      },
    );
  }

  @override
  Future<String> exportXml(EngineSettings s, String source) async => source;
}

class _MemoryThread extends QaEditorConversation {
  _MemoryThread(Directory root)
    : super(root, 'proj', 'qa1', '프로젝트', '로그인 QA', 'claude', 'model-a');
  final items = <String, QaEditorTurn>{};
  @override
  Future<List<QaEditorTurn>> read() async => items.values.toList();
  @override
  Future<void> write(QaEditorTurn turn, {String? candidate}) async {
    items[turn.id] = turn;
  }
}

void main() {
  late Directory tmp;
  late _Author author;
  late _Engine engine;
  late AiAuthoringViewModel vm;
  var qa = 'qa1', source = '<source/>', revision = 0;
  String? node;
  QaEditorConversation thread([String provider = 'claude']) =>
      QaEditorConversation(
        tmp,
        'proj',
        qa,
        '프로젝트',
        '로그인 QA',
        provider,
        'model-a',
      );
  AiStamp stamp() =>
      AiStamp('proj', qa, revision, 0, 0, vm.settingsRevision, 0);
  Future<void> dispatch() => vm.generate(
    stamp: stamp(),
    isCurrent: (s) => s == stamp(),
    engineSettings: const EngineSettings(),
    sessions: tmp,
    source: source,
    instructions: '프로젝트 지침',
    qaPrompt: '대기 화면 확인',
    selectedNode: node,
    loadGuides: () async => {'QA-XML.md': '공용 지침'},
    contract: {'schema': {}},
  );
  Future<void> send(String text, {QaEditorTurn? restore}) => vm.sendMessage(
    text,
    dispatch,
    restore: restore,
    resolveSettings: (p, m) async =>
        AiSettings(provider: p, model: m, executable: 'fixture'),
  );
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('qa-editor-chat-');
    author = _Author();
    engine = _Engine();
    vm = AiAuthoringViewModel(author, engine);
    qa = 'qa1';
    source = '<source/>';
    revision = 0;
    node = null;
    await vm.openConversation(thread());
  });
  tearDown(() async {
    vm.dispose();
    await tmp.delete(recursive: true);
  });

  testWidgets(
    'a natural-language message opens a validated review and only explicit apply updates the editor',
    (tester) async {
      final ui = AiAuthoringViewModel(author, engine);
      final memory = _MemoryThread(tmp);
      await ui.openConversation(memory);
      Future<void> submit() => ui.generate(
        stamp: const AiStamp('proj', 'qa1', 0, 0, 0, 0, 0),
        isCurrent: (_) => true,
        engineSettings: const EngineSettings(),
        sessions: tmp,
        source: source,
        instructions: '',
        qaPrompt: '',
        selectedNode: null,
        contract: {'schema': {}},
      );
      author.answer = const AiAnswer('확인 단계를 추가했습니다.', '<reviewed/>', '');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QaAgentPanel(
              model: ui,
              projectId: 'proj',
              qaId: 'qa1',
              projectName: '프로젝트',
              qaName: '로그인 QA',
              sessions: tmp,
              provider: 'claude',
              modelId: 'model-a',
              resolveSettings: (p, m) async =>
                  AiSettings(provider: p, model: m, executable: 'fixture'),
              selectedNode: null,
              onSend: submit,
              onApply: () {
                source = ui.proposal!.answer.xml;
                ui.dismiss();
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('ai-request')), '확인 단계를 넣어줘');
      await tester.pump();
      final sendButton = find.byKey(const Key('ai-generate'));
      expect(tester.widget<IconButton>(sendButton).onPressed, isNotNull);
      await tester.tap(sendButton);
      await tester.pumpAndSettle();
      expect(author.calls, 1);
      expect(ui.turns.single.status, 'proposal', reason: ui.conversationError);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ai-request')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.text('확인 단계를 넣어줘'), findsOneWidget);
      expect(source, '<source/>');
      await tester.tap(find.text('변경 검토'));
      await tester.pumpAndSettle();
      expect(find.text('현재 원문'), findsOneWidget);
      expect(find.text('제안 XML'), findsOneWidget);
      await tester.tap(find.text('제안 XML'));
      await tester.pumpAndSettle();
      expect(find.text('<reviewed/>'), findsOneWidget);
      await tester.tap(find.byKey(const Key('qa-agent-apply')));
      await tester.pumpAndSettle();
      expect(source, '<reviewed/>');
      expect(memory.items.values.single.status, 'applied');
      await tester.pumpWidget(const SizedBox());
      ui.dispose();
    },
  );

  test('questions use the document provider and project context; history survives a fresh controller and stays scoped', () async {
    await send('무엇을 확인해?');
    expect(vm.proposal, isNull);
    expect(vm.turns.single.status, 'answered');
    expect(author.settings!.provider, 'claude');
    expect(author.settings!.allowConversationReply, true);
    expect(author.payload['editorContext'], containsPair('qaId', 'qa1'));
    expect(author.payload['projectGuideFiles'], contains('QA-XML.md'));
    final first = author.settings!.sessionId;
    await send('방금 답을 줄여줘');
    expect(author.settings!.sessionId, first);
    expect(author.payload['recentConversation'], [
      containsPair('user', '무엇을 확인해?'),
    ]);
    expect((await thread().read()).length, 2);
    final reopened = AiAuthoringViewModel(author, engine);
    await reopened.openConversation(thread());
    expect(reopened.turns.last.request, '방금 답을 줄여줘');
    reopened.dispose();
    qa = 'qa2';
    await vm.openConversation(thread());
    expect(vm.turns, isEmpty);
    qa = 'qa1';
    await vm.openConversation(thread('codex'));
    expect(vm.turns, isEmpty);
  });

  test('a persisted proposal revalidates without another provider call; prior approval cannot apply a different turn', () async {
    author.answer = const AiAnswer('노드를 바꿉니다.', '<candidate/>', '');
    await send('기대 문구를 변경해줘');
    final candidate = vm.turns.single;
    expect(source, '<source/>');
    expect(vm.proposal!.changes, isNotEmpty);
    author.answer = const AiAnswer('현재 원문을 기준으로 설명했습니다.', '', '');
    await send('원래 동작은 뭐야?');
    expect(vm.proposal, isNull);
    await send(candidate.request, restore: candidate);
    expect(author.calls, 2);
    expect(engine.checked.last, '<candidate/>');
    bool apply() {
      source = vm.proposal!.answer.xml;
      revision++;
      vm.dismiss();
      return true;
    }

    await vm.resolveMessageProposal(
      apply,
      accept: true,
      expectedTurn: 'another',
    );
    expect(source, '<source/>');
    await vm.resolveMessageProposal(
      apply,
      accept: true,
      expectedTurn: candidate.id,
    );
    expect(source, '<candidate/>');
    expect((await thread().read()).first.status, 'applied');
    await vm.undoMessage(vm.turns.first, () {
      source = '<source/>';
      revision++;
    });
    expect((await thread().read()).first.status, 'undone');
    author.answer = const AiAnswer('다른 후보', '<second/>', '');
    await send('다른 후보를 제안해');
    final rejected = vm.reviewTurn!;
    await vm.resolveMessageProposal(
      apply,
      accept: false,
      expectedTurn: rejected.id,
    );
    expect(source, '<source/>');
    expect((await thread().read()).last.status, 'dismissed');
  });

  test('source and selection changes block old proposals and a late response stays out of the newly selected QA', () async {
    author.answer = const AiAnswer('변경 제안', '<candidate/>', '');
    await send('변경');
    final turn = vm.turns.single;
    source = '<manual-edit/>';
    revision++;
    await send(turn.request, restore: turn);
    expect(author.calls, 1);
    expect(vm.proposal, isNull);
    expect(vm.conversationError, contains('바뀌'));
    source = '<source/>';
    revision++;
    node = 'start';
    await send(turn.request, restore: turn);
    expect(vm.proposal, isNull);
    expect(author.calls, 1);
    author.hold = Completer<AiAnswer>();
    author.reached = Completer<void>();
    final old = thread();
    final pending = send('다시 변경');
    await author.reached!.future;
    qa = 'qa2';
    await vm.openConversation(thread());
    author.hold!.complete(author.answer);
    await pending;
    expect(vm.turns, isEmpty);
    expect(vm.proposal, isNull);
    expect((await old.read()).last.status, 'stale');
  });

  test('cancellation drops a late response and a subsequent question can explain invalid source', () async {
    author.hold = Completer<AiAnswer>();
    author.reached = Completer<void>();
    final pending = send('변경');
    await author.reached!.future;
    await vm.cancel();
    author.hold!.complete(const AiAnswer('늦은 제안', '<late/>', ''));
    await pending;
    expect(author.stops, 1);
    expect(vm.turns.single.status, 'cancelled');
    expect(vm.proposal, isNull);
    author.hold = null;
    author.reached = null;
    source = 'broken';
    revision++;
    await send('이 파일 오류를 설명해줘');
    expect(author.payload['originalValidationError'], 'INVALID_DOCUMENT');
    expect(vm.turns.last.status, 'answered');
    expect(source, 'broken');
  });
}

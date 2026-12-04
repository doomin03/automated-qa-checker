import 'storyboard_agent_panel.dart';

import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_details.dart';
import 'storyboard_execution_target.dart';

typedef JourneySelection = ({
  String? document,
  String state,
  String journey,
  int step,
});

class ProjectJourneys extends StatefulWidget {
  const ProjectJourneys(this.authoring, {this.initialJourney = 0, super.key});
  final StoryboardAuthoring authoring;
  final int initialJourney;
  @override
  State<ProjectJourneys> createState() => _ProjectJourneysState();
}

class _ProjectJourneysState extends State<ProjectJourneys> {
  late final target = TextEditingController(
    text: widget.authoring.session?.executionTarget,
  );
  final revision = TextEditingController();
  late String platform = widget.authoring.session?.executionPlatform ?? 'web';
  String error = '', revisionStatus = '';
  bool busy = false;
  late int selected = widget.initialJourney;
  Map<String, Map<int, String>> get sourceGaps => {
    for (final s in widget.authoring.board!.sources)
      if (widget.authoring.board!.plan!.tcReferences.contains(s.reference))
        s.reference: widget.authoring.board!.plan!.unlinkedTcLines(s),
  };
  late var unlinked = sourceGaps;
  @override
  void dispose() {
    target.dispose();
    revision.dispose();
    super.dispose();
  }

  Future<void> revise() async {
    final request = await showStoryboardDetails<String>(
      context,
      title: 'AI에 초안 수정 요청',
      builder: (dialogContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          FieldCaption(
            '어떻게 바꿀까요?',
            child: TextField(
              controller: revision,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: '예: 취소 후 재시도를 별도 여정으로 추가해 줘',
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: revision,
              builder: (_, value, _) => FilledButton(
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, value.text.trim()),
                child: const Text('초안 수정'),
              ),
            ),
          ),
        ],
      ),
    );
    if (!mounted || request == null) return;
    setState(() {
      busy = true;
      error = '';
      revisionStatus = '';
    });
    try {
      final original = widget.authoring.board;
      await showStoryboardAgent(
        context,
        widget.authoring,
        request: '스토리보드 초안 변경 요청: $request',
      );
      if (mounted && original != widget.authoring.board) {
        setState(() {
          revision.clear();
          selected = 0;
          unlinked = sourceGaps;
          revisionStatus = '검토한 스토리보드 초안을 적용했습니다.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          revisionStatus = '';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate(QaJourney j) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await showStoryboardAgent(
        context,
        widget.authoring,
        request:
            '여정 ${j.name}의 $platform QA XML 후보를 drafts/에 작성하세요. 시작 대상: ${target.text}',
        journeyName: j.name,
        platform: platform,
        target: target.text,
      );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.authoring.board!,
        plan = board.plan!,
        journey = plan.journeys[selected];
    final states = {for (final s in board.states) s.key: s};
    final original = journey.sourceCase;
    final journeyNames = plan.journeys.map((j) => j.name).toSet();
    final withXml = <String>{}, withRun = <String>{};
    for (final doc in widget.authoring.documents) {
      final name = doc.storyboardJourneyName;
      if (name == null ||
          !journeyNames.contains(name) ||
          doc.source.trim().isEmpty) {
        continue;
      }
      withXml.add(name);
      if (doc.lastRun != null) withRun.add(name);
    }
    final steps = plan.journeys.fold<int>(0, (sum, j) => sum + j.steps.length);
    final links = {for (final link in plan.referenceLinks) link.url: link};
    final gaps = unlinked.entries.where((entry) => entry.value.isNotEmpty);
    const kinds = {
      'plan': '기획',
      'mockup': '목업',
      'code': '구현 코드',
      'tc': '원본 TC',
    };
    final uncited = ['plan', 'mockup', 'code']
        .where(
          (k) =>
              !journey.evidence.any((e) => plan.categories[e.reference] == k),
        )
        .map((k) => kinds[k]!);
    bool needsReview(StoryState state) =>
        state.choice == null &&
        (state.mapping!.uncertain || state.options.length != 1);
    final pending = journey.steps
        .where((k) => needsReview(states[k]!))
        .toSet()
        .length;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('여정별 QA 현황'),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(plan.goal),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text('전체 ${journeyNames.length}개 여정 · $steps단계'),
                    Text('XML 저장 ${withXml.length}/${journeyNames.length}'),
                    Text('실행 기록 ${withRun.length}/${journeyNames.length}'),
                  ],
                ),
                if (!widget.authoring.hasLinkedQa)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: busy ? null : revise,
                      label: const Text('AI에 초안 수정 요청'),
                    ),
                  )
                else
                  const Text('이 스토리보드로 QA가 생성되어 AI 초안 수정이 종료되었습니다.'),
                if (revisionStatus.isNotEmpty) Text(revisionStatus),
                StoryboardDetailTile(
                  icon: Icons.folder_open_outlined,
                  title:
                      '사용한 자료 ${board.sources.length} / 후보 ${plan.available}',
                  onTap: busy
                      ? null
                      : () => showStoryboardDetails<void>(
                          context,
                          title: '사용한 자료',
                          builder: (_) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 14,
                            children: [
                              if (widget.authoring.session?.guidance
                                  case final guide?
                                  when guide.mode != 'none') ...[
                                _DetailText(
                                  guide.mode == 'internal'
                                      ? '프로젝트 지침 · ${guide.reference}'
                                      : '외부 지침서 · ${guide.reference}',
                                  guide.content,
                                ),
                                const Divider(),
                              ],
                              for (final s in board.sources.where(
                                (s) => !links.containsKey(s.reference),
                              ))
                                _DetailText(
                                  kinds[plan.categories[s.reference] ??
                                          s.role] ??
                                      '문서',
                                  s.reference,
                                ),
                              for (final link in links.values)
                                _DetailText(
                                  '${kinds[link.category] ?? '문서'} · ${link.hasExcerpt ? '발췌문 포함' : '링크만 기록'}',
                                  link.url,
                                ),
                            ],
                          ),
                        ),
                ),
                if (plan.questions.isNotEmpty || gaps.isNotEmpty)
                  StoryboardDetailTile(
                    icon: Icons.fact_check_outlined,
                    title: '검토할 항목',
                    subtitle: [
                      if (plan.questions.isNotEmpty)
                        '확인 질문 ${plan.questions.length}개',
                      if (gaps.isNotEmpty)
                        '미연결 원문 ${gaps.fold<int>(0, (total, entry) => total + entry.value.length)}행',
                    ].join(' · '),
                    onTap: busy
                        ? null
                        : () => showStoryboardDetails<void>(
                            context,
                            title: '검토할 항목',
                            builder: (_) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 18,
                              children: [
                                if (plan.questions.isNotEmpty)
                                  _DetailText(
                                    '확인 질문',
                                    plan.questions.join('\n\n'),
                                  ),
                                for (final entry in gaps)
                                  _DetailText(
                                    '원본 TC 대조 · ${entry.key}',
                                    entry.value.entries
                                        .map((e) => '${e.key}행　${e.value}')
                                        .join('\n'),
                                  ),
                              ],
                            ),
                          ),
                  ),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        journey.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (plan.journeys.length > 1)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () async {
                                final index = await showStoryboardDetails<int>(
                                  context,
                                  title: '여정 선택',
                                  builder: (dialogContext) => Column(
                                    children: [
                                      for (final (i, j)
                                          in plan.journeys.indexed)
                                        ListTile(
                                          title: Text(j.name),
                                          subtitle: Text(
                                            '단계 ${j.steps.length}개',
                                          ),
                                          selected: i == selected,
                                          trailing: i == selected
                                              ? const Icon(Icons.check)
                                              : null,
                                          onTap: () =>
                                              Navigator.pop(dialogContext, i),
                                        ),
                                    ],
                                  ),
                                );
                                if (mounted && index != null) {
                                  setState(() {
                                    selected = index;
                                    error = '';
                                  });
                                }
                              },
                        child: const Text('여정 선택'),
                      ),
                  ],
                ),
                if (original == null && plan.tcReferences.isNotEmpty)
                  const Text('AI 추가 제안'),
                if (original != null || plan.categories.isNotEmpty)
                  StoryboardDetailTile(
                    icon: Icons.article_outlined,
                    title: original == null ? '여정 근거 보기' : '원본 TC와 근거 보기',
                    subtitle: [
                      if (original != null) original.id,
                      '인용 ${journey.evidence.length}개',
                    ].join(' · '),
                    onTap: busy
                        ? null
                        : () => showStoryboardDetails<void>(
                            context,
                            title: original == null ? '여정 근거' : '원본 TC와 근거',
                            subtitle: journey.name,
                            builder: (_) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 16,
                              children: [
                                if (original != null) ...[
                                  _DetailText(original.id, original.reference),
                                  if (original.precondition
                                      case final condition?)
                                    _DetailText('사전 조건', condition),
                                  _DetailText(
                                    '원본 절차',
                                    [
                                      for (final (i, step)
                                          in original.procedure.indexed)
                                        '${i + 1}. $step',
                                    ].join('\n'),
                                  ),
                                  _DetailText('기대 결과', original.expected),
                                  _DetailText('원문 발췌', original.excerpt),
                                ],
                                if (journey.evidence.isNotEmpty &&
                                    original != null)
                                  const Divider(),
                                for (final e in journey.evidence)
                                  _DetailText(
                                    '${kinds[plan.categories[e.reference]] ?? '문서'} · ${e.reference}',
                                    e.quote,
                                  ),
                                if (plan.categories.isNotEmpty &&
                                    uncited.isNotEmpty)
                                  Text('연결된 인용 없음 · ${uncited.join(', ')}'),
                              ],
                            ),
                          ),
                  ),
                Text(
                  '여정 단계 ${journey.steps.length}개',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Column(
                  children: [
                    for (final (i, key) in journey.steps.indexed)
                      ListTile(
                        leading: Text('${i + 1}'),
                        title: Text(
                          '${states[key]!.screen} / ${states[key]!.state}',
                        ),
                        subtitle: Text(
                          original == null
                              ? '${states[key]!.mapping!.feature} · ${states[key]!.transition}'
                              : '원본 절차 · ${original.procedure[i]}\n${states[key]!.mapping!.feature} · ${states[key]!.transition}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: busy
                            ? null
                            : () => Navigator.pop<JourneySelection>(context, (
                                document: null,
                                state: key,
                                journey: journey.name,
                                step: i,
                              )),
                      ),
                  ],
                ),
                if (pending > 0)
                  Text(
                    '근거 검토가 필요한 상태 $pending개가 있습니다. 해당 단계를 열어 기대 결과를 선택하세요.',
                  ),
                const Divider(),
                StoryboardExecutionTarget(
                  platform: platform,
                  controller: target,
                  enabled: !busy,
                  onPlatform: (value) => setState(() {
                    platform = value;
                    target.clear();
                  }),
                ),
                if (error.isNotEmpty)
                  SelectableText(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: target,
            builder: (_, value, _) => FilledButton(
              onPressed: busy || pending > 0 || value.text.trim().isEmpty
                  ? null
                  : () => generate(journey),
              child: const Text('터미널에서 여정 QA 작성'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailText extends StatelessWidget {
  const _DetailText(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      SelectableText(value),
    ],
  );
}

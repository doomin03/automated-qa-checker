import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';

class ProjectJourneys extends StatefulWidget {
  const ProjectJourneys(this.authoring, {this.initialJourney = 0, super.key});
  final StoryboardAuthoring authoring;
  final int initialJourney;
  @override
  State<ProjectJourneys> createState() => _ProjectJourneysState();
}

class _ProjectJourneysState extends State<ProjectJourneys> {
  final target = TextEditingController();
  final revision = TextEditingController();
  String platform = 'web', error = '', revisionStatus = '';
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
    setState(() {
      busy = true;
      error = '';
      revisionStatus = '';
    });
    try {
      await widget.authoring.reviseProject(revision.text, () => mounted, (
        text,
      ) {
        if (mounted) setState(() => revisionStatus = text);
      });
      if (mounted) {
        setState(() {
          revision.clear();
          selected = 0;
          unlinked = sourceGaps;
          revisionStatus = '수정한 초안을 저장했습니다.';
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
      final id = await widget.authoring.generateJourney(
        j,
        platform,
        target.text,
        () => mounted,
      );
      if (mounted) {
        Navigator.pop(context, (document: id, state: j.steps.first));
      }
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
    final links = {for (final link in plan.referenceLinks) link.url: link};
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
        title: const Text('AI가 설계한 QA 흐름'),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(plan.goal),
                if (!widget.authoring.hasLinkedQa)
                  ExpansionTile(
                    title: const Text('AI에 초안 수정 요청'),
                    children: [
                      FieldCaption(
                        '어떻게 바꿀까요?',
                        child: TextField(
                          controller: revision,
                          enabled: !busy,
                          minLines: 1,
                          maxLines: 4,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: '예: 취소 후 재시도를 별도 여정으로 추가해 줘',
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton(
                          onPressed: busy || revision.text.trim().isEmpty
                              ? null
                              : revise,
                          child: const Text('초안 수정'),
                        ),
                      ),
                      if (revisionStatus.isNotEmpty) Text(revisionStatus),
                    ],
                  )
                else
                  const Text('이 스토리보드로 QA가 생성되어 AI 초안 수정이 종료되었습니다.'),
                ExpansionTile(
                  title: Text(
                    '사용한 자료 ${board.sources.length} / 후보 ${plan.available}',
                  ),
                  children: [
                    if (widget.authoring.session?.guidance case final guide?
                        when guide.mode != 'none')
                      ExpansionTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(
                          guide.mode == 'internal'
                              ? '적용한 프로젝트 지침'
                              : '적용한 외부 지침서',
                        ),
                        subtitle: Text(guide.reference),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          12,
                        ),
                        children: [SelectableText(guide.content)],
                      ),
                    for (final s in board.sources.where(
                      (s) => !links.containsKey(s.reference),
                    ))
                      ListTile(title: SelectableText(s.reference)),
                    for (final link in links.values)
                      ListTile(
                        leading: const Icon(Icons.link),
                        title: SelectableText(link.url),
                        subtitle: Text(
                          '${kinds[link.category] ?? '문서'} · ${link.hasExcerpt ? '발췌문 포함' : '링크만 기록'}',
                        ),
                      ),
                  ],
                ),
                if (plan.questions.isNotEmpty)
                  ExpansionTile(
                    title: Text('확인할 항목 ${plan.questions.length}'),
                    children: [
                      for (final q in plan.questions)
                        ListTile(title: SelectableText(q)),
                    ],
                  ),
                for (final entry in unlinked.entries.where(
                  (e) => e.value.isNotEmpty,
                ))
                  ExpansionTile(
                    title: Text('원본 TC 대조 · 연결되지 않은 내용 ${entry.value.length}행'),
                    subtitle: Text(entry.key),
                    children: [
                      for (final line in entry.value.entries.take(8))
                        ListTile(
                          title: SelectableText('${line.key}행　${line.value}'),
                        ),
                      if (entry.value.length > 8)
                        ExpansionTile(
                          title: const Text('나머지 원문 확인'),
                          children: [
                            SelectableText(
                              entry.value.entries
                                  .skip(8)
                                  .map((e) => '${e.key}행　${e.value}')
                                  .join('\n'),
                            ),
                          ],
                        ),
                    ],
                  ),
                DropdownButtonFormField<int>(
                  key: ObjectKey(plan),
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'QA 흐름'),
                  items: [
                    for (final (i, j) in plan.journeys.indexed)
                      DropdownMenuItem(
                        value: i,
                        child: Text(j.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (i) => setState(() {
                          selected = i!;
                          error = '';
                        }),
                ),
                if (original != null)
                  ExpansionTile(
                    title: Text('기존 TC · ${original.id}'),
                    subtitle: Text(original.reference),
                    children: [
                      ListTile(
                        title: const Text('원본 절차와 기대 결과'),
                        subtitle: SelectableText(original.excerpt),
                      ),
                    ],
                  )
                else if (plan.tcReferences.isNotEmpty)
                  const Text('AI 추가 제안'),
                if (plan.categories.isNotEmpty)
                  ExpansionTile(
                    title: Text('연결된 근거 ${journey.evidence.length}개'),
                    children: [
                      for (final e in journey.evidence)
                        ListTile(
                          title: Text(
                            '${kinds[plan.categories[e.reference]] ?? '문서'} · ${e.reference}',
                          ),
                          subtitle: SelectableText(e.quote),
                        ),
                      if (uncited.isNotEmpty)
                        ListTile(
                          title: Text('연결된 인용 없음 · ${uncited.join(', ')}'),
                        ),
                    ],
                  ),
                ExpansionTile(
                  key: ObjectKey(journey),
                  title: Text('여정 단계 ${journey.steps.length}개'),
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
                            : () => Navigator.pop(context, (
                                document: null,
                                state: key,
                              )),
                      ),
                  ],
                ),
                if (pending > 0)
                  Text(
                    '근거 검토가 필요한 상태 $pending개가 있습니다. 해당 단계를 열어 기대 결과를 선택하세요.',
                  ),
                const Divider(),
                DropdownButtonFormField<String>(
                  initialValue: platform,
                  decoration: const InputDecoration(labelText: '대상 플랫폼'),
                  items: [
                    for (final p in const ['web', 'android', 'ios'])
                      DropdownMenuItem(value: p, child: Text(p)),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          platform = v!;
                          target.clear();
                        }),
                ),
                FieldCaption(
                  platform == 'web' ? '실행 URL' : '앱 식별자',
                  child: TextField(
                    controller: target,
                    enabled: !busy,
                    onChanged: (_) => setState(() {}),
                  ),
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
          FilledButton(
            onPressed: busy || pending > 0 || target.text.trim().isEmpty
                ? null
                : () => generate(journey),
            child: const Text('흐름 전체를 QA로 생성'),
          ),
        ],
      ),
    );
  }
}

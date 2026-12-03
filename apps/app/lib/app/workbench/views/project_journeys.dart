import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';

class ProjectJourneys extends StatefulWidget {
  const ProjectJourneys(this.authoring, {super.key});
  final StoryboardAuthoring authoring;
  @override
  State<ProjectJourneys> createState() => _ProjectJourneysState();
}

class _ProjectJourneysState extends State<ProjectJourneys> {
  final target = TextEditingController();
  String platform = 'web', error = '';
  bool busy = false;
  int selected = 0;
  @override
  void dispose() {
    target.dispose();
    super.dispose();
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
        Navigator.pop(context, (document: id, state: null as String?));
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
                ExpansionTile(
                  title: Text(
                    '사용한 자료 ${board.sources.length} / 후보 ${plan.available}',
                  ),
                  children: [
                    for (final s in board.sources)
                      ListTile(title: SelectableText(s.reference)),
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
                DropdownButtonFormField<int>(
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
                for (final (i, key) in journey.steps.indexed)
                  ListTile(
                    leading: Text('${i + 1}'),
                    title: Text(
                      '${states[key]!.screen} / ${states[key]!.state}',
                    ),
                    subtitle: Text(
                      '${states[key]!.mapping!.feature} · ${states[key]!.transition}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy
                        ? null
                        : () => Navigator.pop(context, (
                            document: null as String?,
                            state: key,
                          )),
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

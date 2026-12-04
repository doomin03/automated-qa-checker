import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/item_picker.dart';
import '../../interactive_terminal/views/voice_plan_terminal.dart';
import '../models/voice_qa_plan.dart';
import '../../project_workspace/view_models/workspace_view_model.dart';
import '../services/android_inspector_service.dart';
import '../services/voice_playback_service.dart';
import '../services/voice_qa_store.dart';
import '../view_models/android_inspector_view_model.dart';
import '../view_models/voice_qa_view_model.dart';

Future<void> showVoiceQaDialog(
  BuildContext context, {
  required AndroidInspectorViewModel inspector,
  String tc = '',
  String name = '',
}) async {
  final root = inspector.workspace.projectPath(inspector.projectId);
  if (root == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('음성 자료를 보관할 프로젝트 폴더를 먼저 연결하세요.')),
    );
    return;
  }
  final workspace = context.read<WorkspaceViewModel>();
  final project = workspace.workspace.projects
      .where((p) => p.id == inspector.projectId)
      .firstOrNull;
  final sessionId = workspace.projectId == project?.id
      ? workspace.qa?.sessionId
      : null;
  final profile = sessionId == null
      ? null
      : project?.session(sessionId)?.profile;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ChangeNotifierProvider(
      create: (_) => VoiceQaViewModel(
        VoiceQaStore(root),
        inspector.service,
        VoicePlaybackService(),
        serial: inspector.serial,
      ),
      child: VoiceQaDialog(
        projectId: inspector.projectId,
        agentProvider: profile?.provider ?? project?.agentProvider,
        agentModel: profile?.model,
        chooseProvider: (provider) =>
            workspace.chooseProjectAgent(inspector.projectId, provider),
        package: inspector.package,
        name: name,
        tc: tc,
        selector: inspector.selected,
        field: inspector.observationField,
        expected: inspector.expected,
      ),
    ),
  );
}

class VoiceQaDialog extends StatefulWidget {
  const VoiceQaDialog({
    super.key,
    required this.package,
    required this.projectId,
    this.agentProvider,
    this.agentModel,
    this.chooseProvider,
    this.tc = '',
    this.name = '',
    this.expected = '',
    this.selector,
    this.field = AndroidTextField.visibleText,
  });
  final String projectId, package, tc, name, expected;
  final String? agentProvider, agentModel;
  final Future<bool> Function(String)? chooseProvider;
  final AndroidTextField field;
  final AndroidSelector? selector;
  @override
  State<VoiceQaDialog> createState() => _VoiceQaDialogState();
}

class _VoiceQaDialogState extends State<VoiceQaDialog> {
  late final name = TextEditingController(text: widget.name),
      tc = TextEditingController(text: widget.tc),
      package = TextEditingController(text: widget.package);
  List<VoiceStep> steps = [];
  String id = newVoiceId(), error = '', notice = '';
  VoiceQaPlan? saved;
  bool busy = false, dirty = false;

  @override
  void dispose() {
    name.dispose();
    tc.dispose();
    package.dispose();
    super.dispose();
  }

  void changed() => setState(() {
    dirty = true;
    notice = '';
    error = '';
  });
  VoiceQaPlan snapshot() => VoiceQaPlan.read(
    VoiceQaPlan(
      id,
      name.text.trim(),
      tc.text.trim(),
      package.text.trim(),
      steps,
    ).toJson(),
  );
  void loadPlan(VoiceQaPlan plan) {
    setState(() {
      id = plan.id;
      saved = plan;
      name.text = plan.name;
      tc.text = plan.tc;
      package.text = plan.package;
      steps = List.of(plan.steps);
      dirty = false;
      error = '';
      notice = '';
    });
  }

  Future<void> work(Future<void> Function(VoiceQaViewModel) action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = notice = '';
    });
    try {
      await action(context.read<VoiceQaViewModel>());
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> mayReplace() async =>
      !dirty ||
      await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('작성 중인 변경을 닫을까요?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('계속 편집'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('변경 닫기'),
                ),
              ],
            ),
          ) ==
          true;

  Future<void> plans(VoiceQaViewModel vm) async {
    final list = await vm.listPlans();
    if (!mounted) return;
    if (list.plans.isEmpty) {
      setState(
        () => notice = list.invalid.isEmpty
            ? '이 프로젝트에 저장된 음성 계획이 없습니다.'
            : '형식을 확인할 계획 파일 · ${list.invalid.join(', ')}',
      );
      return;
    }
    final index = await pickListItem(
      context,
      title: '저장된 음성 계획',
      labels: [
        for (final p in list.plans)
          '${p.name}${p.tc.isEmpty ? '' : ' · ${p.tc}'}',
      ],
      selected: list.plans.indexWhere((p) => p.id == id),
      searchLabel: '계획 이름·TC 검색',
    );
    if (index == null || !mounted || !await mayReplace() || !mounted) return;
    loadPlan(list.plans[index]);
    if (list.invalid.isNotEmpty) {
      setState(() => notice = '형식을 확인할 계획 파일 · ${list.invalid.join(', ')}');
    }
  }

  Future<void> save(VoiceQaViewModel vm) async {
    final plan = snapshot();
    await vm.savePlan(plan, previous: saved);
    if (mounted) {
      loadPlan(plan);
      setState(() => notice = '프로젝트에 저장했습니다.');
    }
  }

  Future<void> terminal(VoiceQaViewModel vm) async {
    final before = await vm.readPlan(id);
    if (!mounted) return;
    if (saved?.canonical != before.canonical) {
      loadPlan(before);
      setState(() => notice = '최근 저장된 계획을 읽었습니다. 내용을 확인하고 터미널을 여세요.');
      return;
    }
    await showVoicePlanTerminal(
      context,
      projectId: widget.projectId,
      initialProvider: widget.agentProvider,
      initialModel: widget.agentModel,
      chooseProvider: widget.chooseProvider,
      plan: before.toJson(),
      voice: vm,
      apply: (updated) async {
        final value = VoiceQaPlan.read(updated);
        final previous = saved;
        if (previous == null || value.id != before.id) {
          throw const FormatException('선택한 음성 계획의 ID를 유지하세요.');
        }
        await vm.savePlan(value, previous: previous);
        if (mounted) loadPlan(value);
      },
    );
  }

  Future<void> append(VoiceStep? value) async {
    if (value == null || !mounted) return;
    if (steps.length >= 64) {
      throw const FormatException('한 계획에 최대 64단계를 추가할 수 있습니다.');
    }
    steps.add(value);
    changed();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<VoiceQaViewModel>(), locked = busy || vm.running;
    final canRun = !locked && !dirty && saved != null;
    return PopScope(
      canPop: !locked && !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !locked && await mayReplace() && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: AlertDialog(
        title: const Text('음성 QA'),
        scrollable: true,
        content: SizedBox(
          width: 610,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: locked ? null : () => work(plans),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('계획 열기'),
                  ),
                  if (saved != null)
                    TextButton.icon(
                      onPressed: locked
                          ? null
                          : () async {
                              if (await mayReplace() && mounted) {
                                setState(() {
                                  id = newVoiceId();
                                  saved = null;
                                  dirty = false;
                                  steps = [];
                                  name.text = widget.name;
                                  tc.text = widget.tc;
                                  package.text = widget.package;
                                  notice = error = '';
                                });
                              }
                            },
                      icon: const Icon(Icons.add),
                      label: const Text('새 계획'),
                    ),
                ],
              ),
              TextField(
                controller: name,
                enabled: !locked,
                onChanged: (_) => changed(),
                decoration: const InputDecoration(labelText: '검사 이름'),
              ),
              TextField(
                controller: tc,
                enabled: !locked,
                onChanged: (_) => changed(),
                decoration: const InputDecoration(
                  labelText: '연결할 TC 또는 여정 단계 (선택)',
                ),
              ),
              TextField(
                controller: package,
                enabled: !locked,
                onChanged: (_) => changed(),
                decoration: const InputDecoration(labelText: '대상 앱 패키지명'),
              ),
              if (vm.emulator) ...[
                const Text(
                  '발화를 실행하면 선택한 에뮬레이터에 임시 Android SDK 검사 앱을 설치합니다. 녹음 안내가 나타나면 대상 앱의 마이크를 켜세요. 전체 발화 수신 뒤 화면 결과를 확인합니다.',
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: locked
                        ? null
                        : () => work((v) async {
                            final active = await v.checkEmulatorRecording(
                              package.text.trim(),
                            );
                            if (mounted) {
                              setState(
                                () => notice = active
                                    ? '대상 앱이 마이크를 사용 중입니다.'
                                    : '선택한 앱이 마이크를 단독으로 사용 중인지 확인할 수 없습니다.',
                              );
                            }
                          }),
                    icon: const Icon(Icons.mic_outlined),
                    label: const Text('녹음 상태 확인'),
                  ),
                ),
              ] else
                const Text(
                  '앱에서 녹음을 시작하고 PC 스피커를 기기 마이크 가까이에 두세요. 발화와 침묵 뒤 화면에 나타나는 결과를 대조합니다.',
                ),
              if (steps.isNotEmpty)
                for (final (i, step) in steps.indexed)
                  Row(
                    children: [
                      Expanded(child: Text('${i + 1}. ${step.label}')),
                      IconButton(
                        onPressed: locked
                            ? null
                            : () {
                                steps.removeAt(i);
                                changed();
                              },
                        tooltip: '${i + 1}단계 삭제',
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: locked
                        ? null
                        : () => work(
                            (vm) async => append(await vm.pickFixture()),
                          ),
                    icon: const Icon(Icons.audio_file_outlined),
                    label: const Text('발화 WAV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: locked
                        ? null
                        : () => work((vm) async {
                            final text = await _phraseDialog(context);
                            if (text != null && mounted) {
                              await append(await vm.synthesize(text));
                            }
                          }),
                    icon: const Icon(Icons.record_voice_over_outlined),
                    label: const Text('한국어 문장으로 발화 만들기'),
                  ),
                  OutlinedButton.icon(
                    onPressed: locked
                        ? null
                        : () => work(
                            (_) async => append(await _silenceDialog(context)),
                          ),
                    icon: const Icon(Icons.timer_outlined),
                    label: const Text('침묵'),
                  ),
                  OutlinedButton.icon(
                    onPressed: locked
                        ? null
                        : () => work(
                            (_) async =>
                                append(await _observeDialog(context, widget)),
                          ),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('화면 확인'),
                  ),
                ],
              ),
              if (vm.serial == null)
                const Text('기기를 선택하면 저장한 계획을 실행할 수 있습니다.')
              else
                Text('실행 기기 · ${vm.serial}'),
              if (vm.running) ...[
                const LinearProgressIndicator(),
                Text(vm.stopping ? '중단 중…' : vm.progress),
              ],
              if (vm.result.isNotEmpty &&
                  !dirty &&
                  vm.observedPlan == saved?.canonical)
                Text(vm.result),
              if (vm.receiptPath.isNotEmpty &&
                  !dirty &&
                  vm.observedPlan == saved?.canonical)
                SelectableText(vm.receiptPath),
              if (notice.isNotEmpty) Text(notice),
              if (error.isNotEmpty)
                SelectableText(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (saved != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: canRun ? () => work(terminal) : null,
                    icon: const Icon(Icons.terminal),
                    label: const Text('에이전트 터미널'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: locked
                ? null
                : () async {
                    if (await mayReplace() && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
            child: const Text('닫기'),
          ),
          OutlinedButton(
            onPressed: locked || !dirty ? null : () => work(save),
            child: const Text('계획 저장'),
          ),
          if (vm.running)
            FilledButton(
              onPressed: vm.stopping ? null : vm.stop,
              child: const Text('중단'),
            )
          else
            FilledButton(
              onPressed: canRun && vm.serial != null
                  ? () => work((v) => v.run(saved!))
                  : null,
              child: const Text('음성 검사 실행'),
            ),
        ],
      ),
    );
  }
}

Future<String?> _phraseDialog(BuildContext context) {
  var text = '';
  return showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (_, refresh) => AlertDialog(
        title: const Text('한국어 발화 만들기'),
        content: TextField(
          autofocus: true,
          maxLength: 300,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: '기기에 들려줄 문장'),
          onChanged: (value) => refresh(() => text = value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: text.isEmpty ? null : () => Navigator.pop(dialog, text),
            child: const Text('WAV 생성'),
          ),
        ],
      ),
    ),
  );
}

Future<VoiceSilence?> _silenceDialog(BuildContext context) async {
  var text = '2';
  return showDialog<VoiceSilence>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (_, refresh) {
        final value = double.tryParse(text);
        final ms = value != null && value.isFinite && value > 0 && value <= 60
            ? (value * 1000).round()
            : 0;
        return AlertDialog(
          title: const Text('침묵 시간'),
          content: TextFormField(
            initialValue: text,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: '대기할 시간 (초)',
              helperText: '0.001~60초',
            ),
            onChanged: (v) => refresh(() => text = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: ms > 0
                  ? () => Navigator.pop(dialog, VoiceSilence(ms))
                  : null,
              child: const Text('단계 추가'),
            ),
          ],
        );
      },
    ),
  );
}

Future<VoiceObserve?> _observeDialog(
  BuildContext context,
  VoiceQaDialog source,
) async {
  var strategy =
          source.selector?.strategy ?? AndroidSelectorStrategy.accessibilityId,
      field = source.field,
      selector = source.selector?.value ?? '',
      expected = source.expected,
      absent = false;
  return showDialog<VoiceObserve>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (_, refresh) => AlertDialog(
        scrollable: true,
        title: const Text('화면 확인 단계'),
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final kind in AndroidSelectorStrategy.values)
                    ChoiceChip(
                      label: Text(
                        kind == AndroidSelectorStrategy.id
                            ? '리소스 ID'
                            : '접근성 ID',
                      ),
                      selected: strategy == kind,
                      onSelected: (_) => refresh(() => strategy = kind),
                    ),
                ],
              ),
              TextFormField(
                initialValue: selector,
                decoration: const InputDecoration(labelText: '화면 요소의 고유 ID'),
                onChanged: (v) => refresh(() => selector = v),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final f in AndroidTextField.values)
                    ChoiceChip(
                      label: Text(f.label),
                      selected: field == f,
                      onSelected: (_) => refresh(() => field = f),
                    ),
                ],
              ),
              TextFormField(
                initialValue: expected,
                decoration: const InputDecoration(labelText: '원본 TC의 기대 문구'),
                onChanged: (v) => refresh(() => expected = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('앞에서 확인한 요소가 사라짐'),
                value: absent,
                onChanged: (v) => refresh(() => absent = v ?? false),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: selector.trim().isEmpty || expected.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    dialog,
                    VoiceObserve(
                      (strategy: strategy, value: selector),
                      field,
                      expected,
                      absent: absent,
                    ),
                  ),
            child: const Text('단계 추가'),
          ),
        ],
      ),
    ),
  );
}

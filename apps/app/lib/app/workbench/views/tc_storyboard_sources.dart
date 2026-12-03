import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import '../view_models/storyboard_authoring.dart';

class TcStoryboardSources extends StatefulWidget {
  const TcStoryboardSources(this.authoring, {super.key, required this.onBusy});
  final StoryboardAuthoring authoring;
  final ValueChanged<bool> onBusy;

  @override
  State<TcStoryboardSources> createState() => _TcStoryboardSourcesState();
}

class _TcStoryboardSourcesState extends State<TcStoryboardSources> {
  static const defaultGoal = '원본 TC 순서와 기대 결과에 맞춰 화면과 사용자 흐름을 연결해 주세요.';
  static const kindNames = {
    'tc': 'TC',
    'plan': '기획',
    'mockup': '목업',
    'code': '코드',
  };
  final tcText = TextEditingController();
  final instructions = TextEditingController();
  final rootInput = TextEditingController();
  final extraRoots = <String>[];
  String? tcFile;
  bool pasting = false, busy = false;
  bool generating = false;
  int generation = 0;
  Future<void>? cancelRequest;
  String progress = '', error = '', notice = '';
  ProjectStorySources? sources;

  bool get hasInput => pasting ? tcText.text.trim().isNotEmpty : tcFile != null;

  @override
  void dispose() {
    tcText.dispose();
    instructions.dispose();
    rootInput.dispose();
    super.dispose();
  }

  Future<void> perform(String status, Future<void> Function() work) async {
    if (busy) return;
    widget.onBusy(true);
    setState(() {
      busy = true;
      error = '';
      notice = '';
      progress = status;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = '';
        });
        widget.onBusy(false);
      }
    }
  }

  Future<void> collect() async {
    if (!hasInput) return;
    setState(() => progress = '로컬 TC와 참조 자료를 찾는 중…');
    final snapshot = await widget.authoring.collectTcSources(
      roots: List.of(extraRoots),
      tcText: pasting ? tcText.text : null,
      tcFile: pasting ? null : tcFile,
    );
    if (mounted) setState(() => sources = snapshot);
  }

  Future<void> pickTc() => perform('TC 파일 선택 중…', () async {
    final path = await widget.authoring.chooseTcFile();
    if (path == null || !mounted) return;
    setState(() {
      tcFile = path;
      pasting = false;
      sources = null;
    });
    await collect();
  });

  Future<void> addRoot({bool browse = false}) =>
      perform('참조 폴더 확인 중…', () async {
        final path = browse
            ? await widget.authoring.chooseSourceRoot()
            : rootInput.text.trim();
        if (path == null ||
            path.isEmpty ||
            !mounted ||
            extraRoots.contains(path)) {
          return;
        }
        setState(() {
          extraRoots.add(path);
          rootInput.clear();
          sources = null;
        });
        await collect();
      });

  Future<void> removeRoot(String path) => perform('참조 폴더 확인 중…', () async {
    setState(() {
      extraRoots.remove(path);
      sources = null;
    });
    await collect();
  });

  Future<void> generate() => perform('AI 연결을 확인하는 중…', () async {
    final snapshot = sources!;
    final vm = widget.authoring;
    await vm.selectProvider(vm.provider);
    if (!mounted) return;
    final goal = instructions.text.trim();
    final ticket = ++generation;
    bool active() => mounted && generation == ticket;
    cancelRequest = null;
    setState(() => generating = true);
    try {
      await vm.draftProject(
        snapshot,
        goal.isEmpty ? defaultGoal : goal,
        active,
        (message) {
          if (active()) setState(() => progress = message);
        },
      );
    } catch (_) {
      if (active()) rethrow;
    } finally {
      // Wait for the owned process cleanup before another CLI request can begin.
      await cancelRequest;
      if (mounted) setState(() => generating = false);
    }
  });

  void stop() {
    if (!generating || cancelRequest != null) return;
    generation++;
    setState(() {
      generating = false;
      progress = 'AI 생성을 중단하는 중…';
    });
    cancelRequest = _cancelDraft();
  }

  Future<void> _cancelDraft() async {
    try {
      await widget.authoring.cancelDraft();
      if (mounted) {
        setState(() => notice = '생성을 중단했습니다. 확인한 자료로 다시 시작할 수 있습니다.');
      }
    } catch (e) {
      if (mounted) setState(() => error = 'AI 생성 중단 확인 실패 · $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = sources;
    final counts = snapshot?.categoryCounts;
    final missing = [
      for (final kind in ['plan', 'mockup', 'code'])
        if (counts != null && (counts[kind] ?? 0) == 0) kindNames[kind]!,
    ];
    final provider = widget.authoring.provider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : pickTc,
              icon: const Icon(Icons.note_add_outlined),
              label: Text(tcFile == null ? 'TC 파일 선택' : 'TC 파일 변경'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      pasting = !pasting;
                      sources = null;
                      error = '';
                    }),
              child: Text(pasting ? '파일 입력으로' : 'TC 직접 입력'),
            ),
          ],
        ),
        if (pasting)
          FieldCaption(
            'TC 원문',
            child: TextField(
              key: const ValueKey('input-source-tc'),
              controller: tcText,
              enabled: !busy,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: 'TC ID, 조건, 절차, 기대 결과를 붙여넣으세요.',
              ),
              onChanged: (_) => setState(() {
                sources = null;
                error = '';
              }),
            ),
          )
        else if (tcFile != null)
          SelectableText(tcFile!)
        else
          const Text('프로젝트 안의 TC 파일을 선택하면 주변 기획서·목업·코드 후보를 함께 찾습니다.'),
        if (snapshot != null) ...[
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final kind in kindNames.entries)
                Text('${kind.value} ${counts?[kind.key] ?? 0}'),
            ],
          ),
          if (missing.isNotEmpty)
            Text(
              '아직 찾지 못한 자료 · ${missing.join(', ')}. 다른 폴더를 연결하거나 현재 자료로 초안을 만들 수 있습니다.',
            ),
          ExpansionTile(
            title: const Text('AI에 제공할 자료 확인'),
            initiallyExpanded: false,
            children: [
              for (final path in snapshot.roots)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_outlined),
                  title: SelectableText(path),
                ),
              SizedBox(
                height: 160,
                child: ListView.builder(
                  itemCount:
                      snapshot.documents.length + snapshot.skipped.length,
                  itemBuilder: (context, index) => Text(
                    index < snapshot.documents.length
                        ? snapshot.documents.keys.elementAt(index)
                        : snapshot.skipped[index - snapshot.documents.length],
                  ),
                ),
              ),
            ],
          ),
        ],
        ExpansionTile(
          title: const Text('참조 폴더 추가'),
          subtitle: Text(
            pasting && extraRoots.isEmpty
                ? '붙여넣은 TC에 연결할 프로젝트 폴더'
                : '기획·목업·코드가 서로 다른 위치에 있을 때',
          ),
          childrenPadding: const EdgeInsets.only(bottom: 12),
          children: [
            for (final path in extraRoots)
              ListTile(
                title: SelectableText(path),
                trailing: IconButton(
                  tooltip: '참조 폴더 제거',
                  onPressed: busy ? null : () => removeRoot(path),
                  icon: const Icon(Icons.close),
                ),
              ),
            FieldCaption(
              '로컬 폴더 경로',
              child: TextField(
                key: const ValueKey('tc-root-path'),
                controller: rootInput,
                enabled: !busy,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => addRoot(),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : () => addRoot(browse: true),
                  child: const Text('폴더 찾아보기'),
                ),
                TextButton(
                  onPressed: busy || rootInput.text.trim().isEmpty
                      ? null
                      : () => addRoot(),
                  child: const Text('경로 추가'),
                ),
              ],
            ),
          ],
        ),
        FieldCaption(
          '작성 AI',
          child: DropdownButtonFormField<String>(
            key: ValueKey('tc-provider-$provider'),
            initialValue: provider,
            isExpanded: true,
            items: const [
              DropdownMenuItem(value: 'claude', child: Text('Claude Code')),
              DropdownMenuItem(value: 'codex', child: Text('Codex')),
            ],
            onChanged: busy
                ? null
                : (v) {
                    if (v != null) {
                      perform(
                        'AI 연결 설정 중…',
                        () => widget.authoring.selectProvider(v),
                      );
                    }
                  },
          ),
        ),
        ExpansionTile(
          title: const Text('AI 작성 지시'),
          subtitle: const Text('범위, 예외 흐름, 우선순위'),
          childrenPadding: const EdgeInsets.only(bottom: 12),
          children: [
            FieldCaption(
              '추가 요청',
              child: TextField(
                key: const ValueKey('tc-instructions'),
                controller: instructions,
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(hintText: defaultGoal),
              ),
            ),
          ],
        ),
        if (error.isNotEmpty)
          SelectableText(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (busy) ...[
          const LinearProgressIndicator(),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(progress),
              if (generating)
                TextButton.icon(
                  onPressed: stop,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('생성 중단'),
                ),
            ],
          ),
        ] else if (notice.isNotEmpty)
          Text(notice),
        Text(
          '자료 확인은 로컬에서 진행합니다. 생성 시 선택한 AI CLI가 TC 원문과 후보 목록의 미리보기를 받고, 관련 자료의 본문을 읽습니다.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: busy || !hasInput
                ? null
                : snapshot == null
                ? () => perform('자료 확인 중…', collect)
                : generate,
            icon: Icon(
              snapshot == null
                  ? Icons.folder_open
                  : Icons.auto_awesome_outlined,
              size: 18,
            ),
            label: Text(snapshot == null ? '자료 확인' : 'TC로 스토리보드 생성'),
          ),
        ),
      ],
    );
  }
}

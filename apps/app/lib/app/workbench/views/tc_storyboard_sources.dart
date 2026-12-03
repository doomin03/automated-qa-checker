import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_link_dialog.dart';

class TcStoryboardSources extends StatefulWidget {
  const TcStoryboardSources(
    this.authoring, {
    super.key,
    required this.onBusy,
    required this.guidelines,
    required this.initial,
    required this.onChanged,
    required this.blocked,
    required this.beforeGenerate,
    this.onGenerateProject,
  });
  final StoryboardAuthoring authoring;
  final ValueChanged<bool> onBusy;
  final Widget guidelines;
  final Map<String, dynamic> initial;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final bool blocked;
  final Future<void> Function() beforeGenerate;
  final Future<void> Function(ProjectStorySources, String)? onGenerateProject;

  @override
  State<TcStoryboardSources> createState() => _TcStoryboardSourcesState();
}

class _TcStoryboardSourcesState extends State<TcStoryboardSources> {
  static const defaultGoal =
      '기획·목업·코드에서 화면별 상태와 정상·예외 흐름을 설계하고, 원본 TC가 있으면 그 순서와 기대 결과를 연결해 주세요.';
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
  final files = <String, String>{};
  final links = <StoryLinkInput>[];
  String? tcFile;
  bool pasting = false, busy = false;
  bool generating = false;
  int generation = 0;
  Future<void>? cancelRequest;
  String progress = '', error = '', notice = '';
  ProjectStorySources? sources;

  bool get hasInput =>
      (pasting ? tcText.text.trim().isNotEmpty : tcFile != null) ||
      files.isNotEmpty ||
      extraRoots.isNotEmpty ||
      links.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final saved = widget.initial;
    extraRoots.addAll(
      (saved['roots'] as List? ?? const []).whereType<String>(),
    );
    files.addAll((saved['files'] as Map? ?? const {}).cast<String, String>());
    for (final item in (saved['links'] as List? ?? const []).whereType<Map>()) {
      links.add(
        StoryLinkInput(
          item['url'] as String,
          category: item['category'] as String,
          excerpt: item['excerpt'] as String,
        ),
      );
    }
    tcFile = saved['tcFile'] as String?;
    pasting = saved['pasting'] == true;
    tcText.text = saved['text'] as String? ?? '';
    instructions.text = saved['instructions'] as String? ?? '';
    tcText.addListener(changed);
    instructions.addListener(changed);
  }

  void changed() => widget.onChanged({
    'roots': List.of(extraRoots),
    'files': Map.of(files),
    'links': [
      for (final link in links)
        {'url': link.url, 'category': link.category, 'excerpt': link.excerpt},
    ],
    'tcFile': tcFile,
    'pasting': pasting,
    'text': tcText.text,
    'instructions': instructions.text,
  });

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
    changed();
    if (!hasInput) return;
    setState(() => progress = '입력한 자료와 주변 문서를 확인하는 중…');
    final snapshot = await widget.authoring.collectSources(
      roots: List.of(extraRoots),
      tcText: pasting ? tcText.text : null,
      tcFile: pasting ? null : tcFile,
      files: Map.of(files),
      links: List.of(links),
    );
    if (mounted) setState(() => sources = snapshot);
  }

  Future<void> pickFiles() => perform('파일 선택 중…', () async {
    final paths = await widget.authoring.chooseSourceFiles();
    if (!mounted || paths.isEmpty) return;
    setState(() {
      for (final path in paths) {
        files.putIfAbsent(path, () => 'auto');
      }
      sources = null;
    });
    await collect();
  });

  Future<void> editLink([int? index]) async {
    final result = await showDialog<StoryLinkInput>(
      context: context,
      builder: (_) =>
          StoryboardLinkDialog(initial: index == null ? null : links[index]),
    );
    if (!mounted || result == null) return;
    await perform('링크 확인 중…', () async {
      final duplicate = links.indexWhere((v) => v.url == result.url);
      if (duplicate >= 0 && duplicate != index) {
        throw const FormatException('이미 등록한 링크입니다.');
      }
      setState(() {
        if (index == null) {
          links.add(result);
        } else {
          links[index] = result;
        }
        sources = null;
      });
      await collect();
    });
  }

  Future<void> updateSources(VoidCallback change) =>
      perform('자료 확인 중…', () async {
        setState(() {
          change();
          sources = null;
        });
        await collect();
      });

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
    if (sources == null) await collect();
    if (!mounted) return;
    final snapshot = sources;
    if (snapshot == null || snapshot.documents.isEmpty) {
      throw const FormatException('파일·폴더 또는 근거가 담긴 링크 발췌문을 추가하세요.');
    }
    final vm = widget.authoring;
    await widget.beforeGenerate();
    if (!mounted) return;
    final goal = instructions.text.trim();
    final sessionGenerate = widget.onGenerateProject;
    if (sessionGenerate != null) {
      await sessionGenerate(snapshot, goal.isEmpty ? defaultGoal : goal);
      return;
    }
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
    final inputCount =
        files.length +
        extraRoots.length +
        links.length +
        ((pasting ? tcText.text.trim().isNotEmpty : tcFile != null) ? 1 : 0);
    return AbsorbPointer(
      absorbing: widget.blocked && !busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('QA 자료', style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : pickFiles,
                icon: const Icon(Icons.file_copy_outlined),
                label: const Text('파일 추가'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => addRoot(browse: true),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('폴더 추가'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => editLink(),
                icon: const Icon(Icons.add_link),
                label: const Text('링크 추가'),
              ),
            ],
          ),
          if (inputCount > 0)
            ExpansionTile(
              key: const ValueKey('story-selected-inputs'),
              title: Text('선택한 자료 $inputCount개'),
              children: [
                for (final file in files.entries)
                  ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Tooltip(
                      message: file.key,
                      child: Text(
                        file.key.replaceAll('\\', '/').split('/').last,
                      ),
                    ),
                    subtitle: Text(
                      file.value == 'auto'
                          ? '종류 자동 분류'
                          : kindNames[file.value]!,
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: '파일 분류 또는 제거',
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'auto',
                          child: Text('자동 분류'),
                        ),
                        for (final kind in kindNames.entries)
                          PopupMenuItem(
                            value: kind.key,
                            child: Text(kind.value),
                          ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'remove', child: Text('제거')),
                      ],
                      onSelected: (v) => updateSources(() {
                        if (v == 'remove') {
                          files.remove(file.key);
                        } else {
                          files[file.key] = v;
                        }
                      }),
                      enabled: !busy,
                    ),
                  ),
                for (final path in extraRoots)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: SelectableText(path),
                    trailing: IconButton(
                      tooltip: '참조 폴더 제거',
                      onPressed: busy ? null : () => removeRoot(path),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                for (final (i, link) in links.indexed)
                  ListTile(
                    leading: const Icon(Icons.link),
                    title: Text(link.url),
                    subtitle: Text(
                      '${kindNames[link.category]} · ${link.excerpt.isEmpty ? '링크만 기록' : '발췌문 포함'}',
                    ),
                    onTap: busy ? null : () => editLink(i),
                    trailing: IconButton(
                      tooltip: '링크 제거',
                      onPressed: busy
                          ? null
                          : () => updateSources(() => links.removeAt(i)),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (pasting && tcText.text.trim().isNotEmpty ||
                    !pasting && tcFile != null)
                  ListTile(
                    leading: const Icon(Icons.fact_check_outlined),
                    title: Text(pasting ? '직접 입력한 TC' : tcFile!),
                    subtitle: const Text('원본 TC'),
                    trailing: IconButton(
                      tooltip: 'TC 제거',
                      onPressed: busy
                          ? null
                          : () => updateSources(() {
                              tcText.clear();
                              tcFile = null;
                              pasting = false;
                            }),
                      icon: const Icon(Icons.close),
                    ),
                  ),
              ],
            ),
          ExpansionTile(
            key: const ValueKey('story-tc-entry'),
            title: const Text('원본 TC 또는 경로 직접 입력'),
            childrenPadding: const EdgeInsets.only(bottom: 12),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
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
                            changed();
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
                SelectableText(tcFile!),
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
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: busy || rootInput.text.trim().isEmpty
                      ? null
                      : () => addRoot(),
                  child: const Text('경로 추가'),
                ),
              ),
            ],
          ),
          if (snapshot != null) ...[
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final kind in kindNames.entries)
                  Text('${kind.value} ${counts?[kind.key] ?? 0}'),
              ],
            ),
            ExpansionTile(
              key: const ValueKey('story-intake-preview'),
              title: const Text('AI에 제공할 자료 확인'),
              subtitle: Text(
                '${snapshot.documents.length}개 본문 · 제외 ${snapshot.skipped.length}개',
              ),
              initiallyExpanded: false,
              children: [
                if (missing.isNotEmpty)
                  Text('아직 찾지 못한 자료 · ${missing.join(', ')}'),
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
          widget.guidelines,
          ExpansionTile(
            key: const ValueKey('story-intake-instructions'),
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
            snapshot != null && snapshot.documents.isEmpty
                ? 'QA를 생성하려면 링크에 발췌문을 입력하거나 파일·폴더를 추가하세요.'
                : '생성하면 선택한 에이전트에 원본 TC와 관련 자료, 적용한 작성 지침이 전달됩니다.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: busy || !hasInput
                  ? null
                  : snapshot == null && widget.onGenerateProject == null
                  ? () => perform('자료 확인 중…', collect)
                  : snapshot?.documents.isEmpty == true
                  ? null
                  : generate,
              icon: Icon(
                snapshot == null && widget.onGenerateProject == null
                    ? Icons.folder_open
                    : Icons.auto_awesome_outlined,
                size: 18,
              ),
              label: Text(
                widget.onGenerateProject != null
                    ? 'QA 자동 생성'
                    : snapshot == null
                    ? '자료 확인'
                    : '스토리보드 생성',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

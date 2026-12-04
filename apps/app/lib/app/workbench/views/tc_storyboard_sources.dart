import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_link_dialog.dart';
import 'storyboard_source_inventory.dart';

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
    this.onGenerateOriginal,
  });
  final StoryboardAuthoring authoring;
  final ValueChanged<bool> onBusy;
  final Widget guidelines;
  final Map<String, dynamic> initial;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final bool blocked;
  final Future<void> Function() beforeGenerate;
  final Future<void> Function(ProjectStorySources, String)? onGenerateProject;
  final Future<void> Function(ProjectStorySources, String)? onGenerateOriginal;

  @override
  State<TcStoryboardSources> createState() => _TcStoryboardSourcesState();
}

class _TcStoryboardSourcesState extends State<TcStoryboardSources> {
  static const defaultGoal =
      '제공된 자료에서 화면별 상태와 정상·예외 흐름을 찾고, 원본 TC가 있으면 그 순서와 기대 결과를 연결해 주세요.';
  static const kindNames = {
    'tc': 'TC',
    'plan': '기획',
    'mockup': '목업',
    'code': '코드',
  };
  final tcText = TextEditingController();
  final instructions = TextEditingController();
  final extraRoots = <String>[];
  final files = <String, String>{};
  final links = <StoryLinkInput>[];
  String? tcFile;
  bool pasting = false, busy = false, discoverTcProject = false;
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
    discoverTcProject = saved['discoverTcProject'] == true;
    tcText.text = saved['text'] as String? ?? '';
    instructions.text = saved['instructions'] as String? ?? '';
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
    'discoverTcProject': discoverTcProject,
    'text': tcText.text,
    'instructions': instructions.text,
  });

  @override
  void dispose() {
    tcText.dispose();
    instructions.dispose();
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
      if (mounted) setState(() => error = StoryboardAuthoring.errorMessage(e));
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
    setState(() => progress = '선택한 자료를 확인하는 중…');
    final snapshot = await widget.authoring.collectSources(
      roots: List.of(extraRoots),
      tcText: pasting ? tcText.text : null,
      tcFile: pasting ? null : tcFile,
      files: Map.of(files),
      links: List.of(links),
      discoverTcProject: discoverTcProject,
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

  Future<void> addRoot({String? enteredPath}) =>
      perform('참조 폴더 확인 중…', () async {
        final path = enteredPath ?? await widget.authoring.chooseSourceRoot();
        if (path == null ||
            path.isEmpty ||
            !mounted ||
            extraRoots.contains(path)) {
          return;
        }
        setState(() {
          extraRoots.add(path);
          sources = null;
        });
        await collect();
      });

  Future<void> enterRoot() async {
    var path = '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('폴더 경로 입력'),
          scrollable: true,
          content: TextField(
            key: const ValueKey('tc-root-path'),
            autofocus: true,
            decoration: const InputDecoration(labelText: '로컬 폴더 경로'),
            onChanged: (value) => setDialogState(() => path = value.trim()),
            onSubmitted: (_) {
              if (path.isNotEmpty) Navigator.pop(context, path);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: path.isEmpty
                  ? null
                  : () => Navigator.pop(context, path),
              child: const Text('경로 추가'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) await addRoot(enteredPath: result);
  }

  Future<void> classifyFile(String path) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('파일 분류'),
        children: [
          for (final kind in {'auto': '자동 분류', ...kindNames}.entries)
            ListTile(
              selected: files[path] == kind.key,
              title: Text(kind.value),
              trailing: files[path] == kind.key
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, kind.key),
            ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'remove'),
            child: const Text('파일 제거'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
        ],
      ),
    );
    if (!mounted || result == null || result == files[path]) return;
    await updateSources(() {
      if (result == 'remove') {
        files.remove(path);
      } else {
        files[path] = result;
      }
    });
  }

  Future<void> removeRoot(String path) => perform('참조 폴더 확인 중…', () async {
    setState(() {
      extraRoots.remove(path);
      sources = null;
    });
    await collect();
  });

  Future<void> generate({bool originalOnly = false}) =>
      perform('작성 자료를 확인하는 중…', () async {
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
        final sessionGenerate = originalOnly
            ? widget.onGenerateOriginal
            : widget.onGenerateProject;
        if (sessionGenerate != null) {
          await sessionGenerate(snapshot, goal.isEmpty ? defaultGoal : goal);
          return;
        }
        if (originalOnly) return;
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
    final showOriginal =
        widget.onGenerateOriginal != null &&
        (snapshot == null
            ? (!pasting && tcFile?.toLowerCase().endsWith('.xlsx') == true) ||
                  files.keys.any((p) => p.toLowerCase().endsWith('.xlsx'))
            : snapshot.structuredCases.isNotEmpty &&
                  snapshot.tcReferences.every(
                    snapshot.structuredCases.containsKey,
                  ));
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
          if (pasting || tcFile == null)
            FieldCaption(
              'TC 직접 입력',
              child: TextField(
                key: const ValueKey('input-source-tc'),
                controller: tcText,
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: 'TC ID, 조건, 절차, 기대 결과를 붙여넣으세요.',
                ),
                onChanged: (_) {
                  setState(() {
                    pasting = true;
                    sources = null;
                    error = '';
                  });
                  changed();
                },
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : pickTc,
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(
                  tcFile == null || pasting ? 'TC 파일 선택' : 'TC 파일 변경',
                ),
              ),
              if (tcFile != null)
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          if (pasting) {
                            updateSources(() => pasting = false);
                          } else {
                            setState(() {
                              pasting = true;
                              sources = null;
                              error = '';
                            });
                            changed();
                          }
                        },
                  child: Text(pasting ? '선택한 TC 파일 사용' : 'TC 직접 입력'),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : pickFiles,
                icon: const Icon(Icons.file_copy_outlined),
                label: const Text('파일 추가'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => addRoot(),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('폴더 추가'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => editLink(),
                icon: const Icon(Icons.add_link),
                label: const Text('링크 추가'),
              ),
              TextButton(
                onPressed: busy ? null : enterRoot,
                child: const Text('폴더 경로 입력'),
              ),
            ],
          ),
          if ((!pasting && tcFile != null) ||
              files.entries.any(
                (entry) => ProjectStorySources.isTcFile(entry.key, entry.value),
              ))
            CheckboxListTile(
              key: const ValueKey('discover-tc-project'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: const Text('TC가 있는 프로젝트도 탐색'),
              subtitle: const Text('TC 파일의 상위 프로젝트를 찾아 관련 문서를 후보에 포함합니다.'),
              value: discoverTcProject,
              onChanged: busy
                  ? null
                  : (value) => updateSources(() => discoverTcProject = value!),
            ),
          if (inputCount > 0) ...[
            Text(
              '선택한 자료 $inputCount개',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView(
                key: const ValueKey('story-selected-inputs'),
                primary: false,
                shrinkWrap: true,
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
                      trailing: TextButton(
                        onPressed: busy ? null : () => classifyFile(file.key),
                        child: const Text('분류 변경'),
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
                      title: pasting
                          ? const Text('직접 입력한 TC')
                          : Tooltip(
                              message: tcFile!,
                              child: Text(
                                tcFile!.replaceAll('\\', '/').split('/').last,
                              ),
                            ),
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
            ),
          ],
          if (snapshot != null) ...[
            if (snapshot.excludedAccountFiles.isNotEmpty)
              StoryAccountExclusion(snapshot.excludedAccountFiles),
            if (snapshot.folderScanLimited)
              const Text('폴더 자료 일부만 확인했습니다. 필요한 문서는 파일 추가로 직접 포함할 수 있습니다.'),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final kind in kindNames.entries)
                  Text('${kind.value} ${counts?[kind.key] ?? 0}'),
              ],
            ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${snapshot.documents.length}개 본문 · 제외 ${snapshot.skippedCount}개',
                ),
                OutlinedButton.icon(
                  key: const ValueKey('story-intake-preview'),
                  onPressed: busy
                      ? null
                      : () => showStorySourceInventory(context, snapshot),
                  icon: const Icon(Icons.list_alt),
                  label: const Text('AI에 제공할 자료 확인'),
                ),
              ],
            ),
          ],
          widget.guidelines,
          FieldCaption(
            'AI 작성 지시 (선택)',
            child: TextField(
              key: const ValueKey('tc-instructions'),
              controller: instructions,
              enabled: !busy,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: '우선 확인할 범위나 예외 흐름을 입력하세요.',
              ),
            ),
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
                ? '스토리보드를 생성하려면 링크에 발췌문을 입력하거나 파일·폴더를 추가하세요.'
                : showOriginal
                ? '원본 TC는 엑셀의 여정과 검증 포인트로 보드를 엽니다. AI는 함께 선택한 기획·화면 자료를 단계에 연결합니다.'
                : '선택한 에이전트가 자료와 지침으로 스토리보드를 작성합니다. QA XML은 보드에서 생성할 행을 선택하세요.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                if (showOriginal)
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => generate(originalOnly: true),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('원본 TC로 스토리보드 열기'),
                  ),
                FilledButton.icon(
                  onPressed: busy || !hasInput
                      ? null
                      : snapshot == null && widget.onGenerateProject == null
                      ? () => perform('자료 확인 중…', collect)
                      : snapshot?.documents.isEmpty == true
                      ? null
                      : () => generate(),
                  icon: Icon(
                    snapshot == null && widget.onGenerateProject == null
                        ? Icons.folder_open
                        : Icons.auto_awesome_outlined,
                    size: 18,
                  ),
                  label: Text(
                    widget.onGenerateProject == null && snapshot == null
                        ? '자료 확인'
                        : showOriginal
                        ? 'AI로 스토리보드 작성'
                        : '스토리보드 생성',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

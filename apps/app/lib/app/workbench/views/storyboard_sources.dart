import 'storyboard_agent_panel.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import 'tc_storyboard_sources.dart';
import 'storyboard_agent_fields.dart';
import 'storyboard_guidance.dart';
import 'storyboard_execution_target.dart';
import 'storyboard_source_inventory.dart';

class StoryboardSources extends StatefulWidget {
  const StoryboardSources(
    this.authoring, {
    this.sessionMode = false,
    this.onGenerateProject,
    this.onGenerateOriginal,
    this.onGeneratePair,
    this.onBusy,
    super.key,
  });
  final bool sessionMode;
  final Future<void> Function(ProjectStorySources, String)? onGenerateProject;
  final Future<void> Function(ProjectStorySources, String)? onGenerateOriginal;
  final Future<void> Function(List<StorySource>)? onGeneratePair;
  final ValueChanged<bool>? onBusy;
  final StoryboardAuthoring authoring;

  @override
  State<StoryboardSources> createState() => StoryboardSourcesState();
}

class StoryboardSourcesState extends State<StoryboardSources> {
  final paths = {
    for (final role in ['plan', 'mockup', 'figma'])
      role: TextEditingController(),
  };
  final bodies = {
    for (final role in ['plan', 'mockup', 'figma'])
      role: TextEditingController(),
  };
  String visual = 'tc', error = '', progress = '';
  final goal = TextEditingController(
    text: '주요 사용자 여정의 시작부터 완료까지, 정상·오류·복구 흐름을 설계해 주세요.',
  );
  ProjectStorySources? projectSources;
  bool busy = false;
  bool get sessionMode => widget.sessionMode;
  late Map<String, dynamic> inputs;
  String target = '';
  String platform = 'web';
  int version = 0, savedVersion = 0;
  Timer? timer;
  Future<void>? pending;

  @override
  void initState() {
    super.initState();
    final session = sessionMode ? widget.authoring.session : null;
    inputs = Map.of(session?.inputs ?? const <String, dynamic>{});
    platform = session?.executionPlatform ?? 'web';
    target = session?.executionTarget ?? '';
    final mode = inputs['mode'];
    if (const ['tc', 'folder', 'mockup', 'figma'].contains(mode)) {
      visual = mode as String;
    }
    for (final entry in paths.entries) {
      entry.value.text = inputs['path-${entry.key}'] as String? ?? '';
      entry.value.addListener(markChanged);
    }
    for (final entry in bodies.entries) {
      entry.value.text = inputs['body-${entry.key}'] as String? ?? '';
      entry.value.addListener(markChanged);
    }
    if (inputs['goal'] case final String value) goal.text = value;
    goal.addListener(markChanged);
  }

  void setBusy(bool value) {
    if (!mounted) return;
    setState(() => busy = value);
    widget.onBusy?.call(value);
  }

  void markChanged() {
    if (!sessionMode) return;
    version++;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 450), () async {
      try {
        await flush();
      } catch (e) {
        if (mounted) setState(() => error = '세션 입력을 저장할 수 없습니다. $e');
      }
    });
  }

  Future<void> flush() async {
    timer?.cancel();
    if (!sessionMode) return;
    while (savedVersion != version) {
      final active = pending;
      if (active != null) {
        await active;
        continue;
      }
      final revision = version;
      final updated = {
        ...inputs,
        'mode': visual,
        'executionPlatform': platform,
        'executionTarget': target,
        'goal': goal.text,
        for (final entry in paths.entries)
          'path-${entry.key}': entry.value.text,
        for (final entry in bodies.entries)
          'body-${entry.key}': entry.value.text,
      };
      final save = widget.authoring.updateSessionInputs(updated);
      pending = save;
      try {
        await save;
        savedVersion = revision;
      } finally {
        pending = null;
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final controller in [...paths.values, ...bodies.values]) {
      controller.dispose();
    }
    goal.dispose();
    super.dispose();
  }

  Future<void> pick(String role) async {
    setBusy(true);
    setState(() {
      error = '';
    });
    try {
      final source = await widget.authoring.files.pick();
      if (source != null && mounted) {
        paths[role]!.text = source.$1;
        bodies[role]!.text = source.$2;
      }
    } catch (e) {
      if (mounted) setState(() => error = StoryboardAuthoring.errorMessage(e));
    } finally {
      if (mounted) setBusy(false);
    }
  }

  bool generating = false, stopping = false;

  Future<void> generate() async {
    setBusy(true);
    setState(() {
      error = '';
      progress = '';
      generating = true;
      stopping = false;
    });
    bool active() => mounted && !stopping;
    try {
      await flush();
      if (!mounted || stopping) return;
      if (visual == 'folder' && widget.onGenerateProject != null) {
        await widget.onGenerateProject!(projectSources!, goal.text);
      } else if (visual == 'folder') {
        await showStoryboardAgent(
          context,
          widget.authoring,
          request: goal.text,
          sources: terminalSources(projectSources!),
        );
      } else {
        final sources = [
          for (final role in ['plan', visual])
            StorySource(role, paths[role]!.text, bodies[role]!.text),
        ];
        if (widget.onGeneratePair case final generatePair?) {
          await generatePair(sources);
        } else {
          await showStoryboardAgent(
            context,
            widget.authoring,
            sources: sources,
            request: '기획과 화면 자료를 기반으로 스토리보드 JSON을 drafts/에 작성하세요.',
          );
        }
      }
    } catch (e) {
      if (active()) setState(() => error = StoryboardAuthoring.errorMessage(e));
    } finally {
      if (mounted) {
        setBusy(false);
        setState(() {
          generating = false;
          progress = '';
        });
      }
    }
  }

  Future<void> cancel() async {
    setState(() {
      stopping = true;
      progress = '생성을 중단하는 중…';
    });
    try {
      await widget.authoring.cancelDraft();
    } catch (e) {
      if (mounted) setState(() => error = StoryboardAuthoring.errorMessage(e));
    }
  }

  Future<void> chooseFolder([String? savedPath]) async {
    setBusy(true);
    setState(() {
      error = '';
      progress = '폴더에서 문서와 슬라이드 텍스트를 읽는 중…';
    });
    try {
      final path = savedPath ?? await widget.authoring.chooseSourceRoot();
      if (!mounted || path == null) return;
      setState(() {
        inputs['folder'] = path;
        projectSources = null;
      });
      markChanged();
      final next = await widget.authoring.collectSources(roots: [path]);
      if (mounted) setState(() => projectSources = next);
    } catch (e) {
      if (mounted) setState(() => error = StoryboardAuthoring.errorMessage(e));
    } finally {
      if (mounted) {
        setBusy(false);
        setState(() {
          progress = '';
        });
      }
    }
  }

  Future<void> editExecutionTarget() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => JourneyTargetDialog.editDefault(platform, target),
    );
    if (!mounted || result == null || result == (platform, target)) return;
    setState(() {
      platform = result.$1;
      target = result.$2;
    });
    markChanged();
  }

  Widget generationOptions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StoryboardGuidance(
        widget.authoring,
        busy: busy,
        beforeSave: flush,
        onBusy: setBusy,
      ),
      if (widget.onGenerateProject != null &&
          (visual == 'tc' || visual == 'folder'))
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('session-execution-options'),
              onPressed: busy ? null : editExecutionTarget,
              icon: const Icon(Icons.devices_outlined),
              label: const Text('테스트 실행 대상'),
            ),
            Text(
              target.isEmpty
                  ? 'QA XML을 만들 때 설정할 수 있습니다.'
                  : '${switch (platform) {
                      'web' => '웹',
                      'android' => 'Android',
                      _ => 'iOS',
                    }} · $target',
            ),
          ],
        ),
    ],
  );

  Widget folderForm() {
    final folder = projectSources;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : chooseFolder,
            icon: const Icon(Icons.folder_open),
            label: Text(folder == null ? '기획 폴더 선택' : '다른 폴더 선택'),
          ),
        ),
        if (folder == null && inputs['folder'] is String)
          TextButton(
            onPressed: busy
                ? null
                : () => chooseFolder(inputs['folder'] as String),
            child: Text('선택한 폴더 다시 읽기 · ${inputs['folder']}'),
          ),
        if (folder != null) ...[
          SelectableText(folder.folder),
          if (folder.documents.isNotEmpty)
            const Text('AI가 읽는 범위는 문서 본문입니다. 이미지 안의 기준은 글로 적어 주세요.'),
          if (folder.excludedAccountFiles.isNotEmpty)
            StoryAccountExclusion(folder.excludedAccountFiles),
          if (folder.folderScanLimited)
            const Text(
              '폴더 자료 일부만 확인했습니다. 특정 문서를 사용하려면 작성 방식에서 QA 자료로 시작을 선택하고 파일을 추가하세요.',
            ),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => showStorySourceInventory(context, folder),
                icon: const Icon(Icons.list_alt),
                label: const Text('자료 목록 보기'),
              ),
              Text(
                '자료 후보 ${folder.documents.length}개 · 제외 ${folder.skippedCount}개',
              ),
            ],
          ),
        ],
        FieldCaption(
          'AI에 맡길 QA 목표',
          child: TextField(
            controller: goal,
            enabled: !busy,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
          ),
        ),
      ],
    );
  }

  Widget panel(String role) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final (title, icon, pathHint, textHint) = switch (role) {
      'plan' => (
        '기획 자료',
        Icons.description_outlined,
        '예: docs/login.md',
        '화면의 목적과 상태별 요구사항을 입력하세요.',
      ),
      'figma' => (
        'Figma 화면설계서',
        Icons.layers_outlined,
        'Figma 프레임 링크',
        '프레임에서 내보낸 텍스트나 상태 설명을 입력하세요.',
      ),
      _ => (
        '디자인 목업',
        Icons.web_outlined,
        '예: mockups/login.html',
        '관련 HTML이나 목업의 상태별 설명을 입력하세요.',
      ),
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: colors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => pick(role),
                icon: const Icon(Icons.folder_open_outlined, size: 16),
                label: const Text('파일 열기'),
              ),
            ],
          ),
          const Divider(height: 32),
          FieldCaption(
            '출처 경로 또는 원본 링크',
            child: TextField(
              key: ValueKey('source-path-$role'),
              controller: paths[role],
              enabled: !busy,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: pathHint),
            ),
          ),
          if (role == 'figma')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '링크는 출처로 저장됩니다. Figma에서 내보낸 텍스트를 아래에 붙여넣으세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 16),
          FieldCaption(
            '자료 본문 또는 내보낸 텍스트',
            child: TextField(
              key: ValueKey('source-body-$role'),
              controller: bodies[role],
              enabled: !busy,
              minLines: 4,
              maxLines: 8,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: textHint, hintMaxLines: 3),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folderMode = visual == 'folder';
    final ready = folderMode
        ? projectSources != null && goal.text.trim().isNotEmpty
        : visual != 'tc' &&
              ['plan', visual].every(
                (role) =>
                    paths[role]!.text.trim().isNotEmpty &&
                    bodies[role]!.text.trim().isNotEmpty,
              );
    String? missingInput;
    if (!ready && !busy && visual != 'tc') {
      if (folderMode) {
        missingInput = projectSources == null
            ? '기획 폴더를 선택해 사용할 자료를 확인하세요.'
            : '이 자료로 확인할 QA 목표를 입력하세요.';
      } else {
        for (final role in ['plan', visual]) {
          final name = switch (role) {
            'plan' => '기획 자료',
            'figma' => 'Figma 자료',
            _ => '디자인 목업',
          };
          if (paths[role]!.text.trim().isEmpty) {
            missingInput = '$name의 출처 경로 또는 원본 링크를 입력하세요.';
            break;
          }
          if (bodies[role]!.text.trim().isEmpty) {
            missingInput = '$name의 본문을 입력하거나 파일을 여세요.';
            break;
          }
        }
      }
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth >= 860 * MediaQuery.textScalerOf(context).scale(1);
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: bounds.maxWidth < 600 ? 16 : 32,
            vertical: 28,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: visual == 'tc' ? 800 : 1100,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '자료와 작성 지침',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    visual == 'tc'
                        ? '테스트 케이스(TC)나 기획 문서만으로 QA 초안을 만들 수 있습니다. 앱 소스코드는 선택 사항입니다.'
                        : '기획과 화면 자료를 연결해 화면별 상태와 기대 결과를 만듭니다.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (sessionMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          AuthoringAgentIcon(
                            widget.authoring.provider,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '${agentName(widget.authoring.provider)} · ${widget.authoring.model.isEmpty ? 'CLI 기본 모델' : widget.authoring.model}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 18),
                  FieldCaption(
                    '작성 방식',
                    child: Wrap(
                      key: const ValueKey('story-source-mode'),
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final pair in const [
                          ('tc', 'QA 자료로 시작'),
                          ('folder', '기획 폴더 · AI 자동 매핑'),
                          ('mockup', '기획 + 디자인 목업'),
                          ('figma', '기획 + Figma'),
                        ])
                          ChoiceChip(
                            label: Text(pair.$2),
                            selected: visual == pair.$1,
                            onSelected: busy
                                ? null
                                : (selected) {
                                    if (!selected) return;
                                    setState(() {
                                      visual = pair.$1;
                                      error = '';
                                    });
                                    markChanged();
                                  },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Keep a partially entered TC if the user previews another source mode.
                  Offstage(
                    offstage: visual != 'tc',
                    child: TcStoryboardSources(
                      widget.authoring,
                      onBusy: setBusy,
                      blocked: busy,
                      initial:
                          (inputs['tc'] as Map?)?.cast<String, dynamic>() ?? {},
                      onChanged: (value) {
                        inputs['tc'] = value;
                        markChanged();
                      },
                      beforeGenerate: flush,
                      onGenerateProject: widget.onGenerateProject,
                      onGenerateOriginal: widget.onGenerateOriginal,
                      guidelines: sessionMode && visual == 'tc'
                          ? generationOptions()
                          : const SizedBox.shrink(),
                    ),
                  ),
                  if (visual == 'tc' && error.isNotEmpty)
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  if (visual != 'tc') ...[
                    if (folderMode)
                      folderForm()
                    else if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: panel('plan')),
                          const SizedBox(width: 16),
                          Expanded(child: panel(visual)),
                        ],
                      )
                    else ...[
                      panel('plan'),
                      const SizedBox(height: 16),
                      panel(visual),
                    ],
                    const SizedBox(height: 20),
                    if (sessionMode) generationOptions(),
                    const SizedBox(height: 20),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: SelectableText(
                          error,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    if (busy) ...[
                      const LinearProgressIndicator(),
                      if (progress.isNotEmpty) Text(progress),
                      if (generating)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: stopping ? null : cancel,
                            icon: const Icon(Icons.stop_circle_outlined),
                            label: const Text('생성 중단'),
                          ),
                        ),
                    ],
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Text(
                          missingInput ??
                              (folderMode
                                  ? '자료 목록과 선택된 문서 본문을 설정된 AI CLI로 보냅니다.'
                                  : '선택한 두 본문을 설정된 AI CLI로 보냅니다.'),
                          style: theme.textTheme.bodySmall,
                        ),
                        FilledButton.icon(
                          onPressed: ready && !busy ? generate : null,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: Text(folderMode ? '스토리보드 생성' : 'AI 초안 생성'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

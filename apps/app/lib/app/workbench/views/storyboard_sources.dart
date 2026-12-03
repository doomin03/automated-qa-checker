import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import 'tc_storyboard_sources.dart';
import 'storyboard_agent_fields.dart';

class StoryboardSources extends StatefulWidget {
  const StoryboardSources(this.authoring, {super.key});
  final StoryboardAuthoring authoring;

  @override
  State<StoryboardSources> createState() => _StoryboardSourcesState();
}

class _StoryboardSourcesState extends State<StoryboardSources> {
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
  late final model = TextEditingController(text: widget.authoring.model);
  bool customModel = false, configuring = false;

  bool busy = false;

  @override
  void dispose() {
    for (final controller in [...paths.values, ...bodies.values]) {
      controller.dispose();
    }
    goal.dispose();
    model.dispose();
    super.dispose();
  }

  Future<void> chooseAgent(String value) async {
    if (busy || configuring) return;
    setState(() {
      configuring = true;
      error = '';
    });
    try {
      await widget.authoring.selectProvider(value);
      if (mounted) {
        model.text = widget.authoring.model;
        customModel = false;
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => configuring = false);
    }
  }

  Future<void> configureAgent() async {
    final vm = widget.authoring;
    if (customModel && model.text.trim().isEmpty) {
      throw const FormatException('모델 ID를 입력하거나 CLI 기본 모델을 선택하세요.');
    }
    await vm.selectProvider(vm.provider);
    if (mounted && vm.model != model.text.trim()) {
      await vm.selectModel(model.text.trim());
    }
  }

  Widget agentFields() => StoryboardAgentFields(
    provider: widget.authoring.provider,
    savedModel: widget.authoring.model,
    controller: model,
    custom: customModel,
    busy: busy || configuring,
    onProvider: chooseAgent,
    onModel: (value) => setState(() {
      customModel = value == 'custom';
      if (value == 'default') model.clear();
      if (value == 'saved') model.text = widget.authoring.model;
    }),
  );

  Future<void> pick(String role) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final source = await widget.authoring.files.pick();
      if (source != null && mounted) {
        paths[role]!.text = source.$1;
        bodies[role]!.text = source.$2;
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> draft() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await configureAgent();
      if (!mounted) return;
      await widget.authoring.draft([
        for (final role in ['plan', visual])
          StorySource(role, paths[role]!.text, bodies[role]!.text),
      ], () => mounted);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseFolder() async {
    setState(() {
      busy = true;
      error = '';
      progress = '폴더에서 문서와 슬라이드 텍스트를 읽는 중…';
    });
    try {
      final next = await widget.authoring.pickProjectSources();
      if (mounted && next != null) setState(() => projectSources = next);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = '';
        });
      }
    }
  }

  Future<void> planProject() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await configureAgent();
      if (!mounted) return;
      await widget.authoring.draftProject(
        projectSources!,
        goal.text,
        () => mounted,
        (v) {
          if (mounted) setState(() => progress = v);
        },
      );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = '';
        });
      }
    }
  }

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
        if (folder != null) ...[
          SelectableText(folder.folder),
          ExpansionTile(
            title: Text(
              '자료 후보 ${folder.documents.length}개 · 제외 ${folder.skipped.length}개',
            ),
            children: [
              SizedBox(
                height: 180,
                child: ListView.builder(
                  itemCount: folder.documents.length + folder.skipped.length,
                  itemBuilder: (context, i) => Text(
                    i < folder.documents.length
                        ? folder.documents.keys.elementAt(i)
                        : folder.skipped[i - folder.documents.length],
                  ),
                ),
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
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'AI로 스토리보드 만들기',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    visual == 'tc'
                        ? '선택한 자료에서 AI가 화면과 흐름을 찾아 QA 초안을 만듭니다.'
                        : '기획과 화면 자료를 연결해 화면별 상태와 기대 결과를 만듭니다.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  FieldCaption(
                    '작성 방식',
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('story-source-mode'),
                      initialValue: visual,
                      isExpanded: true,
                      items: [
                        for (final pair in const [
                          ('tc', 'QA 자료로 시작'),
                          ('folder', '기획 폴더 · AI 자동 매핑'),
                          ('mockup', 'Git 기획 + 디자인 목업'),
                          ('figma', 'Git 기획 + Figma'),
                        ])
                          DropdownMenuItem(
                            value: pair.$1,
                            child: Text(pair.$2),
                          ),
                      ],
                      onChanged: busy || configuring
                          ? null
                          : (mode) {
                              if (mode != null) {
                                setState(() {
                                  visual = mode;
                                  error = '';
                                });
                              }
                            },
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Keep a partially entered TC if the user previews another source mode.
                  Offstage(
                    offstage: visual != 'tc',
                    child: AbsorbPointer(
                      absorbing: configuring,
                      child: TcStoryboardSources(
                        widget.authoring,
                        agentFields: visual == 'tc'
                            ? agentFields()
                            : const SizedBox.shrink(),
                        configureAgent: configureAgent,
                        onBusy: (v) {
                          if (mounted) setState(() => busy = v);
                        },
                      ),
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
                    agentFields(),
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
                    ],
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Text(
                          folderMode
                              ? '자료 목록과 AI가 선택한 본문을 설정된 AI CLI에 전달합니다. 이미지 내부는 분석하지 않습니다.'
                              : '선택한 두 본문을 설정된 AI CLI에 전달합니다.',
                          style: theme.textTheme.bodySmall,
                        ),
                        FilledButton.icon(
                          onPressed: ready && !busy && !configuring
                              ? (folderMode ? planProject : draft)
                              : null,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: Text(
                            folderMode ? '스토리보드·QA 흐름 생성' : 'AI 초안 생성',
                          ),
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

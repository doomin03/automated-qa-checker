import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';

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
  String visual = 'mockup', error = '';
  bool busy = false;

  @override
  void dispose() {
    for (final controller in [...paths.values, ...bodies.values]) {
      controller.dispose();
    }
    super.dispose();
  }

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
    final ready = ['plan', visual].every(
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
                    '기획과 화면 자료를 연결해 화면별 상태와 기대 결과를 만듭니다.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  FieldCaption(
                    '자료 조합',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final pair in const [
                          ('mockup', 'Git 기획 + 디자인 목업'),
                          ('figma', 'Git 기획 + Figma'),
                        ])
                          ChoiceChip(
                            label: Text(pair.$2),
                            selected: visual == pair.$1,
                            onSelected: busy
                                ? null
                                : (_) => setState(() {
                                    visual = pair.$1;
                                    error = '';
                                  }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (wide)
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
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SelectableText(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      Text(
                        '선택한 두 본문을 설정된 AI CLI에 전달합니다.',
                        style: theme.textTheme.bodySmall,
                      ),
                      FilledButton.icon(
                        onPressed: ready && !busy ? draft : null,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: const Text('AI 초안 생성'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

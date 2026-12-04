import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../view_models/workbench_view_model.dart';
import '../view_models/desktop_workspace_view_model.dart';
import '../../../features/server_connection/views/server_panel.dart';
import '../../../features/run_review/views/engine_settings_fields.dart';
import '../../../features/run_review/views/capability_panel.dart';
import '../../../features/run_review/views/run_results.dart';
import '../../../features/design_baselines/views/reference_form.dart';
import '../../../features/design_baselines/models/reference_input.dart';
import '../../../features/scenario_editor/views/preset_form.dart';
import '../../../features/scenario_editor/views/repeat_form.dart';
import 'shared_panel.dart';

class RunPanel extends StatelessWidget {
  const RunPanel({
    this.execute,
    this.validate,
    this.blocked = false,
    this.openReceivedHome,
    super.key,
  });
  final VoidCallback? execute, validate;
  final VoidCallback? openReceivedHome;
  final bool blocked;
  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkbenchViewModel>();
    final run = work.run;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('로컬 엔진 · 검증 후 명시 실행'),
          const ServerPanel(),
          SharedPanel(openReceivedHome: openReceivedHome),
          CapabilityPanel(busy: work.busy, inspect: work.inspectCapabilities),
          EngineSettingsFields(enabled: !work.busy),
          ExpansionTile(
            title: const Text('디자인 기준 / Appium 로컬 설정'),
            children: [
              DesignReferenceButton(blocked: blocked),
              if (work.design.busy) const Text('기준 파일·Engine 검증 중 (미실행)'),
              if (work.design.error != null) Text(work.design.error!),
              if (work.design.summary != null)
                SelectableText(work.design.summary!),
              TextButton(
                onPressed:
                    work.busy || work.flow.presets.isEmpty || !work.canUsePlan
                    ? null
                    : () async {
                        final ticket = work.stamp;
                        final selected = await showDialog<Map<String, dynamic>>(
                          context: context,
                          builder: (_) => PresetForm(
                            presets: work.flow.presets,
                            blueprint: run.plan!['blueprint'],
                          ),
                        );
                        if (!context.mounted || selected == null) return;
                        await work.expandPreset(selected, ticket);
                      },
                child: const Text('검증한 대상에 UX 팩 매핑'),
              ),
              EngineSettingsFields(enabled: !work.busy, advanced: true),
              const Text(
                '고정 배포판 지원이 필요합니다. 설정 파일의 endpoint/기기 정보는 XML에 저장하지 않습니다. 기기 연결은 실제 실행 때 확인하며 정적 설정 검사는 실기기 검증이 아닙니다.',
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: work.busy ? null : work.expandAuthoring,
                child: const Text('작성 XML/JSON 전개 (미실행)'),
              ),
              OutlinedButton(
                onPressed: work.busy || !work.canUsePlan
                    ? null
                    : () async {
                        final ticket = work.stamp;
                        final source = await showDialog<String>(
                          context: context,
                          builder: (_) =>
                              RepeatForm(blueprint: run.plan!['blueprint']),
                        );
                        if (!context.mounted || source == null) return;
                        await work.expandAuthoring(
                          document: source,
                          ticket: ticket,
                        );
                      },
                child: const Text('검증한 블록으로 반복 작성'),
              ),
              OutlinedButton(
                onPressed: work.busy ? null : work.exportXml,
                child: const Text('원문을 XML로 변환'),
              ),
              OutlinedButton(
                key: const Key('engine-validate'),
                onPressed: work.busy || blocked
                    ? null
                    : validate ?? work.validate,
                child: const Text('검증·계획'),
              ),
              FilledButton(
                key: const Key('engine-run'),
                onPressed: work.busy || blocked
                    ? null
                    : execute ?? work.execute,
                child: const Text('테스트 실행'),
              ),
              OutlinedButton(
                key: const Key('engine-cancel'),
                onPressed: run.running ? work.cancel : null,
                child: const Text('실행 취소'),
              ),
            ],
          ),
          if (work.message != null)
            Text(work.message!, key: const Key('workbench-message')),
          RunResults(source: work.source),
        ],
      ),
    );
  }
}

class DesignReferenceButton extends StatelessWidget {
  const DesignReferenceButton({
    this.compact = false,
    this.blocked = false,
    super.key,
  });
  final bool compact, blocked;

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkbenchViewModel>();
    final desktop = context.watch<DesktopWorkspaceViewModel?>();
    final definitions = desktop?.contract?['schema']?['definitions'];
    final supportsNative =
        definitions is Map && definitions.containsKey('nativeCaptureProfile');
    final cached = work.canUsePlan
        ? work.run.plan!['blueprint'] as Map<String, dynamic>
        : null;
    final unsupported =
        cached != null &&
        cached['target']['platform'] != 'web' &&
        !supportsNative;
    final label = compact ? '디자인 기준 추가' : 'PNG·수치 기준 연결';
    return Tooltip(
      message: work.flow.isDirty
          ? 'Flow 변경을 적용한 뒤 기준을 추가하세요.'
          : unsupported
          ? '현재 Engine은 웹 디자인 기준을 지원합니다.'
          : label,
      child: TextButton.icon(
        icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
        label: Text(
          unsupported && !compact ? '$label (현재 Engine은 웹만 지원)' : label,
        ),
        onPressed: work.busy || blocked || work.flow.isDirty || unsupported
            ? null
            : () async {
                final ticket = work.stamp;
                final settings = work.settings.execution;
                final document = desktop?.workspace.qa;
                final row = document != null && document.source == work.source
                    ? document.singleStoryboardRow
                    : null;
                final plan = cached == null
                    ? work.design.blueprintFor(settings, work.source)
                    : null;
                final input = await showDialog<ReferenceInput>(
                  context: context,
                  barrierDismissible: false,
                  builder: (context) => FutureBuilder<Map<String, dynamic>>(
                    future: plan,
                    initialData: cached,
                    builder: (context, result) {
                      final blueprint = result.data;
                      final platform = blueprint?['target']?['platform'];
                      if (blueprint == null ||
                          (platform != 'web' && !supportsNative)) {
                        final loading = blueprint == null && !result.hasError;
                        return AlertDialog(
                          title: const Text('디자인 기준 추가'),
                          content: Text(
                            loading
                                ? '현재 QA의 캡처 환경을 확인하고 있습니다…'
                                : result.hasError
                                ? 'QA 원문과 엔진 설정을 확인하세요. ${result.error}'
                                : '현재 Engine은 웹 디자인 기준을 지원합니다.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('닫기'),
                            ),
                          ],
                        );
                      }
                      return ReferenceForm(
                        root: settings.referenceRoot,
                        selectors: List<String>.from(
                          blueprint['selectors']?['selectors']?.keys ?? [],
                        ),
                        platform: platform,
                        profile: blueprint['target']['profile'],
                        storyboardRow: platform == 'web' ? row : null,
                        existingIds: {
                          for (final reference in blueprint['references'] ?? [])
                            reference['id'] as String,
                        },
                        supportsStableCapture: supportsNative,
                        loadPreview: work.design.preview,
                        chooseAsset: work.design.choose,
                        onAttach: (input) async {
                          if (work.busy || work.flow.isDirty) {
                            return '현재 작업을 마친 뒤 디자인 기준을 다시 열어 주세요.';
                          }
                          await work.attachReference(
                            input,
                            ticket,
                            validatedBlueprint: blueprint,
                          );
                          return work.message ?? work.design.error;
                        },
                      );
                    },
                  ),
                );
                if (compact && context.mounted && input != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${input.id} 기준을 QA 초안에 추가했습니다. 저장하면 프로젝트에 반영됩니다.',
                      ),
                    ),
                  );
                }
              },
      ),
    );
  }
}

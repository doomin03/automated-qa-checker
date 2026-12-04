import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/model_text_field.dart';
import '../../../app/workbench/view_models/desktop_workspace_view_model.dart';
import '../view_models/engine_settings_view_model.dart';

class EngineSettingsFields extends StatelessWidget {
  const EngineSettingsFields({
    required this.enabled,
    this.advanced = false,
    super.key,
  });
  final bool enabled, advanced;
  @override
  Widget build(BuildContext context) {
    final vm = context.watch<EngineSettingsViewModel>();
    final settings = vm.value;
    final desktop = advanced
        ? context.watch<DesktopWorkspaceViewModel?>()
        : null;
    final legacyReference = desktop?.legacyDocumentPath(device: false);
    final legacyDevice = desktop?.legacyDocumentPath(device: true);
    return Column(
      spacing: 12,
      children: advanced
          ? [
              ModelTextField(
                key: const Key('engine-reference-root'),
                value: settings.referenceRoot,
                enabled: enabled,
                onChanged: (v) =>
                    vm.update(vm.value.copyWith(referenceRoot: v)),
                caption: '기준 PNG/폰트 폴더 절대 경로 (선택)',
              ),
              if (legacyReference != null && settings.referenceRoot.isEmpty)
                TextButton(
                  onPressed: enabled
                      ? () => vm.update(
                          vm.value.copyWith(referenceRoot: legacyReference),
                        )
                      : null,
                  child: Text('이 QA에 이전 기준 폴더 사용 · $legacyReference'),
                ),
              if (desktop?.documentPlatform != 'web')
                ModelTextField(
                  key: const Key('engine-appium-config'),
                  value: settings.appiumConfig,
                  enabled: enabled,
                  onChanged: (v) =>
                      vm.update(vm.value.copyWith(appiumConfig: v)),
                  caption: 'Appium 설정 JSON 절대 경로 (모바일 실행)',
                ),
              if (legacyDevice != null && settings.appiumConfig.isEmpty)
                TextButton(
                  onPressed: enabled
                      ? () => vm.update(
                          vm.value.copyWith(appiumConfig: legacyDevice),
                        )
                      : null,
                  child: Text('이 QA에 이전 Appium 설정 사용 · $legacyDevice'),
                ),
            ]
          : [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: enabled && vm.canUseDefaults
                      ? vm.useDefaults
                      : null,
                  child: Text(
                    vm.usesAutomaticRuntime
                        ? '기본 실행 환경 사용 중'
                        : '이 앱의 기본 실행 환경 사용',
                  ),
                ),
              ),
              ModelTextField(
                key: const Key('engine-node'),
                value: settings.nodePath,
                enabled: enabled,
                onChanged: (v) => vm.update(vm.value.copyWith(nodePath: v)),
                caption: 'Node 실행 파일 절대 경로',
              ),
              ModelTextField(
                key: const Key('engine-cli'),
                value: settings.cliPath,
                enabled: enabled,
                onChanged: (v) => vm.update(vm.value.copyWith(cliPath: v)),
                caption: '설치된 aqa.mjs 절대 경로',
              ),
              ModelTextField(
                key: const Key('engine-report'),
                value: settings.reportRoot,
                enabled: enabled,
                onChanged: (v) => vm.update(vm.value.copyWith(reportRoot: v)),
                caption: '실행 결과 폴더 절대 경로',
              ),
            ],
    );
  }
}

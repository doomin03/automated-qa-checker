import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/item_picker.dart';
import '../../../core/widgets/model_text_field.dart';
import '../view_models/android_inspector_view_model.dart';
import '../services/android_golden_service.dart';
import '../services/android_inspector_service.dart';
import 'voice_qa_dialog.dart';
import '../../../app/workbench/view_models/desktop_workspace_view_model.dart';
import 'journey_media_dialog.dart';

String _selectorLabel(AndroidSelector selector) =>
    '${selector.strategy == AndroidSelectorStrategy.id ? '리소스 ID' : '접근성 ID'} · ${selector.value}';

Future<String?> chooseAndroidRunDevice(
  BuildContext context,
  AndroidInspectorViewModel inspector,
) => showDialog<String>(
  context: context,
  builder: (dialogContext) => ListenableBuilder(
    listenable: inspector,
    builder: (context, _) => AlertDialog(
      title: const Text('QA 실행 기기'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Devices(inspector),
            if (inspector.busy) const LinearProgressIndicator(),
            if (inspector.error != null) Text(inspector.error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: inspector.busy || inspector.serial == null
              ? null
              : () => Navigator.pop(dialogContext, inspector.serial),
          child: const Text('이 기기 사용'),
        ),
      ],
    ),
  ),
);

class AndroidInspectorDialog extends StatelessWidget {
  const AndroidInspectorDialog({super.key, required this.create});
  final Future<bool> Function(String name, String source, String config) create;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AndroidInspectorViewModel>();
    final screen = vm.screen;
    final wide =
        MediaQuery.sizeOf(context).width >= 1000 &&
        MediaQuery.textScalerOf(context).scale(14) < 20;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !vm.busy,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.devices_outlined, color: colors.primary),
            const SizedBox(width: 12),
            const Expanded(child: Text('Android 앱 검사')),
          ],
        ),
        scrollable: true,
        content: SizedBox(
          width: wide ? 900 : 620,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 4, child: _Devices(vm)),
                    const SizedBox(width: 18),
                    Expanded(flex: 5, child: _AppTarget(vm)),
                  ],
                )
              else ...[
                _Devices(vm),
                _AppTarget(vm),
              ],
              if (vm.busy) const LinearProgressIndicator(),
              if (vm.error != null)
                SelectableText(
                  vm.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (screen != null) ...[
                const Divider(),
                _InspectionImage(
                  screen.png,
                  label: '선택한 Android 앱의 실제 화면',
                  action: '캡처 확대',
                ),
                Text('대상 앱  ${screen.package}'),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TextButton.icon(
                      onPressed: vm.busy
                          ? null
                          : () => vm.scrollList(forward: false),
                      icon: const Icon(Icons.arrow_upward),
                      label: const Text('목록 위로'),
                    ),
                    TextButton.icon(
                      onPressed: vm.busy
                          ? null
                          : () => vm.scrollList(forward: true),
                      icon: const Icon(Icons.arrow_downward),
                      label: const Text('목록 아래로'),
                    ),
                    OutlinedButton(
                      onPressed: vm.busy || vm.saved != null
                          ? null
                          : vm.saveEvidence,
                      child: const Text('캡처를 프로젝트에 저장'),
                    ),
                  ],
                ),
                if (vm.saved != null) SelectableText(vm.saved!),
                const _AndroidGoldenPanel(),
                if (screen.selectors.isEmpty)
                  const Text(
                    '이 화면에서 고유한 리소스 ID나 접근성 ID를 찾지 못했습니다. 다른 화면을 열거나 작업실에서 선택자를 지정하세요.',
                  )
                else ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('검사할 화면 요소'),
                    subtitle: Text(
                      vm.selected == null
                          ? '고유한 요소 ${screen.selectors.length}개에서 선택'
                          : _selectorLabel(vm.selected!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.search),
                    enabled: !vm.busy,
                    onTap: vm.busy
                        ? null
                        : () async {
                            final choices = screen.selectors;
                            final index = await pickListItem(
                              context,
                              title: '검사할 화면 요소 선택',
                              labels: choices.map(_selectorLabel).toList(),
                              selected: vm.selected == null
                                  ? -1
                                  : choices.indexOf(vm.selected!),
                              searchLabel: '리소스 ID 또는 접근성 ID 검색',
                              alwaysSearch: true,
                            );
                            if (context.mounted &&
                                index != null &&
                                vm.screen == screen &&
                                choices[index] != vm.selected) {
                              vm.select(choices[index]);
                            }
                          },
                  ),
                  ModelTextField(
                    value: vm.expected,
                    enabled: vm.selected != null && !vm.busy,
                    onChanged: vm.setExpected,
                    decoration: const InputDecoration(
                      labelText: '요구사항에서 확인한 기대 문구',
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final field in AndroidTextField.values)
                        ChoiceChip(
                          label: Text('${field.label} (${field.attribute})'),
                          selected: vm.observationField == field,
                          onSelected: vm.busy
                              ? null
                              : (_) => vm.selectObservationField(field),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: vm.busy || !vm.canCheckCurrentText
                          ? null
                          : vm.checkCurrentText,
                      icon: const Icon(Icons.text_fields),
                      label: const Text('현재 화면 문구 확인'),
                    ),
                  ),
                  if (vm.textObservation case final observation?)
                    _TextObservationResult(observation, screen.package),
                  Text(
                    vm.observationField == AndroidTextField.accessibilityLabel
                        ? '접근성 문구는 현재 화면에서 확인할 수 있습니다. Appium 문구 QA를 만들려면 화면 문구(text)를 선택하세요.'
                        : '새 QA는 앱 열기 → 문구 확인 → 화면 캡처 순서입니다. 필요한 이동 단계를 작업실에 추가하세요. 선택한 기기가 작업실의 Appium 실행 대상으로 설정됩니다.',
                  ),
                ],
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: vm.busy ? null : () => Navigator.pop(context, false),
            child: const Text('닫기'),
          ),
          if (screen != null && screen.selectors.isNotEmpty)
            FilledButton(
              onPressed: vm.busy || !vm.canCreate
                  ? null
                  : () async {
                      await vm.create(create);
                      if (context.mounted && vm.error == null) {
                        Navigator.pop(context, true);
                      }
                    },
              child: const Text('Android QA 만들기'),
            ),
        ],
      ),
    );
  }
}

class _Devices extends StatelessWidget {
  const _Devices(this.vm);
  final AndroidInspectorViewModel vm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('연결된 기기', style: theme.textTheme.titleMedium),
            TextButton.icon(
              onPressed: vm.busy ? null : vm.refresh,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('기기 새로 고침'),
            ),
          ],
        ),
        if (!vm.busy && vm.devices.isEmpty && vm.error == null)
          const Text('Android 에뮬레이터를 시작하거나 USB 디버깅을 허용한 기기를 연결한 뒤 새로 고침하세요.'),
        for (final d in vm.devices)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: d.serial == vm.serial
                      ? colors.primary
                      : colors.outlineVariant,
                ),
              ),
              dense: true,
              selected: d.serial == vm.serial,
              selectedTileColor: colors.primaryContainer.withValues(alpha: .4),
              leading: Icon(
                d.serial.startsWith('emulator-')
                    ? Icons.computer
                    : Icons.smartphone,
              ),
              title: Text(
                d.model.isEmpty
                    ? d.serial
                    : vm.devices
                              .where((other) => other.model == d.model)
                              .length >
                          1
                    ? '${d.model} · ${d.serial}'
                    : d.model.replaceAll('_', ' '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  d.serial.startsWith('emulator-') ? '에뮬레이터' : 'Android 기기',
                  switch (d.state) {
                    'device' => '연결됨',
                    'unauthorized' => '휴대전화에서 USB 디버깅 승인이 필요합니다.',
                    'offline' => '오프라인',
                    _ => d.state,
                  },
                ].join(' · '),
              ),
              trailing: d.serial == vm.serial
                  ? const Icon(Icons.check_circle, size: 19)
                  : null,
              enabled: !vm.busy && d.state == 'device',
              onTap: () => vm.chooseDevice(d.serial),
            ),
          ),
      ],
    );
  }
}

class _AppTarget extends StatelessWidget {
  const _AppTarget(this.vm);
  final AndroidInspectorViewModel vm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final root = vm.workspace.projectPath(vm.projectId);
    final desktop = context.read<DesktopWorkspaceViewModel?>();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 9,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('검사할 앱', style: theme.textTheme.titleMedium),
                if (vm.serial != null)
                  OutlinedButton.icon(
                    onPressed: vm.busy ? null : vm.chooseApk,
                    icon: const Icon(Icons.install_mobile, size: 18),
                    label: const Text('APK 선택'),
                  ),
              ],
            ),
            if (vm.serial == null) const Text('연결된 기기에서 검사 대상을 선택하세요.'),
            if (vm.pendingApk case final apk?) ...[
              Text(
                '파일: ${apk.path.split(RegExp(r'[/\\]')).last}',
                style: theme.textTheme.titleSmall,
              ),
              Text('대상 기기: ${apk.serial}'),
              if (vm.pendingApkInfo case final info?)
                SelectableText(
                  '${info.package} · ${info.versionName} (${info.versionCode})',
                ),
              SelectableText(
                'SHA-256  ${apk.digest}',
                style: theme.textTheme.bodySmall,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: vm.busy ? null : () => vm.installApk(apk),
                  child: const Text('이 기기에 설치'),
                ),
              ),
              const Divider(),
            ],
            if (vm.installMessage case final message?)
              Semantics(liveRegion: true, child: Text(message)),
            if (vm.installedPackage != null)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: vm.busy ? null : vm.openInstalledApp,
                  icon: const Icon(Icons.launch, size: 17),
                  label: const Text('설치한 앱 열기'),
                ),
              ),
            if (vm.serial != null) ...[
              ModelTextField(
                value: vm.package,
                enabled: !vm.busy,
                onChanged: vm.setPackage,
                decoration: const InputDecoration(labelText: '검사할 앱 패키지명'),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(
                    onPressed: vm.busy ? null : vm.identify,
                    child: const Text('기기의 전면 앱 확인'),
                  ),
                  FilledButton(
                    onPressed: vm.busy || vm.package.trim().isEmpty
                        ? null
                        : vm.inspect,
                    child: const Text('화면·요소 확인'),
                  ),
                  if (desktop?.journeys case final recording?)
                    ListenableBuilder(
                      listenable: recording,
                      builder: (context, _) => TextButton.icon(
                        onPressed:
                            vm.busy ||
                                root == null ||
                                !AndroidInspectorService.validPackage(
                                  vm.package.trim(),
                                )
                            ? null
                            : () => showJourneyMedia(
                                context,
                                projectId: vm.projectId,
                                returnToInspector: true,
                                manual: (
                                  projectRoot: root,
                                  projectId: vm.projectId,
                                  qaId: null,
                                  serial: vm.serial!,
                                  package: vm.package.trim(),
                                ),
                              ),
                        icon: const Icon(
                          Icons.video_collection_outlined,
                          size: 18,
                        ),
                        label: Text(
                          recording.occupied &&
                                  !recording.automatic &&
                                  recording.target?.projectId == vm.projectId
                              ? '녹화 상태·종료'
                              : '여정 녹화·사진',
                        ),
                      ),
                    ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.graphic_eq, size: 18),
                label: const Text('음성 QA'),
                onPressed: vm.busy
                    ? null
                    : () => showVoiceQaDialog(context, inspector: vm),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InspectionImage extends StatelessWidget {
  const _InspectionImage(
    this.bytes, {
    required this.label,
    required this.action,
  });
  final Uint8List bytes;
  final String label, action;

  Widget _image() => Image.memory(
    bytes,
    fit: BoxFit.contain,
    semanticLabel: label,
    filterQuality: FilterQuality.none,
    errorBuilder: (_, _, _) => const Text('캡처를 표시할 수 없습니다.'),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SizedBox(height: 200, child: _image()),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          icon: const Icon(Icons.zoom_out_map, size: 17),
          label: Text(action),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _FullPreview(label: label, image: _image()),
          ),
        ),
      ),
    ],
  );
}

class _FullPreview extends StatefulWidget {
  const _FullPreview({required this.label, required this.image});
  final String label;
  final Widget image;
  @override
  State<_FullPreview> createState() => _FullPreviewState();
}

class _FullPreviewState extends State<_FullPreview> {
  final transform = TransformationController();

  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: '두 배 확대',
                  icon: const Icon(Icons.zoom_in),
                  onPressed: () {
                    transform.value = Matrix4.diagonal3Values(2, 2, 1);
                  },
                ),
                IconButton(
                  tooltip: '화면에 맞추기',
                  icon: const Icon(Icons.fit_screen_outlined),
                  onPressed: () => transform.value = Matrix4.identity(),
                ),
                IconButton(
                  tooltip: '확대 닫기',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Expanded(
            child: InteractiveViewer(
              alignment: Alignment.center,
              transformationController: transform,
              maxScale: 12,
              child: SizedBox.expand(child: widget.image),
            ),
          ),
        ],
      ),
    ),
  );
}

class _TextObservationResult extends StatelessWidget {
  const _TextObservationResult(this.result, this.target);
  final AndroidTextObservation result;
  final String target;

  @override
  Widget build(BuildContext context) {
    final verdict = switch (result.status) {
      AndroidTextStatus.matched => '문구 일치',
      AndroidTextStatus.mismatched => '문구 불일치',
      AndroidTextStatus.notFound => '대상 앱에서 선택한 요소를 찾지 못했습니다.',
      AndroidTextStatus.ambiguous => '선택자에 해당하는 요소가 ${result.matches}개입니다.',
      AndroidTextStatus.wrongApp => '다른 앱이 열려 있습니다. $target 앱을 열고 다시 확인하세요.',
      AndroidTextStatus.screenChanged => '읽는 중 화면이 바뀌었습니다. 화면·요소를 다시 확인하세요.',
      AndroidTextStatus.protectedElement => '비밀번호 입력 요소의 문구는 표시할 수 없습니다.',
      AndroidTextStatus.unavailableText =>
        '요소에 ${result.field.attribute} 속성이 없습니다.',
    };
    final time = result.observedAt.toLocal().toIso8601String().substring(
      11,
      19,
    );
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ADB 화면 관측 · $time · ${result.field.label} (${result.field.attribute})',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Text(verdict, style: Theme.of(context).textTheme.titleSmall),
          if (result.status == AndroidTextStatus.wrongApp)
            SelectableText('전면 앱  ${result.foregroundPackage}'),
          if (result.elementClass case final name?)
            SelectableText('클래스  $name'),
          SelectableText('기대 문구  ${result.expected}'),
          if (result.actual case final text?)
            SelectableText('실제 문구  ${text.isEmpty ? '(빈 문자열)' : text}'),
        ],
      ),
    );
  }
}

class _AndroidGoldenPanel extends StatefulWidget {
  const _AndroidGoldenPanel();
  @override
  State<_AndroidGoldenPanel> createState() => _AndroidGoldenPanelState();
}

class _AndroidGoldenPanelState extends State<_AndroidGoldenPanel> {
  String name = '', bounds = '';
  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AndroidInspectorViewModel>();
    final screen = vm.screen!;
    final (w, h) = AndroidGoldenService.size(screen.png);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.compare_outlined),
      title: const Text('디자인 골든 비교'),
      subtitle: Text('현재 캡처 $w×$h px'),
      trailing: const Icon(Icons.open_in_new, size: 18),
      enabled: !vm.busy,
      onTap: vm.busy
          ? null
          : () => showDetailsDialog<void>(
              context,
              title: '디자인 골든 비교',
              subtitle: '현재 캡처 $w×$h px',
              builder: (context) => ListenableBuilder(
                listenable: vm,
                builder: (context, _) => StatefulBuilder(
                  builder: (context, refresh) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      if (vm.busy) const LinearProgressIndicator(),
                      if (vm.error case final error?)
                        SelectableText(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      if (screen.display.isEmpty)
                        const Text('표시 조건을 읽을 수 없어 이 기기에서 골든 비교를 보류했습니다.')
                      else ...[
                        if (vm.goldens.isNotEmpty) ...[
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('승인된 기준'),
                            subtitle: Text(
                              vm.goldens
                                      .where((g) => g.id == vm.goldenId)
                                      .firstOrNull
                                      ?.name ??
                                  '비교할 기준 선택',
                            ),
                            trailing: const Icon(Icons.search),
                            enabled: !vm.busy,
                            onTap: vm.busy
                                ? null
                                : () async {
                                    final baselines = vm.goldens;
                                    final choice = await pickListItem(
                                      context,
                                      title: '승인된 기준 선택',
                                      labels: baselines
                                          .map((g) => g.name)
                                          .toList(),
                                      selected: baselines.indexWhere(
                                        (g) => g.id == vm.goldenId,
                                      ),
                                      searchLabel: '기준 이름 검색',
                                    );
                                    if (context.mounted &&
                                        choice != null &&
                                        baselines[choice].id != vm.goldenId) {
                                      vm.selectGolden(baselines[choice].id);
                                    }
                                  },
                          ),
                          OutlinedButton(
                            onPressed: vm.busy || vm.goldenId == null
                                ? null
                                : vm.compareGolden,
                            child: const Text('현재 캡처와 비교'),
                          ),
                        ],
                        TextFormField(
                          initialValue: name,
                          decoration: const InputDecoration(
                            labelText: '새 기준 이름',
                          ),
                          maxLength: 100,
                          enabled: !vm.busy,
                          onChanged: (v) => refresh(() => name = v),
                        ),
                        TextFormField(
                          initialValue: bounds,
                          decoration: const InputDecoration(
                            labelText: '비교 영역 x,y,너비,높이 (px)',
                            helperText: '비워 두면 전체 화면을 비교합니다.',
                          ),
                          enabled: !vm.busy,
                          onChanged: (v) => bounds = v,
                        ),
                        OutlinedButton(
                          onPressed: vm.busy || name.trim().isEmpty
                              ? null
                              : () {
                                  FocusScope.of(context).unfocus();
                                  vm.approveGolden(name, bounds);
                                },
                          child: const Text('현재 캡처를 기준으로 승인'),
                        ),
                        if (vm.comparison != null)
                          Text(vm.comparison!, semanticsLabel: vm.comparison),
                        if (vm.diff != null)
                          _InspectionImage(
                            vm.diff!,
                            label: '변경 픽셀을 분홍색으로 표시한 차이 이미지',
                            action: '차이 이미지 확대',
                          ),
                        if (vm.comparisonPath != null)
                          SelectableText(vm.comparisonPath!),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

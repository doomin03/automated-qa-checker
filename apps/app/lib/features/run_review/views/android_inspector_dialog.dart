import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/model_text_field.dart';
import '../view_models/android_inspector_view_model.dart';
import '../services/android_golden_service.dart';
import '../services/android_inspector_service.dart';

class AndroidInspectorDialog extends StatelessWidget {
  const AndroidInspectorDialog({super.key, required this.create});
  final Future<bool> Function(String name, String source, String config) create;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AndroidInspectorViewModel>();
    final screen = vm.screen;
    return PopScope(
      canPop: !vm.busy,
      child: AlertDialog(
        title: const Text('Android 앱 검사'),
        scrollable: true,
        content: SizedBox(
          width: 580,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('연결된 기기', style: Theme.of(context).textTheme.titleSmall),
                  TextButton.icon(
                    onPressed: vm.busy ? null : vm.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('기기 새로 고침'),
                  ),
                ],
              ),
              if (!vm.busy && vm.devices.isEmpty && vm.error == null)
                const Text(
                  '기기를 찾지 못했습니다. USB 디버깅을 켜고 휴대전화에서 이 PC를 허용한 뒤 새로 고침하세요.',
                ),
              for (final d in vm.devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    d.serial == vm.serial
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(
                    d.model.isEmpty ? d.serial : '${d.model} · ${d.serial}',
                  ),
                  subtitle: Text(switch (d.state) {
                    'device' => '연결됨',
                    'unauthorized' => '휴대전화에서 USB 디버깅 승인이 필요합니다.',
                    'offline' => '오프라인 · 케이블과 연결 상태를 확인하세요.',
                    _ => d.state,
                  }),
                  enabled: !vm.busy && d.state == 'device',
                  onTap: () => vm.chooseDevice(d.serial),
                ),
              if (vm.serial != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: vm.busy ? null : vm.chooseApk,
                    icon: const Icon(Icons.install_mobile),
                    label: const Text('APK 선택'),
                  ),
                ),
                if (vm.pendingApk case final apk?) ...[
                  Text('파일: ${apk.path.split(RegExp(r'[/\\]')).last}'),
                  Text('대상 기기: ${apk.serial}'),
                  SelectableText('SHA-256  ${apk.digest}'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: vm.busy ? null : () => vm.installApk(apk),
                      child: const Text('이 기기에 설치'),
                    ),
                  ),
                ],
                if (vm.installMessage != null) Text(vm.installMessage!),
                ModelTextField(
                  value: vm.package,
                  enabled: !vm.busy,
                  onChanged: vm.setPackage,
                  decoration: const InputDecoration(labelText: '검사할 앱 패키지명'),
                ),
                Wrap(
                  spacing: 8,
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
                  ],
                ),
              ],
              if (vm.busy) const LinearProgressIndicator(),
              if (vm.error != null)
                SelectableText(
                  vm.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (screen != null) ...[
                const Divider(),
                Image.memory(
                  screen.png,
                  height: 180,
                  fit: BoxFit.contain,
                  semanticLabel: '선택한 Android 앱의 실제 화면',
                  errorBuilder: (_, _, _) => const Text('캡처를 표시할 수 없습니다.'),
                ),
                Text('대상 앱  ${screen.package}'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: vm.busy || vm.saved != null
                        ? null
                        : vm.saveEvidence,
                    child: const Text('캡처를 프로젝트에 저장'),
                  ),
                ),
                if (vm.saved != null) SelectableText(vm.saved!),
                const _AndroidGoldenPanel(),
                if (screen.selectors.isEmpty)
                  const Text(
                    '이 화면에서 고유한 리소스 ID나 접근성 ID를 찾지 못했습니다. 다른 화면을 열거나 작업실에서 선택자를 지정하세요.',
                  )
                else ...[
                  DropdownButtonFormField<AndroidSelector>(
                    key: ValueKey(screen.captured),
                    isExpanded: true,
                    menuMaxHeight: 300,
                    decoration: const InputDecoration(labelText: '검사할 화면 요소'),
                    initialValue: vm.selected,
                    items: [
                      for (final selector in screen.selectors)
                        DropdownMenuItem(
                          value: selector,
                          child: Text(
                            '${selector.strategy == AndroidSelectorStrategy.id ? '리소스 ID' : '접근성 ID'} · ${selector.value}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: vm.busy ? null : vm.select,
                  ),
                  ModelTextField(
                    value: vm.expected,
                    enabled: vm.selected != null && !vm.busy,
                    onChanged: vm.setExpected,
                    decoration: const InputDecoration(
                      labelText: '요구사항에서 확인한 기대 문구',
                    ),
                  ),
                  const Text(
                    '새 QA는 앱 열기 → 문구 확인 → 화면 캡처 순서입니다. 필요한 이동 단계를 작업실에 추가하세요. 선택한 기기가 작업실의 Appium 실행 대상으로 설정됩니다.',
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
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('디자인 골든 비교'),
      subtitle: Text('현재 캡처 $w×$h px'),
      children: [
        if (screen.display.isEmpty)
          const Text('표시 조건을 읽을 수 없어 이 기기에서 골든 비교를 보류했습니다.')
        else ...[
          if (vm.goldens.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              key: ValueKey(vm.goldenId),
              isExpanded: true,
              initialValue: vm.goldenId,
              decoration: const InputDecoration(labelText: '승인된 기준'),
              onChanged: vm.busy ? null : vm.selectGolden,
              items: [
                for (final g in vm.goldens)
                  DropdownMenuItem(
                    value: g.id,
                    child: Text(g.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
            OutlinedButton(
              onPressed: vm.busy || vm.goldenId == null
                  ? null
                  : vm.compareGolden,
              child: const Text('현재 캡처와 비교'),
            ),
          ],
          TextField(
            decoration: const InputDecoration(labelText: '새 기준 이름'),
            maxLength: 100,
            enabled: !vm.busy,
            onChanged: (v) => setState(() => name = v),
          ),
          TextField(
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
                : () => vm.approveGolden(name, bounds),
            child: const Text('현재 캡처를 기준으로 승인'),
          ),
          if (vm.comparison != null)
            Text(vm.comparison!, semanticsLabel: vm.comparison),
          if (vm.diff != null)
            Image.memory(
              vm.diff!,
              height: 140,
              semanticLabel: '변경 픽셀을 분홍색으로 표시한 차이 이미지',
            ),
          if (vm.comparisonPath != null) SelectableText(vm.comparisonPath!),
        ],
      ],
    );
  }
}

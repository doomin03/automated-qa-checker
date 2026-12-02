import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/engine_execution.dart';
import '../view_models/run_view_model.dart';

class RunResults extends StatelessWidget {
  const RunResults({required this.source, super.key});
  final String source;
  @override
  Widget build(BuildContext context) {
    final vm = context.watch<RunViewModel>();
    final theme = Theme.of(context);
    final verifiedImages = {for (final image in vm.images) image.path: image};
    final comparisonPaths = {
      for (final check in vm.checks)
        for (final ref in check['artifactRefs'] as List) ref['path'] as String,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            _statusLabel(vm.status),
            key: const Key('engine-status'),
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (vm.expansion != null)
          SelectableText(
            '원본·대응표·확장 XML 보관: ${vm.expansion!.directory}\n확장 XML을 확인하고 다시 검증한 뒤 실행하세요. 편집한 초안에는 이전 반복 라벨을 적용하지 않습니다.',
          ),
        if (vm.error != null)
          Text(
            vm.error!,
            key: const Key('engine-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        for (final check in vm.checks)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 6),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                spacing: 6,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Row(
                      children: [
                        Icon(
                          switch (check['verdict']) {
                            'passed' => Icons.check_circle_outline,
                            'failed' => Icons.error_outline,
                            _ => Icons.pause_circle_outline,
                          },
                          size: 20,
                          color: check['verdict'] == 'failed'
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_checkKind(check['kind'])} · ${_statusLabel(check['verdict'])}',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${check['nodeId']} · ${check['kind']} · ${check['verdict']} · ${check['reason']}',
                    style: theme.textTheme.bodySmall,
                  ),
                  if ([
                    'expected',
                    'actual',
                    'tolerance',
                  ].any(check.containsKey))
                    _CheckValues(check: check),
                  if (check['kind'] == 'image' ||
                      (check['artifactRefs'] as List).isNotEmpty)
                    _CheckImages(check: check, images: verifiedImages),
                  if (check['fontsInjected'] == true)
                    const Text('명시한 테스트 폰트를 주입했습니다. 앱 원래 폰트 로딩 인수가 아닙니다.'),
                ],
              ),
            ),
          ),
        for (final evidence in vm.images.where(
          (image) => !comparisonPaths.contains(image.path),
        ))
          ExpansionTile(
            title: Text('검증된 PNG · ${evidence.path}'),
            children: [
              Image.memory(
                evidence.bytes,
                key: Key('evidence-image-${evidence.path}'),
                semanticLabel: '실행 캡처 ${evidence.path}',
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('이미지를 표시할 수 없습니다. 원본 증거의 해석을 확인하세요.'),
              ),
            ],
          ),
        if (vm.events.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.list_alt_outlined),
            title: Text('실행 이벤트 · ${vm.events.length}건'),
            children: [
              for (final event in vm.events)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    [
                      event['sequence'],
                      event['type'],
                      vm.iterationLabel(event['nodeId'] ?? '', source) ??
                          event['nodeId'],
                      event['outcome'],
                    ].whereType<Object>().join(' · '),
                  ),
                ),
            ],
          ),
        if (vm.plan != null)
          ExpansionTile(
            title: const Text('검증된 실행 계획'),
            children: [
              SelectableText(
                '단계 순서  ${(vm.plan!['nodeOrder'] as List).join(' → ')}\n요구 액션  ${vm.plan!['requiredActions']}',
              ),
            ],
          ),
        if (vm.result != null)
          ExpansionTile(
            key: const Key('engine-result'),
            title: const Text('엔진 결과 원문'),
            children: [
              if (vm.reportDirectory != null)
                SelectableText(
                  '결과 폴더  ${vm.reportDirectory}\n웹에서 이 폴더의 blueprint.json / events.jsonl을 여세요.',
                ),
              SelectableText(
                const JsonEncoder.withIndent('  ').convert(vm.result),
              ),
            ],
          ),
      ],
    );
  }
}

String _statusLabel(String status) => switch (status) {
  'not_started' => '실행 전',
  'validating' => '검증 중',
  'validated' => '검증 완료',
  'validation_error' => '검증 오류',
  'validation_stale' => '다시 검증 필요',
  'starting' => '실행 준비 중',
  'running' => '실행 중',
  'checking_result' => '결과 확인 중',
  'cancel_requested' => '취소 요청 중',
  'cancelled_before_start' => '시작 전 취소',
  'cancelled' => '취소됨',
  'passed' => '통과',
  'failed' => '실패',
  'blocked' => '차단됨',
  'infra_error' => '실행 환경 오류',
  _ => status,
};

String _checkKind(String kind) => switch (kind) {
  'image' => '이미지 비교',
  'layout' => '레이아웃 검사',
  'ux' => '사용성 검사',
  _ => kind,
};

class _CheckValues extends StatelessWidget {
  const _CheckValues({required this.check});
  final Map<String, dynamic> check;

  @override
  Widget build(BuildContext context) {
    const labels = {'expected': '기대값', 'actual': '실제값', 'tolerance': '허용 오차'};
    final fields = labels.entries.where(
      (entry) => check.containsKey(entry.key),
    );
    return SelectableText.rich(
      TextSpan(
        children: [
          for (final (index, field) in fields.indexed) ...[
            if (index > 0) const TextSpan(text: '\n'),
            TextSpan(
              text: '${field.value}  ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: jsonEncode(check[field.key])),
          ],
        ],
      ),
    );
  }
}

class _CheckImages extends StatelessWidget {
  const _CheckImages({required this.check, required this.images});

  final Map<String, dynamic> check;
  final Map<String, EvidenceImage> images;

  @override
  Widget build(BuildContext context) {
    const labels = {'baseline': '기준', 'actual': '실제', 'diff': '차이'};
    final refs = check['artifactRefs'] as List;
    final panels = <Widget>[];
    for (final role in labels.entries) {
      final paths = [
        for (final ref in refs)
          if (ref['role'] == role.key) ref['path'] as String,
      ];
      if (paths.isEmpty && check['kind'] != 'image') continue;
      panels.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${role.value} 이미지',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (paths.isEmpty) const Text('보고서에 이미지가 없습니다.'),
            for (final path in paths) ...[
              SelectableText(path),
              if (images[path] case final evidence?) ...[
                Image.memory(
                  evidence.bytes,
                  fit: BoxFit.contain,
                  height: 140,
                  semanticLabel: '${check['nodeId']} ${role.value} 이미지 · $path',
                  errorBuilder: (_, _, _) => const Text('PNG를 표시할 수 없습니다.'),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog.fullscreen(
                      child: Scaffold(
                        appBar: AppBar(
                          leading: const CloseButton(),
                          title: Text('${role.value} · $path'),
                        ),
                        body: InteractiveViewer(
                          maxScale: 8,
                          child: SizedBox.expand(
                            child: Image.memory(
                              evidence.bytes,
                              fit: BoxFit.contain,
                              semanticLabel: '${role.value} · $path',
                              errorBuilder: (_, _, _) =>
                                  const Center(child: Text('PNG를 표시할 수 없습니다.')),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: Text('${role.value} 이미지 확대'),
                ),
              ] else
                const Text('검증된 PNG를 확인할 수 없습니다.'),
            ],
          ],
        ),
      );
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('비교 이미지 · ${check['nodeId']}'),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final width = constraints.maxWidth;
            final columns =
                width >= panels.length * 180 + (panels.length - 1) * gap
                ? panels.length
                : 1;
            return SizedBox(
              width: width,
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final panel in panels)
                    SizedBox(
                      width: (width - (columns - 1) * gap) / columns,
                      child: panel,
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

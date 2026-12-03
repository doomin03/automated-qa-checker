import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';

import '../models/reference_input.dart';
import '../models/reference_region.dart';
import '../services/reference_crop.dart';
import 'reference_region_editor.dart';

class ReferenceForm extends StatefulWidget {
  const ReferenceForm({
    required this.root,
    required this.selectors,
    this.loadPreview,
    this.platform = 'web',
    this.supportsStableCapture = false,
    super.key,
  });
  final Future<ReferencePreview> Function(String root, String path)?
  loadPreview;
  final String root;
  final String platform;
  final bool supportsStableCapture;
  final List<String> selectors;
  @override
  State<ReferenceForm> createState() => _ReferenceFormState();
}

class _ReferenceFormState extends State<ReferenceForm> {
  final fields = <String, TextEditingController>{};
  String? error;
  ReferencePreview? preview;
  Rectangle<int>? selection;
  String? previewPath;
  bool loading = false;
  bool stabilized = false, sensitive = false;
  String orientation = 'PORTRAIT';
  bool get native => widget.platform != 'web';
  String sourceKind = 'design';
  @override
  void initState() {
    super.initState();
    for (final e in {
      'id': 'design-v1',
      'screenId': '',
      'stateId': '',
      'sourceLabel': '',
      'png': '',
      'regionId': 'region',
      'rules': '',
      'width': '1280',
      'height': '720',
      'dpr': '1',
      'browserVersion': '',
      'os': 'win32',
      'locale': 'en-US',
      'colorScheme': 'light',
      'ready': '',
      'timeout': '5000',
      'channelTolerance': '0',
      'maxDiffRatio': '0',
      'fonts': '[]',
      'osVersion': '',
      'intervalMs': '80',
      'maxSamples': '5',
    }.entries) {
      fields[e.key] = TextEditingController(text: e.value);
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget input(String key, String label) => FieldCaption(
    label,
    child: TextField(key: Key('design-$key'), controller: fields[key]),
  );
  void save() {
    try {
      if ([
        'screenId',
        'stateId',
        'sourceLabel',
      ].any((k) => fields[k]!.text.trim().isEmpty)) {
        throw const FormatException('화면·상태와 기준 출처를 입력하세요.');
      }
      if (preview != null &&
          (previewPath != fields['png']!.text || selection == null)) {
        throw const FormatException('사용할 영역을 드래그하거나 전체 화면을 선택하세요.');
      }
      final profile = native
          ? {
              'platform': widget.platform,
              'screenId': fields['screenId']!.text.trim(),
              'stateId': fields['stateId']!.text.trim(),
              'orientation': orientation,
              'osVersion': fields['osVersion']!.text.trim(),
              'widthPx': int.parse(fields['width']!.text),
              'heightPx': int.parse(fields['height']!.text),
              'pixelRatio': double.parse(fields['dpr']!.text),
              'sensitive': sensitive,
            }
          : {
              'viewport': {
                'width': int.parse(fields['width']!.text),
                'height': int.parse(fields['height']!.text),
              },
              'dpr': double.parse(fields['dpr']!.text),
              'browserVersion': fields['browserVersion']!.text,
              'os': fields['os']!.text,
              'locale': fields['locale']!.text,
              'colorScheme': fields['colorScheme']!.text,
              'fonts': jsonDecode(fields['fonts']!.text),
              'readiness': {
                'selector': fields['ready']!.text,
                'timeoutMs': int.parse(fields['timeout']!.text),
              },
            };
      Navigator.pop(
        context,
        ReferenceInput(
          root: widget.root,
          id: fields['id']!.text,
          screenId: fields['screenId']!.text.trim(),
          stateId: fields['stateId']!.text.trim(),
          sourceLabel: fields['sourceLabel']!.text.trim(),
          sourceKind: sourceKind,
          pngPath: fields['png']!.text,
          measurementsPath: fields['rules']!.text,
          profileJson: jsonEncode(profile),
          stability: stabilized
              ? {
                  'intervalMs': int.parse(fields['intervalMs']!.text),
                  'maxSamples': int.parse(fields['maxSamples']!.text),
                }
              : null,
          channelTolerance: int.parse(fields['channelTolerance']!.text),
          maxDiffRatio: double.parse(fields['maxDiffRatio']!.text),
          region: selection == null
              ? null
              : ReferenceRegion(
                  fields['regionId']!.text.trim(),
                  selection!,
                  preview!.hash,
                ),
        ),
      );
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> load() async {
    final path = fields['png']!.text;
    setState(() {
      loading = true;
      preview = null;
      previewPath = null;
      selection = null;
      error = null;
    });
    try {
      final data = await widget.loadPreview!(widget.root, path);
      if (mounted && path == fields['png']!.text) {
        setState(() {
          preview = data;
          previewPath = path;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'PNG를 열 수 없습니다. $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('새 디자인 기준 버전'),
    content: SizedBox(
      width: 700,
      height: 560,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              '기준 폴더: ${widget.root}\n이미지에서 수치를 추정하지 않습니다. 수치 JSON은 공개 measurementRules의 source 없는 배열입니다.',
            ),
            Text('현재 selector 별칭: ${widget.selectors.join(', ')}'),
            input('id', '새 기준 ID / 버전'),
            DropdownButton<String>(
              value: sourceKind,
              items: const [
                DropdownMenuItem(value: 'design', child: Text('디자인 시안')),
                DropdownMenuItem(
                  value: 'implementation',
                  child: Text('구현 화면 캡처'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => sourceKind = value);
              },
            ),
            input('screenId', '화면 ID'),
            input('stateId', '화면 상태'),
            input('sourceLabel', '원본 출처 또는 버전'),
            input('png', 'PNG 상대 경로 (선택, 최대 10 MiB)'),
            if (widget.loadPreview != null)
              TextButton(
                onPressed: loading ? null : load,
                child: Text(loading ? 'PNG 읽는 중' : 'PNG에서 비교 영역 선택'),
              ),
            if (preview != null) ...[
              input('regionId', '영역 ID (예: submitButton)'),
              ReferenceRegionEditor(
                preview!,
                onChanged: (r) => setState(() => selection = r),
              ),
              Text(
                selection == null
                    ? '비교 영역의 양 끝을 드래그하세요.'
                    : '원본 PNG 좌표 · ${selection!.left}, ${selection!.top} · ${selection!.width} × ${selection!.height} px',
              ),
              TextButton(
                onPressed: () => setState(() {
                  preview = null;
                  selection = null;
                  previewPath = null;
                }),
                child: const Text('전체 화면 사용'),
              ),
            ],
            input('rules', '수치 JSON 상대 경로 (선택, 최대 1 MiB)'),
            input(
              'width',
              native ? '기준 PNG 너비 (px)' : '기준 viewport width (CSS px)',
            ),
            input(
              'height',
              native ? '기준 PNG 높이 (px)' : '기준 viewport height (CSS px)',
            ),
            input('dpr', native ? '드라이버가 보고한 pixelRatio' : '기준 DPR'),
            if (native) ...[
              input('osVersion', '기준 기기의 OS 버전'),
              DropdownButton<String>(
                value: orientation,
                items: const [
                  DropdownMenuItem(value: 'PORTRAIT', child: Text('세로')),
                  DropdownMenuItem(value: 'LANDSCAPE', child: Text('가로')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => orientation = v);
                },
              ),
              CheckboxListTile(
                value: sensitive,
                title: const Text('민감 화면 · 이미지 수집 차단'),
                onChanged: (v) => setState(() => sensitive = v == true),
              ),
            ] else ...[
              input('browserVersion', '기준을 만든 정확 browser version'),
              input('os', '기준 OS: win32 / linux / darwin'),
              input('locale', '기준 locale'),
              input('colorScheme', '기준 theme: light / dark / no-preference'),
              input('ready', '준비 완료 selector 별칭'),
              input('timeout', '준비 timeout (ms)'),
              input('fonts', '명시 웹폰트 배열 JSON (없으면 [])'),
              if (widget.supportsStableCapture)
                CheckboxListTile(
                  value: stabilized,
                  title: const Text('연속 표본이 안정된 후 이미지 비교'),
                  onChanged: (v) => setState(() => stabilized = v == true),
                ),
              if (stabilized) ...[
                input('intervalMs', '표본 간격 (ms)'),
                input('maxSamples', '최대 표본 수'),
              ],
            ],
            input('channelTolerance', '픽셀 channel 허용 차이 (0~255)'),
            input('maxDiffRatio', '허용 diff 비율 (0~1)'),
            const Text(
              '현재 Flow의 end 진입 직전에 이미지·수치 검사 노드를 연결합니다. URL과 selector는 기존 대상 설정에서 지정하세요. 기준 원본을 덮어쓰지 않습니다.',
            ),
            if (error != null) Text(error!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: loading ? null : save,
        child: const Text('기준을 새 XML에 연결'),
      ),
    ],
  );
}

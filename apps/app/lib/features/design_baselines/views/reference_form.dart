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
    this.chooseAsset,
    this.onAttach,
    this.profile,
    this.storyboardRow,
    this.existingIds = const {},
    this.platform = 'web',
    this.supportsStableCapture = false,
    super.key,
  });
  final Future<ReferencePreview> Function(String root, String path)?
  loadPreview;
  final Future<ReferenceAssetPath?> Function(
    String root,
    ReferenceAssetKind kind,
  )?
  chooseAsset;
  final Future<String?> Function(ReferenceInput input)? onAttach;
  final Map<String, dynamic>? profile;
  final ({String screen, String state})? storyboardRow;
  final Set<String> existingIds;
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
  String? previewPath, previewRoot;
  bool loading = false;
  bool picking = false;
  bool submitting = false;
  bool stabilized = false, sensitive = false;
  String orientation = 'PORTRAIT';
  bool get native => widget.platform != 'web';
  bool get hasPng => fields['png']!.text.trim().isNotEmpty;
  String sourceKind = 'design';
  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    final viewport = profile?['viewport'];
    final readiness = profile?['readiness'];
    orientation = profile?['orientation'] ?? orientation;
    sensitive = profile?['sensitive'] == true;
    var version = 1;
    while (widget.existingIds.contains('design-v$version')) {
      version++;
    }
    for (final e in {
      'root': widget.root,
      'id': 'design-v$version',
      'screenId': profile?['screenId'] ?? widget.storyboardRow?.screen ?? '',
      'stateId': profile?['stateId'] ?? widget.storyboardRow?.state ?? '',
      'sourceLabel': '',
      'png': '',
      'regionId': 'region',
      'rules': '',
      'width': viewport?['width'] ?? profile?['widthPx'] ?? 1280,
      'height': viewport?['height'] ?? profile?['heightPx'] ?? 720,
      'dpr': profile?['dpr'] ?? profile?['pixelRatio'] ?? 1,
      'browserVersion': profile?['browserVersion'] ?? '',
      'os': profile?['os'] ?? 'win32',
      'locale': profile?['locale'] ?? 'en-US',
      'colorScheme': profile?['colorScheme'] ?? 'light',
      'ready': readiness?['selector'] ?? '',
      'timeout': readiness?['timeoutMs'] ?? 5000,
      'channelTolerance': '0',
      'maxDiffRatio': '0',
      'fonts': jsonEncode(profile?['fonts'] ?? []),
      'osVersion': profile?['osVersion'] ?? '',
      'intervalMs': '80',
      'maxSamples': '5',
    }.entries) {
      fields[e.key] = TextEditingController(text: e.value.toString());
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget input(String key, String label, {ReferenceAssetKind? kind}) {
    final field = TextField(
      key: Key('design-$key'),
      controller: fields[key],
      readOnly: key == 'root' && widget.root.isNotEmpty,
      decoration: InputDecoration(
        hintText: kind == null ? null : '기준 폴더 안의 상대 경로',
      ),
      onChanged: key == 'png'
          ? (_) => setState(() {
              preview = null;
              previewPath = null;
              selection = null;
            })
          : null,
    );
    return FieldCaption(
      label,
      child: kind == null || widget.chooseAsset == null
          ? field
          : Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: picking || loading
                      ? null
                      : () => choose(key, kind),
                  child: Text(
                    kind == ReferenceAssetKind.png ? 'PNG 파일 선택' : '수치 JSON 선택',
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> choose(String field, ReferenceAssetKind kind) async {
    final root = fields['root']!.text.trim();
    final previous = fields[field]!.text;
    setState(() => picking = true);
    try {
      final selected = await widget.chooseAsset!(root, kind);
      if (!mounted ||
          selected == null ||
          root != fields['root']!.text.trim() ||
          previous != fields[field]!.text) {
        return;
      }
      final refreshPreview =
          kind == ReferenceAssetKind.png &&
          preview != null &&
          (selected.relativePath != previewPath ||
              selected.root != previewRoot);
      setState(() {
        fields['root']!.text = selected.root;
        fields[field]!.text = selected.relativePath;
        error = null;
      });
      if (refreshPreview) await load();
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = '파일을 열 수 없습니다. 기준 폴더와 파일 경로를 확인하세요.');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> save() async {
    try {
      if (fields['root']!.text.trim().isEmpty) {
        throw const FormatException('PNG 또는 수치 JSON 파일을 선택하거나 기준 폴더를 입력하세요.');
      }
      if (widget.existingIds.contains(fields['id']!.text)) {
        throw const FormatException('이미 사용 중인 기준 ID입니다. 새 버전을 입력하세요.');
      }
      if ([
        'screenId',
        'stateId',
        'sourceLabel',
      ].any((k) => fields[k]!.text.trim().isEmpty)) {
        throw const FormatException('화면·상태와 기준 출처를 입력하세요.');
      }
      if (preview != null &&
          (previewPath != fields['png']!.text ||
              previewRoot != fields['root']!.text.trim() ||
              selection == null)) {
        throw const FormatException('사용할 영역을 드래그하거나 전체 화면을 선택하세요.');
      }
      final values = native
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
      final input = ReferenceInput(
        root: fields['root']!.text.trim(),
        id: fields['id']!.text,
        screenId: fields['screenId']!.text.trim(),
        stateId: fields['stateId']!.text.trim(),
        sourceLabel: fields['sourceLabel']!.text.trim(),
        sourceKind: sourceKind,
        pngPath: hasPng ? fields['png']!.text : '',
        measurementsPath: fields['rules']!.text,
        profileJson: jsonEncode({...?widget.profile, ...values}),
        stability: hasPng && stabilized
            ? {
                'intervalMs': int.parse(fields['intervalMs']!.text),
                'maxSamples': int.parse(fields['maxSamples']!.text),
              }
            : null,
        channelTolerance: hasPng
            ? int.parse(fields['channelTolerance']!.text)
            : 0,
        maxDiffRatio: hasPng ? double.parse(fields['maxDiffRatio']!.text) : 0,
        region: selection == null
            ? null
            : ReferenceRegion(
                fields['regionId']!.text.trim(),
                selection!,
                preview!.hash,
              ),
      );
      if (widget.onAttach != null) {
        FocusScope.of(context).unfocus();
        setState(() {
          submitting = true;
          error = null;
        });
        final message = await widget.onAttach!(input);
        if (!mounted) return;
        if (message != null) {
          setState(() {
            submitting = false;
            error = message;
          });
          return;
        }
      }
      if (mounted) Navigator.pop(context, input);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> load() async {
    final path = fields['png']!.text;
    final root = fields['root']!.text.trim();
    setState(() {
      loading = true;
      preview = null;
      previewPath = null;
      selection = null;
      error = null;
    });
    try {
      final data = await widget.loadPreview!(root, path);
      if (mounted &&
          path == fields['png']!.text &&
          root == fields['root']!.text.trim()) {
        setState(() {
          preview = data;
          previewPath = path;
          previewRoot = root;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'PNG를 열 수 없습니다. $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget captureSettings() => ExpansionTile(
    title: const Text('캡처 환경'),
    subtitle: Text(
      '${fields['width']!.text} × ${fields['height']!.text} · 배율 ${fields['dpr']!.text}',
    ),
    initiallyExpanded: widget.profile == null,
    onExpansionChanged: (_) => setState(() {}),
    tilePadding: EdgeInsets.zero,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          input('width', native ? '기준 PNG 너비 (px)' : '화면 너비 (CSS px)'),
          input('height', native ? '기준 PNG 높이 (px)' : '화면 높이 (CSS px)'),
          input('dpr', native ? '드라이버가 보고한 pixelRatio' : '기기 픽셀 배율 (DPR)'),
          if (native) ...[
            input('osVersion', '기준 기기의 OS 버전'),
            FieldCaption(
              '화면 방향',
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'PORTRAIT', label: Text('세로')),
                  ButtonSegment(value: 'LANDSCAPE', label: Text('가로')),
                ],
                selected: {orientation},
                onSelectionChanged: (values) =>
                    setState(() => orientation = values.single),
              ),
            ),
            CheckboxListTile(
              value: sensitive,
              title: const Text('민감 화면 · 이미지 수집 차단'),
              onChanged: (v) => setState(() => sensitive = v == true),
            ),
          ] else ...[
            input('browserVersion', '기준 이미지의 브라우저 버전'),
            input('os', '기준 OS: win32 / linux / darwin'),
            input('locale', '화면 언어 (예: ko-KR)'),
            input('colorScheme', '기준 theme: light / dark / no-preference'),
            if (widget.selectors.isNotEmpty)
              Text('사용할 수 있는 요소 별칭 · ${widget.selectors.join(', ')}'),
            input('ready', '화면 준비를 확인할 요소 별칭'),
            input('timeout', '화면 준비 최대 대기 시간 (ms)'),
            input('fonts', '명시 웹폰트 배열 JSON (없으면 [])'),
            if (hasPng && widget.supportsStableCapture)
              CheckboxListTile(
                value: stabilized,
                title: const Text('연속 표본이 안정된 후 이미지 비교'),
                onChanged: (v) => setState(() => stabilized = v == true),
              ),
            if (hasPng && stabilized) ...[
              input('intervalMs', '표본 간격 (ms)'),
              input('maxSamples', '최대 표본 수'),
            ],
          ],
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: AlertDialog(
      title: const Text('새 디자인 기준 버전'),
      content: SizedBox(
        width: 700,
        height: 560,
        child: AbsorbPointer(
          absorbing: submitting,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                FieldCaption(
                  '기준 출처 유형',
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'design', label: Text('디자인 시안')),
                      ButtonSegment(
                        value: 'implementation',
                        label: Text('구현 화면 캡처'),
                      ),
                    ],
                    selected: {sourceKind},
                    onSelectionChanged: (values) =>
                        setState(() => sourceKind = values.single),
                  ),
                ),
                input(
                  'png',
                  '기준 이미지 (PNG, 최대 10 MiB)',
                  kind: ReferenceAssetKind.png,
                ),
                input(
                  'rules',
                  '수치 기준 (JSON, 최대 1 MiB)',
                  kind: ReferenceAssetKind.json,
                ),
                if (hasPng && widget.loadPreview != null)
                  TextButton(
                    onPressed: loading || picking ? null : load,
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
                input('screenId', '화면 ID'),
                input('stateId', '화면 상태'),
                input('sourceLabel', '원본 출처 또는 버전'),
                input(
                  'root',
                  widget.root.isEmpty
                      ? '기준 폴더 · PNG와 수치 JSON의 상위 절대 경로'
                      : '공용 기준 폴더 · 변경은 고급 기능의 실행 설정에서',
                ),
                input('id', '새 기준 ID / 버전'),
                captureSettings(),
                if (hasPng) ...[
                  input('channelTolerance', '픽셀 채널별 허용 차이 (0~255)'),
                  input('maxDiffRatio', '허용 diff 비율 (0~1)'),
                ],
                const Text(
                  '현재 Flow의 end 진입 직전에 이미지·수치 검사 노드를 연결합니다. URL과 selector는 기존 대상 설정에서 지정하세요. 기준 원본을 덮어쓰지 않습니다.',
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (error != null) Semantics(liveRegion: true, child: Text(error!)),
        TextButton(
          onPressed: submitting ? null : () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: loading || submitting || picking ? null : save,
          child: Text(submitting ? '기준 검증 중…' : '기준을 새 XML에 연결'),
        ),
      ],
    ),
  );
}

import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/workspace.dart';
import '../../../features/design_baselines/services/reference_crop.dart';
import '../view_models/storyboard_authoring.dart';

class StoryboardDesign extends StatefulWidget {
  const StoryboardDesign({
    required this.authoring,
    required this.document,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final QaDocument document;
  @override
  State<StoryboardDesign> createState() => _StoryboardDesignState();
}

class _StoryboardDesignState extends State<StoryboardDesign> {
  late Future<List<dynamic>> references;
  Object? selectedImage;
  Future<ReferencePreview>? selectedPreview;
  @override
  void initState() {
    super.initState();
    references = widget.authoring.references(widget.document);
  }

  @override
  void didUpdateWidget(StoryboardDesign old) {
    super.didUpdateWidget(old);
    if (old.document.id != widget.document.id ||
        old.document.source != widget.document.source ||
        old.document.referenceRoot != widget.document.referenceRoot) {
      references = widget.authoring.references(widget.document);
      selectedImage = null;
      selectedPreview = null;
    }
  }

  Future<ReferencePreview> readPreview(Map image) async {
    final work = widget.authoring.desktop.work;
    final documentRoot = widget.document.referenceRoot;
    final preview = await work.design.preview(
      documentRoot != null && documentRoot.trim().isNotEmpty
          ? documentRoot
          : work.settings.execution.referenceRoot,
      image['path'] as String,
    );
    if (preview.hash != image['sha256']) {
      throw const FormatException('저장된 기준과 이미지 해시가 다릅니다.');
    }
    return preview;
  }

  void togglePreview(Object key, Map image) {
    setState(() {
      selectedImage = selectedImage == key ? null : key;
      selectedPreview = selectedImage == null ? null : readPreview(image);
    });
  }

  String imageThresholds(Map image) {
    final threshold = image['threshold'];
    if (threshold is! Map) return '허용 오차 미지정';
    final channel = threshold['channelTolerance'];
    final ratio = threshold['maxDiffRatio'];
    final labels = <String>[];
    if (channel != null) labels.add('채널별 허용 차이 $channel');
    if (ratio is num) {
      final percent = num.parse((ratio * 100).toStringAsPrecision(12));
      final formatted = percent == percent.round()
          ? percent.round().toString()
          : percent.toString();
      labels.add('다른 픽셀 허용 $formatted%');
    }
    return labels.isEmpty ? '허용 오차 미지정' : labels.join(' · ');
  }

  void inspectImage(ReferencePreview image, String title) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text(title),
            leading: IconButton(
              icon: const Icon(Icons.close),
              tooltip: '확대 보기 닫기',
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ),
          body: SizedBox.expand(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 12,
              child: Image.memory(
                image.bytes,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.none,
                semanticLabel: title,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: references,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (result.hasError) {
        return Column(
          children: [
            Text('저장된 QA 기준을 읽을 수 없습니다. ${result.error}'),
            TextButton(
              onPressed: () => setState(
                () => references = widget.authoring.references(widget.document),
              ),
              child: const Text('다시 확인'),
            ),
          ],
        );
      }
      if (result.data!.isEmpty) return const Text('이 QA에 연결된 디자인 기준이 없습니다.');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ref in result.data!) ...[
            Text(
              ref['id'].toString(),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final image in ref['images'] ?? []) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.image_outlined),
                title: Text(image['id'].toString()),
                subtitle: Text(
                  [
                    if (image['region'] != null)
                      image['region'] == 'viewport'
                          ? '전체 화면'
                          : '비교 영역 ${image['region']}',
                    imageThresholds(image),
                  ].where((part) => part.isNotEmpty).join('\n'),
                ),
                onTap: () => togglePreview((ref['id'], image['id']), image),
                trailing: IconButton(
                  tooltip: '기준 PNG 미리보기',
                  icon: Icon(
                    selectedImage == (ref['id'], image['id'])
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () =>
                      togglePreview((ref['id'], image['id']), image),
                ),
              ),
              if (selectedImage == (ref['id'], image['id']))
                FutureBuilder<ReferencePreview>(
                  future: selectedPreview,
                  builder: (context, frame) {
                    if (frame.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (frame.hasError) {
                      return Text('기준 PNG 확인 실패 · ${frame.error}');
                    }
                    final p = frame.requireData;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text('${p.width} × ${p.height} px'),
                            TextButton.icon(
                              onPressed: () =>
                                  inspectImage(p, image['id'].toString()),
                              icon: const Icon(Icons.zoom_in),
                              label: const Text('기준 PNG 확대'),
                            ),
                          ],
                        ),
                        Image.memory(
                          p.bytes,
                          height: 160,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Text('PNG를 표시할 수 없습니다.'),
                        ),
                      ],
                    );
                  },
                ),
            ],
            for (final rule in ref['measurementRules'] ?? [])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '${rule['metric']} · ${rule['expected']} ± ${rule['tolerance']} ${rule['unit']}',
                ),
              ),
          ],
        ],
      );
    },
  );
}

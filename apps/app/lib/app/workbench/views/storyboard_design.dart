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
        old.document.source != widget.document.source) {
      references = widget.authoring.references(widget.document);
      selectedImage = null;
      selectedPreview = null;
    }
  }

  Future<ReferencePreview> readPreview(Map image) async {
    final work = widget.authoring.desktop.work;
    final preview = await work.design.preview(
      work.settings.execution.referenceRoot,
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final ref in result.data!) ...[
            Text(
              ref['id'].toString(),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final image in ref['images'] ?? []) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${image['id']} · ${image['region']}'),
                subtitle: Text(
                  '픽셀 허용 차이 ${image['threshold']?['channelTolerance']} · 차이 비율 ${image['threshold']?['maxDiffRatio']}',
                ),
                trailing: IconButton(
                  tooltip: '기준 PNG 미리보기',
                  icon: const Icon(Icons.image_outlined),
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
                        Text('${p.width} × ${p.height} px'),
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

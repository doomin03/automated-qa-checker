import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'adaptive_workbench.dart';

import 'package:provider/provider.dart';

import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/canvas_layout_view_model.dart';
import '../../../core/widgets/qa_brand.dart';
import '../../../features/run_review/models/engine_execution.dart';
import '../../../features/scenario_editor/views/flow_forms.dart';

part 'blueprint_graph_parts.dart';

class BlueprintWorkspace extends StatefulWidget {
  const BlueprintWorkspace({super.key});
  @override
  State<BlueprintWorkspace> createState() => _BlueprintWorkspaceState();
}

class _BlueprintWorkspaceState extends State<BlueprintWorkspace> {
  final _transform = TransformationController();
  final _viewport = GlobalKey();
  String? _dragging, _wireFrom, _wireLabel;
  Offset? _wireEnd;
  final Map<String, Offset> _drag = {};
  bool _properties = true, _runSnapshot = false;
  String? _fitIdentity;
  String? _shownFailure;
  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _fit(Size canvas, Size viewport) {
    final scale = math
        .min(viewport.width / canvas.width, viewport.height / canvas.height)
        .clamp(.02, 1.0);
    _transform.value = Matrix4.identity()
      ..translateByDouble(
        (viewport.width - canvas.width * scale) / 2,
        (viewport.height - canvas.height * scale) / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final desktop = context.watch<DesktopWorkspaceViewModel>(),
        layout = context.watch<CanvasLayoutViewModel>();
    final flow = desktop.work.flow, run = desktop.work.run;
    final b = _runSnapshot
        ? (run.plan?['blueprint'] as Map<String, dynamic>?)
        : flow.blueprint;
    final nodes = List<Map<String, dynamic>>.from(b?['flow']['nodes'] ?? []),
        edges = List<Map<String, dynamic>>.from(b?['flow']['edges'] ?? []);
    final positions = {
      for (var i = 0; i < nodes.length; i++)
        nodes[i]['id'] as String:
            _drag[nodes[i]['id']] ?? layout.position(b!, nodes[i]['id'], i),
    };
    final size = Size(
      positions.values.fold<double>(
        300,
        (v, p) => math.max(v, p.dx + _BlockCard.width + 40),
      ),
      positions.values.fold<double>(
        240,
        (v, p) => math.max(v, p.dy + _BlockCard.height + 45),
      ),
    );
    final fitIdentity =
        '${desktop.workspace.qaId}/${nodes.map((n) => n['id']).join('/')}';
    if (nodes.isNotEmpty && _fitIdentity != fitIdentity) {
      _fitIdentity = fitIdentity;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
        if (box != null) _fit(size, box.size);
      });
    }
    final selected = nodes
        .where((n) => n['id'] == desktop.selectedNode)
        .firstOrNull;
    final matches =
        b != null && jsonEncode(b) == jsonEncode(run.plan?['blueprint']);
    final states = <String, String>{};
    if (matches) {
      for (final e in run.events) {
        if (e['type'] == 'step.started') states[e['nodeId']] = 'running';
        if (e['type'] == 'step.finished') states[e['nodeId']] = e['outcome'];
      }
      for (final id in run.result?['unvisitedNodes'] ?? []) {
        states[id] = 'unrun';
      }
    }
    final readonly = _runSnapshot || run.running;
    final currentRun =
        matches &&
        run.result?['runId'] != null &&
        run.result?['runId'] == desktop.workspace.qa?.lastRun?.runId;
    if (currentRun && _shownFailure != run.result!['runId']) {
      _shownFailure = run.result!['runId'] as String;
      final failure = states.entries
          .where((entry) => entry.value == 'failed')
          .firstOrNull;
      if (failure != null) {
        final id = desktop.workspace.qaId, runId = _shownFailure;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              desktop.workspace.qaId == id &&
              run.result?['runId'] == runId) {
            desktop.selectNode(failure.key);
          }
        });
      }
    }
    final check = currentRun
        ? run.checks.where((c) => c['nodeId'] == selected?['id']).firstOrNull
        : null;
    final failedStep = currentRun && selected != null
        ? run.events
              .where(
                (event) =>
                    event['type'] == 'step.finished' &&
                    event['nodeId'] == selected['id'] &&
                    event['outcome'] == 'failed',
              )
              .lastOrNull
        : null;
    final failureImages = (failedStep?['artifacts'] as List? ?? const [])
        .whereType<Map>()
        .where((entry) => entry['type'] == 'screenshot')
        .map((entry) => entry['path'])
        .toSet();
    final failureImage = run.images
        .where((image) => failureImages.contains(image.path))
        .firstOrNull;
    final theme = Theme.of(context), colors = theme.colorScheme;
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) => LayoutBuilder(
          builder: (context, bounds) => Column(
            children: [
              Container(
                width: double.infinity,
                height: workbenchLineHeight(context, 36),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(
                    bottom: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (bounds.maxWidth >= 1130 && b != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.account_tree_outlined,
                                color: colors.primary,
                                size: 16,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                'QA 블루프린트',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                width: 1,
                                height: 16,
                                color: colors.outlineVariant,
                              ),
                            ],
                          ),
                        ),
                      PopupMenuButton<String>(
                        tooltip: '블록 추가',
                        enabled: !readonly,
                        onSelected: (type) => flow.addNode(type),
                        itemBuilder: (_) => [
                          for (final type in flow.nodeTypes)
                            PopupMenuItem(value: type, child: Text('+ $type')),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text('+ 블록'),
                        ),
                      ),
                      TextButton(
                        onPressed: readonly ? null : desktop.applyFlow,
                        child: Text(flow.isDirty ? 'Flow 적용 *' : 'Flow 적용'),
                      ),
                      TextButton(
                        onPressed: readonly || !flow.canUndo ? null : flow.undo,
                        child: const Text('되돌리기'),
                      ),
                      TextButton(
                        onPressed: () {
                          final box =
                              _viewport.currentContext?.findRenderObject()
                                  as RenderBox?;
                          if (box != null) _fit(size, box.size);
                        },
                        child: const Text('전체 보기'),
                      ),
                      if (run.plan != null)
                        TextButton(
                          onPressed: () =>
                              setState(() => _runSnapshot = !_runSnapshot),
                          child: Text(_runSnapshot ? '편집 보기' : '실행 snapshot'),
                        ),
                      if (check != null)
                        TextButton.icon(
                          icon: const Icon(Icons.compare_outlined, size: 16),
                          label: const Text('단계 비교 보기'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: Text(
                                '${check['nodeId']} · ${check['verdict']}',
                              ),
                              content: SizedBox(
                                width: 580,
                                child: SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(check['reason'].toString()),
                                      SelectableText(
                                        '기대값 ${jsonEncode(check['expected'])}\n관측값 ${jsonEncode(check['actual'])}\n허용치 ${jsonEncode(check['tolerance'])}',
                                      ),
                                      for (final ref
                                          in check['artifactRefs'] as List) ...[
                                        Text('${ref['role']} · ${ref['path']}'),
                                        if (run.images
                                                .where(
                                                  (i) => i.path == ref['path'],
                                                )
                                                .firstOrNull
                                            case final image?)
                                          Image.memory(
                                            image.bytes,
                                            fit: BoxFit.contain,
                                          )
                                        else
                                          const Text('검증된 이미지가 없습니다.'),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(
                                    context,
                                    rootNavigator: true,
                                  ).pop(),
                                  child: const Text('닫기'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      TextButton(
                        onPressed: () async {
                          if (bounds.maxWidth >= 950) {
                            setState(() => _properties = !_properties);
                            return;
                          }
                          if (selected != null) {
                            final stamp = flow.revision;
                            final result =
                                await showDialog<Map<String, dynamic>>(
                                  context: context,
                                  builder: (_) =>
                                      NodeForm(node: selected, editor: flow),
                                );
                            if (mounted &&
                                !readonly &&
                                stamp == flow.revision &&
                                result != null) {
                              flow.updateNode(selected['id'], result);
                            }
                          } else if (b != null && !readonly) {
                            final stamp = flow.revision;
                            final result =
                                await showDialog<Map<String, dynamic>>(
                                  context: context,
                                  builder: (_) => TargetForm(
                                    blueprint: b,
                                    strategies: flow.locatorStrategies,
                                    platformStrategies: flow.platformStrategies,
                                  ),
                                );
                            if (mounted &&
                                stamp == flow.revision &&
                                result != null) {
                              flow.settings(result);
                            }
                          }
                        },
                        child: const Text('속성'),
                      ),
                    ],
                  ),
                ),
              ),
              if (flow.error != null || layout.error != null)
                Text(
                  flow.error ?? layout.error!,
                  style: const TextStyle(color: Colors.orange),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (b != null && bounds.maxWidth >= 1130)
                      SizedBox(
                        width: (bounds.maxWidth * .15).clamp(162.0, 208.0),
                        child: _BlueprintOutline(
                          title:
                              desktop.workspace.qa?.name ??
                              b['name']?.toString() ??
                              'QA',
                          nodes: nodes,
                          states: states,
                          selected: desktop.selectedNode,
                          onSelect: (id) {
                            desktop.selectNode(id);
                            setState(() => _properties = true);
                          },
                        ),
                      ),
                    Expanded(
                      child: ClipRect(
                        key: _viewport,
                        child: ColoredBox(
                          color: b == null
                              ? theme.scaffoldBackgroundColor
                              : Bp.canvas,
                          child: b == null
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text('문서를 검증하면 Blueprint가 표시됩니다.'),
                                      TextButton(
                                        onPressed: desktop.busy
                                            ? null
                                            : desktop.validate,
                                        child: const Text('검증하여 그래프 열기'),
                                      ),
                                    ],
                                  ),
                                )
                              : CustomPaint(
                                  painter: _BlueprintGrid(_transform),
                                  child: InteractiveViewer(
                                    key: const Key('blueprint-viewport'),
                                    transformationController: _transform,
                                    constrained: false,
                                    minScale: .02,
                                    maxScale: 2.5,
                                    boundaryMargin: const EdgeInsets.all(500),
                                    panEnabled:
                                        _dragging == null && _wireFrom == null,
                                    scaleEnabled:
                                        _dragging == null && _wireFrom == null,
                                    child: SizedBox(
                                      key: const Key('blueprint-canvas'),
                                      width: size.width,
                                      height: size.height,
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: CustomPaint(
                                              painter: _BlueprintPainter(
                                                positions,
                                                edges,
                                                nodes,
                                                _wireFrom,
                                                _wireLabel,
                                                _wireEnd,
                                              ),
                                            ),
                                          ),
                                          for (final node in nodes)
                                            Positioned(
                                              left: positions[node['id']]!.dx,
                                              top: positions[node['id']]!.dy,
                                              child: _BlockCard(
                                                node: node,
                                                ordinal:
                                                    nodes.indexOf(node) + 1,
                                                state: states[node['id']],
                                                selected:
                                                    desktop.selectedNode ==
                                                    node['id'],
                                                readonly: readonly,
                                                onSelect: () {
                                                  desktop.selectNode(
                                                    node['id'],
                                                  );
                                                  setState(
                                                    () => _properties = true,
                                                  );
                                                },
                                                onStart: () {
                                                  desktop.selectNode(
                                                    node['id'],
                                                  );
                                                  setState(
                                                    () =>
                                                        _dragging = node['id'],
                                                  );
                                                },
                                                onMove: (delta) => setState(
                                                  () => _drag[node['id']] =
                                                      positions[node['id']]! +
                                                      delta,
                                                ),
                                                onStop: () {
                                                  final position = _drag.remove(
                                                    node['id'],
                                                  );
                                                  if (position != null) {
                                                    layout.move(
                                                      node['id'],
                                                      position,
                                                    );
                                                  }
                                                  setState(
                                                    () => _dragging = null,
                                                  );
                                                },
                                                onWire: (label) => setState(() {
                                                  _wireFrom = node['id'];
                                                  _wireLabel = label;
                                                }),
                                                onPointer: (point) {
                                                  final box =
                                                      _viewport.currentContext
                                                              ?.findRenderObject()
                                                          as RenderBox?;
                                                  if (box != null) {
                                                    setState(
                                                      () => _wireEnd =
                                                          _transform.toScene(
                                                            box.globalToLocal(
                                                              point,
                                                            ),
                                                          ),
                                                    );
                                                  }
                                                },
                                                onConnect: (from) {
                                                  flow.connect(
                                                    from,
                                                    node['id'],
                                                    _wireLabel ?? '',
                                                  );
                                                  setState(() {
                                                    _wireFrom = null;
                                                    _wireEnd = null;
                                                  });
                                                },
                                                onWireEnd: () => setState(() {
                                                  _wireFrom = null;
                                                  _wireEnd = null;
                                                }),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    if (b != null && _properties && bounds.maxWidth >= 950)
                      SizedBox(
                        width: 270,
                        child: Material(
                          color: colors.surface,
                          shape: Border(
                            left: BorderSide(color: colors.outlineVariant),
                          ),
                          child: selected == null
                              ? SingleChildScrollView(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const _DetailCaption('세부 정보'),
                                        Text(
                                          desktop.workspace.qa?.name ??
                                              'QA 그래프',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 10),
                                        const Text('블록을 선택하여 속성을 편집하세요.'),
                                        const SizedBox(height: 16),
                                        if (b['target']?['platform']
                                            case final String platform)
                                          Text(
                                            '실행 대상  $platform',
                                            style: theme.textTheme.labelMedium,
                                          ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${nodes.length}개 블록 · ${edges.length}개 연결',
                                        ),
                                        TextButton(
                                          onPressed: readonly
                                              ? null
                                              : () async {
                                                  final result =
                                                      await showDialog<
                                                        Map<String, dynamic>
                                                      >(
                                                        context: context,
                                                        builder: (_) => TargetForm(
                                                          blueprint: b,
                                                          strategies: flow
                                                              .locatorStrategies,
                                                          platformStrategies: flow
                                                              .platformStrategies,
                                                        ),
                                                      );
                                                  if (result != null &&
                                                      mounted) {
                                                    flow.settings(result);
                                                  }
                                                },
                                          child: const Text('대상 / 선택자 설정'),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : _BlockInspector(
                                  node: selected,
                                  ordinal: nodes.indexOf(selected) + 1,
                                  edges: edges,
                                  state: states[selected['id']],
                                  check: failedStep == null
                                      ? check
                                      : {
                                          if (selected['params']?['expected'] !=
                                              null)
                                            'expected':
                                                selected['params']['expected'],
                                          if (failedStep['failure']?['message'] !=
                                              null)
                                            'reason':
                                                failedStep['failure']['message'],
                                          ...?check,
                                        },
                                  image: failureImage,
                                  onEdit: readonly
                                      ? null
                                      : () async {
                                          final revision = flow.revision,
                                              qa = desktop.workspace.qaId;
                                          final changed =
                                              await showDialog<
                                                Map<String, dynamic>
                                              >(
                                                context: context,
                                                builder: (_) => NodeForm(
                                                  node: selected,
                                                  editor: flow,
                                                ),
                                              );
                                          if (mounted &&
                                              qa == desktop.workspace.qaId &&
                                              flow.revision == revision &&
                                              !run.running &&
                                              changed != null) {
                                            flow.updateNode(
                                              selected['id'],
                                              changed,
                                            );
                                          }
                                        },
                                  onDelete: readonly
                                      ? null
                                      : () => flow.removeNode(selected['id']),
                                  onUnlink: readonly ? null : flow.removeEdge,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlueprintPainter extends CustomPainter {
  _BlueprintPainter(
    this.positions,
    this.edges,
    this.nodes,
    this.from,
    this.label,
    this.pointer,
  );
  final Map<String, Offset> positions;
  final List<Map<String, dynamic>> edges, nodes;
  final String? from, label;
  final Offset? pointer;
  @override
  void paint(Canvas canvas, Size size) {
    for (final node in nodes) {
      final pos = positions[node['id']];
      if (pos == null) continue;
      final bounds = Rect.fromLTWH(
        pos.dx - 12,
        pos.dy - 29,
        _BlockCard.width + 24,
        _BlockCard.height + 42,
      );
      final group = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
      final color = Bp.head(node);
      canvas.drawRRect(group, Paint()..color = color.withValues(alpha: .055));
      canvas.drawRRect(
        group,
        Paint()
          ..color = color.withValues(alpha: .28)
          ..style = PaintingStyle.stroke,
      );
      final title = TextPainter(
        text: TextSpan(
          text: _blockGroup(node),
          style: TextStyle(
            color: Color.lerp(Bp.muted, color, .18),
            fontSize: 10.5,
            fontFamily: 'Pretendard',
            fontFamilyFallback: ['Malgun Gothic', 'Segoe UI'],
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      title.paint(canvas, Offset(bounds.left + 11, bounds.top + 6));
      title.dispose();
    }
    void wire(String id, String? tag, Offset end) {
      final start = positions[id];
      if (start == null) return;
      final a = start + Offset(_BlockCard.width - 6, _BlockCard.outputY(tag));
      final distance = math.max(70, (end.dx - a.dx).abs() * .5);
      final pen = Paint()
        ..color = tag == 'false'
            ? const Color(0xffc78e64)
            : Bp.wire.withValues(alpha: .8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25;
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(
            a.dx + distance,
            a.dy,
            math.max(12, end.dx - distance),
            end.dy,
            end.dx,
            end.dy,
          ),
        pen,
      );
    }

    for (final edge in edges) {
      final end = positions[edge['to']];
      if (end != null) {
        wire(
          edge['from'],
          edge['label'],
          end + const Offset(6, _BlockCard.pinY),
        );
      }
    }
    if (from != null && pointer != null) wire(from!, label, pointer!);
  }

  @override
  bool shouldRepaint(covariant _BlueprintPainter old) => true;
}

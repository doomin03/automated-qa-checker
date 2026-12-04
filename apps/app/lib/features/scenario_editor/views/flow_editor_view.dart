import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/field_caption.dart';
import '../view_models/flow_editor_view_model.dart';
import '../../run_review/view_models/run_view_model.dart';
import 'flow_forms.dart';

class FlowEditorView extends StatefulWidget {
  const FlowEditorView({
    required this.loadSource,
    required this.loadPlan,
    required this.applyFlow,
    required this.canLoadPlan,
    this.onSelected,
    super.key,
  });
  final VoidCallback loadSource, loadPlan, applyFlow;
  final bool canLoadPlan;
  final ValueChanged<String?>? onSelected;
  @override
  State<FlowEditorView> createState() => _FlowEditorViewState();
}

class _FlowEditorViewState extends State<FlowEditorView> {
  String? _selected;
  String? _error;
  bool _showRun = false;
  final Map<String, Offset> _drag = {};
  final Map<String, Offset> _dragOrigins = {};

  Future<void> _connect(
    FlowEditorViewModel vm,
    List<Map<String, dynamic>> nodes,
  ) async {
    final revision = vm.revision;
    final sources = {
      for (final n in nodes)
        if (n['type'] != 'end') n['id'] as String: n['type'] as String,
    };
    String? from = sources.containsKey(_selected) ? _selected : null;
    String? to, branch;
    final edge = await showDialog<(String, String, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final isBranch = sources[from] == 'branch';
          final destinations = [
            for (final n in nodes)
              if (n['type'] != 'start' && n['id'] != from) n['id'] as String,
          ];
          return AlertDialog(
            scrollable: true,
            title: const Text('노드 연결'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  FieldCaption(
                    '출발 노드',
                    child: DropdownButton<String>(
                      key: const Key('flow-connect-from'),
                      isExpanded: true,
                      value: from,
                      hint: const Text('노드 선택'),
                      items: [
                        for (final id in sources.keys)
                          DropdownMenuItem(
                            value: id,
                            child: Text(id, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (value) => update(() {
                        from = value;
                        if (to == from) to = null;
                        branch = null;
                      }),
                    ),
                  ),
                  if (isBranch)
                    FieldCaption(
                      '분기 결과',
                      child: SegmentedButton<String>(
                        emptySelectionAllowed: true,
                        segments: const [
                          ButtonSegment(value: 'true', label: Text('참 (true)')),
                          ButtonSegment(
                            value: 'false',
                            label: Text('거짓 (false)'),
                          ),
                        ],
                        selected: {?branch},
                        onSelectionChanged: (values) =>
                            update(() => branch = values.firstOrNull),
                      ),
                    ),
                  FieldCaption(
                    '도착 노드',
                    child: DropdownButton<String>(
                      key: const Key('flow-connect-to'),
                      isExpanded: true,
                      value: to,
                      hint: const Text('노드 선택'),
                      items: [
                        for (final id in destinations)
                          DropdownMenuItem(
                            value: id,
                            child: Text(id, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: from == null
                          ? null
                          : (value) => update(() => to = value),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed:
                    from == null || to == null || (isBranch && branch == null)
                    ? null
                    : () => Navigator.pop(context, (
                        from!,
                        to!,
                        isBranch ? branch! : '',
                      )),
                child: const Text('연결 적용'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || edge == null) return;
    if (vm.revision != revision) {
      setState(() => _error = 'Flow가 변경되었습니다. 연결할 노드를 다시 선택하세요.');
      return;
    }
    setState(() => _error = null);
    vm.connect(edge.$1, edge.$2, edge.$3);
  }

  Future<void> _nodeForm(
    FlowEditorViewModel vm,
    Map<String, dynamic> node,
  ) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => NodeForm(node: node, editor: vm),
    );
    if (mounted && result != null) vm.updateNode(node['id'], result);
  }

  Future<void> _targetForm(
    FlowEditorViewModel vm,
    Map<String, dynamic> blueprint,
  ) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => TargetForm(
        blueprint: blueprint,
        strategies: vm.locatorStrategies,
        platformStrategies: vm.platformStrategies,
      ),
    );
    if (mounted && result != null) vm.settings(result);
  }

  Future<void> _settings(
    String title,
    Map<String, dynamic> value,
    void Function(Map<String, dynamic>) apply,
  ) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(value),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 700,
          height: 400,
          child: TextField(
            key: const Key('flow-settings-json'),
            controller: controller,
            maxLines: null,
            expands: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('설정 적용'),
          ),
        ],
      ),
    );
    // Dialog route finishes its exit animation before its controller is released.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (!mounted || result == null) return;
    try {
      apply(jsonDecode(result) as Map<String, dynamic>);
      setState(() => _error = null);
    } catch (_) {
      setState(() => _error = '올바른 JSON 객체를 입력하세요.');
    }
  }

  Offset _position(Map<String, dynamic> b, String id, int index) {
    final raw = b['flow']['metadata']?['presentation']?['positions']?[id];
    return _drag[id] ??
        (raw is Map && raw['x'] is num && raw['y'] is num
            ? Offset(
                (raw['x'] as num).toDouble().clamp(0, 1000000),
                (raw['y'] as num).toDouble().clamp(0, 1000000),
              )
            : Offset(24 + (index % 5) * 280, 30 + (index ~/ 5) * 160));
  }

  @override
  Widget build(BuildContext context) => Consumer<FlowEditorViewModel>(
    builder: (context, vm, _) {
      final run = context.watch<RunViewModel>();
      final b = _showRun && run.plan != null
          ? run.plan!['blueprint'] as Map<String, dynamic>
          : vm.blueprint;
      final nodes = List<Map<String, dynamic>>.from(b?['flow']['nodes'] ?? []);
      final edges = List<Map<String, dynamic>>.from(b?['flow']['edges'] ?? []);
      final ids = nodes.map((n) => n['id'] as String).toList();
      final positions = {
        for (var i = 0; i < nodes.length; i++)
          nodes[i]['id'] as String: _position(b!, nodes[i]['id'], i),
      };
      final canvasWidth = positions.values.fold<double>(
        1600,
        (width, position) => math.max(width, position.dx + 180),
      );
      final canvasHeight = positions.values.fold<double>(
        1000,
        (height, position) => math.max(height, position.dy + 120),
      );
      final selected = nodes.where((n) => n['id'] == _selected).firstOrNull;
      final matches =
          b != null && jsonEncode(b) == jsonEncode(run.plan?['blueprint']);
      final states = {for (final id in ids) id: 'pending'};
      if (matches) {
        for (final event in run.events) {
          if (event['type'] == 'step.started') {
            states[event['nodeId']] = 'running';
          }
          if (event['type'] == 'step.finished') {
            states[event['nodeId']] = event['outcome'];
          }
        }
        if (run.result != null) {
          for (final id in run.result!['unvisitedNodes'] as List) {
            states[id] = 'unrun';
          }
        }
      }
      final colors = Theme.of(context).colorScheme;
      return LayoutBuilder(
        builder: (context, space) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: space.maxHeight * .55),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (run.plan != null)
                      SwitchListTile(
                        title: const Text('실행 snapshot 보기 (읽기 전용)'),
                        value: _showRun,
                        onChanged: (v) => setState(() {
                          _showRun = v;
                          _drag.clear();
                          _dragOrigins.clear();
                        }),
                      ),
                    if (run.events.isNotEmpty && !matches)
                      const Text(
                        '편집 Flow가 실행 snapshot과 다릅니다. 실행 snapshot 보기에서 진행을 확인하세요.',
                      ),
                    if (!_showRun)
                      Wrap(
                        spacing: 6,
                        children: [
                          TextButton(
                            onPressed: vm.nodeTypes.isEmpty
                                ? null
                                : () => vm.create(),
                            child: const Text('공개 예제로 새 Flow'),
                          ),
                          TextButton(
                            onPressed: widget.loadSource,
                            child: const Text('JSON 초안 불러오기'),
                          ),
                          TextButton(
                            onPressed: widget.canLoadPlan
                                ? widget.loadPlan
                                : null,
                            child: const Text('검증 계획에서 불러오기'),
                          ),
                          TextButton(
                            onPressed: b == null ? null : widget.applyFlow,
                            child: const Text('Flow를 원문에 적용'),
                          ),
                          IconButton(
                            tooltip: '되돌리기',
                            onPressed: vm.canUndo ? vm.undo : null,
                            icon: const Icon(Icons.undo),
                          ),
                          IconButton(
                            tooltip: '다시 실행',
                            onPressed: vm.canRedo ? vm.redo : null,
                            icon: const Icon(Icons.redo),
                          ),
                        ],
                      ),
                    if (_error != null || vm.error != null)
                      Text(
                        _error ?? vm.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (b != null) ...[
                      if (!_showRun)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final type in vm.nodeTypes)
                              OutlinedButton(
                                onPressed: () {
                                  vm.addNode(type);
                                  if (vm.nodes.isNotEmpty) {
                                    _nodeForm(vm, vm.nodes.last);
                                  }
                                },
                                child: Text('+ $type'),
                              ),
                            TextButton(
                              onPressed: () => _targetForm(vm, b),
                              child: const Text('대상·선택자·TC 설정'),
                            ),
                            TextButton.icon(
                              onPressed: nodes.length < 2
                                  ? null
                                  : () => _connect(vm, nodes),
                              icon: const Icon(Icons.link),
                              label: const Text('노드 연결'),
                            ),
                            if (selected != null)
                              TextButton(
                                onPressed: () => _nodeForm(vm, selected),
                                child: const Text('노드 설정'),
                              ),
                            if (selected != null)
                              TextButton(
                                onPressed: () => _settings(
                                  '고급 노드 JSON',
                                  selected,
                                  (n) => vm.updateNode(_selected!, n),
                                ),
                                child: const Text('고급 JSON'),
                              ),
                            if (selected != null)
                              TextButton(
                                onPressed: () => vm.removeNode(_selected!),
                                child: const Text('노드 삭제'),
                              ),
                          ],
                        ),
                      if (vm.actions.isNotEmpty)
                        ExpansionTile(
                          dense: true,
                          title: const Text('공개 지원 액션'),
                          children: [SelectableText(vm.actions.join(', '))],
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (b != null) ...[
              Expanded(
                child: SingleChildScrollView(
                  physics: _drag.isNotEmpty
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    physics: _drag.isNotEmpty
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    child: SizedBox(
                      key: const Key('flow-canvas'),
                      width: canvasWidth,
                      height: canvasHeight,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _EdgesPainter(
                                edges,
                                positions,
                                colors.outline,
                              ),
                            ),
                          ),
                          for (final node in nodes)
                            Positioned(
                              left: positions[node['id']]!.dx,
                              top: positions[node['id']]!.dy,
                              child: Listener(
                                behavior: HitTestBehavior.opaque,
                                key: Key('flow-node-${node['id']}'),
                                onPointerDown: (event) => setState(() {
                                  _selected = node['id'];
                                  widget.onSelected?.call(_selected);
                                  if (!_showRun) {
                                    _drag[node['id']] = positions[node['id']]!;
                                    _dragOrigins[node['id']] =
                                        positions[node['id']]!;
                                  }
                                }),
                                onPointerMove: _showRun
                                    ? null
                                    : (event) => setState(
                                        () => _drag[node['id']] = Offset(
                                          (positions[node['id']]!.dx +
                                                  event.delta.dx)
                                              .clamp(0, canvasWidth - 150),
                                          (positions[node['id']]!.dy +
                                                  event.delta.dy)
                                              .clamp(0, canvasHeight - 100),
                                        ),
                                      ),
                                onPointerUp: (_) {
                                  final pos = _drag.remove(node['id']);
                                  final origin = _dragOrigins.remove(
                                    node['id'],
                                  );
                                  if (pos != null && pos != origin) {
                                    vm.move(node['id'], pos.dx, pos.dy);
                                  }
                                },
                                onPointerCancel: (_) => setState(() {
                                  _drag.remove(node['id']);
                                  _dragOrigins.remove(node['id']);
                                }),
                                child: Semantics(
                                  selected: _selected == node['id'],
                                  child: InkWell(
                                    onTap: () {
                                      if (_selected == node['id']) return;
                                      setState(() => _selected = node['id']);
                                      widget.onSelected?.call(_selected);
                                    },
                                    child: Ink(
                                      width: 140,
                                      height: 80,
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color:
                                            matches &&
                                                states[node['id']] == 'failed'
                                            ? colors.errorContainer
                                            : matches &&
                                                  states[node['id']] ==
                                                      'running'
                                            ? colors.primaryContainer
                                            : _selected == node['id']
                                            ? colors.secondaryContainer
                                            : colors.surfaceContainerLow,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: _selected == node['id']
                                              ? colors.primary
                                              : colors.outlineVariant,
                                          width: _selected == node['id']
                                              ? 2
                                              : 1,
                                        ),
                                      ),
                                      child: Text(
                                        '${node['id']}\n${node['type']} ${node['action'] ?? ''}\n${matches ? states[node['id']] : '편집'}',
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color:
                                              matches &&
                                                  states[node['id']] == 'failed'
                                              ? colors.onErrorContainer
                                              : colors.onSurface,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (edges.isNotEmpty)
                SizedBox(
                  height: math.min(60.0, space.maxHeight * .18),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < edges.length; i++)
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: InputChip(
                            label: Text(
                              '${edges[i]['from']} → ${edges[i]['to']} ${edges[i]['label'] ?? ''}',
                            ),
                            onDeleted: _showRun ? null : () => vm.removeEdge(i),
                          ),
                        ),
                    ],
                  ),
                ),
            ] else
              const Expanded(
                child: Center(child: Text('예제로 생성하거나 검증한 XML의 실행계획을 불러오세요.')),
              ),
          ],
        ),
      );
    },
  );
}

class _EdgesPainter extends CustomPainter {
  _EdgesPainter(this.edges, this.positions, this.color);
  final List<Map<String, dynamic>> edges;
  final Map<String, Offset> positions;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (final edge in edges) {
      final from = positions[edge['from']], to = positions[edge['to']];
      if (from == null || to == null) continue;
      final a = from + const Offset(140, 40), b = to + const Offset(0, 40);
      canvas.drawLine(a, b, pen);
      final direction = (a - b);
      final length = direction.distance;
      if (length > 0) {
        final unit = direction / length;
        final normal = Offset(-unit.dy, unit.dx);
        canvas.drawLine(b, b + unit * 12 + normal * 5, pen);
        canvas.drawLine(b, b + unit * 12 - normal * 5, pen);
      }
      final text = TextPainter(
        text: TextSpan(
          text: edge['label'] ?? '',
          style: TextStyle(color: color, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, (a + b) / 2);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgesPainter oldDelegate) => true;
}

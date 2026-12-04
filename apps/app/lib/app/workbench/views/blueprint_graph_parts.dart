part of 'blueprint_workspace.dart';

class _DetailCaption extends StatelessWidget {
  const _DetailCaption(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class _FailureFacts extends StatelessWidget {
  const _FailureFacts({required this.check});
  final Map<String, dynamic> check;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('blueprint-failure-facts'),
      padding: const EdgeInsets.all(8),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '이 블록에서 실패했습니다',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onErrorContainer,
            ),
          ),
          if (check['reason'] case final String reason)
            Text(reason, style: theme.textTheme.bodySmall),
          for (final (key, title) in [('expected', '기대'), ('actual', '실제')])
            if (check[key] != null)
              Text(
                '$title  ${check[key] is String ? check[key] : jsonEncode(check[key])}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        ],
      ),
    );
  }
}

class _BlueprintGrid extends CustomPainter {
  _BlueprintGrid(this.transform) : super(repaint: transform);
  final TransformationController transform;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Bp.canvas);
    final matrix = transform.value, scale = matrix.getMaxScaleOnAxis();
    for (final (worldStep, color) in [
      (16.0, Bp.gridMinor),
      (128.0, Bp.gridMajor),
    ]) {
      final step = worldStep * scale;
      if (step < 5) continue;
      final pen = Paint()..color = color;
      for (double x = matrix.storage[12] % step; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
      }
      for (double y = matrix.storage[13] % step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_BlueprintGrid old) => old.transform != transform;
}

String _blockTitle(Map<String, dynamic> n) {
  final declared = n['label'] ?? n['name'];
  if (declared is String && declared.trim().isNotEmpty) return declared;
  return switch (n['action'] ?? n['type']) {
    'start' => '실행 시작',
    'end' => '실행 종료',
    'launch' => '대상 열기',
    'tap' || 'click' => '요소 선택',
    'input' || 'fill' || 'type' || 'typeText' => '값 입력',
    'assertText' => '문구 확인',
    'assertVisible' => '요소 표시 확인',
    'assertLayout' => '배치 확인',
    'screenshot' => '화면 증거 저장',
    'branch' => '조건 분기',
    'wait' => '대기',
    final name => name.toString(),
  };
}

IconData _blockIcon(Map<String, dynamic> n) =>
    switch (n['action'] ?? n['type']) {
      'start' => Icons.play_arrow_rounded,
      'end' => Icons.flag_outlined,
      'tap' || 'click' => Icons.near_me_outlined,
      'screenshot' => Icons.photo_camera_outlined,
      'branch' => Icons.alt_route,
      'launch' => Icons.open_in_new,
      _ when n['type'] == 'assertion' => Icons.check_circle_outline,
      _ => Icons.widgets_outlined,
    };

String _blockGroup(Map<String, dynamic> n) =>
    switch (n['action'] ?? n['type']) {
      'screenshot' => '증거',
      'start' || 'end' || 'branch' => '흐름',
      _ when n['type'] == 'assertion' => '검증',
      _ => '동작',
    };

Color _outcomeColor(String? state) => switch (state) {
  'passed' => Bp.pass,
  'failed' => Bp.fail,
  'running' => Bp.running,
  'infra_error' || 'unsupported' => Bp.infra,
  _ => Bp.muted,
};

IconData _outcomeIcon(String? state) => switch (state) {
  'passed' => Icons.check_circle,
  'failed' => Icons.cancel,
  'running' => Icons.timelapse,
  'infra_error' || 'unsupported' => Icons.error_outline,
  _ => Icons.radio_button_unchecked,
};

typedef _BlockField = ({String label, String value});
List<_BlockField> _blockFields(Map<String, dynamic> node) {
  final params = node['params'] as Map? ?? const {};
  final fields = <_BlockField>[];
  for (final (key, label) in [
    ('selector', '대상'),
    ('target', '실행 대상'),
    ('expected', '기대값'),
  ]) {
    final value = params[key];
    if (value is String || value is num || value is bool) {
      fields.add((label: label, value: value.toString()));
    }
  }
  if (fields.isEmpty) {
    final variable = node['condition']?['variable'];
    fields.add((
      label: variable == null ? '단계' : '변수',
      value: (variable ?? node['action'] ?? node['type']).toString(),
    ));
  }
  return fields;
}

class _BlueprintOutline extends StatelessWidget {
  const _BlueprintOutline({
    required this.title,
    required this.nodes,
    required this.states,
    required this.selected,
    required this.onSelect,
  });
  final String title;
  final List<Map<String, dynamic>> nodes;
  final Map<String, String> states;
  final String? selected;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 15, 12, 9),
            child: Text(
              '실행 단계',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(
              children: [
                const Icon(Icons.account_tree_outlined, size: 16),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              children: [
                for (final n in nodes)
                  ListTile(
                    key: ValueKey('outline-${n['id']}'),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    selected: selected == n['id'],
                    selectedTileColor: colors.primary.withValues(alpha: .09),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    horizontalTitleGap: 7,
                    minLeadingWidth: 14,
                    leading: Icon(_blockIcon(n), size: 15, color: Bp.head(n)),
                    title: Text(
                      _blockTitle(n),
                      style: const TextStyle(fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: states[n['id']] == null
                        ? null
                        : Icon(
                            _outcomeIcon(states[n['id']]),
                            color: _outcomeColor(states[n['id']]),
                            size: 13,
                          ),
                    onTap: () => onSelect(n['id'] as String),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BlockCard extends StatelessWidget {
  const _BlockCard({
    required this.node,
    required this.ordinal,
    required this.state,
    required this.selected,
    required this.onSelect,
    required this.onStart,
    required this.onMove,
    required this.onStop,
    required this.onConnect,
    required this.onWire,
    required this.onPointer,
    required this.onWireEnd,
    required this.readonly,
  });
  final Map<String, dynamic> node;
  final int ordinal;
  final String? state;
  final bool selected, readonly;
  final VoidCallback onSelect, onStart, onStop, onWireEnd;
  final ValueChanged<Offset> onMove, onPointer;
  final ValueChanged<String> onConnect, onWire;
  static const width = 216.0, height = 130.0, pinY = 21.0;
  static double outputY(String? label) => label == 'false' ? height - 23 : pinY;

  @override
  Widget build(BuildContext context) {
    final id = node['id'] as String, tint = Bp.head(node);
    final accent = state == 'failed'
        ? Bp.fail
        : selected
        ? Bp.select
        : state == 'running'
        ? Bp.running
        : Bp.nodeEdge;
    final fields = _blockFields(node).take(2);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onSelect,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Bp.node,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: accent,
                    width: selected || state == 'failed' ? 2 : 1,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GestureDetector(
                        key: Key('blueprint-node-$id'),
                        onTap: onSelect,
                        onPanStart: readonly ? null : (_) => onStart(),
                        onPanUpdate: readonly ? null : (d) => onMove(d.delta),
                        onPanEnd: readonly ? null : (_) => onStop(),
                        onPanCancel: readonly ? null : onStop,
                        child: Container(
                          height: 37,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(7),
                            ),
                            gradient: LinearGradient(
                              colors: [
                                Color.lerp(tint, Colors.black, .12)!,
                                Color.lerp(Bp.node, tint, .17)!,
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _blockIcon(node),
                                size: 16,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _blockTitle(node),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              Text(
                                ordinal.toString().padLeft(2, '0'),
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                _outcomeIcon(state),
                                size: 14,
                                color: state == null
                                    ? Colors.white54
                                    : _outcomeColor(state),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(13, 7, 13, 5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final field in fields)
                                Flexible(
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: field.label == '기대값'
                                                ? const Color(0xffe895b9)
                                                : const Color(0xff83b8cf),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        field.label,
                                        style: const TextStyle(
                                          color: Bp.muted,
                                          fontSize: 10,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Bp.field,
                                            border: Border.all(
                                              color: Bp.fieldEdge,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            field.value,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Bp.text,
                                              fontSize: 11,
                                              fontFamily: 'Consolas',
                                              fontFamilyFallback: [
                                                'Malgun Gothic',
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const Spacer(),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Consolas',
                                        color: Bp.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    state ?? '미실행',
                                    key: ValueKey('blueprint-outcome-$id'),
                                    style: TextStyle(
                                      color: _outcomeColor(state),
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (node['type'] != 'start')
            Positioned(
              left: -7,
              top: pinY - 13,
              child: DragTarget<String>(
                onWillAcceptWithDetails: (d) => !readonly && d.data != id,
                onAcceptWithDetails: (d) => onConnect(d.data),
                builder: (_, c, _) =>
                    _PortMark(key: Key('pin-in-$id'), active: c.isNotEmpty),
              ),
            ),
          if (node['type'] != 'end')
            for (final label
                in node['type'] == 'branch' ? ['true', 'false'] : [''])
              Positioned(
                right: -7,
                top: outputY(label) - 13,
                child: Draggable<String>(
                  data: id,
                  maxSimultaneousDrags: readonly ? 0 : 1,
                  feedback: const Material(
                    type: MaterialType.transparency,
                    child: Icon(Icons.play_arrow, size: 16, color: Bp.wire),
                  ),
                  onDragStarted: () => onWire(label),
                  onDragUpdate: (d) => onPointer(d.globalPosition),
                  onDragEnd: (_) => onWireEnd(),
                  child: _PortMark(
                    key: Key('pin-out-$id-$label'),
                    label: label,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _BlockInspector extends StatelessWidget {
  const _BlockInspector({
    required this.node,
    required this.ordinal,
    required this.edges,
    required this.state,
    required this.check,
    required this.image,
    required this.onEdit,
    required this.onDelete,
    required this.onUnlink,
  });
  final Map<String, dynamic> node;
  final int ordinal;
  final List<Map<String, dynamic>> edges;
  final String? state;
  final Map<String, dynamic>? check;
  final EvidenceImage? image;
  final VoidCallback? onEdit, onDelete;
  final ValueChanged<int>? onUnlink;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context),
        colors = theme.colorScheme,
        id = node['id'];
    final links = edges.indexed.where(
      (pair) => pair.$2['from'] == id || pair.$2['to'] == id,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 16),
      children: [
        const _DetailCaption('세부 정보'),
        Row(
          children: [
            Icon(_blockIcon(node), size: 17, color: Bp.head(node)),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '${ordinal.toString().padLeft(2, '0')}  ${_blockTitle(node)}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (state == 'failed' && check != null) _FailureFacts(check: check!),
        if (state == 'failed' && image != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              label: '실패 시점 화면',
              image: true,
              child: Image.memory(
                image!.bytes,
                key: const Key('blueprint-failure-image'),
                height: 95,
                fit: BoxFit.contain,
              ),
            ),
          ),
        for (final field in [
          (label: '블록 ID', value: '$id'),
          ..._blockFields(node),
        ]) ...[
          Text(
            field.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(5),
            ),
            child: SelectableText(
              field.value,
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (state != null)
          Row(
            children: [
              Icon(_outcomeIcon(state), color: _outcomeColor(state), size: 14),
              const SizedBox(width: 6),
              Text(state!, style: theme.textTheme.bodySmall),
            ],
          ),
        if (onEdit != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('blueprint-edit-node'),
              onPressed: onEdit,
              icon: const Icon(Icons.tune, size: 15),
              label: const Text('속성 편집'),
            ),
          ),
        if (links.isNotEmpty) ...[
          const Divider(),
          const _DetailCaption('연결'),
          for (final (index, edge) in links)
            Row(
              children: [
                Expanded(
                  child: Text(
                    "${edge['from']} → ${edge['to']} ${edge['label'] ?? ''}",
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                if (onUnlink != null)
                  IconButton(
                    tooltip: '연결 해제',
                    onPressed: () => onUnlink!(index),
                    icon: const Icon(Icons.link_off, size: 15),
                  ),
              ],
            ),
        ],
        if (onDelete != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: onDelete, child: const Text('블록 삭제')),
          ),
      ],
    );
  }
}

class _PortMark extends StatelessWidget {
  const _PortMark({this.active = false, this.label = '', super.key});
  final bool active;
  final String label;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 26,
    width: label.isEmpty ? 26 : 64,
    child: Stack(
      alignment: Alignment.centerRight,
      children: [
        if (label.isNotEmpty)
          Positioned(
            left: 0,
            right: 22,
            child: Text(
              label,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9, color: Bp.text),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 5),
          child: Icon(
            Icons.play_arrow_rounded,
            size: 16,
            color: active ? Bp.select : Bp.wire,
          ),
        ),
      ],
    ),
  );
}

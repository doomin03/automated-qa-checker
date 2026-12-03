import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import '../../../features/project_workspace/models/storyboard.dart';

/// A screen-only destination has no state until the author or a TC identifies it.
class StoryFlowBlock {
  const StoryFlowBlock(this.key, this.screen, this.state);
  final String key, screen;
  final StoryState? state;
}

class StoryboardFlow {
  StoryboardFlow._(
    this.blocks,
    this.successors,
    this.predecessors,
    this.starts,
  );
  final Map<String, StoryFlowBlock> blocks;
  final Map<String, Set<String>> successors, predecessors;
  final List<String> starts;

  factory StoryboardFlow.fromBoard(Storyboard board, {QaJourney? journey}) {
    final blocks = <String, StoryFlowBlock>{},
        screens = <String, List<String>>{};
    final successors = <String, Set<String>>{},
        predecessors = <String, Set<String>>{};
    final starts = <String>{};
    void addEdge(String from, String to) {
      successors.putIfAbsent(from, () => {}).add(to);
      predecessors.putIfAbsent(to, () => {}).add(from);
    }

    final included = journey?.steps.toSet();
    for (final state in board.states) {
      final key = state.key;
      if (included != null && !included.contains(key)) continue;
      blocks[key] = StoryFlowBlock(key, state.screen, state);
      screens.putIfAbsent(state.screen, () => []).add(key);
    }
    final journeys = journey == null
        ? board.plan?.journeys ?? const <QaJourney>[]
        : [journey];
    for (final j in journeys) {
      starts.add(j.steps.first);
      for (var i = 1; i < j.steps.length; i++) {
        addEdge(j.steps[i - 1], j.steps[i]);
      }
    }
    if (journey != null) {
      return StoryboardFlow._(
        blocks,
        successors,
        predecessors,
        starts.toList(),
      );
    }
    for (final state in board.states) {
      final target = state.nextScreen;
      if (target == null) continue;
      final key = state.key;
      if ((successors[key] ?? const {}).any(
        (id) => blocks[id]?.screen == target,
      )) {
        continue;
      }
      final options = screens[target]!;
      if (options.length == 1) {
        addEdge(key, options.single);
      } else {
        final screenKey = 'screen/$target';
        blocks[screenKey] = StoryFlowBlock(screenKey, target, null);
        addEdge(key, screenKey);
      }
    }
    return StoryboardFlow._(blocks, successors, predecessors, starts.toList());
  }

  List<StoryState> nextStates(String key) => [
    for (final id in successors[key] ?? const <String>{}) ?blocks[id]?.state,
  ];
  List<String> nextScreens(String key) => [
    for (final id in successors[key] ?? const <String>{})
      if (blocks[id]!.state == null) blocks[id]!.screen,
  ];
}

/// Components are separate. Longest forward paths determine each layer; return
/// edges stay visible in gutters without moving an earlier step behind its child.
class StoryFlowLayout {
  StoryFlowLayout._(
    this.boxes,
    this.layers,
    this.gutters,
    this.extent,
    this.vertical,
  );
  final Map<String, Rect> boxes;
  final Map<String, int> layers;
  final Map<String, double> gutters;
  final Size extent;
  final bool vertical;

  factory StoryFlowLayout(
    StoryboardFlow graph, {
    required bool vertical,
    required Size blockSize,
  }) {
    final boxes = <String, Rect>{},
        layers = <String, int>{},
        gutters = <String, double>{};
    final width = vertical ? blockSize.height : blockSize.width;
    final height = vertical ? blockSize.width : blockSize.height;
    const margin = 22.0, gap = 66.0, rowGap = 28.0;
    var cross = margin, length = margin;
    final assigned = <String>{};
    // Prefer known journey starts when laying out a closed loop.
    final seeds = <String>{...graph.starts, ...graph.blocks.keys};
    for (final first in seeds) {
      if (!assigned.add(first)) continue;
      final component = <String>[first];
      for (var i = 0; i < component.length; i++) {
        final id = component[i];
        for (final adjacent in [
          ...?graph.successors[id],
          ...?graph.predecessors[id],
        ]) {
          if (assigned.add(adjacent)) component.add(adjacent);
        }
      }
      final visiting = <String>{}, finished = <String>{}, order = <String>[];
      final back = <(String, String)>{};
      void visit(String key) {
        if (!finished.add(key)) return;
        visiting.add(key);
        for (final to in graph.successors[key] ?? const <String>{}) {
          if (visiting.contains(to)) {
            back.add((key, to));
          } else {
            visit(to);
          }
        }
        visiting.remove(key);
        order.add(key);
      }

      for (final id in component) {
        if (graph.predecessors[id]?.isNotEmpty != true) visit(id);
      }
      for (final id in component) {
        visit(id);
      }
      final columns = SplayTreeMap<int, List<String>>();
      for (final id in order.reversed) {
        final col = layers[id] ?? 0;
        layers[id] = col;
        for (final to in graph.successors[id] ?? const <String>{}) {
          if (!back.contains((id, to))) {
            layers[to] = math.max(layers[to] ?? 0, col + 1);
          }
        }
      }
      for (final id in component) {
        columns.putIfAbsent(layers[id]!, () => []).add(id);
      }
      final count = columns.values.map((c) => c.length).reduce(math.max);
      final hasDetour = component.any(
        (id) => (graph.successors[id] ?? const <String>{}).any(
          (next) => layers[next] != layers[id]! + 1,
        ),
      );
      final top = cross + (hasDetour ? 32 : 0);
      for (final entry in columns.entries) {
        final depth = margin + entry.key * (width + gap);
        final centered = (count - entry.value.length) * (height + rowGap) / 2;
        for (final (row, id) in entry.value.indexed) {
          final across = top + centered + row * (height + rowGap);
          final pos = vertical ? Offset(across, depth) : Offset(depth, across);
          boxes[id] = pos & blockSize;
          gutters[id] = cross;
        }
        length = math.max(length, depth + width + margin);
      }
      cross = top + count * (height + rowGap) + margin;
    }
    final size = vertical ? Size(cross, length) : Size(length, cross);
    return StoryFlowLayout._(boxes, layers, gutters, size, vertical);
  }
}

import '../../project_workspace/models/storyboard.dart';

/// Verifies authoring evidence on the graph already accepted by the Engine.
/// Native capture profiles declare a screen and a state; only an executed
/// observation of the selected row can establish readiness for comparison.
void validateNativeDesignReadiness(
  Map blueprint, {
  required String target,
  required Iterable<String> stateEvidence,
  Iterable<String> implementationEvidence = const [],
}) => _checkNativeDesign(
  blueprint,
  target,
  stateEvidence,
  implementationEvidence,
);

void validateNativeJourneyDesignReadiness(
  Map blueprint, {
  required String target,
  required Iterable<Map> steps,
  Iterable<String> implementationEvidence = const [],
}) {
  if (!_native(blueprint)) return;
  final byId = {for (final step in steps) step['assertionId']: step};
  for (final node in blueprint['flow']['nodes'] as List) {
    if (!_compares(node as Map)) continue;
    final step = byId[node['id']];
    if (step == null) {
      throw StateError('디자인 비교 [${node['id']}]가 어느 여정 단계의 화면인지 확인할 수 없습니다.');
    }
    _checkNativeDesign(
      blueprint,
      target,
      [
        if (step['quote'] case final String quote) quote,
        if (step['mapping']?['quote'] case final String mapping) mapping,
      ],
      implementationEvidence,
      onlyComparison: node['id'] as String,
    );
  }
}

bool _native(Map blueprint) =>
    const {'android', 'ios'}.contains(blueprint['target']?['platform']);
bool _compares(Map node) =>
    node['type'] == 'assertion' &&
    (node['action'] == 'assertImage' || node['action'] == 'assertLayout');

void _checkNativeDesign(
  Map blueprint,
  String target,
  Iterable<String> stateEvidence,
  Iterable<String> implementationEvidence, {
  String? onlyComparison,
}) {
  if (!_native(blueprint)) return;
  final platform = blueprint['target']['platform'] as String;
  final flow = blueprint['flow'] as Map;
  final nodes = {
    for (final n in flow['nodes'] as List) n['id'] as String: n as Map,
  };
  if (!nodes.values.any(_compares)) return;

  final locators = blueprint['selectors']?['selectors'];
  final quotes = stateEvidence.where((e) => e.trim().isNotEmpty).toList();
  final edges = <String, List<String>>{};
  for (final edge in flow['edges'] as List) {
    edges
        .putIfAbsent(edge['from'] as String, () => [])
        .add(edge['to'] as String);
  }
  final routes = [
    (
      id: flow['entryNode'] as String,
      launched: false,
      ready: false,
      compared: false,
    ),
  ];
  final visited = <({String id, bool launched, bool ready, bool compared})>{};
  while (routes.isNotEmpty) {
    final path = routes.removeLast();
    if (!visited.add(path)) continue;
    final node = nodes[path.id]!;
    final action = node['action'];
    var launched = path.launched, ready = path.ready, compared = path.compared;
    if (action == 'launch') {
      launched =
          blueprint['target']['launchTargets']?[node['params']['target']] ==
          target;
      ready = false;
    } else if (_compares(node) &&
        (onlyComparison == null || path.id == onlyComparison)) {
      if (!launched || !ready) {
        throw StateError(
          '디자인 비교 [${path.id}] 전에 요청한 앱에서 이 행의 화면 상태를 확인해야 합니다. '
          '마지막 화면 조작 뒤에 채택한 근거의 고유 요소 또는 문구를 실제로 확인하는 단계를 넣어 주세요.',
        );
      }
      compared = true;
    } else if (launched &&
        _observesRow(
          node,
          locators,
          platform,
          quotes,
          implementationEvidence,
        )) {
      ready = true;
    } else if ((node['type'] == 'action' && action != 'screenshot') ||
        (node['type'] == 'assertion' && !_compares(node))) {
      // A UI mutation or a wait for a different condition can take us past
      // the verified state, e.g. waiting for the verified bubble to disappear.
      ready = false;
    }
    if (onlyComparison == null && node['type'] == 'end' && !compared) {
      throw StateError('디자인 비교를 건너뛰고 종료하는 경로가 있습니다.');
    }
    for (final id in edges[path.id] ?? const <String>[]) {
      routes.add((
        id: id,
        launched: launched,
        ready: ready,
        compared: compared,
      ));
    }
  }
}

bool _observesRow(
  Map node,
  dynamic locators,
  String platform,
  List<String> quotes,
  Iterable<String> implementationEvidence,
) {
  final action = node['action'];
  final params = node['params'];
  if (params is! Map) return false;
  final visible =
      (node['type'] == 'assertion' && action == 'assertVisible') ||
      (node['type'] == 'action' &&
          action == 'waitFor' &&
          (params['state'] ?? 'visible') == 'visible');
  final matchesText =
      node['type'] == 'assertion' &&
      (action == 'assertText' || action == 'assertValue');
  if (!visible && !matchesText) return false;
  final locator = locators?[params['selector']]?[platform];
  if (locator is! Map) return false;
  final value = locator['value'];
  if (value is! String || value.trim().isEmpty) return false;
  if (locator['strategy'] == 'xpath') {
    // A positional tree path or wildcard alone can match on any screen.
    if (!_identityXPath.hasMatch(value)) return false;
  } else if (locator['strategy'] != 'id' &&
      locator['strategy'] != 'accessibilityId') {
    return false;
  }
  final expected = params['expected'];
  final rowLocator = quotes.any((quote) => _cites(quote, value));
  if (visible) return rowLocator;
  if (expected is! String ||
      expected.trim().isEmpty ||
      !quotes.any((quote) => _cites(quote, expected))) {
    return false;
  }
  // A locator from a shared journey cannot by itself identify this row.
  // Link the implementation excerpt to the row's exact assertion text.
  return rowLocator ||
      implementationEvidence.any(
        (snippet) => _cites(snippet, value) && _cites(snippet, expected),
      );
}

final _identityXPath = RegExp(
  r'''^//(?:\*|[\w.:-]+)\[@(?:resource-id|content-desc|name|label|identifier|text)\s*=\s*(?:"[^"]+"|'[^']+')\]$''',
);

bool _cites(String text, String literal) {
  // Reject partial IDs such as "ready" borrowed from "not-ready-yet".
  final pattern = RegExp(
    '(?:^|[^\\p{L}\\p{N}_./:-])${RegExp.escape(literal)}'
    '(?=\$|[^\\p{L}\\p{N}_./:-])',
    unicode: true,
  );
  return pattern.hasMatch(text);
}

Iterable<String> linkedNativeImplementationEvidence(
  Storyboard board,
  Iterable<QaJourney> journeys,
) => {
  for (final journey in journeys)
    for (final evidence in journey.evidence)
      if (board.plan?.categories[evidence.reference] == 'code') evidence.quote,
};

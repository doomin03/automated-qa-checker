import 'package:automated_qa_desktop/features/design_baselines/models/native_design_readiness.dart';
import 'package:flutter_test/flutter_test.dart';

const target = 'org.study.app';
const receiptMarker = 'org.study.app:id/receipt_ready';
const loginMarker = 'org.study.app:id/login_empty';
const receiptEvidence = '결과 화면에는 "$receiptMarker"에 "완료"가 표시됩니다.';
const loginEvidence = '로그인 화면 고유 요소 "$loginMarker"가 표시됩니다.';

Map<String, dynamic> node(
  String id,
  String type, [
  String? action,
  Map? params,
]) => {'id': id, 'type': type, 'action': ?action, 'params': ?params};
final launch = node('open', 'action', 'launch', {'target': 'app'});
final check = node('ready', 'assertion', 'assertVisible', {
  'selector': 'receipt',
});
final compare = node('step1', 'assertion', 'assertImage');
final layout = node('step2', 'assertion', 'assertLayout');
final tap = node('tap', 'action', 'tap', {'selector': 'login'});

Map graph(
  List<Map> body, {
  String platform = 'android',
  List<(String, String)>? edges,
}) {
  final nodes = [node('start', 'start'), ...body, node('end', 'end')];
  return {
    'target': {
      'platform': platform,
      'launchTargets': {'app': target, 'other': 'org.other'},
      'profile': {'screenId': 'receipt', 'stateId': 'ready'},
    },
    'selectors': {
      'selectors': {
        for (final entry in {
          'receipt': receiptMarker,
          'login': loginMarker,
        }.entries)
          entry.key: {
            platform: {'strategy': 'id', 'value': entry.value},
          },
      },
    },
    'flow': {
      'entryNode': 'start',
      'nodes': nodes,
      'edges': [
        for (final edge
            in edges ??
                [
                  for (var i = 1; i < nodes.length; i++)
                    (nodes[i - 1]['id'] as String, nodes[i]['id'] as String),
                ])
          {'from': edge.$1, 'to': edge.$2},
      ],
    },
  };
}

void validate(Map candidate) => validateNativeDesignReadiness(
  candidate,
  target: target,
  stateEvidence: [receiptEvidence],
);

void main() {
  test('split row evidence can bind a documented locator to the observed target text', () {
    final text = node('proof', 'assertion', 'assertText', {
      'selector': 'receipt',
      'expected': '완료',
    });
    const expected = '결제하면 "완료"를 표시한다.';
    void validateSplit(Map observation, List<String> row, List<String> code) =>
        validateNativeDesignReadiness(
          graph([launch, observation, compare]),
          target: target,
          stateEvidence: row,
          implementationEvidence: code,
        );
    validateSplit(text, [expected, '결제 후 요소 "$receiptMarker"'], []);
    validateSplit(
      text,
      [expected],
      ['Receipt(identifier: "$receiptMarker", text: "완료")'],
    );
    expect(
      () => validateSplit(
        text,
        [expected],
        ['Login(identifier: "$receiptMarker", text: "대기")'],
      ),
      throwsStateError,
    );
    expect(
      () => validateSplit(
        check,
        [expected],
        ['Receipt(identifier: "$receiptMarker", text: "완료")'],
      ),
      throwsStateError,
    );
  });
  test('native profile declaration or screenshot alone never proves the selected screen', () {
    for (final platform in ['android', 'ios']) {
      final previous = graph([launch, compare], platform: platform);
      expect(() => validate(previous), throwsStateError);
      validate(graph([launch, check, compare, layout], platform: platform));
    }
    validate(graph([launch, compare], platform: 'web'));
    validate(graph([launch, check]));
  });
  test(
    'every reachable path requires the intended app and fresh visible marker',
    () {
      final branch = node('split', 'branch');
      final scenario = graph(
        [launch, branch, check, node('join', 'action', 'screenshot'), compare],
        edges: [
          ('start', 'open'),
          ('open', 'split'),
          ('split', 'ready'),
          ('ready', 'join'),
          ('split', 'join'),
          ('join', 'step1'),
          ('step1', 'end'),
        ],
      );
      expect(() => validate(scenario), throwsStateError);
      expect(() => validate(graph([check, launch, compare])), throwsStateError);
      expect(
        () => validate(
          graph([
            node('open', 'action', 'launch', {'target': 'other'}),
            check,
            compare,
          ]),
        ),
        throwsStateError,
      );
      expect(
        () => validate(graph([launch, check, compare, tap, layout])),
        throwsStateError,
      );
      expect(
        () => validate(
          graph([
            launch,
            check,
            node('gone', 'action', 'waitFor', {
              'selector': 'receipt',
              'state': 'hidden',
            }),
            compare,
          ]),
        ),
        throwsStateError,
      );
      validate(
        graph([
          launch,
          check,
          compare,
          tap,
          node('newCheck', 'action', 'waitFor', {
            'selector': 'receipt',
            'state': 'visible',
          }),
          layout,
        ]),
      );
      final skipped = graph(
        [launch, branch, check, compare],
        edges: [
          ('start', 'open'),
          ('open', 'split'),
          ('split', 'end'),
          ('split', 'ready'),
          ('ready', 'step1'),
          ('step1', 'end'),
        ],
      );
      expect(() => validate(skipped), throwsStateError);
    },
  );
  test('matches positive grounded runtime checks, not aliases, other state or substring', () {
    for (final observation in [
      node('proof', 'action', 'waitFor', {
        'selector': 'receipt',
        'state': 'hidden',
      }),
      node('proof', 'action', 'waitFor', {
        'selector': 'receipt',
        'state': 'attached',
      }),
      node('proof', 'assertion', 'assertVisible', {'selector': 'login'}),
      node('proof', 'assertion', 'assertText', {
        'selector': 'receipt',
        'expected': '환불',
      }),
    ]) {
      expect(
        () => validate(graph([launch, observation, compare])),
        throwsStateError,
      );
    }
    for (final action in ['assertText', 'assertValue']) {
      validate(
        graph([
          launch,
          node('proof', 'assertion', action, {
            'selector': 'receipt',
            'expected': '완료',
          }),
          compare,
        ]),
      );
    }
    expect(
      () => validateNativeDesignReadiness(
        graph([launch, check, compare]),
        target: target,
        stateEvidence: ['receipt', '${receiptMarker}_OLD'],
      ),
      throwsStateError,
    );
  });
  test('journey comparisons bind to their own accepted step and reject unmapped checks', () {
    final steps = [
      {'assertionId': 'step1', 'quote': receiptEvidence},
      {'assertionId': 'step2', 'quote': loginEvidence},
    ];
    void validateJourney(List<Map> body) =>
        validateNativeJourneyDesignReadiness(
          graph(body),
          target: target,
          steps: steps,
        );
    expect(
      () => validateJourney([launch, check, compare, layout]),
      throwsStateError,
    );
    validateJourney([
      launch,
      check,
      compare,
      tap,
      node('proofLogin', 'assertion', 'assertVisible', {'selector': 'login'}),
      layout,
    ]);
    expect(
      () => validateJourney([
        launch,
        check,
        node('unknown', 'assertion', 'assertImage'),
      ]),
      throwsStateError,
    );
  });
}

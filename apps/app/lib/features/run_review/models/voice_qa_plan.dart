import 'dart:convert';
import 'dart:math';

import '../services/android_inspector_service.dart';

String newVoiceId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

bool voiceIdIsValid(String id) =>
    id.length == 32 && RegExp(r'^[a-f0-9]+$').hasMatch(id);

String _text(dynamic value, int limit) {
  if (value is! String || value.trim().isEmpty || value.length > limit) {
    throw const FormatException('음성 검사에 필요한 문구를 확인하세요.');
  }
  return value;
}

void _known(Map<String, dynamic> data, Set<String> keys) {
  if (data.keys.any((key) => !keys.contains(key))) {
    throw const FormatException('음성 계획에 지원하지 않는 필드가 있습니다.');
  }
}

sealed class VoiceStep {
  const VoiceStep();
  String get label;
  Map<String, dynamic> toJson();

  static VoiceStep read(Map<String, dynamic> item) {
    switch (item['kind']) {
      case 'speech':
        _known(item, {'kind', 'fixture', 'name'});
        final digest = _text(item['fixture'], 64);
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
          throw const FormatException('발화 파일의 SHA-256을 확인하세요.');
        }
        return VoiceSpeech(digest, _text(item['name'], 255));
      case 'silence':
        _known(item, {'kind', 'durationMs'});
        final ms = item['durationMs'];
        if (ms is! int || ms < 1 || ms > 60000) {
          throw const FormatException('침묵 시간은 1~60,000ms로 입력하세요.');
        }
        return VoiceSilence(ms);
      case 'observe':
        _known(item, {
          'kind',
          'strategy',
          'selector',
          'expected',
          'field',
          'condition',
        });
        final strategy = AndroidSelectorStrategy.values
            .where((s) => s.name == item['strategy'])
            .firstOrNull;
        final field = AndroidTextField.values
            .where((s) => s.attribute == item['field'])
            .firstOrNull;
        if (strategy == null ||
            field == null ||
            !{null, 'equals', 'absent'}.contains(item['condition'])) {
          throw const FormatException('화면 검사의 요소 종류, 관측 속성과 조건을 확인하세요.');
        }
        return VoiceObserve(
          (strategy: strategy, value: _text(item['selector'], 4096)),
          field,
          _text(item['expected'], 4096),
          absent: item['condition'] == 'absent',
        );
      default:
        throw const FormatException('지원하지 않는 음성 단계입니다.');
    }
  }
}

class VoiceSpeech extends VoiceStep {
  const VoiceSpeech(this.fixture, this.name);
  final String fixture, name;
  @override
  String get label => '발화 · $name';
  @override
  Map<String, dynamic> toJson() => {
    'kind': 'speech',
    'fixture': fixture,
    'name': name,
  };
}

class VoiceSilence extends VoiceStep {
  const VoiceSilence(this.durationMs);
  final int durationMs;
  @override
  String get label => '침묵 · ${durationMs / 1000}초';
  @override
  Map<String, dynamic> toJson() => {
    'kind': 'silence',
    'durationMs': durationMs,
  };
}

class VoiceObserve extends VoiceStep {
  const VoiceObserve(
    this.selector,
    this.field,
    this.expected, {
    this.absent = false,
  });
  final AndroidSelector selector;
  final AndroidTextField field;
  final String expected;
  final bool absent;
  @override
  String get label => '${absent ? '요소 사라짐' : field.label} · $expected';
  @override
  Map<String, dynamic> toJson() => {
    'kind': 'observe',
    'strategy': selector.strategy.name,
    'selector': selector.value,
    'field': field.attribute,
    'expected': expected,
    if (absent) 'condition': 'absent',
  };
}

class VoiceQaPlan {
  VoiceQaPlan(this.id, this.name, this.tc, this.package, List<VoiceStep> steps)
    : steps = List.unmodifiable(steps);
  final String id, name, tc, package;
  final List<VoiceStep> steps;
  Map<String, dynamic> toJson() => {
    'schemaVersion': 'qa.voice-plan/v1',
    'id': id,
    'name': name,
    'tc': tc,
    'package': package,
    'steps': [for (final step in steps) step.toJson()],
  };
  String get canonical => jsonEncode(toJson());
  factory VoiceQaPlan.read(dynamic data) {
    if (data is! Map<String, dynamic> ||
        data['schemaVersion'] != 'qa.voice-plan/v1') {
      throw const FormatException('음성 계획 형식을 확인하세요.');
    }
    _known(data, {'schemaVersion', 'id', 'name', 'tc', 'package', 'steps'});
    final id = _text(data['id'], 32), name = _text(data['name'], 200);
    final tc = data['tc'],
        package = _text(data['package'], 255),
        raw = data['steps'];
    if (!voiceIdIsValid(id) ||
        tc is! String ||
        tc.length > 500 ||
        !AndroidInspectorService.validPackage(package) ||
        raw is! List ||
        raw.isEmpty ||
        raw.length > 64 ||
        raw.any((e) => e is! Map<String, dynamic>)) {
      throw const FormatException('음성 계획 ID·대상 앱·연결 TC와 1~64개 단계를 확인하세요.');
    }
    final steps = raw.cast<Map<String, dynamic>>().map(VoiceStep.read).toList();
    if (!steps.any((s) => s is VoiceSpeech || s is VoiceSilence) ||
        steps.last is! VoiceObserve) {
      throw const FormatException('발화 또는 침묵을 추가하고 마지막에 화면 확인 단계를 넣으세요.');
    }
    final present = <(AndroidSelector, AndroidTextField, String)>{};
    for (final step in steps.whereType<VoiceObserve>()) {
      final key = (step.selector, step.field, step.expected);
      if (step.absent) {
        if (!present.remove(key)) {
          throw const FormatException('사라짐 확인 전에 같은 요소의 문구 일치 단계를 추가하세요.');
        }
      } else {
        present.add(key);
      }
    }
    return VoiceQaPlan(id, name, tc, package, steps);
  }
}

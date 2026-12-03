import 'dart:convert';

import 'package:crypto/crypto.dart';

String _string(dynamic value, int max) {
  if (value is! String ||
      value.trim().isEmpty ||
      utf8.encode(value).length > max) {
    throw const FormatException('스토리보드 문자열 길이 또는 내용이 올바르지 않습니다.');
  }
  return value;
}

List<Map<String, dynamic>> _items(dynamic value, int max) {
  if (value is! List ||
      value.isEmpty ||
      value.length > max ||
      value.any((v) => v is! Map<String, dynamic>)) {
    throw const FormatException('스토리보드 목록 형식 또는 개수를 확인하세요.');
  }
  return value.cast<Map<String, dynamic>>();
}

String storyDigest(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

class StorySource {
  StorySource(String role, String reference, String content)
    : role = _string(role, 16),
      reference = _string(reference, 2048),
      content = _string(content, 262144) {
    if (!['plan', 'mockup', 'figma'].contains(role)) {
      throw const FormatException('지원하지 않는 자료 역할입니다.');
    }
    if (RegExp(r'^(?:https?://\S+|[A-Za-z]:[\\/][^\r\n]+)$')
        .hasMatch(content.trim())) {
      throw const FormatException('링크나 경로와 함께 자료 본문이나 export 내용을 제공하세요.');
    }
  }
  final String role, reference, content;
  String get version => sha256.convert(utf8.encode(content)).toString();
  Map<String, dynamic> toJson() => {
    'role': role,
    'reference': reference,
    'content': content,
    'version': version,
  };
  factory StorySource.read(Map<String, dynamic> j) {
    final s = StorySource(j['role'], j['reference'], j['content']);
    if (j['version'] != s.version) {
      throw const FormatException('자료 버전이 일치하지 않습니다.');
    }
    return s;
  }
}

class StoryOption {
  const StoryOption(this.expected, this.role, this.quote);
  final String expected, role, quote;
  Map<String, dynamic> toJson() => {
    'expected': expected,
    'role': role,
    'quote': quote,
  };
}

class StoryState {
  StoryState(
    this.screen,
    this.state,
    this.transition,
    this.options,
    this.choice, [
    this.nextScreen,
  ]);
  final String screen, state, transition;
  final List<StoryOption> options;
  final int? choice;
  final String? nextScreen;
  String get key => storyDigest([screen, state]);
  StoryState select(int? index) =>
      StoryState(screen, state, transition, options, index, nextScreen);
  Map<String, dynamic> toJson() => {
    'screen': screen,
    'state': state,
    'transition': transition,
    'options': options.map((v) => v.toJson()).toList(),
    'choice': choice,
    if (nextScreen != null) 'nextScreen': nextScreen,
  };
}

enum StoryScope { state, screen, project }

class Storyboard {
  Storyboard._(this.sources, this.states);
  final List<StorySource> sources;
  final List<StoryState> states;
  factory Storyboard.parse(
    List<StorySource> sources,
    dynamic rows, {
    bool saved = false,
  }) {
    if (sources.length != 2 ||
        sources.first.role != 'plan' ||
        !['mockup', 'figma'].contains(sources.last.role)) {
      throw const FormatException('기획과 시각 자료를 함께 선택하세요.');
    }
    final seen = <String>{};
    final states = <StoryState>[];
    for (final row in _items(rows, 128)) {
      final options = <StoryOption>[];
      for (final o in _items(row['options'], 8)) {
        final role = _string(o['role'], 16), quote = _string(o['quote'], 2048);
        if (!sources.any((s) => s.role == role && s.content.contains(quote))) {
          throw const FormatException('선택한 자료 원문에서 AI가 인용한 근거를 찾지 못했습니다.');
        }
        options.add(StoryOption(_string(o['expected'], 2048), role, quote));
      }
      final choice = saved ? row['choice'] : null;
      if (choice != null &&
          (choice is! int || choice < 0 || choice >= options.length)) {
        throw const FormatException('저장된 검토 결정을 확인하세요.');
      }
      final state = StoryState(
        _string(row['screen'], 192),
        _string(row['state'], 192),
        _string(row['transition'], 2048),
        List.unmodifiable(options),
        choice,
        row['nextScreen'] == null ? null : _string(row['nextScreen'], 192),
      );
      if (!seen.add(state.key)) throw const FormatException('중복 화면 상태입니다.');
      states.add(state);
    }
    final screens = states.map((state) => state.screen).toSet();
    if (states.any(
      (state) =>
          state.nextScreen != null && !screens.contains(state.nextScreen),
    )) {
      throw const FormatException('이어지는 화면이 스토리보드에 없습니다.');
    }
    return Storyboard._(List.unmodifiable(sources), List.unmodifiable(states));
  }
  Storyboard connect(String stateKey, String? destination) {
    if (!states.any((s) => s.key == stateKey) ||
        (destination != null && !states.any((s) => s.screen == destination))) {
      throw const FormatException('연결할 화면과 상태를 확인하세요.');
    }
    return Storyboard._(
      sources,
      List.unmodifiable(
        states.map(
          (s) => s.key == stateKey
              ? StoryState(
                  s.screen,
                  s.state,
                  s.transition,
                  s.options,
                  s.choice,
                  destination,
                )
              : s,
        ),
      ),
    );
  }

  Storyboard review(String key, int? choice) {
    final state = states.firstWhere((s) => s.key == key);
    if (choice != null && (choice < 0 || choice >= state.options.length)) {
      throw RangeError.index(choice, state.options);
    }
    return Storyboard._(
      sources,
      List.unmodifiable(states.map((s) => s.key == key ? s.select(choice) : s)),
    );
  }

  List<StoryState> scoped(StoryScope scope, StoryState current) => states
      .where(
        (s) => switch (scope) {
          StoryScope.state => s.key == current.key,
          StoryScope.screen => s.screen == current.screen,
          StoryScope.project => true,
        },
      )
      .toList();
  Map<String, dynamic> toJson() => {
    'sources': sources.map((v) => v.toJson()).toList(),
    'states': states.map((v) => v.toJson()).toList(),
  };
  factory Storyboard.read(Map<String, dynamic> j) => Storyboard.parse(
    _items(j['sources'], 2).map(StorySource.read).toList(),
    j['states'],
    saved: true,
  );
}

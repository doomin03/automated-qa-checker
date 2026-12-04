import 'dart:convert';

import '../../../core/authoring_profile.dart';
import 'storyboard.dart';

class SessionGuidance {
  const SessionGuidance._(this.mode, this.reference, this.content);
  static const none = SessionGuidance._('none', '', '');
  final String mode, reference, content;

  factory SessionGuidance.read(dynamic value) {
    if (value is! Map ||
        !const {'none', 'internal', 'external'}.contains(value['mode']) ||
        value['reference'] is! String ||
        value['content'] is! String) {
      throw const FormatException('세션 지침을 확인하세요.');
    }
    final mode = value['mode'] as String;
    final reference = value['reference'] as String,
        content = value['content'] as String;
    if (mode == 'none') {
      if (content.isNotEmpty || reference.isNotEmpty) {
        throw const FormatException('미선택 지침에 본문이 있습니다.');
      }
      return none;
    }
    if (reference.trim().isEmpty ||
        reference.length > 4096 ||
        content.trim().isEmpty ||
        utf8.encode(content).length > 256 * 1024) {
      throw const FormatException('지침서의 출처와 256 KiB 이내의 본문을 확인하세요.');
    }
    return SessionGuidance._(mode, reference, content);
  }
  Map<String, dynamic> toJson() => {
    'mode': mode,
    'reference': reference,
    'content': content,
  };
}

class QaAuthoringSession {
  QaAuthoringSession({
    required this.id,
    required this.number,
    required this.profile,
    required this.createdAt,
    this.guidance = SessionGuidance.none,
    this.filteredEvidenceContext = false,
    Map<String, dynamic> inputs = const {},
    Map<String, String> lastBatchReasons = const {},
    this.board,
  }) : inputs = _snapshot(inputs) as Map<String, dynamic>,
       lastBatchReasons = Map.unmodifiable(lastBatchReasons);
  final String id, createdAt;
  final int number;
  final AuthoringProfile profile;
  final SessionGuidance guidance;
  final bool filteredEvidenceContext;
  String get conversationId =>
      filteredEvidenceContext ? '$id-filtered-evidence' : id;
  final Map<String, dynamic> inputs;
  final Map<String, String> lastBatchReasons;
  final Storyboard? board;

  String get executionPlatform => switch (inputs['executionPlatform']) {
    'android' => 'android',
    'ios' => 'ios',
    _ => 'web',
  };
  String get executionTarget => switch (inputs['executionTarget']) {
    final String target => target,
    _ => '',
  };

  String get title =>
      board?.plan?.journeys.firstOrNull?.name ?? 'QA 세션 $number';

  static dynamic _snapshot(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.unmodifiable({
        for (final e in value.entries) e.key as String: _snapshot(e.value),
      });
    }
    if (value is List) return List<dynamic>.unmodifiable(value.map(_snapshot));
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    throw const FormatException('세션 입력값을 저장할 수 없습니다.');
  }

  QaAuthoringSession copyWith({
    SessionGuidance? guidance,
    bool? filteredEvidenceContext,
    Map<String, dynamic>? inputs,
    Map<String, String>? lastBatchReasons,
    Storyboard? board,
  }) => QaAuthoringSession(
    id: id,
    number: number,
    profile: profile,
    createdAt: createdAt,
    guidance: guidance ?? this.guidance,
    filteredEvidenceContext:
        filteredEvidenceContext ?? this.filteredEvidenceContext,
    inputs: inputs ?? this.inputs,
    lastBatchReasons: lastBatchReasons ?? this.lastBatchReasons,
    board: board ?? this.board,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'createdAt': createdAt,
    'profile': profile.toJson(),
    'guidance': guidance.toJson(),
    'inputs': inputs,
    if (filteredEvidenceContext) 'filteredEvidenceContext': true,
    if (lastBatchReasons.isNotEmpty) 'lastBatchReasons': lastBatchReasons,
    if (board != null) 'board': board!.toJson(),
  };
  factory QaAuthoringSession.read(dynamic value) {
    if (value is! Map ||
        value['id'] is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(value['id']) ||
        value['number'] is! int ||
        value['number'] < 1 ||
        value['createdAt'] is! String ||
        DateTime.tryParse(value['createdAt']) == null ||
        value['inputs'] is! Map<String, dynamic>) {
      throw const FormatException('저장한 QA 세션 정보를 확인하세요.');
    }
    final reasons = value['lastBatchReasons'] ?? {};
    if (reasons is! Map ||
        reasons.entries.any((e) => e.key is! String || e.value is! String)) {
      throw const FormatException('저장한 QA 대기 사유를 확인하세요.');
    }
    return QaAuthoringSession(
      id: value['id'],
      number: value['number'],
      createdAt: value['createdAt'],
      profile: AuthoringProfile.read(value['profile']),
      guidance: SessionGuidance.read(value['guidance']),
      filteredEvidenceContext: value['filteredEvidenceContext'] == true,
      inputs: value['inputs'],
      lastBatchReasons: reasons.cast<String, String>(),
      board: value['board'] == null ? null : Storyboard.read(value['board']),
    );
  }
}

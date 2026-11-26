//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:json_annotation/json_annotation.dart';

part 'baseline_candidate_input.g.dart';

@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class BaselineCandidateInput {
  /// Returns a new [BaselineCandidateInput] instance.
  BaselineCandidateInput({required this.reportArtifactId, required this.runId});

  @JsonKey(name: r'reportArtifactId', required: true, includeIfNull: false)
  final String reportArtifactId;

  @JsonKey(name: r'runId', required: true, includeIfNull: false)
  final String runId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BaselineCandidateInput &&
          other.reportArtifactId == reportArtifactId &&
          other.runId == runId;

  @override
  int get hashCode => reportArtifactId.hashCode + runId.hashCode;

  factory BaselineCandidateInput.fromJson(Map<String, dynamic> json) =>
      _$BaselineCandidateInputFromJson(json);

  Map<String, dynamic> toJson() => _$BaselineCandidateInputToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

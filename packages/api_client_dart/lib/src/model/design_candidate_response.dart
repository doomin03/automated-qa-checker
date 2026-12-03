//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:json_annotation/json_annotation.dart';

part 'design_candidate_response.g.dart';

@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DesignCandidateResponse {
  /// Returns a new [DesignCandidateResponse] instance.
  DesignCandidateResponse({
    required this.baselineKey,

    required this.id,

    required this.imageArtifactId,

    required this.imageSha256,

    required this.nodeId,

    required this.profileHash,

    required this.referenceHash,

    required this.reportArtifactId,

    required this.reportSha256,

    required this.runId,

    required this.submittedAt,

    required this.submittedBy,
  });

  @JsonKey(name: r'baselineKey', required: true, includeIfNull: false)
  final String baselineKey;

  @JsonKey(name: r'id', required: true, includeIfNull: false)
  final String id;

  @JsonKey(name: r'imageArtifactId', required: true, includeIfNull: false)
  final String imageArtifactId;

  @JsonKey(name: r'imageSha256', required: true, includeIfNull: false)
  final String imageSha256;

  @JsonKey(name: r'nodeId', required: true, includeIfNull: false)
  final String nodeId;

  @JsonKey(name: r'profileHash', required: true, includeIfNull: false)
  final String profileHash;

  @JsonKey(name: r'referenceHash', required: true, includeIfNull: false)
  final String referenceHash;

  @JsonKey(name: r'reportArtifactId', required: true, includeIfNull: false)
  final String reportArtifactId;

  @JsonKey(name: r'reportSha256', required: true, includeIfNull: false)
  final String reportSha256;

  @JsonKey(name: r'runId', required: true, includeIfNull: false)
  final String runId;

  @JsonKey(name: r'submittedAt', required: true, includeIfNull: false)
  final String submittedAt;

  @JsonKey(name: r'submittedBy', required: true, includeIfNull: false)
  final String submittedBy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesignCandidateResponse &&
          other.baselineKey == baselineKey &&
          other.id == id &&
          other.imageArtifactId == imageArtifactId &&
          other.imageSha256 == imageSha256 &&
          other.nodeId == nodeId &&
          other.profileHash == profileHash &&
          other.referenceHash == referenceHash &&
          other.reportArtifactId == reportArtifactId &&
          other.reportSha256 == reportSha256 &&
          other.runId == runId &&
          other.submittedAt == submittedAt &&
          other.submittedBy == submittedBy;

  @override
  int get hashCode =>
      baselineKey.hashCode +
      id.hashCode +
      imageArtifactId.hashCode +
      imageSha256.hashCode +
      nodeId.hashCode +
      profileHash.hashCode +
      referenceHash.hashCode +
      reportArtifactId.hashCode +
      reportSha256.hashCode +
      runId.hashCode +
      submittedAt.hashCode +
      submittedBy.hashCode;

  factory DesignCandidateResponse.fromJson(Map<String, dynamic> json) =>
      _$DesignCandidateResponseFromJson(json);

  Map<String, dynamic> toJson() => _$DesignCandidateResponseToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

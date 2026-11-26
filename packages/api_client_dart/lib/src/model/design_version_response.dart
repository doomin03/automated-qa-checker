//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:json_annotation/json_annotation.dart';

part 'design_version_response.g.dart';

@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DesignVersionResponse {
  /// Returns a new [DesignVersionResponse] instance.
  DesignVersionResponse({
    required this.approvedAt,

    required this.approvedBy,

    required this.baselineKey,

    required this.id,

    required this.imageArtifactId,

    required this.imageSha256,

    required this.nodeId,

    required this.profileHash,

    required this.reason,

    required this.referenceHash,

    required this.reportArtifactId,

    required this.reportSha256,

    required this.revision,

    required this.runId,

    required this.submittedAt,

    required this.submittedBy,
  });

  @JsonKey(name: r'approvedAt', required: true, includeIfNull: false)
  final String approvedAt;

  @JsonKey(name: r'approvedBy', required: true, includeIfNull: false)
  final String approvedBy;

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

  @JsonKey(name: r'reason', required: true, includeIfNull: false)
  final String reason;

  @JsonKey(name: r'referenceHash', required: true, includeIfNull: false)
  final String referenceHash;

  @JsonKey(name: r'reportArtifactId', required: true, includeIfNull: false)
  final String reportArtifactId;

  @JsonKey(name: r'reportSha256', required: true, includeIfNull: false)
  final String reportSha256;

  @JsonKey(name: r'revision', required: true, includeIfNull: false)
  final num revision;

  @JsonKey(name: r'runId', required: true, includeIfNull: false)
  final String runId;

  @JsonKey(name: r'submittedAt', required: true, includeIfNull: false)
  final String submittedAt;

  @JsonKey(name: r'submittedBy', required: true, includeIfNull: false)
  final String submittedBy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesignVersionResponse &&
          other.approvedAt == approvedAt &&
          other.approvedBy == approvedBy &&
          other.baselineKey == baselineKey &&
          other.id == id &&
          other.imageArtifactId == imageArtifactId &&
          other.imageSha256 == imageSha256 &&
          other.nodeId == nodeId &&
          other.profileHash == profileHash &&
          other.reason == reason &&
          other.referenceHash == referenceHash &&
          other.reportArtifactId == reportArtifactId &&
          other.reportSha256 == reportSha256 &&
          other.revision == revision &&
          other.runId == runId &&
          other.submittedAt == submittedAt &&
          other.submittedBy == submittedBy;

  @override
  int get hashCode =>
      approvedAt.hashCode +
      approvedBy.hashCode +
      baselineKey.hashCode +
      id.hashCode +
      imageArtifactId.hashCode +
      imageSha256.hashCode +
      nodeId.hashCode +
      profileHash.hashCode +
      reason.hashCode +
      referenceHash.hashCode +
      reportArtifactId.hashCode +
      reportSha256.hashCode +
      revision.hashCode +
      runId.hashCode +
      submittedAt.hashCode +
      submittedBy.hashCode;

  factory DesignVersionResponse.fromJson(Map<String, dynamic> json) =>
      _$DesignVersionResponseFromJson(json);

  Map<String, dynamic> toJson() => _$DesignVersionResponseToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

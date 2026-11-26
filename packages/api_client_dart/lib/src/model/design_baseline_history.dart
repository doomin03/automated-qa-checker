//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:api_client_dart/src/model/design_version_response.dart';
import 'package:api_client_dart/src/model/design_candidate_response.dart';
import 'package:json_annotation/json_annotation.dart';

part 'design_baseline_history.g.dart';

@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DesignBaselineHistory {
  /// Returns a new [DesignBaselineHistory] instance.
  DesignBaselineHistory({required this.pending, required this.versions});

  @JsonKey(name: r'pending', required: true, includeIfNull: false)
  final List<DesignCandidateResponse> pending;

  @JsonKey(name: r'versions', required: true, includeIfNull: false)
  final List<DesignVersionResponse> versions;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesignBaselineHistory &&
          other.pending == pending &&
          other.versions == versions;

  @override
  int get hashCode => pending.hashCode + versions.hashCode;

  factory DesignBaselineHistory.fromJson(Map<String, dynamic> json) =>
      _$DesignBaselineHistoryFromJson(json);

  Map<String, dynamic> toJson() => _$DesignBaselineHistoryToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

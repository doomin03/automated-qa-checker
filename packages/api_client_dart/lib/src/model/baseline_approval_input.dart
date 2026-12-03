//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:json_annotation/json_annotation.dart';

part 'baseline_approval_input.g.dart';

@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class BaselineApprovalInput {
  /// Returns a new [BaselineApprovalInput] instance.
  BaselineApprovalInput({required this.expectedRevision, required this.reason});

  // minimum: 0
  @JsonKey(name: r'expectedRevision', required: true, includeIfNull: false)
  final num expectedRevision;

  @JsonKey(name: r'reason', required: true, includeIfNull: false)
  final String reason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BaselineApprovalInput &&
          other.expectedRevision == expectedRevision &&
          other.reason == reason;

  @override
  int get hashCode => expectedRevision.hashCode + reason.hashCode;

  factory BaselineApprovalInput.fromJson(Map<String, dynamic> json) =>
      _$BaselineApprovalInputFromJson(json);

  Map<String, dynamic> toJson() => _$BaselineApprovalInputToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

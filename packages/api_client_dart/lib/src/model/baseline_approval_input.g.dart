// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'baseline_approval_input.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BaselineApprovalInput _$BaselineApprovalInputFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('BaselineApprovalInput', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['expectedRevision', 'reason']);
  final val = BaselineApprovalInput(
    expectedRevision: $checkedConvert('expectedRevision', (v) => v as num),
    reason: $checkedConvert('reason', (v) => v as String),
  );
  return val;
});

Map<String, dynamic> _$BaselineApprovalInputToJson(
  BaselineApprovalInput instance,
) => <String, dynamic>{
  'expectedRevision': instance.expectedRevision,
  'reason': instance.reason,
};

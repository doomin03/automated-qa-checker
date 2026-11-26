// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'baseline_candidate_input.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BaselineCandidateInput _$BaselineCandidateInputFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('BaselineCandidateInput', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['reportArtifactId', 'runId']);
  final val = BaselineCandidateInput(
    reportArtifactId: $checkedConvert('reportArtifactId', (v) => v as String),
    runId: $checkedConvert('runId', (v) => v as String),
  );
  return val;
});

Map<String, dynamic> _$BaselineCandidateInputToJson(
  BaselineCandidateInput instance,
) => <String, dynamic>{
  'reportArtifactId': instance.reportArtifactId,
  'runId': instance.runId,
};

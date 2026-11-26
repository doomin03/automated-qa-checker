// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'design_candidate_response.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DesignCandidateResponse _$DesignCandidateResponseFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DesignCandidateResponse', json, ($checkedConvert) {
  $checkKeys(
    json,
    requiredKeys: const [
      'baselineKey',
      'id',
      'imageArtifactId',
      'imageSha256',
      'nodeId',
      'profileHash',
      'referenceHash',
      'reportArtifactId',
      'reportSha256',
      'runId',
      'submittedAt',
      'submittedBy',
    ],
  );
  final val = DesignCandidateResponse(
    baselineKey: $checkedConvert('baselineKey', (v) => v as String),
    id: $checkedConvert('id', (v) => v as String),
    imageArtifactId: $checkedConvert('imageArtifactId', (v) => v as String),
    imageSha256: $checkedConvert('imageSha256', (v) => v as String),
    nodeId: $checkedConvert('nodeId', (v) => v as String),
    profileHash: $checkedConvert('profileHash', (v) => v as String),
    referenceHash: $checkedConvert('referenceHash', (v) => v as String),
    reportArtifactId: $checkedConvert('reportArtifactId', (v) => v as String),
    reportSha256: $checkedConvert('reportSha256', (v) => v as String),
    runId: $checkedConvert('runId', (v) => v as String),
    submittedAt: $checkedConvert('submittedAt', (v) => v as String),
    submittedBy: $checkedConvert('submittedBy', (v) => v as String),
  );
  return val;
});

Map<String, dynamic> _$DesignCandidateResponseToJson(
  DesignCandidateResponse instance,
) => <String, dynamic>{
  'baselineKey': instance.baselineKey,
  'id': instance.id,
  'imageArtifactId': instance.imageArtifactId,
  'imageSha256': instance.imageSha256,
  'nodeId': instance.nodeId,
  'profileHash': instance.profileHash,
  'referenceHash': instance.referenceHash,
  'reportArtifactId': instance.reportArtifactId,
  'reportSha256': instance.reportSha256,
  'runId': instance.runId,
  'submittedAt': instance.submittedAt,
  'submittedBy': instance.submittedBy,
};

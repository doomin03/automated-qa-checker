// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'design_version_response.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DesignVersionResponse _$DesignVersionResponseFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DesignVersionResponse', json, ($checkedConvert) {
  $checkKeys(
    json,
    requiredKeys: const [
      'approvedAt',
      'approvedBy',
      'baselineKey',
      'id',
      'imageArtifactId',
      'imageSha256',
      'nodeId',
      'profileHash',
      'reason',
      'referenceHash',
      'reportArtifactId',
      'reportSha256',
      'revision',
      'runId',
      'submittedAt',
      'submittedBy',
    ],
  );
  final val = DesignVersionResponse(
    approvedAt: $checkedConvert('approvedAt', (v) => v as String),
    approvedBy: $checkedConvert('approvedBy', (v) => v as String),
    baselineKey: $checkedConvert('baselineKey', (v) => v as String),
    id: $checkedConvert('id', (v) => v as String),
    imageArtifactId: $checkedConvert('imageArtifactId', (v) => v as String),
    imageSha256: $checkedConvert('imageSha256', (v) => v as String),
    nodeId: $checkedConvert('nodeId', (v) => v as String),
    profileHash: $checkedConvert('profileHash', (v) => v as String),
    reason: $checkedConvert('reason', (v) => v as String),
    referenceHash: $checkedConvert('referenceHash', (v) => v as String),
    reportArtifactId: $checkedConvert('reportArtifactId', (v) => v as String),
    reportSha256: $checkedConvert('reportSha256', (v) => v as String),
    revision: $checkedConvert('revision', (v) => v as num),
    runId: $checkedConvert('runId', (v) => v as String),
    submittedAt: $checkedConvert('submittedAt', (v) => v as String),
    submittedBy: $checkedConvert('submittedBy', (v) => v as String),
  );
  return val;
});

Map<String, dynamic> _$DesignVersionResponseToJson(
  DesignVersionResponse instance,
) => <String, dynamic>{
  'approvedAt': instance.approvedAt,
  'approvedBy': instance.approvedBy,
  'baselineKey': instance.baselineKey,
  'id': instance.id,
  'imageArtifactId': instance.imageArtifactId,
  'imageSha256': instance.imageSha256,
  'nodeId': instance.nodeId,
  'profileHash': instance.profileHash,
  'reason': instance.reason,
  'referenceHash': instance.referenceHash,
  'reportArtifactId': instance.reportArtifactId,
  'reportSha256': instance.reportSha256,
  'revision': instance.revision,
  'runId': instance.runId,
  'submittedAt': instance.submittedAt,
  'submittedBy': instance.submittedBy,
};

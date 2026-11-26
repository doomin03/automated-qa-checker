// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'design_baseline_history.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DesignBaselineHistory _$DesignBaselineHistoryFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DesignBaselineHistory', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['pending', 'versions']);
  final val = DesignBaselineHistory(
    pending: $checkedConvert(
      'pending',
      (v) => (v as List<dynamic>)
          .map(
            (e) => DesignCandidateResponse.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
    ),
    versions: $checkedConvert(
      'versions',
      (v) => (v as List<dynamic>)
          .map((e) => DesignVersionResponse.fromJson(e as Map<String, dynamic>))
          .toList(),
    ),
  );
  return val;
});

Map<String, dynamic> _$DesignBaselineHistoryToJson(
  DesignBaselineHistory instance,
) => <String, dynamic>{
  'pending': instance.pending.map((e) => e.toJson()).toList(),
  'versions': instance.versions.map((e) => e.toJson()).toList(),
};

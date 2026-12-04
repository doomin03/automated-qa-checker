import 'reference_region.dart';

enum ReferenceAssetKind { png, json }

typedef ReferenceAssetPath = ({String root, String relativePath});

class ReferenceInput {
  const ReferenceInput({
    required this.root,
    required this.id,
    required this.pngPath,
    required this.measurementsPath,
    required this.profileJson,
    required this.channelTolerance,
    required this.maxDiffRatio,
    this.region,
    this.stability,
    this.screenId = '',
    this.stateId = '',
    this.sourceLabel = '',
    this.sourceKind = 'design',
  });
  final String root, id, pngPath, measurementsPath, profileJson;
  final int channelTolerance;
  final double maxDiffRatio;
  final ReferenceRegion? region;
  final Map<String, int>? stability;
  final String screenId, stateId, sourceLabel, sourceKind;
}

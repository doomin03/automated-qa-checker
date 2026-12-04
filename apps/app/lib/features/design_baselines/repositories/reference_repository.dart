import '../models/reference_input.dart';
import '../services/reference_file_service.dart';
import '../services/reference_crop.dart';

class ReferenceRepository {
  ReferenceRepository(this._files);
  final ReferenceFileService _files;
  Future<ReferenceAssetPath?> choose(String root, ReferenceAssetKind kind) =>
      _files.choose(root, kind);
  Future<ReferencePreview> preview(String root, String path) =>
      _files.preview(root, path);
  Future<Map<String, dynamic>> read(ReferenceInput input) => _files.read(input);
}

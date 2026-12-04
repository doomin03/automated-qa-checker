import 'package:file_selector/file_selector.dart';

Future<String?> chooseProjectParent() => getDirectoryPath();

abstract interface class ScenarioFilePicker {
  Future<String?> choose({bool allowJson = false});
  Future<String?> saveXml(String suggestedName);
}

class NativeScenarioFilePicker implements ScenarioFilePicker {
  @override
  Future<String?> saveXml(String suggestedName) async {
    final location = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'QA XML', extensions: ['xml']),
      ],
    );
    return location?.path;
  }

  @override
  Future<String?> choose({bool allowJson = false}) async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: allowJson ? 'QA XML / JSON' : 'QA XML',
          extensions: allowJson ? ['xml', 'json'] : ['xml'],
        ),
      ],
    );
    return file?.path;
  }
}

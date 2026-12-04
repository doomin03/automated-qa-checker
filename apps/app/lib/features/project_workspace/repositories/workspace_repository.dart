import '../models/workspace.dart';
import '../services/workspace_file_service.dart';

class WorkspaceRepository {
  WorkspaceRepository(this.service);
  final WorkspaceFileService service;
  Future<Workspace> load() async {
    final value = await service.read();
    await service.folders.loadLocations(value.projects);
    return value;
  }

  String get defaultParent => service.folders.defaultParent.absolute.path;
  String? projectPath(String id) => service.folders.location(id);
  Future<void> prepareAgentDrafts(String id, Map<String, dynamic>? contract) =>
      service.folders.prepareAgentDrafts(id, contract);
  Future<List<String>> agentDraftNames(String id) =>
      service.folders.agentDraftNames(id);
  Future<String> agentDraftSource(String id, String name) =>
      service.folders.agentDraftSource(id, name);
  Future<String> writeAuthoringContext(
    String id,
    Map<String, dynamic> context,
  ) => service.folders.writeAuthoringContext(id, context);
  String? sourcePath(String projectId, QaDocument qa) {
    final root = projectPath(projectId);
    return root == null ? null : service.folders.sourcePath(root, qa);
  }

  Future<Map<String, String>> guides(String projectId) =>
      service.folders.guides(projectId);
  Future<void> ensureAgentKit(String projectId) =>
      service.folders.ensureAgentKit(projectId);
  Future<String?> agentSkill(String projectId, String provider) =>
      service.folders.agentSkill(projectId, provider);
  Future<Workspace> save(
    Workspace value, {
    bool Function()? canCommit,
    String? projectId,
    String? qaId,
    Iterable<String> generatedIds = const [],
    String? parent,
  }) => service.write(
    value,
    canCommit: canCommit,
    prepareFiles: projectId == null
        ? null
        : (next) async {
            final project = next.projects.firstWhere((p) => p.id == projectId);
            if (parent != null) {
              await service.folders.connect(project, parent);
            } else {
              final root = projectPath(project.id);
              if (root == null) return;
              for (final id in [?qaId, ...generatedIds]) {
                await service.folders.saveSource(
                  root,
                  project.documents.firstWhere((q) => q.id == id),
                );
              }
            }
          },
  );
  String get directory => service.directory.path;
  Future<String> androidConfig(String serial) =>
      service.folders.saveAndroidConfig(serial);
  Future<String> refreshAndroidConfig(String path) =>
      service.folders.refreshAndroidConfig(path);
  Future<String> androidEvidence(
    String projectId,
    List<int> png,
    Map<String, Object> observation, {
    List<int>? diff,
  }) => service.folders.saveAndroidEvidence(
    projectId,
    png,
    observation,
    diff: diff,
  );
  Future<List<({String id, String name})>> androidGoldens(
    String projectId,
    String package,
  ) => service.folders.androidGoldens(projectId, package);
  Future<({List<int> png, Map<String, dynamic> data})> androidGolden(
    String projectId,
    String id,
  ) => service.folders.readAndroidGolden(projectId, id);
}

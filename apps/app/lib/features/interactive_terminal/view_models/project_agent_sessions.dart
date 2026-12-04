import 'dart:async';

import 'package:flutter/foundation.dart';

import '../repositories/project_conversation_repository.dart';
import '../repositories/terminal_preferences_repository.dart';
import '../services/terminal_profile_service.dart';
import 'project_agent_terminal_model.dart';

class _ProjectTabs {
  _ProjectTabs(this.id, this.root);
  final String id;
  final String root;
  final tabs = <ProjectAgentTerminalModel>[];
  ProjectAgentTerminalModel? selected;
  ProjectAgentTerminalModel? primary;
}

/// Each project tab owns a PTY, screen buffer and request draft until closed.
class ProjectAgentSessions extends ChangeNotifier {
  ProjectAgentSessions(this.profiles, this.preferences);
  final TerminalProfileService profiles;
  final TerminalPreferencesRepository preferences;
  final _projects = <String, _ProjectTabs>{};
  final _owned = <ProjectAgentTerminalModel>{};
  Future<void>? _ending;
  bool _disposed = false;

  bool get active =>
      _owned.any((s) => s.service.active || s.busy || s.service.cleanupUnknown);

  _ProjectTabs _project(String id, String root) {
    final existing = _projects[id];
    if (existing != null && sameTerminalProjectRoot(existing.root, root)) {
      return existing;
    }
    final next = _projects[id] = _ProjectTabs(id, root);
    if (existing != null) {
      for (final old in existing.tabs) {
        unawaited(_release(old).catchError((Object _) {}));
      }
    }
    return next;
  }

  ProjectAgentTerminalModel _new(_ProjectTabs group, {bool primary = false}) {
    if (_disposed || _ending != null) throw StateError('프로젝트 터미널을 종료하는 중입니다.');
    var number = 1;
    while (group.tabs.any((tab) => tab.tabNumber == number)) {
      number++;
    }
    final model = ProjectAgentTerminalModel(
      null,
      profiles,
      preferences,
      projectRoot: group.root,
      projectId: group.id,
      tabNumber: number,
      tabId: primary
          ? primaryTerminalId(group.id, group.root)
          : newTerminalUuid(),
      conversations: ProjectConversationRepository(preferences.directory),
    );
    group.tabs.add(model);
    if (primary) group.primary = model;
    group.selected = model;
    _owned.add(model);
    return model;
  }

  ProjectAgentTerminalModel forProject(String id, String root) {
    final group = _project(id, root);
    return group.selected ?? primaryForProject(id, root);
  }

  ProjectAgentTerminalModel primaryForProject(String id, String root) {
    final group = _project(id, root);
    return group.primary ?? _new(group, primary: true);
  }

  ProjectAgentTerminalModel? selectedForProject(String id, String root) {
    final group = _projects[id];
    return group != null && sameTerminalProjectRoot(group.root, root)
        ? group.selected
        : null;
  }

  ProjectAgentTerminalModel openPrimary(String id, String root) {
    final primary = primaryForProject(id, root);
    selectTab(id, root, primary);
    return primary;
  }

  List<ProjectAgentTerminalModel> tabsForProject(String id, String root) {
    final group = _projects[id];
    if (group == null || !sameTerminalProjectRoot(group.root, root)) {
      return const [];
    }
    return List.unmodifiable(group.tabs);
  }

  bool canAddTab(String id, String root) {
    final group = _projects[id];
    return !_disposed &&
        _ending == null &&
        (group == null ||
            !sameTerminalProjectRoot(group.root, root) ||
            group.tabs.length < (group.primary == null ? 7 : 8));
  }

  ProjectAgentTerminalModel addTab(String id, String root) {
    if (!canAddTab(id, root)) throw StateError('기존 터미널 탭을 닫은 뒤 추가하세요.');
    final group = _project(id, root);
    final tab = _new(group, primary: group.tabs.isEmpty);
    notifyListeners();
    return tab;
  }

  void selectTab(String id, String root, ProjectAgentTerminalModel tab) {
    final group = _projects[id];
    if (group == null ||
        !sameTerminalProjectRoot(group.root, root) ||
        !group.tabs.contains(tab) ||
        group.selected == tab) {
      return;
    }
    group.selected = tab;
    notifyListeners();
  }

  Future<void> _release(ProjectAgentTerminalModel tab) async {
    await tab.close();
    if (tab.service.cleanupUnknown) {
      throw StateError('프로젝트 터미널 종료를 확인할 수 없습니다.');
    }
    if (_owned.remove(tab)) tab.dispose();
  }

  Future<void> closeTab(
    String id,
    String root,
    ProjectAgentTerminalModel tab,
  ) async {
    final group = _projects[id];
    if (group == null ||
        !sameTerminalProjectRoot(group.root, root) ||
        !group.tabs.contains(tab)) {
      return;
    }
    await _release(tab);
    final index = group.tabs.indexOf(tab);
    if (index < 0) return;
    group.tabs.removeAt(index);
    if (group.primary == tab) group.primary = null;
    if (group.selected == tab) {
      group.selected = group.tabs.isEmpty
          ? null
          : group.tabs[index < group.tabs.length ? index : index - 1];
    }
    if (!_disposed && _projects[id] == group) notifyListeners();
  }

  Future<void> closeAll() =>
      _ending ??= _closeAll().whenComplete(() => _ending = null);

  Future<void> _closeAll() async {
    final tabs = _owned.toList();
    await Future.wait(tabs.map((s) => s.close()));
    if (tabs.any((s) => s.service.cleanupUnknown)) {
      throw StateError('프로젝트 터미널 종료를 확인할 수 없습니다.');
    }
    for (final s in tabs) {
      if (_owned.remove(s)) s.dispose();
    }
    _projects.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _owned.toList()) {
      if (_owned.remove(s)) s.dispose();
    }
    _projects.clear();
    super.dispose();
  }
}

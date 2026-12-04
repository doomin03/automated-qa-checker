import 'dart:async';

import 'package:flutter/foundation.dart';

import '../repositories/terminal_preferences_repository.dart';
import '../services/terminal_profile_service.dart';
import 'project_agent_terminal_model.dart';

class _ProjectTabs {
  _ProjectTabs(this.root);
  final String root;
  final tabs = <ProjectAgentTerminalModel>[];
  ProjectAgentTerminalModel? selected;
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
    if (existing != null && existing.root == root) return existing;
    final next = _projects[id] = _ProjectTabs(root);
    if (existing != null) {
      for (final old in existing.tabs) {
        unawaited(_release(old).catchError((Object _) {}));
      }
    }
    return next;
  }

  ProjectAgentTerminalModel _new(_ProjectTabs group) {
    if (_disposed || _ending != null) throw StateError('프로젝트 터미널을 종료하는 중입니다.');
    final model = ProjectAgentTerminalModel(
      null,
      profiles,
      preferences,
      projectRoot: group.root,
    );
    group.tabs.add(model);
    group.selected = model;
    _owned.add(model);
    return model;
  }

  ProjectAgentTerminalModel forProject(String id, String root) {
    final group = _project(id, root);
    return group.selected ?? _new(group);
  }

  List<ProjectAgentTerminalModel> tabsForProject(String id, String root) {
    forProject(id, root);
    return List.unmodifiable(_projects[id]!.tabs);
  }

  bool canAddTab(String id, String root) =>
      !_disposed &&
      _ending == null &&
      (_projects[id]?.root != root || _projects[id]!.tabs.length < 8);

  ProjectAgentTerminalModel addTab(String id, String root) {
    if (!canAddTab(id, root)) throw StateError('기존 터미널 탭을 닫은 뒤 추가하세요.');
    final tab = _new(_project(id, root));
    notifyListeners();
    return tab;
  }

  void selectTab(String id, String root, ProjectAgentTerminalModel tab) {
    final group = _projects[id];
    if (group == null ||
        group.root != root ||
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
    if (group == null || group.root != root || !group.tabs.contains(tab)) {
      return;
    }
    await _release(tab);
    final index = group.tabs.indexOf(tab);
    if (index < 0) return;
    group.tabs.removeAt(index);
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

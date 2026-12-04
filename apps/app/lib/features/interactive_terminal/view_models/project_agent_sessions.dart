import 'dart:async';

import 'package:flutter/foundation.dart';

import '../repositories/terminal_preferences_repository.dart';
import '../services/terminal_profile_service.dart';
import 'project_agent_terminal_model.dart';

/// Project terminals stay attached while their panel is hidden.
class ProjectAgentSessions extends ChangeNotifier {
  ProjectAgentSessions(this.profiles, this.preferences);
  final TerminalProfileService profiles;
  final TerminalPreferencesRepository preferences;
  final _sessions = <String, ProjectAgentTerminalModel>{};
  bool get active => _sessions.values.any((s) => s.service.active || s.busy);
  ProjectAgentTerminalModel forProject(String id, String root) {
    final existing = _sessions[id];
    if (existing != null && existing.projectRoot == root) return existing;
    existing?.dispose();
    return _sessions[id] = ProjectAgentTerminalModel(
      null,
      profiles,
      preferences,
      projectRoot: root,
    );
  }

  Future<void> closeAll() async {
    final sessions = _sessions.values.toList();
    await Future.wait(sessions.map((s) => s.close()));
    if (sessions.any((s) => s.service.cleanupUnknown)) {
      throw StateError('프로젝트 터미널 종료를 확인할 수 없습니다.');
    }
    for (final s in sessions) {
      s.dispose();
    }
    _sessions.clear();
  }

  @override
  void dispose() {
    for (final s in _sessions.values) {
      s.dispose();
    }
    super.dispose();
  }
}

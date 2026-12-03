import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../features/shared_scenarios/models/qa_receipt.dart';
import '../../../features/shared_scenarios/repositories/qa_receipt_repository.dart';
import '../../../features/shared_scenarios/view_models/shared_view_model.dart';
import '../../../features/organization_login/view_models/organization_view_model.dart';
import '../../../features/xml_blocks/repositories/xml_block_repository.dart';
import 'desktop_workspace_view_model.dart';

typedef ReceiptSource = ({
  int connection,
  String origin,
  String project,
  String package,
  String version,
  String id,
  String hash,
  String snapshot,
});

class ProjectHomeViewModel extends ChangeNotifier {
  ProjectHomeViewModel(
    this.desktop,
    this.shared,
    this.auth,
    this.receipts,
    this.blocks,
  ) {
    desktop.workspace.addListener(_workspaceChanged);
    shared.addListener(_changed);
    auth.addListener(_changed);
  }
  final DesktopWorkspaceViewModel desktop;
  final SharedViewModel shared;
  final OrganizationViewModel auth;
  final QaReceiptRepository receipts;
  final XmlBlockRepository blocks;
  String section = 'projects', query = '', origin = '', _token = '';
  int queryResetRevision = 0;
  String? serverProject, destination, selectedLocalQa, error;
  String message = '';
  List<Map<String, dynamic>> projects = [];
  Map<String, QaReceipt> received = {};
  bool working = false, _disposed = false, localMode = false;
  int _generation = 0, _loadedRevision = -1, _loadGeneration = 0;
  Set<String> _indexedQas = {};
  bool _receiptDirectoryReadable = true;
  bool get busy => working || shared.busy || auth.busy;
  bool get canReceive =>
      shared.connected &&
      !busy &&
      shared.preview != null &&
      shared.repository.project == serverProject &&
      shared.allows('pinVersions');
  String get cacheFolder =>
      '${desktop.workspace.repository.directory}/shared-cache';
  String key(String project, String qa) => '$project/$qa';
  QaReceipt? receipt(String project, String qa) => received[key(project, qa)];
  List<QaReceipt> get duplicates => received.values
      .where(
        (r) =>
            r.origin == shared.repository.origin &&
            r.serverProjectId == shared.repository.project &&
            r.versionId == shared.preview?['id'],
      )
      .toList();
  ReceiptSource? get receiptSource {
    final v = shared.preview;
    if (v == null) return null;
    return (
      connection: shared.repository.connectionGeneration,
      origin: shared.repository.origin,
      project: shared.repository.project,
      package: v['packageId'] as String,
      version: v['version'] as String,
      id: v['id'] as String,
      hash: v['sha256'] as String,
      snapshot: v['blueprintSnapshotHash'] as String,
    );
  }

  Iterable<QaReceipt> packageCopies(ReceiptSource s, String destination) =>
      received.values.where(
        (r) =>
            r.projectId == destination &&
            r.origin == s.origin &&
            r.serverProjectId == s.project &&
            r.version['packageId'] == s.package,
      );

  bool receiptConflict(ReceiptSource s) => received.values.any((r) {
    if (r.origin != s.origin || r.serverProjectId != s.project) return false;
    final sameRelease =
        r.version['packageId'] == s.package &&
        r.version['version'] == s.version;
    if (r.versionId != s.id && !sameRelease) return false;
    return r.versionId != s.id ||
        !sameRelease ||
        r.hash != s.hash ||
        r.version['blueprintSnapshotHash'] != s.snapshot;
  });

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _workspaceChanged() {
    _restoreSource();
    if (desktop.workspace.ready &&
        _loadedRevision != desktop.workspace.workspace.revision) {
      _loadedRevision = desktop.workspace.workspace.revision;
      refreshReceipts(onlyNew: true);
    }
    _changed();
  }

  Future<bool> refreshReceipts({bool onlyNew = false}) async {
    final documents = {
      for (final p in desktop.workspace.workspace.projects)
        for (final q in p.documents) key(p.id, q.id): (project: p.id, qa: q),
    };
    final indexed = documents.keys.toSet();
    if (onlyNew && _receiptDirectoryReadable && setEquals(indexed, _indexedQas)) return true;
    final ticket = ++_loadGeneration;
    final found = onlyNew
        ? ({...received}..removeWhere((key, _) => !documents.containsKey(key)))
        : <String, QaReceipt>{};
    final failures = <String>[];
    try {
      final candidates = await receipts.existingKeys();
      for (final id in candidates) {
        if (_disposed || ticket != _loadGeneration) return false;
        final doc = documents[id];
        if (doc == null || (onlyNew && _indexedQas.contains(id))) continue;
        try {
          final r = await receipts.read(doc.project, doc.qa.id);
          if (r != null) found[id] = r;
        } catch (_) {
          failures.add(doc.qa.name);
          indexed.remove(id);
        }
      }
    } catch (_) {
      if (!_disposed && ticket == _loadGeneration) {
        _receiptDirectoryReadable = false;
        error = '수신 출처 폴더를 읽지 못했습니다. 로컬 문서는 열 수 있습니다.';
        _changed();
      }
      return false;
    }
    if (_disposed || ticket != _loadGeneration) return false;
    if (!_receiptDirectoryReadable && error == '수신 출처 폴더를 읽지 못했습니다. 로컬 문서는 열 수 있습니다.') {
      error = null;
    }
    _indexedQas = indexed;
    _receiptDirectoryReadable = true;
    received = found;
    _restoreSource();
    if (failures.isNotEmpty) {
      error = '출처를 읽지 못한 QA: ${failures.join(', ')}. 로컬 문서는 열 수 있습니다.';
    }
    _changed();
    return true;
  }

  void _restoreSource() {
    final ws = desktop.workspace;
    final identity = ws.qaId == null ? null : key(ws.projectId!, ws.qaId!);
    shared.repository.activateDocument(identity);
    if (identity != null) {
      final r = received[identity];
      shared.repository.restoreDocumentReceipt(
        identity,
        r?.version,
        r?.origin,
        r?.serverProjectId,
      );
    }
  }

  void navigate(String value) {
    if (busy) return;
    section = value;
    query = '';
    queryResetRevision++;
    selectedLocalQa = null;
    _changed();
  }

  void search(String value) {
    query = value;
    _changed();
  }

  void chooseLocalQa(String? value) {
    if (busy) return;
    selectedLocalQa = value;
    _changed();
  }

  void chooseDestination(String? value) {
    if (busy) return;
    destination = value;
    _generation++;
    _changed();
  }

  bool matches(String value) =>
      value.toLowerCase().contains(query.trim().toLowerCase());
  Future<void> discover(
    String address, {
    String token = '',
    bool organization = false,
  }) async {
    if (busy || desktop.busy) return;
    final ticket = ++_generation;
    working = true;
    error = null;
    _changed();
    try {
      if (organization) await desktop.work.login(address);
      if (_disposed || ticket != _generation) return;
      final credential = auth.identity == null
          ? token
          : auth.credentialFor(address);
      final me = await shared.repository.discover(address, credential);
      if (_disposed || ticket != _generation) return;
      shared.disconnect();
      origin = address;
      _token = credential;
      localMode = me.localMode;
      projects = me.projects.map((p) => p.toJson()).toList();
      serverProject = null;
      message = projects.isEmpty ? '접근 가능한 서버 프로젝트가 없습니다.' : '서버 프로젝트를 선택하세요.';
    } catch (_) {
      if (ticket == _generation) {
        error = '서버 연결을 확인할 수 없습니다. 주소와 로그인 권한을 확인하세요.';
      }
    } finally {
      if (!_disposed && ticket == _generation) {
        working = false;
        _changed();
      }
    }
  }

  Future<void> connectProject(String value) async {
    if (busy || !projects.any((p) => p['id'] == value)) return;
    final ticket = ++_generation;
    working = true;
    error = null;
    serverProject = value;
    _changed();
    try {
      await shared.connect(origin, _token, value, cacheFolder);
      if (_disposed || ticket != _generation) return;
      if (shared.allows('readPublished')) await shared.loadSuites();
      if (_disposed || ticket != _generation) return;
      if (shared.allows('readPublished')) await shared.loadSuitePins();
      if (_disposed || ticket != _generation) return;
      message = shared.message;
    } finally {
      if (!_disposed && ticket == _generation) {
        working = false;
        _changed();
      }
    }
  }

  void disconnect() {
    _generation++;
    working = false;
    shared.disconnect();
    projects = [];
    serverProject = null;
    _token = '';
    message = '서버 연결을 해제했습니다. 가져온 QA는 계속 사용할 수 있습니다.';
    _changed();
  }

  Future<void> logout() async {
    disconnect();
    await auth.logout();
  }

  Future<bool> receive(
    String projectId,
    String name, {
    ReceiptSource? reviewed,
    String? localId,
  }) async {
    if (!canReceive || desktop.busy) return false;
    final preview = shared.preview;
    final source = receiptSource;
    if (preview == null || source == null) return false;
    String? issue;
    if (desktop.dirty) {
      issue = '현재 작업의 변경 내용을 저장한 다음 QA를 받으세요.';
    } else if (reviewed != null && source != reviewed) {
      issue = '검토한 서버 또는 QA 버전이 바뀌었습니다. 다시 선택하세요.';
    } else if (receiptConflict(source)) {
      issue = '기존 수신 기록과 게시 버전의 ID 또는 해시가 충돌합니다.';
    } else if (name.trim().isEmpty ||
        name.trim().length > 512 ||
        !desktop.workspace.workspace.projects.any((p) => p.id == projectId)) {
      issue = '받을 프로젝트와 QA 이름(1~512자)을 확인하세요.';
    }
    if (issue != null) {
      error = issue;
      _changed();
      return false;
    }
    final version = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(preview)) as Map,
    );
    final address = shared.repository.origin,
        remoteProject = shared.repository.project;
    final connection = shared.repository.connectionGeneration;
    final selection = desktop.workspace.selectionRevision;
    final ticket = ++_generation;
    final suite =
        shared.suitePinned &&
            shared.selectedSuite != null &&
            (shared.selectedSuite!['cases'] as List).any(
              (m) =>
                  m['versionId'] == version['id'] &&
                  m['sha256'] == version['sha256'],
            )
        ? Map<String, dynamic>.from(
            jsonDecode(jsonEncode(shared.selectedSuite)) as Map,
          )
        : null;
    bool current() =>
        !_disposed &&
        ticket == _generation &&
        connection == shared.repository.connectionGeneration &&
        shared.repository.origin == address &&
        shared.repository.project == remoteProject &&
        receiptSource == source &&
        !desktop.dirty &&
        desktop.workspace.selectionRevision == selection;
    working = true;
    error = null;
    _changed();
    try {
      await shared.repository.accept(version, attachToDocument: false);
      if (!current()) return false;
      final ok = await desktop.workspace.receiveQa(
        projectId,
        name,
        version['xml'] as String,
        localId: localId,
        isCurrent: current,
        prepare: (qaId) async {
          final r = QaReceipt(
            projectId: projectId,
            qaId: qaId,
            origin: address,
            serverProjectId: remoteProject,
            version: version,
            receivedAt: DateTime.now().toUtc().toIso8601String(),
            suite: suite,
          );
          await receipts.write(r);
          if (!current()) throw const FormatException('수신 연결이 변경되었습니다.');
          await blocks.write(
            desktop.workspace.repository.directory,
            '$projectId/$qaId',
            {'mode': 'direct', 'assets': [], 'instances': [], 'links': []},
            0,
          );
        },
      );
      if (!ok) {
        error = desktop.workspace.error;
        return false;
      }
      desktop.select(projectId, desktop.workspace.qaId);
      final qa = desktop.workspace.qa!;
      final path = desktop.workspace.repository.sourcePath(projectId, qa);
      await refreshReceipts();
      message = path == null
          ? '${qa.name} · ${source.version} 수신 완료'
          : '${qa.name} · ${source.version} 수신 완료\n$path';
      return true;
    } catch (failure) {
      if (current()) {
        shared.reportServerError(failure);
        error = 'QA를 가져오지 못했습니다. 연결·권한·원본 버전과 저장 공간을 확인하세요.';
      }
      return false;
    } finally {
      if (!_disposed && ticket == _generation) {
        working = false;
        _changed();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _loadGeneration++;
    desktop.workspace.removeListener(_workspaceChanged);
    shared.removeListener(_changed);
    auth.removeListener(_changed);
    super.dispose();
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../core/windows_browser.dart';
import 'jira_cloud_issue.dart';

class JiraHandoffReceipt {
  const JiraHandoffReceipt(
    this.site,
    this.key, {
    this.method = 'form',
    this.project,
    this.issueType,
  });
  final Uri site;
  final String? key;
  final String method;
  final String? project, issueType;
  bool get awaitingRest => method == 'restPending';
  bool get rejectedRest => method == 'restRejected';
  String? get issueUrl =>
      key == null ? null : site.resolve('/browse/$key').toString();
}

class JiraHandoffService {
  JiraHandoffService(
    String workspace,
    String projectId,
    String qaId,
    String runId,
    int attempt, {
    Future<void> Function(String)? launchBrowser,
    JiraCloudSender? sendIssue,
    String? personalSiteAddress,
  }) : _directory = Directory('$workspace/jira-handoffs'),
       _identity = sha256
           .convert(utf8.encode(jsonEncode([projectId, qaId, runId, attempt])))
           .toString(),
       _launch = launchBrowser ?? openWindowsBrowser,
       _sendIssue = sendIssue ?? postJiraCloudIssue,
       _siteAddress =
           personalSiteAddress ?? Platform.environment['QA_JIRA_PERSONAL_SITE'];

  final Directory _directory;
  final String _identity;
  final Future<void> Function(String) _launch;
  final JiraCloudSender _sendIssue;
  final String? _siteAddress;
  Uri? get personalSite {
    final address = _siteAddress;
    if (address == null) return null;
    try {
      return JiraCloudIssue.parseSite(address);
    } on FormatException {
      return null;
    }
  }

  static final _locks = <String, Future<void>>{};
  static final _host = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.atlassian\.net$',
  );
  static final _issueKey = RegExp(r'^[A-Z][A-Z0-9_]*-[1-9][0-9]*$');
  File get _file => File('${_directory.path}/$_identity.json');

  static bool _trusted(Uri uri) =>
      uri.scheme == 'https' &&
      _host.hasMatch(uri.host) &&
      uri.userInfo.isEmpty &&
      uri.port == 443;

  static Uri formUri(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        !_trusted(uri) ||
        uri.hasFragment ||
        text.length > 2048 ||
        RegExp(r'[\x00-\x20\\"<>]').hasMatch(text.trim())) {
      throw const FormatException(
        '팀이 공유한 https://사이트.atlassian.net Jira 폼 링크를 입력하세요.',
      );
    }
    final parts = uri.pathSegments;
    final jiraForm = parts.any((part) => part == 'form' || part == 'forms');
    final portalForm = parts.contains('portal') && parts.contains('create');
    if (!(jiraForm || portalForm)) {
      throw const FormatException('Jira의 폼 공유 메뉴에서 복사한 주소를 입력하세요.');
    }
    return uri;
  }

  Future<bool> _ensureDirectory({bool create = false}) async {
    var type = await FileSystemEntity.type(_directory.path, followLinks: false);
    if (type == FileSystemEntityType.notFound && create) {
      await _directory.create(recursive: true);
      type = await FileSystemEntity.type(_directory.path, followLinks: false);
    }
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.directory) {
      throw const FormatException('Jira 연결 기록 폴더를 확인하세요.');
    }
    return true;
  }

  Future<JiraHandoffReceipt?> read() async {
    if (!await _ensureDirectory()) return null;
    final file = _file;
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file || await file.length() > 4096) {
      throw const FormatException('Jira 연결 기록을 읽을 수 없습니다.');
    }
    final data = jsonDecode(await file.readAsString());
    if (data is! Map || data['site'] is! String || !data.containsKey('key')) {
      throw const FormatException('Jira 연결 기록 형식을 확인하세요.');
    }
    final site = Uri.tryParse(data['site'] as String);
    final key = data['key'];
    if (site == null ||
        !_trusted(site) ||
        site.toString() != site.origin ||
        !(key == null || (key is String && _issueKey.hasMatch(key)))) {
      throw const FormatException('Jira 사이트 또는 이슈 키 기록을 확인하세요.');
    }
    final method = data['method'] ?? 'form';
    final project = data['project'];
    final issueType = data['issueType'];
    if (!const [
          'form',
          'restPending',
          'restRejected',
          'restCreated',
          'restLinked',
        ].contains(method) ||
        (method != 'form' &&
            (project is! String ||
                !JiraCloudIssue.projectPattern.hasMatch(project) ||
                issueType is! String ||
                !JiraCloudIssue.typePattern.hasMatch(issueType) ||
                ((method == 'restCreated' || method == 'restLinked') !=
                    (key != null)) ||
                (key is String && !key.startsWith('$project-'))))) {
      throw const FormatException('Jira 등록 기록의 대상 또는 상태를 확인하세요.');
    }
    return JiraHandoffReceipt(
      site,
      key as String?,
      method: method as String,
      project: method == 'form' ? null : project as String,
      issueType: method == 'form' ? null : issueType as String,
    );
  }

  Future<JiraHandoffReceipt> _save(
    JiraHandoffReceipt Function(JiraHandoffReceipt?) change,
  ) async {
    // Also serialize callers inside this isolate, where process-scoped file
    // locks alone may not distinguish two overlapping operations.
    final path = _file.absolute.path;
    final prior = _locks[path];
    final released = Completer<void>();
    _locks[path] = released.future;
    try {
      if (prior != null) await prior;
      return await _writeLocked(change);
    } finally {
      released.complete();
      if (identical(_locks[path], released.future)) _locks.remove(path);
    }
  }

  Future<JiraHandoffReceipt> _writeLocked(
    JiraHandoffReceipt Function(JiraHandoffReceipt?) change,
  ) async {
    await _ensureDirectory(create: true);
    final path = '${_file.path}.lock';
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw const FormatException('Jira 연결 기록 잠금 파일을 확인하세요.');
    }
    final lock = await File(path).open(mode: FileMode.append);
    Directory? stage;
    try {
      await lock.lock(FileLock.blockingExclusive);
      final next = change(await read());
      stage = await _directory.createTemp('.handoff-');
      final file = File('${stage.path}/receipt.json');
      await file.writeAsString(
        jsonEncode({
          'site': next.site.origin,
          'key': next.key,
          'method': next.method,
          if (next.project != null) 'project': next.project,
          if (next.issueType != null) 'issueType': next.issueType,
        }),
        flush: true,
      );
      await file.rename(_file.path);
      return next;
    } finally {
      await lock.close();
      if (stage != null) await stage.delete(recursive: true);
    }
  }

  Future<JiraHandoffReceipt> openForm(
    String address, {
    required bool resume,
  }) async {
    final form = formUri(address);
    final receipt = await _save((current) {
      if (current?.awaitingRest == true ||
          current?.key != null ||
          (current != null && !resume)) {
        throw const FormatException('이 실행에 기존 Jira 기록이 있습니다. 기록을 다시 확인하세요.');
      }
      if (current != null && current.site.origin != form.origin) {
        throw const FormatException('이 실행을 처음 인계한 Jira 사이트의 폼을 선택하세요.');
      }
      return JiraHandoffReceipt(Uri.parse(form.origin), null);
    });
    await _launch(form.toString());
    return receipt;
  }

  Future<JiraHandoffReceipt> confirmKey(String text, {String? previousKey}) {
    final key = text.trim().toUpperCase();
    if (key.length > 128 || !_issueKey.hasMatch(key)) {
      throw const FormatException('Jira에 표시된 이슈 키를 입력하세요. 예: QA-123');
    }
    return _save((current) {
      if (current == null || current.key != previousKey) {
        throw const FormatException('연결 기록이 바뀌었습니다. 현재 키를 다시 확인하세요.');
      }
      if (current.project != null && !key.startsWith('${current.project}-')) {
        throw const FormatException('등록 대상 프로젝트의 이슈 키를 입력하세요.');
      }
      return JiraHandoffReceipt(
        current.site,
        key,
        method: current.project == null ? 'form' : 'restLinked',
        project: current.project,
        issueType: current.issueType,
      );
    });
  }

  Future<JiraHandoffReceipt> createIssue(JiraCloudIssue issue) async {
    if (personalSite != issue.site) {
      throw const FormatException('개인 등록에 허용한 Jira 사이트를 확인하세요.');
    }
    JiraHandoffReceipt state(String method, [String? key]) =>
        JiraHandoffReceipt(
          issue.site,
          key,
          method: method,
          project: issue.project,
          issueType: issue.issueType,
        );
    await _save((current) {
      if (current != null &&
          (!current.rejectedRest || current.site != issue.site)) {
        throw const FormatException('기존 등록 기록을 확인하세요. 중복 등록을 중지했습니다.');
      }
      return state('restPending');
    });
    const unknown = FormatException(
      'Jira 수신 여부를 확인할 수 없습니다. Jira에서 실행 ID나 제목을 찾아 이슈 키를 기록하세요.',
    );
    final JiraCloudReply reply;
    try {
      reply = await _sendIssue(issue);
    } catch (_) {
      throw unknown;
    }
    final key = reply.key;
    final created =
        reply.status == HttpStatus.created &&
        key != null &&
        key.length <= 128 &&
        _issueKey.hasMatch(key) &&
        key.startsWith('${issue.project}-');
    // Only an explicit refusal can unlock another submission.
    const refused = {400, 401, 403, 404, 413, 415, 422, 429};
    if (!created && !refused.contains(reply.status)) throw unknown;
    final saved = await _save((current) {
      if (current?.awaitingRest != true ||
          current!.site != issue.site ||
          current.project != issue.project ||
          current.issueType != issue.issueType) {
        throw const FormatException('다른 작업에서 연결 기록을 갱신했습니다. 현재 이슈 키를 확인하세요.');
      }
      return state(
        created ? 'restCreated' : 'restRejected',
        created ? key : null,
      );
    });
    if (!created) {
      final hint = switch (reply.status) {
        401 || 403 => '계정, 범위 없는 API 토큰과 이슈 생성 권한을 확인하세요.',
        429 => '요청 제한이 풀린 다음 다시 시도하세요.',
        _ => '프로젝트 키, 이슈 유형과 필수 필드를 확인하세요. 추가 필드는 팀 등록 폼에서 입력할 수 있습니다.',
      };
      throw FormatException('Jira가 등록을 거절했습니다 (HTTP ${reply.status}). $hint');
    }
    return saved;
  }

  Future<void> openIssue() async {
    final url = (await read())?.issueUrl;
    if (url == null) throw const FormatException('기록된 Jira 이슈가 없습니다.');
    await _launch(url);
  }
}

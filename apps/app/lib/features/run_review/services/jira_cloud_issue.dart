import 'dart:convert';
import 'dart:io';

/// User-supplied, per-submission data. Never serialize credentials or drafts
/// into the local receipt.
class JiraCloudIssue {
  JiraCloudIssue({
    required String address,
    required String projectKey,
    required String issueTypeId,
    required String email,
    required this.token,
    required String summary,
    required String description,
  }) : site = parseSite(address),
       project = projectKey.trim().toUpperCase(),
       issueType = issueTypeId.trim(),
       email = email.trim(),
       summary = summary.trim(),
       description = description.trim() {
    if (!projectPattern.hasMatch(project) || !typePattern.hasMatch(issueType)) {
      throw const FormatException('대상 프로젝트 키와 숫자 이슈 유형 ID를 확인하세요.');
    }
    if (!RegExp(r'^[^\s:@]+@[^\s:@]+$').hasMatch(this.email) ||
        this.email.length > 254 ||
        token.isEmpty ||
        token.length > 4096 ||
        RegExp(r'[^!-~]').hasMatch(token)) {
      throw const FormatException('Atlassian 이메일과 개인 API 토큰을 확인하세요.');
    }
    if (this.summary.isEmpty ||
        this.summary.length > 255 ||
        this.summary.contains(RegExp(r'[\r\n]')) ||
        this.description.isEmpty ||
        this.description.length > 16000) {
      throw const FormatException('제목은 1~255자 한 줄, 본문은 1~16,000자로 입력하세요.');
    }
  }

  static final projectPattern = RegExp(r'^[A-Z][A-Z0-9_]{1,63}$');
  static final typePattern = RegExp(r'^[1-9][0-9]{0,17}$');
  final Uri site;
  final String project, issueType, email, token, summary, description;

  static Uri parseSite(String input) {
    final raw = input.trim().toLowerCase();
    if (!RegExp(
      r'^https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.atlassian\.net/?$',
    ).hasMatch(raw)) {
      throw const FormatException(
        'https://팀이름.atlassian.net 형식의 Jira 사이트를 입력하세요.',
      );
    }
    return Uri.parse(Uri.parse(raw).origin);
  }

  Uri get endpoint => site.resolve('/rest/api/3/issue');
  Map<String, Object> get payload => {
    'fields': {
      'project': {'key': project},
      'issuetype': {'id': issueType},
      'summary': summary,
      'description': {
        'type': 'doc',
        'version': 1,
        'content': [
          for (final line in const LineSplitter().convert(description))
            {
              'type': 'paragraph',
              if (line.isNotEmpty)
                'content': [
                  {'type': 'text', 'text': line},
                ],
            },
        ],
      },
    },
  };
}

typedef JiraCloudReply = ({int status, String? key});
typedef JiraCloudSender = Future<JiraCloudReply> Function(JiraCloudIssue issue);

Future<JiraCloudReply> postJiraCloudIssue(JiraCloudIssue issue) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<JiraCloudReply> send() async {
    final request = await client.postUrl(issue.endpoint);
    request.followRedirects = false;
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.acceptHeader, 'application/json')
      ..set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('${issue.email}:${issue.token}'))}',
      );
    request.add(utf8.encode(jsonEncode(issue.payload)));
    final response = await request.close();
    if (response.statusCode != HttpStatus.created) {
      return (status: response.statusCode, key: null);
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      if (chunk.length + bytes.length > 16384) throw const FormatException();
      bytes.addAll(chunk);
    }
    final result = jsonDecode(utf8.decode(bytes));
    return (
      status: response.statusCode,
      key: result is Map && result['key'] is String
          ? result['key'] as String
          : null,
    );
  }

  try {
    return await send().timeout(const Duration(seconds: 25));
  } finally {
    client.close(force: true);
  }
}

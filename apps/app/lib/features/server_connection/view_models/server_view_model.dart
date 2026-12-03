import 'package:flutter/foundation.dart';
import 'package:api_client_dart/health_client.dart';

import '../repositories/server_repository.dart';

class ServerViewModel extends ChangeNotifier {
  ServerViewModel(this._repository);
  final ServerRepository _repository;
  Object? _active;
  bool get busy => _active != null;
  bool canRetry = false;
  bool _disposed = false;
  String message = '서버 없이 로컬 QA를 실행할 수 있습니다.';
  Future<void> connect(String origin) async {
    if (_disposed || busy) return;
    final attempt = Object();
    _active = attempt;
    canRetry = false;
    message = '연결 확인 중';
    notifyListeners();
    String result;
    var failed = true;
    try {
      result = await _repository.connect(origin);
      failed = false;
    } on ApiFailure catch (e) {
      result = 'API ${e.status}: ${e.body.code} (${e.body.requestId})';
    } on TransportFailure catch (e) {
      result = e.reason == 'timeout'
          ? '서버 응답 시간이 초과되었습니다.'
          : '연결 오류: ${e.reason}';
    } catch (_) {
      result = '주소 또는 API 계약 오류입니다.';
    }
    if (!identical(_active, attempt)) return;
    _active = null;
    canRetry = failed;
    message = result;
    notifyListeners();
  }

  void continueLocally() {
    if (_disposed) return;
    _active = null;
    _repository.cancel();
    canRetry = false;
    message = '로컬 작업을 계속합니다.';
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _active = null;
    _repository.cancel();
    super.dispose();
  }
}

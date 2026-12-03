import 'package:api_client_dart/health_client.dart';

class ServerRepository {
  HealthClient? _client;
  Future<String> connect(String origin) async {
    cancel();
    final client = HealthClient(origin);
    _client = client;
    try {
      final response = await client.getHealth(client: 'app');
      return '${response.service} · ${response.status.value} · ${response.client?.value} · API ${response.apiVersion}';
    } finally {
      if (identical(_client, client)) cancel();
    }
  }

  void cancel() {
    _client?.close();
    _client = null;
  }

  void dispose() => cancel();
}

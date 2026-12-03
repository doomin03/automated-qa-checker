/// The portable AI selection saved with a storyboard. Executable paths stay local.
class AuthoringProfile {
  const AuthoringProfile(this.provider, this.model);
  final String provider, model;

  static String normalizeModel(String input) {
    final id = input.trim();
    if (id.length > 256 ||
        id.startsWith('-') ||
        RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(id)) {
      throw const FormatException(
        '모델 ID는 공백 없이 256자 이내로 입력하세요. 첫 글자에는 하이픈을 사용할 수 없습니다.',
      );
    }
    return id;
  }

  Map<String, dynamic> toJson() => {'provider': provider, 'model': model};
  factory AuthoringProfile.read(dynamic value) {
    if (value is! Map ||
        !{'codex', 'claude'}.contains(value['provider']) ||
        value['model'] is! String) {
      throw const FormatException('스토리보드의 AI 작성 설정을 확인하세요.');
    }
    return AuthoringProfile(
      value['provider'] as String,
      normalizeModel(value['model'] as String),
    );
  }
}

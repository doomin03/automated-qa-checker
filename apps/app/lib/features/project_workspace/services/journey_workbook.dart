import '../models/storyboard.dart';

typedef JourneySheetRow = ({int row, Map<int, String> cells});
typedef ImportedJourney = ({
  String title,
  SourceTestCase testCase,
  List<String> stepExpectations,
});

const _listSheet = '여정 목록';
const _stepSheet = '여정 단계';
const _listFields = ['번호', '여정명', '시작 조건', '성공 기준'];
const _stepFields = ['여정 번호', '순번', '동작', '검증 포인트'];

String _label(String text) => text.replaceAll(RegExp(r'\s+'), '');

Never _invalid(String sheet, int row, String problem) =>
    throw FormatException('$sheet $row행 · $problem');

({int row, Map<String, int> columns})? _header(
  String sheet,
  List<JourneySheetRow> rows,
  List<String> required,
) {
  for (final row in rows) {
    final columns = <String, int>{};
    final duplicates = <String>{};
    for (final cell in row.cells.entries) {
      final label = _label(cell.value);
      if (columns.containsKey(label)) duplicates.add(label);
      columns[label] = cell.key;
    }
    if (!required.every((name) => columns.containsKey(_label(name)))) continue;
    if (required.any((name) => duplicates.contains(_label(name)))) {
      _invalid(sheet, row.row, '필수 열 이름이 중복됩니다.');
    }
    return (row: row.row, columns: columns);
  }
  return null;
}

/// Recognizes the paired journey sheets by name and header. Cell values used
/// as evidence retain their original whitespace and line breaks.
Map<String, ImportedJourney>? parseJourneyWorkbook(
  String reference,
  Map<String, List<JourneySheetRow>> sheets,
) {
  List<JourneySheetRow>? findSheet(String name) {
    final matches = sheets.entries.where(
      (sheet) => _label(sheet.key) == _label(name),
    );
    if (matches.length > 1) throw FormatException('$name 이름의 시트가 중복됩니다.');
    return matches.firstOrNull?.value;
  }

  final summaries = findSheet(_listSheet), steps = findSheet(_stepSheet);
  if (summaries == null || steps == null) return null;
  final summaryHeader = _header(_listSheet, summaries, _listFields);
  final stepHeader = _header(_stepSheet, steps, _stepFields);
  if (summaryHeader == null && stepHeader == null) return null;
  if (summaryHeader == null) {
    throw const FormatException('여정 목록의 번호·여정명·시작 조건·성공 기준 열을 확인하세요.');
  }
  if (stepHeader == null) {
    throw const FormatException('여정 단계의 여정 번호·순번·동작·검증 포인트 열을 확인하세요.');
  }

  String cell(JourneySheetRow row, Map<String, int> columns, String name) =>
      row.cells[columns[_label(name)]] ?? '';
  final byId = <String, JourneySheetRow>{};
  final procedures = <String, Map<int, JourneySheetRow>>{};
  for (final row in summaries.where((r) => r.row > summaryHeader.row)) {
    final values = [
      for (final key in _listFields) cell(row, summaryHeader.columns, key),
    ];
    if (values.every((v) => v.trim().isEmpty)) continue;
    final id = values[0].trim();
    if (id.isEmpty || values[1].trim().isEmpty || values[3].trim().isEmpty) {
      _invalid(_listSheet, row.row, '번호·여정명·성공 기준을 확인하세요.');
    }
    if (byId.containsKey(id)) _invalid(_listSheet, row.row, '여정 번호가 중복됩니다.');
    byId[id] = row;
    procedures[id] = {};
  }
  for (final row in steps.where((r) => r.row > stepHeader.row)) {
    final values = [
      for (final key in _stepFields) cell(row, stepHeader.columns, key),
    ];
    if (values.every((v) => v.trim().isEmpty)) continue;
    final procedure = procedures[values[0].trim()];
    if (procedure == null) {
      _invalid(_stepSheet, row.row, '목록에 대응하는 여정 번호가 없습니다.');
    }
    final number = int.tryParse(values[1].trim());
    if (number == null || number < 1) {
      _invalid(_stepSheet, row.row, '순번은 1 이상의 정수여야 합니다.');
    }
    if (procedure.containsKey(number)) {
      _invalid(_stepSheet, row.row, '같은 여정의 순번이 중복됩니다.');
    }
    if (values[2].trim().isEmpty || values[3].trim().isEmpty) {
      _invalid(_stepSheet, row.row, '동작과 검증 포인트를 확인하세요.');
    }
    procedure[number] = row;
  }
  if (byId.isEmpty) throw const FormatException('여정 목록에 테스트할 여정이 없습니다.');

  final result = <String, ImportedJourney>{};
  for (final entry in byId.entries) {
    final summary = entry.value;
    final stepsByNumber = procedures[entry.key]!;
    if (stepsByNumber.isEmpty) {
      _invalid(_listSheet, summary.row, '여정에 연결된 단계가 없습니다.');
    }
    final excerpt = StringBuffer('$_listSheet · ${summary.row}행\n');
    for (final column in [
      '번호',
      '여정명',
      '시작 조건',
      '트리거',
      '성공 기준',
      '근거 시나리오와 화면 흐름 및 버전',
      '위험 등급',
    ]) {
      final value = cell(summary, summaryHeader.columns, column);
      if (value.trim().isNotEmpty) excerpt.writeln('$column\t$value');
    }
    final actions = <String>[], expectations = <String>[];
    for (var number = 1; number <= stepsByNumber.length; number++) {
      final step = stepsByNumber[number];
      if (step == null) {
        _invalid(_listSheet, summary.row, '$number번째 단계가 없습니다.');
      }
      actions.add(cell(step, stepHeader.columns, '동작'));
      expectations.add(cell(step, stepHeader.columns, '검증 포인트'));
      excerpt.writeln('$_stepSheet · ${step.row}행 · $number단계');
      for (final column in [
        '동작',
        '참조 FRD와 규칙',
        '앞 단계에서 받는 값',
        '이음새',
        '검증 포인트',
        '실패 시 판정',
      ]) {
        final value = cell(step, stepHeader.columns, column);
        if (value.trim().isNotEmpty) excerpt.writeln('$column\t$value');
      }
    }
    final ref = '$reference#journey/${Uri.encodeComponent(entry.key)}';
    final precondition = cell(summary, summaryHeader.columns, '시작 조건');
    result[ref] = (
      title: cell(summary, summaryHeader.columns, '여정명'),
      testCase: SourceTestCase(
        entry.key,
        ref,
        excerpt.toString(),
        precondition.trim().isEmpty ? null : precondition,
        List.unmodifiable(actions),
        cell(summary, summaryHeader.columns, '성공 기준'),
      ),
      stepExpectations: List.unmodifiable(expectations),
    );
  }
  return result;
}

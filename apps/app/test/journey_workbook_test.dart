import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/journey_workbook.dart';
import 'package:flutter_test/flutter_test.dart';

JourneySheetRow row(int number, List<String> data) => (
  row: number,
  cells: {for (final (index, value) in data.indexed) index + 1: value},
);

Map<String, List<JourneySheetRow>> workbook() => {
  '여정 목록': [
    row(1, ['기획 검증 일정']),
    row(3, ['시작 조건', '여정명', '성공 기준', '번호', '트리거', 'P/F']),
    row(4, ['기기 연결', '첫 학습', '완료 안내', '1', '시작 버튼', 'F']),
    row(5, ['', '설정 복귀', '홈이 보임', 'J-02']),
  ],
  '여정 단계': [
    row(2, ['순번', '검증\n포인트', '여정 번호', '동작', '참조 FRD와 규칙', '실제로 본 것과 비고']),
    row(5, ['2', ' 완료\n안내 ', '1', '완료 누르기', 'FRD-2', '이전 실행의 메모']),
    row(6, ['1', '홈이 보임', 'J-02', '돌아가기']),
    row(9, ['1', '학습 표지가 보임', '1', '학습 열기']),
  ],
  '참고': [
    row(1, ['관련 없는 시트의 메모']),
  ],
};

void main() {
  test('joins source rows by ID and declared order with verbatim evidence', () {
    final data = parseJourneyWorkbook('file:QA.xlsx', workbook())!;
    expect(data.keys, ['file:QA.xlsx#journey/1', 'file:QA.xlsx#journey/J-02']);
    final first = data.values.first;
    expect(first.testCase.id, '1');
    expect(first.title, '첫 학습');
    expect(first.testCase.excerpt, contains('여정명\t첫 학습'));
    expect(first.testCase.precondition, '기기 연결');
    expect(first.testCase.procedure, ['학습 열기', '완료 누르기']);
    expect(first.stepExpectations, ['학습 표지가 보임', ' 완료\n안내 ']);
    expect(first.testCase.expected, '완료 안내');
    expect(first.testCase.excerpt, contains('여정 목록 · 4행'));
    expect(first.testCase.excerpt, contains('여정 단계 · 9행 · 1단계'));
    expect(first.testCase.excerpt, contains('참조 FRD와 규칙\tFRD-2'));
    expect(first.testCase.excerpt, isNot(contains('이전 실행의 메모')));
    expect(data.values.last.testCase.precondition, isNull);
    final sources = {
      for (final item in data.values)
        item.testCase.reference: StorySource(
          'document',
          item.testCase.reference,
          item.testCase.excerpt,
        ),
    };
    for (final entry in data.entries) {
      final tc = entry.value.testCase;
      expect(
        SourceTestCase.read(
          tc.toJson(),
          sources,
          sources.keys.toList(),
          tc.procedure.length,
        ).toJson(),
        tc.toJson(),
      );
      for (final quote in entry.value.stepExpectations) {
        expect(sources[entry.key]!.content, contains(quote));
      }
    }
  });

  test('unrecognized workbooks stay on the normal import path', () {
    expect(
      parseJourneyWorkbook('QA.xlsx', {'여정 목록': workbook()['여정 목록']!}),
      isNull,
    );
    expect(
      parseJourneyWorkbook('QA.xlsx', {
        '여정 목록': [
          row(1, ['기타 자료']),
        ],
        '여정 단계': [
          row(1, ['기타 자료']),
        ],
      }),
      isNull,
    );
  });

  test(
    'ambiguous joins and incomplete procedures fail without exposing cell data',
    () {
      void invalid(
        void Function(Map<String, List<JourneySheetRow>>) change,
        String expected,
      ) {
        final data = workbook();
        change(data);
        expect(
          () => parseJourneyWorkbook('QA.xlsx', data),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              '위치와 사유',
              allOf(contains(expected), isNot(contains('셀 값 비공개'))),
            ),
          ),
        );
      }

      invalid(
        (s) => s['여정 목록']!.add(row(7, ['', '셀 값 비공개', '완료', '1'])),
        '여정 목록 7행',
      );
      invalid(
        (s) => s['여정 단계']!.add(row(10, ['3', '셀 값 비공개', 'unknown', '시작'])),
        '여정 단계 10행',
      );
      invalid(
        (s) => s['여정 단계']!.add(row(10, ['2', '완료', '1', '셀 값 비공개'])),
        '중복',
      );
      invalid(
        (s) => s['여정 단계']!.add(row(10, ['4', '완료', '1', '셀 값 비공개'])),
        '3번째',
      );
      invalid(
        (s) => s['여정 단계']!.add(row(10, ['3', '', '1', '셀 값 비공개'])),
        '검증 포인트',
      );
      invalid(
        (s) => s['여정 단계']![0] = row(2, ['순번', '검증 포인트', '동작', '여정 번호', '동작']),
        '필수 열',
      );
      invalid((s) => s['여정 단계']!.removeAt(2), '연결된 단계');
    },
  );
}

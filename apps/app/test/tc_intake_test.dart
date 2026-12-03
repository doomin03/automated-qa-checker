import 'dart:io';

import 'package:archive/archive.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory area;
  setUp(() => area = Directory.systemTemp.createTempSync('checker-tc-intake-'));
  tearDown(() => area.deleteSync(recursive: true));
  File put(String relative, String contents) {
    final file = File('${area.path}/$relative');
    file.createSync(recursive: true);
    file.writeAsStringSync(contents);
    return file;
  }

  test('explicit TC is kept when supplementing its inferred local project with a code repository', () async {
    put('product/.git', 'gitdir: example');
    final tc = put('product/tests/cases.csv', 'ID,expected\nTC-1,Welcome');
    put('product/frd/login.md', '로그인 기획');
    put('product/mockups/login.vue', '<button>Continue</button>');
    put('checkout/lib/login.dart', "const Key('sign_in')");
    put('checkout/node_modules/v/other.ts', 'skip');
    put('checkout/lib/models.g.dart', 'skip');
    put('checkout/src/credentials.ts', 'skip');
    put('checkout/.env', 'skip');
    final intake = await ProjectStorySources.collect(
      tcFile: tc.path,
      roots: ['${area.path}/checkout'],
    );
    expect(intake.roots, hasLength(2));
    expect(intake.tcReferences, ['product/tests/cases.csv']);
    expect(
      intake.documents.keys,
      unorderedEquals([
        'product/tests/cases.csv',
        'product/frd/login.md',
        'product/mockups/login.vue',
        'checkout/lib/login.dart',
      ]),
    );
    expect(intake.categoryCounts, {'tc': 1, 'plan': 1, 'mockup': 1, 'code': 1});
    expect(
      intake.inventory.singleWhere((i) => i['category'] == 'code')['reference'],
      'checkout/lib/login.dart',
    );
  });
  test('an explicit subtree replaces the inferred root and retains the external TC and supplemental repo', () async {
    put('large/.git', 'gitdir: example');
    final tc = put('large/qa/flow.csv', 'TC-9,Continue');
    put('large/unrelated/other.md', 'Out of scope');
    put('large/features/login/plan.md', 'TC-9 plan');
    put('frontend/src/login.vue', '<button>Continue</button>');
    final intake = await ProjectStorySources.collect(
      tcFile: tc.path,
      roots: ['${area.path}/large/features/login', '${area.path}/frontend'],
    );
    expect(intake.roots, hasLength(2));
    expect(intake.tcReferences, ['tc:file/flow.csv']);
    expect(
      intake.documents.keys,
      unorderedEquals([
        'login/plan.md',
        'frontend/src/login.vue',
        'tc:file/flow.csv',
      ]),
    );
    expect(
      intake.documents[intake.tcReferences.single]!.content,
      'TC-9,Continue',
    );
  });
  test('loose TC outside a project does not scan neighboring files', () async {
    final tc = put('Downloads/checks.csv', 'TC-1,Sign in');
    put('Downloads/bystander.md', 'Unrelated document');
    final intake = await ProjectStorySources.collect(
      tcFile: tc.path,
      tcText: '  TC-2 — logout\nwithin one second.  ',
    );
    expect(intake.roots, isEmpty);
    expect(intake.tcReferences, hasLength(2));
    expect(intake.documents, hasLength(2));
    expect(
      intake.documents['tc:pasted']!.content,
      '  TC-2 — logout\nwithin one second.  ',
    );
  });
  test('overlapping directories and distinct repositories with the same basename keep stable references', () async {
    put('a/app/src/login.ts', 'path A');
    put('b/app/src/login.ts', 'path B');
    final intake = await ProjectStorySources.collect(
      roots: [
        '${area.path}/a/app/src',
        '${area.path}/a/app',
        '${area.path}/b/app',
      ],
    );
    expect(
      intake.documents.keys,
      unorderedEquals(['app/src/login.ts', 'app-2/src/login.ts']),
    );
  });
  test('xlsx retains shared and inline text cells, column gaps, worksheets and existing TC IDs', () async {
    final xlsx = put('Downloads/workbook.xlsx', '');
    final zip = Archive()
      ..addFile(
        ArchiveFile.string(
          'xl/sharedStrings.xml',
          '<sst><si><r><t>TC-</t></r><r><t>001</t></r></si></sst>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'xl/worksheets/sheet1.xml',
          '<worksheet><sheetData><row><c r="A2" t="s"><v>0</v></c><c r="C2" t="inlineStr"><is><t>Welcome</t></is></c></row></sheetData></worksheet>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'xl/worksheets/sheet2.xml',
          '<worksheet><sheetData><row><c r="A1" t="inlineStr"><is><t>TC-002</t></is></c></row></sheetData></worksheet>',
        ),
      )
      ..addFile(ArchiveFile.string('xl/worksheets/sheet3.xml', '<worksheet/>'));
    xlsx.writeAsBytesSync(ZipEncoder().encode(zip));
    final intake = await ProjectStorySources.collect(tcFile: xlsx.path);
    expect(intake.tcReferences, hasLength(2));
    expect(
      intake.documents[intake.tcReferences.first]!.content,
      'TC-001\t\tWelcome',
    );
    expect(intake.skipped.join(), contains('sheet3.xml'));
    xlsx.writeAsStringSync('damaged');
    await expectLater(
      ProjectStorySources.collect(tcFile: xlsx.path),
      throwsFormatException,
    );
  });
}

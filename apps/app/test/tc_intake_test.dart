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
  test('explicit structured and Gherkin TC keeps original text without importing unrelated project configs', () async {
    put('app/.git', 'fixture');
    put('app/settings.json','{"settings":"local-only"}');
    for (final item in {
      'json':'{"case":"TC-8","expected":"Ready"}',
      'xml':'<case id="TC-8"><expected>Ready</expected></case>',
      'yml':'id: TC-8\nexpected: Ready',
      'feature':'Feature: Cart\n  Scenario: Cancel\n    Then the cart is empty',
    }.entries) {
      final file = put('app/check.${item.key}',item.value);
      final bundle = await ProjectStorySources.collect(tcFile:file.path,forAi:true);
      expect(bundle.documents.keys,bundle.tcReferences);
      expect(bundle.documents.values.single.content,item.value);
    }
    final invalid=put('bad.json','{broken');
    await expectLater(ProjectStorySources.collect(tcFile:invalid.path),throwsFormatException);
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
  test('direct TC in a repository can exclude its surroundings while including an explicitly chosen folder', () async {
    put('product/.git', 'gitdir: example');
    final tc = put('product/qa/flow.csv', 'TC-9,Continue');
    put('product/qa/neighbor.md', 'Unselected document');
    put('product/lib/home.dart', 'Unselected code');
    put('design/plan.md', 'Expected result');
    final direct = await ProjectStorySources.collect(
      tcFile: tc.path,
      discoverTcProject: false,
    );
    expect(direct.roots, isEmpty);
    expect(direct.documents.keys, ['tc:file/flow.csv']);
    final withFolder = await ProjectStorySources.collect(
      files: {tc.path: 'tc'},
      discoverTcProject: false,
      roots: ['${area.path}/design'],
    );
    expect(withFolder.roots, hasLength(1));
    expect(
      withFolder.documents.keys,
      unorderedEquals(['file:flow.csv', 'plan.md']),
    );
    expect(withFolder.folderScanLimited, isFalse);
    expect(ProjectStorySources.isTcFile('qa/9주차_TC.csv', 'auto'), isTrue);
    expect(ProjectStorySources.isTcFile('qa/checks.csv', 'tc'), isTrue);
    expect(ProjectStorySources.isTcFile('TC/기획.md', 'auto'), isFalse);
    expect(ProjectStorySources.isTcFile('qa/TC.csv', 'plan'), isFalse);
  });
  test('large numbers of unsupported files retain an exact count and bounded details', () async {
    put('product/home.dart', 'Home');
    put('product/lib/screens/detail.dart', 'Detail');
    for (var i = 0; i < 209; i++) {
      put('product/lib/assets/asset$i.png', '');
    }
    final result = await ProjectStorySources.scan('${area.path}/product');
    expect(
      result.documents.keys,
      unorderedEquals(['home.dart', 'lib/screens/detail.dart']),
    );
    expect(result.folderScanLimited, isFalse);
    expect(result.skippedCount, 209);
    expect(result.skipped, hasLength(200));
  });
  test('automatic discovery skips account lists and credential files, but preserves a directly chosen file', () async {
    put('qa/9주차_TC.csv', 'TC-9,Continue');
    put('qa/9주차_Android_테스트계정.csv', 'Unrelated test data');
    final accounts = put('qa/계정정보.txt', 'Directly chosen text');
    final numbered = put('qa/계정_1_아이폰.md', 'Synthetic selected text');
    put('qa/계정_2_안드로이드.md', 'Unrelated test data');
    put('qa/week-9_accounts_2_android.md', 'Unrelated test data');
    put('qa/test-accounts.csv', 'Unrelated test data');
    put('qa/비밀번호 메모.md', 'Unrelated text');
    put('qa/계정 설정 기획.md', 'Account Settings');
    final folder = await ProjectStorySources.scan('${area.path}/qa');
    expect(
      folder.documents.keys,
      unorderedEquals(['9주차_TC.csv', '계정 설정 기획.md']),
    );
    final direct = await ProjectStorySources.collect(
      files: {accounts.path: 'plan', numbered.path: 'plan'},
    );
    expect(direct.documents.keys, ['file:계정정보.txt', 'file:계정_1_아이폰.md']);
  });
  test('AI intake omits named account attachments before opening the files, including decomposed Hangul', () async {
    final tc = put('qa/TC.csv', 'TC-1,Open');
    final account = put('qa/계정_1_아이폰.md', 'SYNTHETIC-ACCOUNT');
    const decomposed = '\u1100\u1168\u110c\u1165\u11bc_2_안드로이드.md';
    final missing = '${area.path}/qa/$decomposed';
    final intake = await ProjectStorySources.collect(
      tcFile: tc.path, files: {account.path: 'plan', missing: 'plan'}, forAi: true,
    );
    expect(intake.excludedAccountFiles, unorderedEquals(['계정_1_아이폰.md', decomposed]));
    expect(intake.documents.values.single.content, 'TC-1,Open');
    expect(intake.skipped, isEmpty);
    final only = await ProjectStorySources.collect(tcFile: missing, forAi: true);
    expect(only.documents, isEmpty);
    expect(only.excludedAccountFiles, [decomposed]);
    expect((await ProjectStorySources.collect(files: {account.path: 'plan'})).documents.values.single.content, 'SYNTHETIC-ACCOUNT');
  });

  test('generic workbooks exclude named account sheets on AI intake without opening their XML', () async {
    final xlsx = put('qa/generic.xlsx', '');
    final archive = Archive()
      ..addFile(ArchiveFile.string('xl/workbook.xml', '<workbook xmlns:r="urn:rel"><sheets><sheet name="TC" r:id="r2"/><sheet name="계정·기기 배정" r:id="r1"/></sheets></workbook>'))
      ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', '<Relationships><Relationship Id="r1" Target="worksheets/sheet1.xml"/><Relationship Id="r2" Target="/xl/worksheets/sheet2.xml"/></Relationships>'))
      ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', '<malformed'))
      ..addFile(ArchiveFile.string('xl/worksheets/sheet2.xml', '<worksheet><row r="7"><c r="A7" t="inlineStr"><is><t>TC-2 Open</t></is></c></row></worksheet>'));
    xlsx.writeAsBytesSync(ZipEncoder().encode(archive));
    final intake = await ProjectStorySources.collect(tcFile: xlsx.path, forAi: true);
    expect(intake.documents.values.single.content, 'TC-2 Open');
    expect(intake.excludedAccountFiles.single, endsWith('#계정·기기 배정'));
    expect(intake.structuredCases, isEmpty);
  });

  test('a full folder inventory keeps explicit evidence and reports omitted candidates without discarding the preview', () async {
    put('first/login.dart', 'Ignore when the document budget is full.');
    final plan = put('second/z.md', 'Selected plan');
    final deck = put('second/screens.pptx', '');
    final zip = Archive();
    for (var i = 1; i <= 1801; i++) {
      zip.addFile(
        ArchiveFile.string(
          'ppt/slides/slide$i.xml',
          '<slide><p><t>Screen $i</t></p></slide>',
        ),
      );
    }
    deck.writeAsBytesSync(ZipEncoder().encode(zip));
    const url = 'https://example.org/flow';
    final result = await ProjectStorySources.collect(
      roots: ['${area.path}/first', '${area.path}/second'],
      tcText: 'TC-1,Welcome',
      files: {plan.path: 'plan'},
      links: const [StoryLinkInput(url, excerpt: 'Login flow')],
    );
    expect(result.folderScanLimited, isTrue);
    expect(result.documents, hasLength(1800));
    expect(result.requiredReferences, {'tc:pasted', 'second/z.md', url});
    expect(result.documents.keys, contains('second/screens.pptx#slide1.xml'));
    expect(
      result.documents.keys,
      isNot(contains('second/screens.pptx#slide1798.xml')),
    );
    expect(result.documents.keys, isNot(contains('first/login.dart')));
    await expectLater(
      ProjectStorySources.collect(files: {deck.path: 'mockup'}),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'limit',
          contains('1,800개'),
        ),
      ),
    );
  });
  test(
    'the byte budget admits a folder prefix with the selected TC intact',
    () async {
      final page = 'x' * (256 * 1024);
      for (var i = 0; i < 65; i++) {
        put('code/page${i.toString().padLeft(2, '0')}.dart', page);
      }
      final result = await ProjectStorySources.collect(
        roots: ['${area.path}/code'],
        tcText: '보이는 로그인 버튼',
      );
      expect(result.folderScanLimited, isTrue);
      expect(result.documents, hasLength(64));
      expect(result.documents.keys, contains('page62.dart'));
      expect(result.documents.keys, isNot(contains('page63.dart')));
      expect(result.documents['tc:pasted']!.content, '보이는 로그인 버튼');
    },
  );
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

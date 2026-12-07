// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

import 'fake_jira.dart';

late Directory root;

PmRepo _repo({String? language, String? repoUrl}) => PmRepo(
  root: root.path,
  config: JiraConfig(
    baseUrl: 'https://jira.example.com',
    project: 'ABC',
    label: 'sample_pm',
    repoUrl: repoUrl ?? 'https://github.com/example/sample_pm.git',
    language: language,
  ),
);

void _mkdir(String rel) =>
    Directory('${root.path}/$rel').createSync(recursive: true);

void main() {
  setUp(() => root = copySampleRepo());
  tearDown(() => root.deleteSync(recursive: true));

  group('PmRepo', () {
    test('finds languages, the current quarter and the stories', () {
      final repo = PmRepo.example(root: root.path);
      expect(repo.languages, ['de', 'en']);
      expect(repo.language, 'de');
      expect(repo.quarter, '2026-Q4');
      expect(repo.storiesDir(), 'pm/de/2026-Q4/stories');
      expect(repo.storiesDir('en'), 'pm/en/2026-Q4/stories');
      expect(repo.stories().map((s) => s.basename), [
        '001-anna-can-see-results.md',
        'abc-7-ben-imports-races.md',
      ]);
      expect(_repo(language: 'en').language, 'en');
    });

    test('has no stories without a stories folder', () {
      Directory('${root.path}/pm/de/2026-Q4/stories')
          .deleteSync(recursive: true);
      expect(_repo().stories(), isEmpty);
    });

    test('lists copies, reads, writes and renames', () {
      final repo = _repo();
      expect(repo.copies('001-anna-can-see-results.md'), [
        'pm/de/2026-Q4/stories/001-anna-can-see-results.md',
        'pm/en/2026-Q4/stories/001-anna-can-see-results.md',
      ]);
      expect(repo.copies('missing.md'), isEmpty);
      const file = 'pm/de/2026-Q4/stories/x.md';
      repo.write(file, 'a');
      expect(repo.read(file), 'a');
      repo.rename(file, 'y.md');
      expect(repo.read('pm/de/2026-Q4/stories/y.md'), 'a');
    });

    test('lists the Markdown of the current quarter and the READMEs', () {
      File('${root.path}/README.de.md').writeAsStringSync('');
      File('${root.path}/notes.md').writeAsStringSync('');
      Directory('${root.path}/pm/en/2026-Q4')
          .renameSync('${root.path}/pm/en/2026-Q3');
      final files = _repo().markdownFiles();
      expect(files, contains('pm/de/2026-Q4/tickets/003-build-the-list.md'));
      expect(files, contains('README.de.md'));
      expect(files, isNot(contains('notes.md')));
      expect(files.where((f) => f.contains('2026-Q3')), isEmpty);
    });

    test('reads the Jira names of team/people.md', () {
      expect(_repo().people, containsPair('Anna', 'anna'));
      File('${root.path}/pm/de/2026-Q4/team/people.md').deleteSync();
      expect(_repo().people, isEmpty);
    });

    test('links files on GitHub, Azure DevOps and the web', () {
      final repo = _repo();
      const file = 'pm/de/2026-Q4/stories/a.md';
      expect(
        repo.link(file),
        'https://github.com/example/sample_pm/blob/main/$file',
      );
      expect(
        repo.link(file, '../team/roles.md#x'),
        'https://github.com/example/sample_pm/blob/main/'
        'pm/de/2026-Q4/team/roles.md',
      );
      expect(repo.link(file, '#anchor'), isNull);
      expect(repo.link(file, 'https://x'), 'https://x');
      expect(
        _repo(repoUrl: 'https://dev.azure.com/o/p/_git/r').link(file),
        'https://dev.azure.com/o/p/_git/r?path=/$file&version=GBmain'
        '&_a=preview',
      );
    });

    group('fails', () {
      test('without pm folder', () {
        Directory('${root.path}/pm').deleteSync(recursive: true);
        expect(_repo, throwsA(isA<JiraException>()));
      });

      test('without language folder', () {
        Directory('${root.path}/pm').deleteSync(recursive: true);
        _mkdir('pm');
        expect(_repo, throwsA(isA<JiraException>()));
      });

      test('with an unknown language', () {
        expect(() => _repo(language: 'fr'), throwsA(isA<JiraException>()));
      });

      test('without quarter folder', () {
        Directory('${root.path}/pm').deleteSync(recursive: true);
        _mkdir('pm/de/misc');
        expect(_repo, throwsA(isA<JiraException>()));
      });
    });
  });
}

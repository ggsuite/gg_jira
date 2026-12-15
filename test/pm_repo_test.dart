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
    test('finds languages, the current quarter, epics and tickets', () {
      final repo = PmRepo.example(root: root.path);
      expect(repo.languages, ['de', 'en']);
      expect(repo.language, 'de');
      expect(repo.quarter, '2026-Q4');
      expect(repo.dir(ItemKind.epic), 'pm/de/2026-Q4/epics');
      expect(repo.dir(ItemKind.ticket, 'en'), 'pm/en/2026-Q4/tickets');
      expect(repo.items().map((s) => '${s.kind.name} ${s.basename}'), [
        'epic 001-anna-can-see-results.md',
        'epic abc-7-ben-imports-races.md',
        'ticket 003-build-the-list.md',
        'ticket 005-tidy-up-the-old-list.md',
        'ticket 2026-12-05-004-write-the-import.md',
      ]);
      expect(_repo(language: 'en').language, 'en');
    });

    test('has no items without their folders', () {
      for (final kind in ItemKind.values) {
        Directory('${root.path}/pm/de/2026-Q4/${kind.folder}')
            .deleteSync(recursive: true);
      }
      expect(_repo().items(), isEmpty);
    });

    test('skips a ticket that does not parse, not an epic', () {
      const ticket = 'pm/de/2026-Q4/tickets/notes.md';
      final repo = _repo()..write(ticket, 'Notizen');
      final warnings = <String>[];
      expect(repo.items(warn: warnings.add), hasLength(5));
      expect(warnings.single, startsWith('⚠ skipped: $ticket: the first'));
      expect(repo.items(), hasLength(5));
      repo.write('pm/de/2026-Q4/epics/notes.md', 'Notizen');
      expect(repo.items, throwsA(isA<JiraException>()));
    });

    test('lists copies, reads, writes and renames', () {
      final repo = _repo();
      final anna = repo.readItem(
        'pm/de/2026-Q4/epics/001-anna-can-see-results.md',
      );
      expect(anna.kind, ItemKind.epic);
      expect(repo.copies(anna), [
        'pm/de/2026-Q4/epics/001-anna-can-see-results.md',
        'pm/en/2026-Q4/epics/001-anna-can-see-results.md',
      ]);
      final tidy = repo.readItem(
        'pm/de/2026-Q4/tickets/005-tidy-up-the-old-list.md',
      );
      expect(tidy.kind, ItemKind.ticket);
      expect(repo.copies(tidy), [
        'pm/de/2026-Q4/tickets/005-tidy-up-the-old-list.md',
      ]);
      const file = 'pm/de/2026-Q4/epics/x.md';
      expect(repo.exists(file), isFalse);
      repo.write(file, 'a');
      expect(repo.exists(file), isTrue);
      expect(repo.read(file), 'a');
      repo.rename(file, 'y.md');
      expect(repo.read('pm/de/2026-Q4/epics/y.md'), 'a');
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

    test('reads the label catalogue and appends what it does not know', () {
      final repo = _repo();
      expect(repo.labelsFile(), 'pm/de/2026-Q4/labels.md');
      expect(repo.labelsFile('en'), 'pm/en/2026-Q4/labels.md');
      expect(repo.labels(), ['devops', 'next-sprint']);
      expect(repo.labels('en'), ['devops', 'next-sprint']);

      expect(repo.addLabel('devops'), isFalse);
      expect(repo.addLabel('urgent'), isTrue);
      expect(repo.addLabel('urgent'), isFalse);
      expect(repo.labels(), ['devops', 'next-sprint', 'urgent']);
      expect(
        repo.read(repo.labelsFile()),
        endsWith('Soll in den nächsten Sprint.\n\n## urgent\n'),
      );
      expect(repo.labels('en'), ['devops', 'next-sprint']);

      // A catalogue that does not end with a line break, and none at all
      repo.write(repo.labelsFile('en'), '# Labels\r\n\r\n## a');
      expect(repo.addLabel('b', 'en'), isTrue);
      expect(
        repo.read(repo.labelsFile('en')),
        '# Labels\r\n\r\n## a\n\n## b\n',
      );
      expect(repo.labels('en'), ['a', 'b']);
      File('${root.path}/pm/en/2026-Q4/labels.md').deleteSync();
      expect(repo.labels('en'), isEmpty);
      expect(repo.addLabel('c', 'en'), isTrue);
      expect(repo.read(repo.labelsFile('en')), '# Labels\n\n## c\n');
    });

    test('links files on GitHub, Azure DevOps and the web', () {
      final repo = _repo();
      const file = 'pm/de/2026-Q4/epics/a.md';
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

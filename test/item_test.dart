// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

PlanItem _ticket(String file, String text) => PlanItem.parse(
  'pm/de/2026-Q4/tickets/$file',
  text,
  JiraConfig.example(),
  kind: ItemKind.ticket,
);

void main() {
  group('ItemKind', () {
    test('names its folder', () {
      expect(ItemKind.epic.folder, 'epics');
      expect(ItemKind.ticket.folder, 'tickets');
    });
  });

  group('PlanItem', () {
    test('parses title, sections, status table and key', () {
      final s = PlanItem.parse(
        'pm/de/2026-Q4/epics/abc-7-x.md',
        '# ABC-7: MM | Ben\r\n\r\nvor\n## Epic\n\n> Ben\n\n'
            '## Status\n\n|  Jira: | [ABC-7](https://j/browse/ABC-7) |\n'
            '| Lead: | Ben |\n\n'
            '## Contributes to\n\n- [004](../epics/004-x.md)\n',
        JiraConfig.example(),
        kind: ItemKind.epic,
      );
      expect(s.kind, ItemKind.epic);
      expect(s.number, 'ABC-7');
      expect(s.title, 'MM | Ben');
      expect(s.basename, 'abc-7-x.md');
      expect(s.sections['Epic'], '> Ben');
      expect(s.status, {
        'Jira': '[ABC-7](https://j/browse/ABC-7)',
        'Lead': 'Ben',
      });
      expect(s.key, 'ABC-7');
      expect(s.epicFile, isNull, reason: 'only tickets have an epic');
    });

    test('takes the key from the title line or the file name', () {
      expect(_ticket('x.md', '# abc-12: X\n').key, 'ABC-12');
      expect(_ticket('abc-13-x.md', '# X-1: X\n').key, 'ABC-13');
      expect(_ticket('2026-12-05-Abc-14-x.md', '# 7: X\n').key, 'ABC-14');
      expect(_ticket('2026-12-05-007-x.md', '# 007: X\n').key, isNull);
      expect(_ticket('abcd-1-x.md', '# ABCD-1: X\n').key, isNull);
    });

    test('finds the epic of a ticket', () {
      final t = _ticket(
        '003-x.md',
        '# 003: X\n\n## Contributes to\n\n'
            '- [team](../team/a.md), [ABC-12](../epics/abc-12-x.md#top), '
            '[004](../epics/004-y.md)\n',
      );
      expect(t.epicFile, 'abc-12-x.md');
      expect(_ticket('a.md', '# 1: X\n').epicFile, isNull);
      expect(
        _ticket(
          'a.md',
          '# 1: X\n\n## Contributes to\n\n[e](epics/e.md)\n',
        ).epicFile,
        'e.md',
      );
    });

    test('gives the file name for a Jira key', () {
      expect(
        _ticket('003-build-the-list.md', '# 003: X\n').basenameFor('ABC-11'),
        'abc-11-build-the-list.md',
      );
      expect(
        _ticket('2026-12-05-T4-write.md', '# t4: X\n').basenameFor('ABC-12'),
        '2026-12-05-abc-12-write.md',
      );
      expect(
        _ticket('2026-12-05-004-write.md', '# 4: X\n').basenameFor('ABC-12'),
        '2026-12-05-abc-12-write.md',
      );
    });

    test('example has no key yet', () {
      final s = PlanItem.example();
      expect(s.number, '001');
      expect(s.key, isNull);
      expect(s.status['Lead'], 'Anna');
      final t = PlanItem.example(kind: ItemKind.ticket);
      expect(t.kind, ItemKind.ticket);
      expect(t.epicFile, '001-anna-can-see-results.md');
    });

    test('fails on a wrong first line', () {
      expect(
        () => PlanItem.example(text: 'Title'),
        throwsA(
          isA<JiraException>().having(
            (e) => e.message,
            'message',
            contains('the first line must be "# <number>: <title>"'),
          ),
        ),
      );
    });
  });

  group('statusTable', () {
    test('reads the rows ending with a colon, not the rule', () {
      expect(statusTable('| Feld | Wert |\n| ---: | --- |\n|  A: | 1 |'), {
        'A': '1',
      });
    });
  });

  group('setStatusField', () {
    test('sets a row and keeps its padding', () {
      expect(
        setStatusField('x\n|   Lead: | Anna   |\n', 'Lead', 'Ben'),
        'x\n|   Lead: | Ben   |\n',
      );
    });

    test('is null without the row', () {
      expect(setStatusField('| A: | 1 |', 'Lead', 'Ben'), isNull);
    });
  });

  group('putStatusField', () {
    String? put(String text) =>
        putStatusField(text, 'Jira', 'K', section: 'Status', before: 'Status');

    test('sets an existing row', () {
      expect(
        put('## Status\n\n| Jira: | x |\n'),
        '## Status\n\n| Jira: | K |\n',
      );
    });

    test('inserts the row above the row before', () {
      expect(
        put('## Status\n\n| F | W |\n| --: | - |\n| A: | 1 |\n| Status: | x |'),
        '## Status\n\n| F | W |\n| --: | - |\n| A: | 1 |\n| Jira: | K |\n'
        '| Status: | x |',
      );
    });

    test('inserts the row as the first row of the table', () {
      expect(
        put('## Status\n\n| F | W |\n| --: | - |\n| A: | 1 |\n\n## B\n'),
        '## Status\n\n| F | W |\n| --: | - |\n| Jira: | K |\n| A: | 1 |\n'
        '\n## B\n',
      );
    });

    test('inserts the row below the row after, else as the last row', () {
      String? put(String text) => putStatusField(
        text,
        'Labels',
        'a, b',
        section: 'Status',
        after: 'Status',
      );
      expect(
        put('## Status\n\n| Jira: | K |\n| Status: | x |\n| Lead: | A |\n'),
        '## Status\n\n| Jira: | K |\n| Status: | x |\n| Labels: | a, b |\n'
        '| Lead: | A |\n',
      );
      expect(
        put('## Status\n\n| Jira: | K |\n| Lead: | A |\n\n## B\n'),
        '## Status\n\n| Jira: | K |\n| Lead: | A |\n| Labels: | a, b |\n'
        '\n## B\n',
      );
      expect(
        put('## Status\n\n| Labels: | x |\n| Status: | x |\n'),
        '## Status\n\n| Labels: | a, b |\n| Status: | x |\n',
      );
      expect(put('## Status\n\nnone\n'), isNull);
    });

    test('ignores the rows of other sections', () {
      expect(put('## Status\n\nnone\n\n## B\n\n| Status: | x |\n'), isNull);
      expect(put('## B\n\n| A: | 1 |\n'), isNull);
    });
  });
}

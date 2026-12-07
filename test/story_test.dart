// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

void main() {
  group('Story', () {
    test('parses title, sections, status table and key', () {
      final s = Story.parse(
        'pm/de/2026-Q4/stories/abc-7-x.md',
        '# ABC-7: MM | Ben\r\n\r\nvor\n## Story\n\n> Ben\n\n'
            '## Status\n\n|  Jira: | [ABC-7](https://j/browse/ABC-7) |\n'
            '| Lead: | Ben |\n',
        JiraConfig.example(),
      );
      expect(s.number, 'ABC-7');
      expect(s.title, 'MM | Ben');
      expect(s.basename, 'abc-7-x.md');
      expect(s.sections['Story'], '> Ben');
      expect(s.status, {
        'Jira': '[ABC-7](https://j/browse/ABC-7)',
        'Lead': 'Ben',
      });
      expect(s.key, 'ABC-7');
    });

    test('example has no key yet', () {
      final s = Story.example();
      expect(s.number, '001');
      expect(s.key, isNull);
      expect(s.status['Lead'], 'Anna');
    });

    test('fails on a wrong first line', () {
      expect(
        () => Story.example(text: 'Title'),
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
    test('reads the rows ending with a colon', () {
      expect(statusTable('| Feld | Wert |\n| --- | --- |\n|  A: | 1 |'), {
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
}

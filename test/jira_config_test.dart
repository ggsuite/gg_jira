// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

import 'fake_jira.dart';

const _minimal = {
  'baseUrl': 'https://jira.example.com//',
  'project': 'ABC',
  'label': 'sample_pm',
  'repoUrl': 'https://github.com/example/sample_pm',
};

void main() {
  group('JiraConfig', () {
    test('example', () {
      final c = JiraConfig.example(language: 'de');
      expect(c.project, 'ABC');
      expect(c.language, 'de');
    });

    test('fromJson fills the defaults', () {
      final c = JiraConfig.fromJson(_minimal);
      expect(c.baseUrl, 'https://jira.example.com');
      expect(c.issueType, 'Story');
      expect(c.repoBranch, 'main');
      expect(c.language, isNull);
      expect(c.sprint, isNull);
      expect(c.acceptanceCriteriaField, isNull);
      expect(c.statusSection, 'Status');
      expect(c.acceptanceCriteriaSection, 'Acceptance criteria');
      expect(c.descriptionSections.first, 'Story');
      expect(
        [c.jiraRow, c.statusRow, c.sprintRow, c.leadRow, c.estimateRow],
        ['Jira', 'Status', 'Sprint', 'Lead', 'Estimate'],
      );
      expect(c.statuses, isEmpty);
      expect(c.footer, contains('{link}'));
    });

    test('fromJson takes what jira.jsonc sets', () {
      final c = JiraConfig.fromJson({
        ..._minimal,
        'issueType': 'Task',
        'language': 'en',
        'sprint': 42,
        'repoBranch': 'dev',
        'fields': {'estimate': 'customfield_3'},
        'sections': {
          'description': ['A'],
        },
        'statusFields': {'estimate': 'Schätzung'},
        'statuses': {
          'done': ['In Progress', 'Done'],
          'draft': 'Open',
        },
        'footer': 'F {link}',
      }, jiraUrl: 'http://localhost:1/');
      expect(c.baseUrl, 'http://localhost:1');
      expect(c.issueType, 'Task');
      expect(c.language, 'en');
      expect(c.sprint, 42);
      expect(c.repoBranch, 'dev');
      expect(c.estimateField, 'customfield_3');
      expect(c.descriptionSections, ['A']);
      expect(c.estimateRow, 'Schätzung');
      expect(c.statuses, {
        'done': ['In Progress', 'Done'],
        'draft': ['Open'],
      });
      expect(c.footer, 'F {link}');
    });

    test('fromJson keeps baseUrl when JIRA_URL is empty', () {
      final c = JiraConfig.fromJson(_minimal, jiraUrl: '');
      expect(c.baseUrl, JiraConfig.fromJson(_minimal).baseUrl);
    });

    test('fromJson names a missing key', () {
      expect(
        () => JiraConfig.fromJson({..._minimal, 'label': ''}),
        throwsA(
          isA<JiraException>().having(
            (e) => e.message,
            'message',
            'jira.jsonc: "label" is missing.',
          ),
        ),
      );
    });

    group('load', () {
      late Directory dir;
      setUp(() => dir = Directory.systemTemp.createTempSync('gg_jira_'));
      tearDown(() => dir.deleteSync(recursive: true));

      test('reads jira.jsonc of the sample repo', () {
        final c = JiraConfig.load(sampleRepo);
        expect(c.label, 'sample_pm');
        expect(c.statuses['done'], ['In Progress', 'Done']);
      });

      test('fails without jira.jsonc', () {
        expect(() => JiraConfig.load(dir.path), throwsA(isA<JiraException>()));
      });

      test('fails when jira.jsonc holds no object', () {
        File('${dir.path}/jira.jsonc').writeAsStringSync('[]');
        expect(
          () => JiraConfig.load(dir.path),
          throwsA(
            isA<JiraException>().having(
              (e) => e.message,
              'message',
              contains('must hold an object'),
            ),
          ),
        );
      });
    });
  });

  group('parseJsonc', () {
    test('drops comments and trailing commas, keeps strings', () {
      expect(
        parseJsonc(
          '{\n  // line\n  "a": "x // y /* z */", /* block */\n'
          '  "b": [1, 2,],\n  "c": "q\\"/",\n}',
        ),
        {
          'a': 'x // y /* z */',
          'b': [1, 2],
          'c': 'q"/',
        },
      );
    });

    test('ends an open block comment at the end of the text', () {
      expect(parseJsonc('1 /* open'), 1);
      expect(parseJsonc('1 // open'), 1);
    });

    test('keeps a comma before a bracket inside a string', () {
      expect(parseJsonc('{"f": "a, }", "g": "b,]",}'), {
        'f': 'a, }',
        'g': 'b,]',
      });
    });

    test('fails on invalid JSON', () {
      expect(
        () => parseJsonc('{'),
        throwsA(
          isA<JiraException>().having(
            (e) => e.message,
            'message',
            startsWith('jira.jsonc is no valid JSON'),
          ),
        ),
      );
    });
  });
}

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
      expect(c.board, 313);
    });

    test('fromJson fills the defaults', () {
      final c = JiraConfig.fromJson(_minimal);
      expect(c.baseUrl, 'https://jira.example.com');
      expect(c.issueType(ItemKind.epic), 'Epic');
      expect(c.issueType(ItemKind.ticket), 'Story');
      expect(c.repoBranch, 'main');
      expect(c.language, isNull);
      expect(c.sprint, isNull);
      expect(c.board, isNull);
      expect(c.backlog, ['Backlog']);
      expect(c.acceptanceCriteriaField, isNull);
      expect(c.epicNameField, isNull);
      expect(c.epicLinkField, isNull);
      expect(c.statusSection, 'Status');
      expect(c.acceptanceCriteriaSection, 'Acceptance criteria');
      expect(c.contributesToSection, 'Contributes to');
      expect(c.descriptionSections(ItemKind.epic), [
        'Epic',
        'Not yet',
        'Tickets',
        'Contributes to',
        'Questions',
      ]);
      expect(c.descriptionSections(ItemKind.ticket), [
        'Task',
        'Not yet',
        'Work steps',
        'Affected repos',
        'Contributes to',
        'Questions',
      ]);
      expect(c.done, ['done', 'Done']);
      expect(
        [c.jiraRow, c.statusRow, c.sprintRow, c.leadRow, c.estimateRow],
        ['Jira', 'Status', 'Sprint', 'Lead', 'Estimate'],
      );
      expect(c.labelsRow, 'Labels');
      expect(c.placeholders, JiraConfig.defaultPlaceholders);
      expect(c.placeholders, contains('Bisher keine zugeordnet'));
      expect(c.placeholders, contains('n. n.'));
      expect(c.statuses, isEmpty);
      expect(c.footer, contains('{link}'));
    });

    test('fromJson takes what jira.jsonc sets', () {
      final c = JiraConfig.fromJson({
        ..._minimal,
        'issueTypes': {'epic': 'Big', 'ticket': 'Task'},
        'language': 'en',
        'sprint': 42,
        'board': 313,
        'backlog': ['Später', 'Icebox'],
        'repoBranch': 'dev',
        'fields': {
          'estimate': 'customfield_3',
          'epicName': 'customfield_4',
          'epicLink': 'customfield_5',
        },
        'sections': {
          'contributesTo': 'Zahlt ein auf',
          'epic': ['A'],
          'ticket': ['B'],
        },
        'done': ['fertig'],
        'statusFields': {'estimate': 'Schätzung', 'labels': 'Schlagworte'},
        'placeholders': ['Nichts'],
        'statuses': {
          'done': ['In Progress', 'Done'],
          'draft': 'Open',
          'review': 10010,
          'closed': [3, '10211'],
        },
        'footer': 'F {link}',
      }, jiraUrl: 'http://localhost:1/');
      expect(c.baseUrl, 'http://localhost:1');
      expect(c.issueType(ItemKind.epic), 'Big');
      expect(c.issueType(ItemKind.ticket), 'Task');
      expect(c.language, 'en');
      expect(c.sprint, 42);
      expect(c.board, 313);
      expect(c.backlog, ['Später', 'Icebox']);
      expect(c.repoBranch, 'dev');
      expect(c.estimateField, 'customfield_3');
      expect(c.epicNameField, 'customfield_4');
      expect(c.epicLinkField, 'customfield_5');
      expect(c.contributesToSection, 'Zahlt ein auf');
      expect(c.descriptionSections(ItemKind.epic), ['A']);
      expect(c.descriptionSections(ItemKind.ticket), ['B']);
      expect(c.done, ['fertig']);
      expect(c.estimateRow, 'Schätzung');
      expect(c.labelsRow, 'Schlagworte');
      expect(c.placeholders, ['Nichts']);
      expect(c.statuses, {
        'done': ['In Progress', 'Done'],
        'draft': ['Open'],
        'review': ['10010'],
        'closed': ['3', '10211'],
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

    test('fromJson tells to replace issueType by issueTypes', () {
      expect(
        () => JiraConfig.fromJson({..._minimal, 'issueType': 'Story'}),
        throwsA(
          isA<JiraException>().having(
            (e) => e.message,
            'message',
            contains('Replace it by "issueTypes"'),
          ),
        ),
      );
    });

    test('fromJson tells to replace sections.description', () {
      expect(
        () => JiraConfig.fromJson({
          ..._minimal,
          'sections': {
            'description': ['Story'],
          },
        }),
        throwsA(
          isA<JiraException>().having(
            (e) => e.message,
            'message',
            contains('"sections.epic" and "sections.ticket"'),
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
        expect(c.epicLinkField, 'customfield_400');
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

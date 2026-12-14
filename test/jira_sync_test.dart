// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

import 'fake_jira.dart';

// Runs the sync against a copy of the sample PM repo in
// test/sample_folder/jira_sync/pm_repo and a fake Jira that keeps its
// issues in memory.

// .............................................................................
late FakeJira jira;
late Directory repo;

Future<(int, String)> _run(List<String> args) async {
  final out = <String>[];
  final write = args.contains('--write');
  final all = args.contains('--all');
  final resolved = <String>[];
  final files = <String>[];
  for (var i = 1; i < args.length; i++) {
    if (args[i] == '--write' || args[i] == '--all') continue;
    if (args[i] == '--resolved') {
      resolved.add(args[++i]);
    } else {
      files.add(args[i]);
    }
  }
  final config = JiraConfig.load(repo.path, jiraUrl: jira.url);
  final sync = JiraSync(
    repo: PmRepo(root: repo.path, config: config),
    jira: JiraClient(config: config, token: 'secret'),
    ggLog: out.add,
  );
  var ok = true;
  try {
    switch (args.first) {
      case 'status':
        await sync.status();
      case 'pull':
        await sync.pull(write: write);
      default:
        ok = await sync.push(
          files: files,
          resolved: resolved,
          all: all,
          write: write,
        );
    }
  } on JiraException catch (e) {
    out.add('✗ $e');
    ok = false;
  }
  return (ok ? 0 : 1, out.join('\n'));
}

// A row of the status table; prettier may pad its cells
RegExp _field(String name, String value) => RegExp(
  r'\|\s*' +
      RegExp.escape(name) +
      r':\s*\|\s*' +
      RegExp.escape(value) +
      r'\s*\|',
);

String _read(String rel) => File('${repo.path}/$rel').readAsStringSync();
bool _exists(String rel) => File('${repo.path}/$rel').existsSync();

const _azure = 'https://dev.azure.com/sample-org/sample/_git/sample_pm';
const _de = 'pm/de/2026-Q4/epics';
const _en = 'pm/en/2026-Q4/epics';
const _deT = 'pm/de/2026-Q4/tickets';
const _enT = 'pm/en/2026-Q4/tickets';
const _anna = '001-anna-can-see-results.md';
const _annaNew = 'abc-10-anna-can-see-results.md';
const _ben = 'abc-7-ben-imports-races.md';
const _list = '003-build-the-list.md';
const _listNew = 'abc-11-build-the-list.md';
const _import = '2026-12-05-004-write-the-import.md';
const _importNew = '2026-12-05-abc-12-write-the-import.md';
const _tidy = '005-tidy-up-the-old-list.md';

/// Changes the text of the ticket [name] in German.
void _touchTicket(String name) {
  final file = File('${repo.path}/$_deT/$name');
  file.writeAsStringSync('${file.readAsStringSync()}\nMehr.\n');
}

/// Sets the row Sprint of the German copy of the ticket [name].
void _setSprintRow(String name, String value) {
  final file = File('${repo.path}/$_deT/$name');
  file.writeAsStringSync(
    putStatusField(
      file.readAsStringSync(),
      'Sprint',
      value,
      section: 'Status',
      before: 'Lead',
    )!,
  );
}

/// How many pages of the sprints of the board were read.
int _boardReads() => jira.requests
    .where((r) => r == 'GET /rest/agile/1.0/board/313/sprint')
    .length;

/// The id of the last sprint of the issue [key].
String _sprintOf(String key) =>
    RegExp(r'id=(\d+)')
        .allMatches(jira.fields(key)['customfield_200'].toString())
        .last[1]!;

void main() {
  setUp(() async {
    jira = FakeJira();
    await jira.start();
    jira.addIssue('ABC-7', summary: 'MM | Ben importiert Rennen', type: 'Epic');
    jira.addIssue(
      'ABC-9',
      summary: 'MM | Carla plant Läufe',
      description: 'h2. Epic\n\n{quote}Carla braucht einen Plan.{quote}',
      type: 'Epic',
    );
    jira.addIssue('ABC-99', summary: 'Fremd', labels: ['other']);
    repo = copySampleRepo();
  });

  tearDown(() async {
    await jira.stop();
    repo.deleteSync(recursive: true);
  });

  group('JiraSync', () {
    test('status tells new, unlinked and Jira-only items apart', () async {
      final (code, out) = await _run(['status']);
      expect(code, 0, reason: out);
      final lines = out.trim().split('\n');
      expect(lines, hasLength(5));
      expect(lines[0], 'new in repo      epic    001        $_anna');
      expect(
        lines[1],
        matches(RegExp(r'^not linked yet\s+epic\s+ABC-7\s+' + _ben + r'$')),
      );
      expect(
        lines[2],
        matches(RegExp(r'^new in repo\s+ticket\s+003\s+' + _list)),
      );
      expect(
        lines[3],
        matches(RegExp(r'^new in repo\s+ticket\s+004\s+' + _import)),
      );
      expect(
        lines[4],
        matches(RegExp(r'^new in Jira\s+epic\s+ABC-9\s+ABC-9$')),
      );
      // The finished ticket without Jira key is left out
      expect(out, isNot(contains(_tidy)));
    });

    test('status takes an issue of another type for a ticket', () async {
      jira.addIssue('ABC-8', summary: 'Ein Ticket aus Jira');
      final (_, out) = await _run(['status']);
      expect(out, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8\s+ABC-8')));
    });

    test('push without files and without --all sends nothing', () async {
      final (code, out) = await _run(['push', '--write']);
      expect(code, 1);
      expect(out, contains('Nothing pushed. Name the epic and ticket files'));
      expect(out, contains('--all'));
      expect(jira.requests, isEmpty);
    });

    test('push --all without --write only shows what it would do', () async {
      final (code, out) = await _run(['push', '--all']);
      expect(out, contains('→ create new in repo      epic'));
      expect(out, contains('→ create new in repo      ticket'));
      expect(out, contains('Dry run'));
      expect(code, 0);
      expect(jira.issues.keys, isNot(contains('ABC-10')));
      expect(_exists('$_de/$_anna'), isTrue);
    });

    test('push --all --write creates epics, then tickets, and gives them '
        'their Jira keys', () async {
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      final lines = out.split('\n');
      expect(lines, [
        '✓ created ABC-10 epic $_annaNew',
        '✓ created ABC-11 ticket $_listNew (sprint 42 set)',
        '✓ created ABC-12 ticket $_importNew (sprint 42 set)',
        // The create of ABC-11 rewrote the link in the epic
        '✓ updated ABC-10 epic $_annaNew (links changed by this push)',
      ]);
      expect(
        jira.fields('ABC-10')['description'],
        contains('[ABC-11|$_azure?path=/$_deT/$_listNew'),
      );

      // Jira: the epic
      final f = jira.fields('ABC-10');
      expect(f['issuetype'], {'name': 'Epic'});
      expect(f['customfield_300'], 'MM | Anna kann Ergebnisse sehen');
      expect(f['customfield_200'], isNull, reason: 'epics get no sprint');
      expect(jira.created.first.keys, isNot(contains('customfield_200')));
      expect(f['summary'], 'MM | Anna kann Ergebnisse sehen');
      expect(f['labels'], ['sample_pm']);
      expect(f['assignee'], {'name': 'anna'});
      expect(f['status'], {'name': 'Eingegangen'});
      expect(
        f['customfield_100'],
        '* ☐ Die Liste zeigt die ersten *10* Läufer\n'
        '* ☑ Die Liste lädt in 2 Sekunden',
      );
      final description = f['description'] as String;
      expect(
        description,
        startsWith('h2. Epic\n\n{quote}Anna, [Zeitnehmerin|'),
      );
      expect(description, contains('team/roles.md&version=GBmain'));
      expect(
        description,
        contains('h2. Noch nicht\n\n* Noch kein Export als {{PDF}}'),
      );
      expect(description, contains('||Ticket||Titel||Lead||'));
      expect(description, isNot(contains('DoR')));
      expect(description, isNot(contains('Status')));
      expect(
        description,
        endsWith(
          'Quelle: [$_annaNew|$_azure?path=/$_de/$_annaNew'
          '&version=GBmain&_a=preview] im '
          'Projektmanagement-Repo.',
        ),
      );
      expect(jira.properties['ABC-10']!['path'], '$_de/$_annaNew');
      expect(jira.remoteLinks['ABC-10']!.keys, ['pm-repo:sample_pm:ABC-10']);

      // Jira: the tickets, linked to their epics and in the sprint
      final t = jira.fields('ABC-11');
      expect(t['issuetype'], {'name': 'Story'});
      expect(t['customfield_400'], 'ABC-10');
      expect(t['customfield_300'], isNull);
      expect(t['customfield_200'].toString(), contains('id=42'));
      expect(t['description'], startsWith('h2. Aufgabe\n\nBaue die'));
      expect(t['description'], contains('h2. Zahlt ein auf'));
      expect(jira.fields('ABC-12')['customfield_400'], 'ABC-7');
      expect(jira.properties['ABC-12']!['path'], '$_deT/$_importNew');
      // The finished ticket stays out of Jira
      expect(jira.issues, hasLength(6));

      // Repo
      expect(_exists('$_de/$_anna'), isFalse);
      expect(_exists('$_en/$_anna'), isFalse);
      for (final file in ['$_de/$_annaNew', '$_en/$_annaNew']) {
        final text = _read(file);
        expect(text, startsWith('# ABC-10: MM | Anna'));
        expect(
          text,
          matches(_field('Jira', '[ABC-10](${jira.url}/browse/ABC-10)')),
        );
      }
      expect(
        _read('$_de/000-index.md'),
        matches(
          RegExp(
            r'\| ABC-10\s*\| ' +
                RegExp.escape('[MM \\| Anna kann Ergebnisse sehen]($_annaNew)'),
          ),
        ),
      );
      expect(
        _read('$_enT/$_listNew'),
        contains('[ABC-10](../epics/$_annaNew)'),
      );
      expect(
        _read('$_de/$_annaNew'),
        contains('[ABC-11](../tickets/$_listNew)'),
      );
      // The older quarter stays as it is, even where it links the epic
      expect(_exists('pm/de/2026-Q3/epics/001-old-epic.md'), isTrue);
      expect(
        _read('pm/de/2026-Q3/epics/000-index.md'),
        contains('[Anna]($_anna)'),
      );

      // Repo: the tickets, the Jira row inserted where there was none
      for (final dir in [_deT, _enT]) {
        expect(_exists('$dir/$_list'), isFalse);
        expect(_exists('$dir/$_import'), isFalse);
      }
      final list = _read('$_deT/$_listNew');
      expect(list, startsWith('# ABC-11: Baue die Liste'));
      expect(
        list,
        contains(
          '| Jira: | [ABC-11](${jira.url}/browse/ABC-11) |\n'
          '| Status: | Entwurf |',
        ),
      );
      final import = _read('$_enT/$_importNew');
      expect(import, startsWith('# ABC-12: Write the import'));
      expect(
        import,
        contains(
          '| ----: | ----- |\n'
          '| Jira: | [ABC-12](${jira.url}/browse/ABC-12) |\n'
          '| Lead: | Ben   |',
        ),
      );
      final index = _read('$_deT/000-index.md');
      expect(index, contains('| ABC-11 | [Baue die Liste]($_listNew)'));
      expect(index, contains('| ABC-12 | [Schreibe den Import]($_importNew)'));
      expect(index, contains('| 005 | [Räume die alte Liste auf]($_tidy)'));
      expect(_exists('$_deT/$_tidy'), isTrue);

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-12')));
    });

    test(
      'pull shows the changes in Jira and takes over sprint and lead',
      () async {
        await _run(['push', '--all', '--write']);
        jira.setSprint('ABC-10', 55, 'Sprint ABC-2026-51/52');
        jira.fields('ABC-10')['assignee'] = {'name': 'ben'};
        jira.fields('ABC-10')['description'] =
            '<div class="je_html"><p>Anna braucht <strong>alle</strong> '
            'Läufer.</p></div>';

        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in Jira\s+epic\s+ABC-10')));

        final (code, out) = await _run(['pull']);
        expect(code, 0, reason: out);
        expect(out, contains('sprint: — → ABC-2026-51/52'));
        expect(out, contains('assignee: anna → ben'));
        expect(out, contains('Anna braucht **alle** Läufer.'));
        expect(_read('$_de/$_annaNew'), matches(_field('Lead', 'Anna')));

        final (code2, out2) = await _run(['pull', '--write']);
        expect(code2, 0, reason: out2);
        expect(out2, contains('✓ took over sprint and lead into 2 file(s)'));
        final de = _read('$_de/$_annaNew');
        expect(de, matches(_field('Sprint', 'ABC-2026-51/52, Primärepic')));
        expect(de, matches(_field('Lead', 'Ben')));
        expect(
          _read('$_en/$_annaNew'),
          matches(_field('Sprint', 'ABC-2026-51/52, primary epic')),
        );
      },
    );

    test('push sends the links a create of the same push rewrote', () async {
      final ben = File('${repo.path}/$_de/$_ben');
      ben.writeAsStringSync(
        ben.readAsStringSync().replaceFirst(
          'abzutippen.',
          'abzutippen, wie [001]($_anna).',
        ),
      );

      final (code, out) = await _run([
        'push',
        _anna,
        '--resolved',
        _ben,
        '--write',
      ]);
      expect(code, 0, reason: out);
      expect(out, contains('✓ created ABC-10'));
      expect(out, contains('✓ updated ABC-7'));

      final description = jira.fields('ABC-7')['description'] as String;
      expect(description, contains('$_de/$_annaNew'));
      expect(description, isNot(contains(_anna)));
    });

    test('push refuses an item changed in Jira until resolved', () async {
      await _run(['push', '--all', '--write']);
      jira.fields('ABC-10')['summary'] = 'MM | Anna sieht Ergebnisse';
      final file = File('${repo.path}/$_de/$_annaNew');
      file.writeAsStringSync(
        file.readAsStringSync().replaceFirst('2 Sekunden', '1 Sekunde'),
      );

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'conflict\s+epic\s+ABC-10')));

      final (code, out) = await _run(['push', _annaNew, '--write']);
      expect(code, 1);
      expect(out, contains('work in the changes from Jira first'));
      expect(jira.fields('ABC-10')['summary'], 'MM | Anna sieht Ergebnisse');

      final (code2, out2) = await _run([
        'push',
        '--resolved',
        '$_de/$_annaNew',
        '--write',
      ]);
      expect(code2, 0, reason: out2);
      expect(out2, contains('✓ updated ABC-10'));
      expect(
        jira.fields('ABC-10')['summary'],
        'MM | Anna kann Ergebnisse sehen',
      );
      expect(jira.fields('ABC-10')['customfield_100'], contains('1 Sekunde'));
      final (_, status2) = await _run(['status']);
      expect(status2, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
    });

    test('push with --resolved sends the resolved item only', () async {
      jira.fields('ABC-7')['labels'] = <String>[];
      final (code, out) = await _run(['push', '--resolved', _ben, '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('✓ updated ABC-7'));
      expect(out, isNot(contains('created')));
      expect(jira.issues.keys, isNot(contains('ABC-10')));
      expect(_exists('$_de/$_anna'), isTrue);
    });

    test('a started or renamed sprint changes nothing', () async {
      await _run(['push', '--all', '--write']);
      jira.fields('ABC-11')['customfield_200'] = [
        'com.atlassian.greenhopper.service.sprint.Sprint@2[id=42,'
            'rapidViewId=313,state=ACTIVE,name=MM Sprint,goal=]',
      ];
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
    });

    group('the sprint of a ticket', () {
      setUp(() async {
        await _run(['push', '--all', '--write']);
        _touchTicket(_listNew);
      });

      Future<String> push() async {
        final (code, out) = await _run([
          'push',
          '--resolved',
          _listNew,
          '--write',
        ]);
        expect(code, 0, reason: out);
        return out;
      }

      test('stays when it is active', () async {
        jira.setSprint('ABC-11', 55, 'X', state: 'ACTIVE');
        expect(await push(), isNot(contains('sprint 42 set')));
        expect(
          jira.fields('ABC-11')['customfield_200'].toString(),
          contains('id=55'),
        );
      });

      test('stays when it is a future one, also as an object', () async {
        jira.fields('ABC-11')['customfield_200'] = [
          {'id': 56, 'name': 'Y', 'state': 'future'},
        ];
        expect(await push(), isNot(contains('sprint 42 set')));
        expect(jira.fields('ABC-11')['customfield_200'], [
          {'id': 56, 'name': 'Y', 'state': 'future'},
        ]);
      });

      test('is the one of jira.jsonc when it is closed', () async {
        jira.setSprint('ABC-11', 30, 'Old', state: 'CLOSED');
        expect(await push(), contains('(sprint 42 set)'));
        expect(
          jira.fields('ABC-11')['customfield_200'].toString(),
          contains('id=42'),
        );
      });

      test('is the one of jira.jsonc when there is none', () async {
        jira.fields('ABC-11')['customfield_200'] = null;
        expect(await push(), contains('(sprint 42 set)'));
      });
    });

    test('a new ticket goes into the sprint its file names; the board is '
        'read once', () async {
      _setSprintRow(_list, 'ABC-2026-51/52');
      _setSprintRow(
        _import,
        '[ABC-2026-49/50](https://jira.example.com/x), Primärstory',
      );

      final (_, dry) = await _run(['push', '--all']);
      expect(dry, contains('$_list (sprint — → ABC-2026-51/52)'));
      expect(_boardReads(), 0);

      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(out.split('\n'), [
        '✓ created ABC-10 epic $_annaNew',
        '✓ created ABC-11 ticket $_listNew (sprint ABC-2026-51/52 set)',
        '✓ created ABC-12 ticket $_importNew (sprint ABC-2026-49/50 set)',
        '✓ updated ABC-10 epic $_annaNew (links changed by this push)',
      ]);
      expect(_sprintOf('ABC-11'), '51');
      expect(_sprintOf('ABC-12'), '50');
      // The epic names a sprint, too, but gets none
      expect(jira.fields('ABC-10')['customfield_200'], isNull);
      // Five sprints, two a page: one pass of three pages for the push
      expect(_boardReads(), 3);
      expect(jira.boards[313], hasLength(5));

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-12')));
    });

    group('the sprint a ticket names', () {
      setUp(() async {
        await _run(['push', '--all', '--write']);
        expect(_sprintOf('ABC-11'), '42');
        jira.requests.clear();
        jira.sprintPuts.clear();
      });

      Future<String> push({bool resolved = false}) async {
        final (code, out) = await _run([
          'push',
          if (resolved) '--resolved',
          _listNew,
          '--write',
        ]);
        expect(code, 0, reason: out);
        return out;
      }

      test('moves the issue to that future sprint', () async {
        _setSprintRow(_listNew, 'ABC-2026-51/52');
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in repo\s+ticket\s+ABC-11')));
        final (_, dry) = await _run(['push', _listNew]);
        expect(dry, contains('$_listNew (sprint MM → ABC-2026-51/52)'));

        expect(await push(), contains('(sprint ABC-2026-51/52 set)'));
        expect(_sprintOf('ABC-11'), '51');
        expect(jira.sprintPuts, ['ABC-11 51']);
        final (_, status2) = await _run(['status']);
        expect(status2, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      });

      test('moves the issue to the active sprint; what follows a comma '
          'does not count', () async {
        _setSprintRow(_listNew, 'ABC-2026-49/50, Primärstory');
        expect(await push(), contains('(sprint ABC-2026-49/50 set)'));
        expect(_sprintOf('ABC-11'), '50');
      });

      test('finds the sprint in any case, with or without "Sprint"', () async {
        _setSprintRow(_listNew, 'abc-2026-53/54');
        expect(await push(), contains('(sprint abc-2026-53/54 set)'));
        expect(_sprintOf('ABC-11'), '52');

        _setSprintRow(_listNew, 'Sprint ABC-2026-51/52');
        expect(await push(), contains('(sprint Sprint ABC-2026-51/52 set)'));
        expect(_sprintOf('ABC-11'), '51');
      });

      test('leaves the issue in the sprint it is in already', () async {
        _setSprintRow(_listNew, 'MM');
        final (_, dry) = await _run(['push', _listNew]);
        expect(dry, isNot(contains('(sprint')));
        expect(await push(), isNot(contains('sprint')));
        expect(_sprintOf('ABC-11'), '42');
        expect(jira.sprintPuts, isEmpty);
      });

      test('keeps a closed sprint out', () async {
        _setSprintRow(_listNew, 'ABC-2026-45/46');
        expect(
          await push(),
          contains('(sprint "ABC-2026-45/46" is not open in Jira)'),
        );
        expect(_sprintOf('ABC-11'), '42');

        jira.fields('ABC-11')['customfield_200'] = null;
        expect(
          await push(resolved: true),
          contains(
            '(sprint "ABC-2026-45/46" is not open in Jira; sprint 42 set)',
          ),
        );
        expect(_sprintOf('ABC-11'), '42');
      });

      test('creates no sprint that does not exist', () async {
        _setSprintRow(_listNew, 'ABC-2099-01/02');
        expect(
          await push(),
          contains(
            '(sprint "ABC-2099-01/02" does not exist in Jira; no sprint is '
            'created)',
          ),
        );
        expect(_sprintOf('ABC-11'), '42');
        expect(
          jira.requests.where(
            (r) => r.startsWith('POST') && r.contains('sprint'),
          ),
          isEmpty,
        );
        expect(jira.boards[313], hasLength(5));
        expect(jira.sprintPuts, isEmpty);
      });

      test('keeps the planned sprint for a placeholder', () async {
        _setSprintRow(_listNew, 'offen');
        final (_, dry) = await _run(['push', _listNew]);
        expect(dry, isNot(contains('(sprint')));
        expect(await push(), isNot(contains('sprint')));
        expect(_sprintOf('ABC-11'), '42');
        expect(_boardReads(), 0);

        jira.fields('ABC-11')['customfield_200'] = null;
        expect(await push(resolved: true), contains('(sprint 42 set)'));
      });

      test('needs a board to plan by name', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst('"board": 313,', ''),
        );
        _setSprintRow(_listNew, 'ABC-2026-51/52');
        expect(
          await push(),
          contains('(set "board" in jira.jsonc to plan by sprint name)'),
        );
        expect(_sprintOf('ABC-11'), '42');
        expect(_boardReads(), 0);
      });

      test('a sprint changed in Jira is pulled, then pushed back', () async {
        _setSprintRow(_listNew, 'MM');
        await push();
        jira.setSprint('ABC-11', 51, 'Sprint ABC-2026-51/52');

        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in Jira\s+ticket\s+ABC-11')));
        final (code, out) = await _run(['push', _listNew, '--write']);
        expect(code, 1);
        expect(out, contains('work in the changes from Jira first'));

        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: MM → ABC-2026-51/52'));
        expect(
          _read('$_deT/$_listNew'),
          matches(_field('Sprint', 'ABC-2026-51/52')),
        );
        jira.sprintPuts.clear();
        expect(await push(resolved: true), isNot(contains('sprint')));
        expect(_sprintOf('ABC-11'), '51');
        expect(jira.sprintPuts, isEmpty);
        final (_, status2) = await _run(['status']);
        expect(status2, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      });
    });

    test('a ticket whose epic has no Jira key gets no epic link', () async {
      final (code, out) = await _run(['push', _list, '--write']);
      expect(code, 0, reason: out);
      expect(
        out,
        contains(
          '✓ created ABC-10 ticket abc-10-build-the-list.md (no Jira key for '
          'the epic $_anna, so no epic link; sprint 42 set)',
        ),
      );
      expect(jira.fields('ABC-10')['customfield_400'], isNull);
      expect(_exists('$_de/$_anna'), isTrue);
    });

    test('pull shows a changed epic link', () async {
      await _run(['push', '--all', '--write']);
      jira.fields('ABC-11')['customfield_400'] = 'ABC-7';
      final (code, out) = await _run(['pull']);
      expect(code, 0, reason: out);
      expect(out, contains('epicLink: ABC-10 → ABC-7'));
    });

    test('push refuses an issue of the wrong type', () async {
      jira.fields('ABC-7')['issuetype'] = {'name': 'Story'};
      final (_, status) = await _run(['status']);
      expect(status, contains('(type Story in Jira, expected Epic)'));
      final (code, out) = await _run(['push', '--resolved', _ben, '--write']);
      expect(code, 1);
      expect(out, contains('— move the issue to the type Epic in Jira first'));
      expect(jira.properties['ABC-7'], isNull);
    });

    test('a finished ticket without Jira key is not synced', () async {
      final (code, out) = await _run(['push', _tidy, '--write']);
      expect(code, 1);
      expect(
        out,
        contains('✗ $_tidy is no epic of $_de and no ticket of $_deT'),
      );
      expect(out, contains('a finished one without Jira key is not synced'));
    });

    test('skips a ticket that does not parse, but not an epic', () async {
      File('${repo.path}/$_deT/notes.md').writeAsStringSync('Notizen\n');
      final (code, out) = await _run(['status']);
      expect(code, 0, reason: out);
      expect(
        out,
        startsWith(
          '⚠ skipped: $_deT/notes.md: the first line must be '
          '"# <number>: <title>"',
        ),
      );
      expect(out, contains('new in repo      ticket  003'));

      File('${repo.path}/$_de/notes.md').writeAsStringSync('Notizen\n');
      final (code2, out2) = await _run(['status']);
      expect(code2, 1);
      expect(out2, contains('✗ $_de/notes.md: the first line must be'));
    });

    test('an epic without a lead unassigns the issue', () async {
      await _run(['push', '--all', '--write']);
      expect(jira.fields('ABC-10')['assignee'], {'name': 'anna'});
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Lead:(\s*)\| Anna'),
            'Lead: | offen',
          ),
        );
      }
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['assignee'], isNull);
    });

    test('pull --write reports a copy without the row', () async {
      await _run(['push', '--all', '--write']);
      final en = File('${repo.path}/$_en/$_annaNew');
      en.writeAsStringSync(
        en.readAsStringSync().replaceFirst(RegExp(r'\|\s*Sprint:.*\n'), ''),
      );
      jira.setSprint('ABC-10', 55, 'Sprint ABC-2026-51/52');
      final (code, out) = await _run(['pull', '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('has no row "Sprint:"'));
      expect(out, contains('✓ took over sprint into 1 file(s)'));
    });

    test('the lead stays the assignee when the workflow reassigns', () async {
      await _run(['push', '--all', '--write']);
      jira.assignOnTransition = {'name': 'mover'};
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Status:(\s*)\| Entwurf'),
            'Status: | in Arbeit',
          ),
        );
      }
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['status'], {'name': 'In Progress'});
      expect(jira.fields('ABC-10')['assignee'], {'name': 'anna'});
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
    });

    test('push moves the Jira status along the workflow', () async {
      await _run(['push', '--all', '--write']);
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Status:(\s*)\| Entwurf'),
            'Status: | done',
          ),
        );
      }
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
    });

    test('an epic made in Jira is linked once its file exists', () async {
      final (_, pull) = await _run(['pull']);
      expect(pull, contains('new in Jira'));
      expect(pull, contains('summary: MM | Carla plant Läufe'));
      expect(pull, contains('> Carla braucht einen Plan.'));

      File('${repo.path}/$_de/abc-9-carla-plans-runs.md').writeAsStringSync(
        '# ABC-9: MM | Carla plant Läufe\n\n## Epic\n\n> Carla braucht '
        'einen Plan.\n\n## Status\n\n| Feld | Wert |\n| ---: | --- |\n'
        '| Jira: | [ABC-9](${jira.url}/browse/ABC-9) |\n',
      );
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'not linked yet\s+epic\s+ABC-9')));

      final (code, out) = await _run([
        'push',
        '--resolved',
        'abc-9-carla-plans-runs.md',
        '--write',
      ]);
      expect(code, 0, reason: out);
      expect(
        jira.properties['ABC-9']!['path'],
        '$_de/abc-9-carla-plans-runs.md',
      );
    });

    test('an issue linked by its key gets the label of the repo', () async {
      jira.fields('ABC-7')['labels'] = <String>[];
      final (code, out) = await _run(['push', '--resolved', _ben, '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-7')['labels'], ['sample_pm']);
    });

    test('example', () {
      expect(JiraEntry.example().describe(), startsWith('new in repo'));
      final sync = JiraSync.example(root: repo.path);
      expect(sync.config.project, 'ABC');
    });

    test('says when there is nothing to do', () async {
      for (final dir in [_de, _deT]) {
        for (final f in Directory('${repo.path}/$dir').listSync()) {
          f.deleteSync();
        }
      }
      jira.issues.clear();
      final (_, status) = await _run(['status']);
      expect(status, 'No epics or tickets in the repo and none in Jira.');
      final (_, pull) = await _run(['pull']);
      expect(pull, 'Nothing changed in Jira.');
      final (_, push) = await _run(['push', '--all']);
      expect(push, 'Nothing to push.');
    });

    test('names an item whose issue does not exist', () async {
      jira.issues.remove('ABC-7');
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'missing in Jira\s+epic\s+ABC-7')));
      final (code, out) = await _run(['push', '--resolved', _ben]);
      expect(code, 1);
      expect(out, contains('the issue does not exist; check the field Jira'));
    });

    test('refuses a file that is no epic or ticket', () async {
      final (code, out) = await _run(['push', 'nope.md']);
      expect(code, 1);
      expect(out, contains('✗ nope.md is no epic of $_de and no ticket'));
    });

    test('notes a status Jira offers no way to', () async {
      final file = File('${repo.path}/jira.jsonc');
      file.writeAsStringSync(
        file.readAsStringSync().replaceFirst(
          '"Entwurf": "Eingegangen"',
          '"Entwurf": "Done"',
        ),
      );
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('Jira offers no way to "Done"'));
    });

    test('puts the acceptance criteria into the description and sends the '
        'estimate when jira.jsonc says so', () async {
      final file = File('${repo.path}/jira.jsonc');
      file.writeAsStringSync(
        file
            .readAsStringSync()
            .replaceFirst(
              '"acceptanceCriteria": "customfield_100",',
              '"estimate": "customfield_500",',
            )
            .replaceFirst(
              '"lead": "Lead",',
              '"lead": "Lead", "estimate": "Source",',
            ),
      );
      final epic = File('${repo.path}/$_de/$_anna');
      epic.writeAsStringSync(
        epic.readAsStringSync().replaceFirst('Gabriel, 2026-12-01', '2,5 Tage'),
      );
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      final f = jira.fields('ABC-10');
      expect(f['description'], startsWith('h2. Akzeptanzkriterien\n\n* ☐'));
      expect(f['customfield_500'], 2.5);
    });

    test('push of an item in sync sends nothing', () async {
      await _run(['push', '--all', '--write']);
      final (code, out) = await _run(['push', _annaNew, '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('— nothing to send'));
    });

    test('pull shows changed acceptance criteria as Markdown', () async {
      await _run(['push', '--all', '--write']);
      jira.fields('ABC-10')['customfield_100'] = '* ☑ Alles';
      final (code, out) = await _run(['pull']);
      expect(code, 0, reason: out);
      expect(out, contains('--- Akzeptanzkriterien in Jira, as Markdown:'));
      expect(out, contains('    - [x] Alles'));
    });
  });
}

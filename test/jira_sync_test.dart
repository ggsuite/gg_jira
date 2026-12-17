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

/// The link to [path] of the repo as it goes to Jira.
String _url(String path) => '$_azure?path=/$path&version=GBmain&_a=preview';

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
const _importNew = '2026-12-05-abc-13-write-the-import.md';
// Finished in the repo, and without Jira key
const _tidy = '005-tidy-up-the-old-list.md';
const _tidyNew = 'abc-12-tidy-up-the-old-list.md';

/// Changes the text of the ticket [name] in German.
void _touchTicket(String name) {
  final file = File('${repo.path}/$_deT/$name');
  file.writeAsStringSync('${file.readAsStringSync()}\nMehr.\n');
}

/// Sets the row Sprint of the German copy of the ticket [name].
void _setSprintRow(String name, String value) => _setRow(name, 'Sprint', value);

/// Sets the row [row] of the German copy of the ticket [name].
void _setRow(String name, String row, String value) {
  final file = File('${repo.path}/$_deT/$name');
  file.writeAsStringSync(
    putStatusField(
      file.readAsStringSync(),
      row,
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
      expect(lines, hasLength(6));
      expect(lines[0], 'new in repo      epic    001        $_anna');
      expect(
        lines[1],
        matches(RegExp(r'^not linked yet\s+epic\s+ABC-7\s+' + _ben + r'$')),
      );
      expect(
        lines[2],
        matches(RegExp(r'^new in repo\s+ticket\s+003\s+' + _list)),
      );
      // The finished ticket without Jira key is new like any other
      expect(
        lines[3],
        matches(RegExp(r'^new in repo\s+ticket\s+005\s+' + _tidy + r'$')),
      );
      expect(
        lines[4],
        matches(RegExp(r'^new in repo\s+ticket\s+004\s+' + _import)),
      );
      expect(
        lines[5],
        matches(RegExp(r'^new in Jira\s+epic\s+ABC-9\s+ABC-9$')),
      );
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
        // The finished ticket: created too, but in no sprint
        '✓ created ABC-12 ticket $_tidyNew',
        '✓ created ABC-13 ticket $_importNew (sprint 42 set)',
        // The create of ABC-11 rewrote the link in the epic
        '✓ updated ABC-10 epic $_annaNew (links changed by this push)',
      ]);
      // Jira links the key of the ticket itself
      expect(
        jira.fields('ABC-10')['description'],
        contains('||Ticket||Titel||Lead||\n|ABC-11|Baue die Liste|Anna|'),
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
      expect(
        t['description'],
        contains(
          'h2. Zahlt ein auf\n\n* Epics\n** ABC-10: Anna kann Ergebnisse sehen',
        ),
      );
      expect(jira.fields('ABC-13')['customfield_400'], 'ABC-7');
      expect(jira.properties['ABC-13']!['path'], '$_deT/$_importNew');

      // Jira: the finished ticket, moved to its final status, in no sprint
      final d = jira.fields('ABC-12');
      expect(d['issuetype'], {'name': 'Story'});
      expect(d['summary'], 'Räume die alte Liste auf');
      expect(d['description'], startsWith('h2. Aufgabe\n\nLösche die alte'));
      expect(d['assignee'], {'name': 'anna'});
      expect(d['status'], {'name': 'Done'});
      expect(d['customfield_200'], isNull);
      expect(jira.sprintPuts, ['ABC-11 42', 'ABC-13 42']);
      expect(jira.properties['ABC-12']!['path'], '$_deT/$_tidyNew');
      expect(jira.remoteLinks['ABC-12']!.keys, ['pm-repo:sample_pm:ABC-12']);
      expect(jira.issues, hasLength(7));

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
      // The finished ticket has a German copy only
      expect(_exists('$_deT/$_tidy'), isFalse);
      final tidy = _read('$_deT/$_tidyNew');
      expect(tidy, startsWith('# ABC-12: Räume die alte Liste auf'));
      expect(
        tidy,
        matches(_field('Jira', '[ABC-12](${jira.url}/browse/ABC-12)')),
      );
      expect(tidy, matches(_field('Status', 'done')));
      final list = _read('$_deT/$_listNew');
      expect(list, startsWith('# ABC-11: Baue die Liste'));
      expect(
        list,
        contains(
          '| Jira: | [ABC-11](${jira.url}/browse/ABC-11) |\n'
          '| Status: | Entwurf             |',
        ),
      );
      final import = _read('$_enT/$_importNew');
      expect(import, startsWith('# ABC-13: Write the import'));
      expect(
        import,
        contains(
          '| ----: | ----- |\n'
          '| Jira: | [ABC-13](${jira.url}/browse/ABC-13) |\n'
          '| Lead: | Ben   |',
        ),
      );
      final index = _read('$_deT/000-index.md');
      expect(index, contains('| ABC-11 | [Baue die Liste]($_listNew)'));
      expect(index, contains('| ABC-13 | [Schreibe den Import]($_importNew)'));
      expect(
        index,
        contains('| ABC-12 | [Räume die alte Liste auf]($_tidyNew)'),
      );

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-13')));
      // Done in the repo and in Jira: it has left the sync
      expect(
        status,
        matches(RegExp(r'closed\s+ticket\s+ABC-12\s+' + _tidyNew)),
      );
      final (code2, again) = await _run(['push', '--all', '--write']);
      expect(code2, 0, reason: again);
      expect(again, isNot(contains('ABC-12')));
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
      expect(description, contains('abzutippen, wie ABC-10.{quote}'));
      expect(description, isNot(contains('001')));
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
        '✓ created ABC-12 ticket $_tidyNew',
        '✓ created ABC-13 ticket $_importNew (sprint ABC-2026-49/50 set)',
        '✓ updated ABC-10 epic $_annaNew (links changed by this push)',
      ]);
      expect(_sprintOf('ABC-11'), '51');
      expect(_sprintOf('ABC-13'), '50');
      // The finished ticket names no sprint and gets none
      expect(jira.sprintPuts, ['ABC-11 51', 'ABC-13 50']);
      // The epic names a sprint, too, but gets none
      expect(jira.fields('ABC-10')['customfield_200'], isNull);
      // Five sprints, two a page: one pass of three pages for the push
      expect(_boardReads(), 3);
      expect(jira.boards[313], hasLength(5));

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-13')));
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

    group('a ticket that names the backlog', () {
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

      /// Sends everything, so ABC-11 is in the sprint of jira.jsonc.
      Future<void> pushAll() async {
        await _run(['push', '--all', '--write']);
        expect(_sprintOf('ABC-11'), '42');
        jira.requests.clear();
        jira.sprintPuts.clear();
      }

      test('is created in no sprint, without a look at the board', () async {
        _setSprintRow(_list, 'Backlog');
        final (_, dry) = await _run(['push', '--all']);
        expect(dry, contains('ticket  003        $_list\n'));

        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(out, contains('✓ created ABC-11 ticket $_listNew\n'));
        expect(jira.fields('ABC-11')['customfield_200'], isNull);
        // The other new ticket still goes into the sprint of jira.jsonc
        expect(jira.sprintPuts, ['ABC-13 42']);
        expect(jira.sprintClears, isEmpty);
        expect(_boardReads(), 0);
        expect(
          jira.created.map((f) => f.keys),
          everyElement(isNot(contains('customfield_200'))),
        );
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      });

      test('is taken out of the sprint of jira.jsonc', () async {
        await pushAll();
        _setSprintRow(_listNew, 'Backlog');
        final (_, dry) = await _run(['push', _listNew]);
        expect(dry, contains('$_listNew (sprint MM → Backlog)'));
        expect(jira.sprintClears, isEmpty);

        expect(
          await push(),
          '✓ updated ABC-11 ticket $_listNew (moved to the backlog)',
        );
        expect(jira.fields('ABC-11')['customfield_200'], isNull);
        expect(jira.sprintClears, ['ABC-11']);
        expect(jira.sprintPuts, isEmpty);
        expect(_boardReads(), 0);
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));

        // In no sprint now: a further push sends no sprint and notes none
        _touchTicket(_listNew);
        final (_, dry2) = await _run(['push', _listNew]);
        expect(dry2, isNot(contains('(sprint')));
        expect(await push(), '✓ updated ABC-11 ticket $_listNew');
        expect(jira.sprintClears, ['ABC-11']);
        expect(jira.sprintPuts, isEmpty);
      });

      test('is taken out of an active sprint, as an object too', () async {
        await pushAll();
        jira.fields('ABC-11')['customfield_200'] = [
          {'id': 30, 'name': 'Sprint ABC-2026-45/46', 'state': 'closed'},
          {'id': 50, 'name': 'Sprint ABC-2026-49/50', 'state': 'active'},
        ];
        _setSprintRow(_listNew, 'Backlog');
        final (_, dry) = await _run(['push', '--resolved', _listNew]);
        expect(dry, contains('$_listNew (sprint ABC-2026-49/50 → Backlog)'));
        expect(await push(resolved: true), contains('(moved to the backlog)'));
        expect(jira.sprintClears, ['ABC-11']);
      });

      test('stays out of the sprint of jira.jsonc when its sprint is '
          'closed', () async {
        await pushAll();
        jira.setSprint('ABC-11', 30, 'Sprint ABC-2026-45/46', state: 'CLOSED');
        _setSprintRow(_listNew, 'Backlog');
        final (_, dry) = await _run(['push', '--resolved', _listNew]);
        expect(dry, isNot(contains('(sprint')));
        expect(await push(resolved: true), '✓ updated ABC-11 ticket $_listNew');
        expect(_sprintOf('ABC-11'), '30');
        expect(jira.sprintClears, isEmpty);
        expect(jira.sprintPuts, isEmpty);
      });

      test('in any case, also with more after a comma', () async {
        await pushAll();
        _setSprintRow(_listNew, 'backlog');
        final (_, dry) = await _run(['push', _listNew]);
        expect(dry, contains('$_listNew (sprint MM → backlog)'));
        expect(await push(), contains('(moved to the backlog)'));
        expect(jira.sprintClears, ['ABC-11']);

        jira.setSprint('ABC-11', 51, 'Sprint ABC-2026-51/52');
        _setSprintRow(_listNew, '[BACKLOG](https://x.example), Primärstory');
        expect(await push(resolved: true), contains('(moved to the backlog)'));
        expect(jira.sprintClears, ['ABC-11', 'ABC-11']);
        expect(jira.fields('ABC-11')['customfield_200'], isNull);
        expect(jira.sprintPuts, isEmpty);
        expect(_boardReads(), 0);
      });

      test('by the words of jira.jsonc', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst(
            '"board": 313,',
            '"board": 313, "backlog": ["Später", "Icebox"],',
          ),
        );
        await pushAll();

        // The default word is a sprint name like any other now
        _setSprintRow(_listNew, 'Backlog');
        expect(
          await push(),
          contains('(sprint "Backlog" does not exist in Jira; no sprint'),
        );
        expect(_sprintOf('ABC-11'), '42');
        expect(jira.sprintClears, isEmpty);

        _setSprintRow(_listNew, 'icebox');
        expect(await push(), contains('(moved to the backlog)'));
        expect(jira.sprintClears, ['ABC-11']);

        // pull --write takes the first word
        _setSprintRow(_listNew, 'MM');
        expect(await push(), contains('(sprint MM set)'));
        jira.fields('ABC-11')['customfield_200'] = null;
        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('✓ took over sprint into 1 file(s)'));
        expect(_read('$_deT/$_listNew'), matches(_field('Sprint', 'Später')));
      });

      test('is not found without any word in jira.jsonc', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst(
            '"board": 313,',
            '"board": 313, "backlog": [],',
          ),
        );
        await pushAll();
        _setSprintRow(_listNew, 'MM');
        await push();
        jira.fields('ABC-11')['customfield_200'] = null;
        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: MM → —'));
        expect(pull, isNot(contains('took over')));
        expect(_read('$_deT/$_listNew'), matches(_field('Sprint', 'MM')));
      });

      test('when Jira took its issue out of the sprint: pull --write '
          'writes Backlog', () async {
        await pushAll();
        _setSprintRow(_listNew, 'MM, Primärstory');
        expect(await push(), isNot(contains('sprint')));
        jira.fields('ABC-11')['customfield_200'] = null;

        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in Jira\s+ticket\s+ABC-11')));
        final (_, shown) = await _run(['pull']);
        expect(shown, contains('sprint: MM → —'));
        expect(_read('$_deT/$_listNew'), isNot(contains('Backlog')));

        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: MM → —'));
        expect(pull, contains('✓ took over sprint into 1 file(s)'));
        expect(
          _read('$_deT/$_listNew'),
          matches(_field('Sprint', 'Backlog, Primärstory')),
        );

        // Pushed back, it stays in no sprint
        expect(await push(resolved: true), '✓ updated ABC-11 ticket $_listNew');
        expect(jira.fields('ABC-11')['customfield_200'], isNull);
        expect(jira.sprintPuts, isEmpty);
        expect(jira.sprintClears, isEmpty);
        final (_, status2) = await _run(['status']);
        expect(status2, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      });

      test('a ticket without a sprint keeps its row when Jira took its '
          'issue out', () async {
        await pushAll();
        jira.fields('ABC-11')['customfield_200'] = null;
        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: MM → —'));
        expect(pull, isNot(contains('took over')));
        expect(_read('$_deT/$_listNew'), isNot(contains('Backlog')));
      });

      test('a sprint Jira gives it later comes into the row', () async {
        await pushAll();
        _setSprintRow(_listNew, 'Backlog');
        expect(await push(), contains('(moved to the backlog)'));
        jira.setSprint('ABC-11', 51, 'Sprint ABC-2026-51/52');

        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: — → ABC-2026-51/52'));
        expect(
          _read('$_deT/$_listNew'),
          matches(_field('Sprint', 'ABC-2026-51/52')),
        );
        expect(await push(resolved: true), isNot(contains('sprint')));
        expect(_sprintOf('ABC-11'), '51');
        expect(jira.sprintClears, ['ABC-11']);
      });

      test('an epic that names it gets no sprint and loses none', () async {
        await pushAll();
        jira.setSprint('ABC-10', 50, 'Sprint ABC-2026-49/50', state: 'ACTIVE');
        final file = File('${repo.path}/$_de/$_annaNew');
        file.writeAsStringSync(
          setStatusField(file.readAsStringSync(), 'Sprint', 'Backlog')!,
        );
        final (_, dry) = await _run(['push', '--resolved', _annaNew]);
        expect(dry, isNot(contains('(sprint')));
        final (code, out) = await _run([
          'push',
          '--resolved',
          _annaNew,
          '--write',
        ]);
        expect(code, 0, reason: out);
        expect(out, '✓ updated ABC-10 epic $_annaNew');
        expect(_sprintOf('ABC-10'), '50');
        expect(jira.sprintClears, isEmpty);

        // Out of its sprint in Jira: the row of an epic is left alone
        jira.fields('ABC-10')['customfield_200'] = null;
        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, contains('sprint: ABC-2026-49/50 → —'));
        expect(pull, isNot(contains('took over')));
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

    group('a finished ticket without Jira key', () {
      const tidyNew = 'abc-10-tidy-up-the-old-list.md';

      test('is created, closed in Jira and put into no sprint', () async {
        final (_, dry) = await _run(['push', _tidy]);
        expect(dry, matches(RegExp(r'→ create new in repo\s+ticket\s+005')));
        expect(jira.issues.keys, isNot(contains('ABC-10')));

        final (code, out) = await _run(['push', _tidy, '--write']);
        expect(code, 0, reason: out);
        expect(out, '✓ created ABC-10 ticket $tidyNew');

        // Jira: the fields and the link are set, the status is the final one
        final f = jira.fields('ABC-10');
        expect(f['issuetype'], {'name': 'Story'});
        expect(f['summary'], 'Räume die alte Liste auf');
        expect(f['description'], startsWith('h2. Aufgabe\n\nLösche die alte'));
        expect(f['assignee'], {'name': 'anna'});
        expect(f['labels'], ['sample_pm']);
        expect(f['status'], {'name': 'Done'});
        expect(jira.remoteLinks['ABC-10']!.values.single['object'], {
          'url': _url('$_deT/$tidyNew'),
          'title': 'sample_pm: $tidyNew',
        });
        expect(jira.properties['ABC-10']!['path'], '$_deT/$tidyNew');
        // It went along the path of jira.jsonc: Jira has no direct way
        expect(
          jira.requests.where((r) => r == 'POST /issue/ABC-10/transitions'),
          hasLength(2),
        );
        // Not the fallback sprint of jira.jsonc, nor any other
        expect(jira.sprintPuts, isEmpty);
        expect(f['customfield_200'], isNull);
        expect(jira.created.single.keys, isNot(contains('customfield_200')));

        // Repo: the file has its key
        expect(_exists('$_deT/$_tidy'), isFalse);
        final text = _read('$_deT/$tidyNew');
        expect(text, startsWith('# ABC-10: Räume die alte Liste auf'));
        expect(
          text,
          matches(_field('Jira', '[ABC-10](${jira.url}/browse/ABC-10)')),
        );
        expect(
          _read('$_deT/000-index.md'),
          contains('| ABC-10 | [Räume die alte Liste auf]($tidyNew)'),
        );

        // It has left the sync
        final (_, status) = await _run(['status']);
        expect(
          status,
          matches(RegExp(r'closed\s+ticket\s+ABC-10\s+' + tidyNew)),
        );
        final (code2, out2) = await _run(['push', tidyNew, '--write']);
        expect(code2, 0, reason: out2);
        expect(out2, contains('done on both sides, nothing to send'));
        final (_, pull) = await _run(['pull']);
        expect(pull, isNot(contains('ABC-10')));
      });

      test('goes into the active sprint its file names', () async {
        _setSprintRow(_tidy, 'ABC-2026-49/50');
        final (code, out) = await _run(['push', _tidy, '--write']);
        expect(code, 0, reason: out);
        expect(
          out,
          '✓ created ABC-10 ticket $tidyNew (sprint ABC-2026-49/50 set)',
        );
        expect(jira.sprintPuts, ['ABC-10 50']);
        expect(_sprintOf('ABC-10'), '50');
        expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-10')));
      });

      test('gets no sprint when the one its file names is closed', () async {
        _setSprintRow(_tidy, 'ABC-2026-45/46');
        final (code, out) = await _run(['push', _tidy, '--write']);
        expect(code, 0, reason: out);
        expect(
          out,
          '✓ created ABC-10 ticket $tidyNew '
          '(sprint "ABC-2026-45/46" is not open in Jira)',
        );
        expect(jira.sprintPuts, isEmpty);
        expect(jira.fields('ABC-10')['customfield_200'], isNull);
        expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
      });

      test('is closed even when the workflow makes the closed issue '
          'read-only', () async {
        jira.readOnlyStatuses.add('Done');
        final (code, out) = await _run(['push', _tidy, '--write']);
        expect(code, 0, reason: out);
        expect(
          out,
          '✓ created ABC-10 ticket $tidyNew '
          '(closed in Jira; it takes no further changes)',
        );
        expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
        expect(jira.remoteLinks['ABC-10'], isNotNull);
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-10')));
      });
    });

    test('a finished epic without Jira key is created and closed', () async {
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_anna');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Status:(\s*)\| Entwurf'),
            'Status: | done',
          ),
        );
      }
      final (_, before) = await _run(['status']);
      expect(before, contains('new in repo      epic    001        $_anna'));
      final (code, out) = await _run(['push', _anna, '--write']);
      expect(code, 0, reason: out);
      expect(out, '✓ created ABC-10 epic $_annaNew');
      expect(jira.fields('ABC-10')['issuetype'], {'name': 'Epic'});
      expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'closed\s+epic\s+ABC-10')));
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

    test('a field Jira refuses is left out and named', () async {
      await _run(['push', '--all', '--write']);
      // An issue in progress does not take an assignee in this workflow
      jira.lockedFields['In Progress'] = {'assignee'};
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Status:(\s*)\| Entwurf'),
            'Status: | in Arbeit',
          ),
        );
      }
      // The first push moves it: only the assignee after the move fails
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['status'], {'name': 'In Progress'});
      expect(out, contains('Jira does not take assignee for this issue'));

      // The next push finds it locked: the rest of the fields still goes
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst('# ABC-10: MM | ', '# ABC-10: '),
        );
      }
      final (code2, out2) = await _run(['push', '--all', '--write']);
      expect(code2, 0, reason: out2);
      expect(out2, contains('Jira does not take assignee for this issue'));
      expect(jira.fields('ABC-10')['summary'], isNot(startsWith('MM | ')));
      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
    });

    test('an item done on both sides leaves the sync', () async {
      await _run(['push', '--all', '--write']);
      // A closed issue is read-only in this workflow
      jira.readOnlyStatuses.add('Done');
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            RegExp(r'Status:(\s*)\| Entwurf'),
            'Status: | done',
          ),
        );
      }
      // The push that closes the issue does not fail on it
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
      expect(out, contains('closed in Jira; it takes no further changes'));

      final (_, status) = await _run(['status']);
      expect(status, matches(RegExp(r'closed\s+epic\s+ABC-10')));
      final (_, pull) = await _run(['pull']);
      expect(pull, isNot(contains('ABC-10')));

      // Named or not, it is not sent again
      final (code2, out2) = await _run(['push', '$_de/$_annaNew', '--write']);
      expect(code2, 0, reason: out2);
      expect(out2, contains('done on both sides, nothing to send'));
      final (code3, out3) = await _run(['push', '--all', '--write']);
      expect(code3, 0, reason: out3);
      expect(out3, isNot(contains('ABC-10')));
    });

    test('a read-only issue that is not done stops the push', () async {
      await _run(['push', '--all', '--write']);
      jira.readOnlyStatuses.add('In Progress');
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
      expect(code, 1);
      expect(out, contains('with 403'));
    });

    test('an answer that refuses no field of the push stops it', () async {
      await _run(['push', '--all', '--write']);
      jira.lockedFields['Eingegangen'] = {'*'};
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync('${file.readAsStringSync()}\nMehr.\n');
      }
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 1);
      expect(out, contains('✗ Jira answered PUT /issue/ABC-10 with 400'));
    });

    test('several refused fields are named together', () async {
      await _run(['push', '--all', '--write']);
      jira.lockedFields['Eingegangen'] = {'summary', 'unknown'};
      for (final dir in [_de, _en]) {
        final file = File('${repo.path}/$dir/$_annaNew');
        file.writeAsStringSync('${file.readAsStringSync()}\nMehr.\n');
      }
      final (code, out) = await _run(['push', '--all', '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('Jira does not take summary for this issue'));
    });

    test('a lead without a Jira name keeps the assignee Jira has', () async {
      await _run(['push', '--all', '--write']);
      jira.assignOnTransition = {'name': 'mover'};
      void edit(String from, String to) {
        for (final dir in [_de, _en]) {
          final file = File('${repo.path}/$dir/$_annaNew');
          file.writeAsStringSync(
            file.readAsStringSync().replaceFirst(RegExp(from), to),
          );
        }
      }

      // Zoe is not in team/people.md, so the push leaves the assignee
      edit(r'Lead:(\s*)\| Anna', 'Lead: | Zoe');
      edit(r'Status:(\s*)\| Entwurf', 'Status: | in Arbeit');
      jira.fields('ABC-10')['assignee'] = {'name': 'carla'};
      final (code, out) = await _run([
        'push',
        '--resolved',
        '$_de/$_annaNew',
        '--write',
      ]);
      expect(code, 0, reason: out);
      expect(jira.fields('ABC-10')['status'], {'name': 'In Progress'});
      expect(jira.fields('ABC-10')['assignee'], {'name': 'carla'});

      // An unassigned issue stays unassigned
      edit(r'Status: \| in Arbeit', 'Status: | done');
      jira.fields('ABC-10')['assignee'] = null;
      final (code2, out2) = await _run([
        'push',
        '--resolved',
        '$_de/$_annaNew',
        '--write',
      ]);
      expect(code2, 0, reason: out2);
      expect(jira.fields('ABC-10')['status'], {'name': 'Done'});
      expect(jira.fields('ABC-10')['assignee'], isNull);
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

    group('labels', () {
      /// The labels of the issue [key].
      List<dynamic> labelsOf(String key) =>
          jira.fields(key)['labels'] as List<dynamic>;

      /// Makes the labels of the issue [key] in Jira [labels].
      void setLabels(String key, List<String> labels) =>
          jira.fields(key)['labels'] = labels;

      Future<String> push(String name, {bool resolved = false}) async {
        final (code, out) = await _run([
          'push',
          if (resolved) '--resolved',
          name,
          '--write',
        ]);
        expect(code, 0, reason: out);
        return out;
      }

      test('of a new ticket go to Jira with the label of the repo', () async {
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(jira.created[1]['labels'], [
          'sample_pm',
          'devops',
          'next-sprint',
        ]);
        expect(labelsOf('ABC-11'), ['devops', 'next-sprint', 'sample_pm']);
        // An item without the row has the label of the repo only
        expect(labelsOf('ABC-10'), ['sample_pm']);
        expect(labelsOf('ABC-12'), ['sample_pm']);
        expect(labelsOf('ABC-13'), ['sample_pm']);
        expect(jira.properties['ABC-11']!['jira']['labels'], [
          'devops',
          'next-sprint',
        ]);
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
      });

      test('removed in the repo are removed in Jira', () async {
        await _run(['push', '--all', '--write']);
        _setRow(_listNew, 'Labels', 'devops');
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in repo\s+ticket\s+ABC-11')));
        await push(_listNew);
        expect(labelsOf('ABC-11'), ['devops', 'sample_pm']);

        // A placeholder names no label; the label of the repo stays
        _setRow(_listNew, 'Labels', 'offen');
        await push(_listNew);
        expect(labelsOf('ABC-11'), ['sample_pm']);

        _setRow(_listNew, 'Labels', '');
        await push(_listNew);
        expect(labelsOf('ABC-11'), ['sample_pm']);
      });

      test('are named without links and backticks, each once', () async {
        _setRow(
          _list,
          'Labels',
          '[devops](../labels.md#devops), `ux`, sample_pm, ux, ',
        );
        await push(_list);
        expect(labelsOf('ABC-10'), ['devops', 'sample_pm', 'ux']);
      });

      test('with whitespace are refused, the others go on', () async {
        _setRow(_list, 'Labels', 'devops, Nice  to have');
        final (dryCode, dry) = await _run(['push', '--all']);
        expect(dryCode, 1);
        expect(dry, contains('the label "Nice  to have" holds whitespace'));

        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 1);
        expect(
          out,
          contains(
            '$_list — the label "Nice  to have" holds whitespace, which '
            'Jira labels cannot; write it as nice-to-have',
          ),
        );
        expect(out, matches(RegExp(r'✗ new in repo\s+ticket\s+003')));
        expect(out, contains('✓ created ABC-10 epic $_annaNew'));
        expect(out, contains('✓ created ABC-11 ticket abc-11-tidy-up-'));
        expect(out, contains('✓ created ABC-12 ticket 2026-12-05-abc-12-'));
        expect(_exists('$_deT/$_list'), isTrue);
        expect(jira.issues.keys, isNot(contains('ABC-13')));
      });

      test('added in Jira are pulled into the row and the catalogue of '
          'every language', () async {
        await _run(['push', '--all', '--write']);
        setLabels('ABC-11', ['devops', 'sample_pm', 'urgent', 'next-sprint']);

        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in Jira\s+ticket\s+ABC-11')));
        final (code, out) = await _run(['pull']);
        expect(code, 0, reason: out);
        expect(
          out,
          contains(
            '  labels: devops, next-sprint → devops, next-sprint, urgent',
          ),
        );
        expect(out, isNot(contains('sample_pm')));
        expect(
          _read('$_deT/$_listNew'),
          matches(_field('Labels', 'devops, next-sprint')),
        );
        expect(_read('pm/de/2026-Q4/labels.md'), isNot(contains('urgent')));

        final (code2, out2) = await _run(['pull', '--write']);
        expect(code2, 0, reason: out2);
        expect(out2, contains('  ✓ took over labels into 2 file(s)'));
        expect(out2, contains('  ✓ added label urgent to labels.md'));
        expect(out2, isNot(contains('added label devops')));
        for (final dir in [_deT, _enT]) {
          expect(
            _read('$dir/$_listNew'),
            matches(_field('Labels', 'devops, next-sprint, urgent')),
          );
        }
        expect(
          _read('pm/de/2026-Q4/labels.md'),
          endsWith('Soll in den nächsten Sprint.\n\n## urgent\n'),
        );
        expect(
          _read('pm/en/2026-Q4/labels.md'),
          endsWith('Is to go into the next sprint.\n\n## urgent\n'),
        );

        // As with sprint and lead: the file changed, so it is resolved
        final (code3, out3) = await _run(['push', _listNew, '--write']);
        expect(code3, 1);
        expect(out3, contains('work in the changes from Jira first'));
        await push(_listNew, resolved: true);
        expect(labelsOf('ABC-11'), [
          'devops',
          'next-sprint',
          'sample_pm',
          'urgent',
        ]);
        final (_, status2) = await _run(['status']);
        expect(status2, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
        // A second pull adds nothing
        final (_, out4) = await _run(['pull', '--write']);
        expect(out4, isNot(contains('ABC-11')));
        expect(out4, isNot(contains('added label')));
      });

      test('are pulled into a new row below the status and a new '
          'catalogue, with sprint and lead', () async {
        await _run(['push', '--all', '--write']);
        File('${repo.path}/pm/en/2026-Q4/labels.md').deleteSync();
        setLabels('ABC-10', ['ux', 'sample_pm', 'devops']);
        jira.setSprint('ABC-10', 55, 'Sprint ABC-2026-51/52');
        jira.fields('ABC-10')['assignee'] = {'name': 'ben'};

        final (_, shown) = await _run(['pull']);
        expect(shown, contains('  labels: — → devops, ux'));
        final (code, out) = await _run(['pull', '--write']);
        expect(code, 0, reason: out);
        expect(
          out,
          contains('✓ took over sprint, lead and labels into 2 file(s)'),
        );
        expect(out, contains('✓ added label ux to labels.md'));
        // English has no catalogue yet, so devops is new there
        expect(out, contains('✓ added label devops to labels.md'));
        expect(
          _read('$_de/$_annaNew'),
          contains(
            '| Status: | Entwurf                    |\n'
            '| Labels: | devops, ux |\n'
            '| Sprint: |',
          ),
        );
        expect(
          _read('$_en/$_annaNew'),
          matches(_field('Labels', 'devops, ux')),
        );
        expect(
          _read('pm/en/2026-Q4/labels.md'),
          '# Labels\n\n## devops\n\n## ux\n',
        );
        final de = _read('pm/de/2026-Q4/labels.md');
        expect(de, endsWith('Sprint.\n\n## ux\n'));
        expect(RegExp('## devops').allMatches(de), hasLength(1));
      });

      test('removed in Jira empty the row; no row is added for none', () async {
        final en = File('${repo.path}/$_enT/$_list');
        en.writeAsStringSync(
          en.readAsStringSync().replaceFirst(RegExp(r'\| Labels:.*\n'), ''),
        );
        await _run(['push', '--all', '--write']);
        setLabels('ABC-11', ['sample_pm']);

        final (code, out) = await _run(['pull', '--write']);
        expect(code, 0, reason: out);
        expect(out, contains('  labels: devops, next-sprint → —'));
        expect(out, contains('✓ took over labels into 1 file(s)'));
        expect(out, isNot(contains('added label')));
        expect(_read('$_deT/$_listNew'), matches(_field('Labels', '')));
        expect(_read('$_enT/$_listNew'), isNot(contains('Labels')));
        await push(_listNew, resolved: true);
        expect(labelsOf('ABC-11'), ['sample_pm']);
      });

      test('are not pulled into a copy without a status table', () async {
        await _run(['push', '--all', '--write']);
        final en = File('${repo.path}/$_en/$_annaNew');
        en.writeAsStringSync(
          en.readAsStringSync().replaceAll(RegExp(r'\|.*\|\n'), ''),
        );
        setLabels('ABC-10', ['sample_pm', 'ux']);
        final (code, out) = await _run(['pull', '--write']);
        expect(code, 0, reason: out);
        expect(
          out,
          contains(
            '  ✗ $_en/$_annaNew has no status table for the row "Labels:"',
          ),
        );
        expect(out, contains('✓ took over labels into 1 file(s)'));
      });

      test('of an issue made in Jira are shown', () async {
        setLabels('ABC-9', ['sample_pm', 'plan']);
        final (_, pull) = await _run(['pull']);
        expect(pull, contains('sprint: —, labels: plan'));
        expect(pull, contains('sprint: —, labels: —'), reason: 'ABC-7');
      });

      test('of an issue synced before show it changed in Jira once', () async {
        await _run(['push', '--all', '--write']);
        // As gg_jira 0.2 wrote the snapshot: without the labels
        final property = jira.properties['ABC-10']!;
        final old = {...property['jira'] as Map<String, dynamic>}
          ..remove('labels');
        property['jira'] = old;
        property['jiraHash'] = hash({
          ...old,
          'sprint': (old['sprint'] as Map?)?['id'],
        });

        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'changed in Jira\s+epic\s+ABC-10')));
        final (_, pull) = await _run(['pull', '--write']);
        expect(pull, isNot(contains('\n  labels:')));
        await push(_annaNew, resolved: true);
        final (_, status2) = await _run(['status']);
        expect(status2, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
      });
    });

    group('the text in Jira', () {
      /// Appends [md] to the German copy of the ticket [name].
      void append(String name, String md) {
        final file = File('${repo.path}/$_deT/$name');
        file.writeAsStringSync('${file.readAsStringSync()}$md');
      }

      test('names issues by their plain key and keeps other links', () async {
        append(
          _list,
          '  - [ABC-7](../epics/$_ben): Ben, siehe [Rollen](../team/roles.md)\n'
          '  - [XYZ-7](https://other.example.com/XYZ-7) und '
          '[ABC-7 Import](../epics/$_ben)\n',
        );
        final before = _read('$_deT/$_list');
        final (code, out) = await _run(['push', _list, '--write']);
        expect(code, 0, reason: out);
        final description = jira.fields('ABC-10')['description'] as String;
        expect(
          description,
          contains(
            '** ABC-7: Ben, siehe '
            '[Rollen|${_url('pm/de/2026-Q4/team/roles.md')}]\n'
            '** [XYZ-7|https://other.example.com/XYZ-7] und '
            '[ABC-7 Import|$_azure?path=/$_de/$_ben',
          ),
        );
        // The file keeps its links
        expect(
          _read('$_deT/abc-10-build-the-list.md'),
          contains(before.substring(before.indexOf('  - [ABC-7]'))),
        );
      });

      test('leaves out sections and list groups that hold only '
          'placeholders', () async {
        final file = File('${repo.path}/$_deT/$_list');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            '- Epics\n',
            '- Anforderungen\n'
                '  - Bisher keine zugeordnet.\n'
                '- Ziele\n'
                '  - [Schnell](../goals/fast.md)\n'
                '  - bisher keine\n'
                '- Epics\n',
          ),
        );
        append(
          _list,
          '\n## Noch nicht\n\n- Epics\n  - Kein Epic\n- Sonstiges\n'
          '  - Keine\n'
          '\n## Arbeitsschritte\n\n- [ ] offen\n'
          '\n## Betroffene Repos\n\nBisher nichts benannt.\n'
          '\n## Fragen\n\nKeine, die Liste ist klar.\n'
          '\n## Akzeptanzkriterien\n\n- n. n.\n',
        );
        final before = _read('$_deT/$_list');

        final (code, out) = await _run(['push', _list, '--write']);
        expect(code, 0, reason: out);
        final f = jira.fields('ABC-10');
        expect(
          f['description'],
          startsWith(
            'h2. Aufgabe\n\nBaue die Ergebnisliste.\n\n'
            'h2. Zahlt ein auf\n\n'
            '* Ziele\n'
            '** [Schnell|${_url('pm/de/2026-Q4/goals/fast.md')}]\n'
            '** bisher keine\n'
            '* Epics\n'
            '** [001|${_url('$_de/$_anna')}]: '
            'Anna kann Ergebnisse sehen\n\n'
            'h2. Fragen\n\nKeine, die Liste ist klar.\n\n'
            '----\n',
          ),
        );
        expect(f['customfield_100'], '');
        // Only the key was written into the file
        expect(
          _read('$_deT/abc-10-build-the-list.md')
              .split('\n')
              .where((l) => !l.startsWith('| Jira:'))
              .skip(1),
          before.split('\n').skip(1),
        );
      });

      test('leaves out the acceptance criteria of the description when '
          'they hold only placeholders', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst(
            '"acceptanceCriteria": "customfield_100",',
            '',
          ),
        );
        append(_list, '\n## Akzeptanzkriterien\n\n- [ ] Offen.\n');
        final (code, out) = await _run(['push', _list, '--write']);
        expect(code, 0, reason: out);
        expect(
          jira.fields('ABC-10')['description'],
          startsWith('h2. Aufgabe\n\n'),
        );
      });

      test('takes the placeholders of jira.jsonc', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst(
            '"project": "ABC",',
            '"project": "ABC", "placeholders": ["Noch nichts", "tbd"],',
          ),
        );
        append(
          _list,
          '\n## Noch nicht\n\nKeine.\n'
          '\n## Fragen\n\n- Gruppe\n  - TBD\n- noch nichts.\n',
        );
        final (code, out) = await _run(['push', _list, '--write']);
        expect(code, 0, reason: out);
        final description = jira.fields('ABC-10')['description'] as String;
        expect(description, contains('h2. Noch nicht\n\nKeine.\n'));
        expect(description, isNot(contains('Fragen')));
      });
    });

    group('only what is committed on the main branch or on a pushed '
        'branch goes to Jira:', () {
      late Directory remote;

      void git(List<String> args) {
        final result = Process.runSync('git', [
          '-c',
          'user.name=Anna',
          '-c',
          'user.email=anna@example.com',
          '-c',
          'commit.gpgsign=false',
          '-c',
          'core.hooksPath=/dev/null',
          ...args,
        ], workingDirectory: repo.path);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }

      /// Checks out the new branch `more-tickets` and pushes it to a bare
      /// repo, which makes that its upstream.
      void pushedBranch() {
        git(['checkout', '--quiet', '-b', 'more-tickets']);
        git(['remote', 'add', 'origin', remote.path]);
        git(['push', '--quiet', '-u', 'origin', 'more-tickets']);
      }

      setUp(() {
        remote = Directory.systemTemp.createTempSync('gg_jira_remote_');
        Process.runSync('git', ['init', '--quiet', '--bare', remote.path]);
        git(['init', '--quiet', '--initial-branch=main']);
        git(['add', '.']);
        git(['commit', '--quiet', '-m', 'Plan the quarter']);
      });

      tearDown(() => remote.deleteSync(recursive: true));

      test('on a branch that is not pushed push refuses, even the dry '
          'run', () async {
        git(['checkout', '--quiet', '-b', 'more-tickets']);
        for (final args in [
          ['push', '--all'],
          ['push', _list, '--write'],
        ]) {
          final (code, out) = await _run(args);
          expect(code, 1);
          expect(
            out,
            '✗ Push the branch more-tickets first: only what is pushed goes '
            'to Jira.',
          );
        }
        expect(jira.requests, isEmpty);

        // status and pull are not restricted
        final (code, status) = await _run(['status']);
        expect(code, 0, reason: status);
        expect(status, contains('new in repo      ticket  003'));
        final (code2, pull) = await _run(['pull', '--write']);
        expect(code2, 0, reason: pull);
        expect(pull, contains('new in Jira'));
      });

      test('on a branch with commits its upstream does not have push '
          'refuses', () async {
        pushedBranch();
        _touchTicket(_list);
        git(['commit', '--quiet', '-am', 'Say more']);
        final (code, out) = await _run(['push', _list, '--write']);
        expect(code, 1);
        expect(
          out,
          '✗ Push the branch more-tickets first: only what is pushed goes '
          'to Jira.',
        );
        expect(jira.requests, isEmpty);

        git(['push', '--quiet']);
        final (code2, out2) = await _run(['push', _list, '--write']);
        expect(code2, 0, reason: out2);
        expect(out2, contains('✓ created ABC-10 ticket'));
      });

      test('what is committed on a pushed branch is sent, and the issue '
          'remembers the branch', () async {
        pushedBranch();
        final (dryCode, dry) = await _run(['push', _list]);
        expect(dryCode, 0, reason: dry);
        expect(dry, contains('→ create new in repo      ticket'));

        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(out, contains('✓ created ABC-10 epic $_annaNew'));
        expect(out, contains('✓ created ABC-11 ticket $_listNew'));
        expect(jira.properties['ABC-11']!['branch'], 'more-tickets');
        expect(jira.properties['ABC-11']!['path'], '$_deT/$_listNew');
        // The links lead to the main branch, where the file is once the
        // branch is merged
        expect(
          jira.remoteLinks['ABC-11']!.values.single['object']['url'],
          _url('$_deT/$_listNew'),
        );
        expect(
          jira.fields('ABC-11')['description'],
          contains(_url('$_deT/$_listNew')),
        );

        // The keys are in the files now; they are committed and pushed
        // before anything of them goes again
        _touchTicket(_listNew);
        final (code2, out2) = await _run(['push', _listNew, '--write']);
        expect(code2, 1);
        expect(
          out2,
          contains(
            '$_listNew — commit and push it first; only what is pushed '
            'goes to Jira',
          ),
        );
        git(['add', '.']);
        git(['commit', '--quiet', '-m', 'Take the Jira keys']);
        final (code3, out3) = await _run(['push', _listNew, '--write']);
        expect(code3, 1);
        expect(out3, startsWith('✗ Push the branch more-tickets first'));
        git(['push', '--quiet']);
        final (code4, out4) = await _run(['push', _listNew, '--write']);
        expect(code4, 0, reason: out4);
        expect(out4, '✓ updated ABC-11 ticket $_listNew');
      });

      test('a file with uncommitted changes on a pushed branch is held '
          'back', () async {
        pushedBranch();
        _touchTicket(_list);
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 1);
        expect(
          out,
          contains(
            '$_list — commit and push it first; only what is pushed goes '
            'to Jira',
          ),
        );
        expect(out, contains('✓ created ABC-10 epic $_annaNew'));
        expect(_exists('$_deT/$_list'), isTrue);
      });

      test('with no branch checked out push refuses', () async {
        git(['checkout', '--quiet', '--detach']);
        final (code, out) = await _run(['push', _list]);
        expect(code, 1);
        expect(
          out,
          '✗ The repo is on no branch (detached HEAD). Check out main or a '
          'pushed branch first: only what is on one of them goes to Jira.',
        );
        expect(jira.requests, isEmpty);
      });

      test('the main branch is the one of jira.jsonc', () async {
        final config = File('${repo.path}/jira.jsonc');
        config.writeAsStringSync(
          config.readAsStringSync().replaceFirst(
            '"project": "ABC",',
            '"project": "ABC", "repoBranch": "trunk",',
          ),
        );
        git(['commit', '--quiet', '-am', 'Name the main branch']);
        // main is a branch like any other now, and not pushed
        final (code, out) = await _run(['push', _list]);
        expect(code, 1);
        expect(out, startsWith('✗ Push the branch main first:'));
        // trunk needs no upstream
        git(['checkout', '--quiet', '-b', 'trunk']);
        final (code2, out2) = await _run(['push', _list, '--write']);
        expect(code2, 0, reason: out2);
        expect(out2, contains('✓ created ABC-10 ticket'));
        expect(jira.properties['ABC-10']!['branch'], 'trunk');
      });

      test('a file with uncommitted changes is held back', () async {
        _touchTicket(_list);
        // Also a change of the copy that does not go to Jira, and a new file
        final en = File('${repo.path}/$_en/$_anna');
        en.writeAsStringSync('${en.readAsStringSync()}\nMore.\n');
        File('${repo.path}/$_de/002-new.md')
            .writeAsStringSync('# 002: Neu\n\n## Epic\n\n> Neu.\n');

        final (dryCode, dry) = await _run(['push', '--all']);
        expect(dryCode, 1);
        expect(dry, contains('→ create new in repo      ticket  004'));
        for (final name in [_list, _anna, '002-new.md']) {
          expect(
            dry,
            contains(
              '$name — commit it first; only what is committed goes to '
              'Jira',
            ),
          );
        }

        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 1);
        expect(
          out,
          matches(RegExp(r'✗ new in repo\s+ticket\s+003\s+' + _list)),
        );
        expect(out, contains('✓ created ABC-10 ticket abc-10-tidy-up-'));
        expect(out, contains('✓ created ABC-11 ticket 2026-12-05-abc-11-'));
        expect(jira.issues.keys, isNot(contains('ABC-12')));
        expect(_exists('$_deT/$_list'), isTrue);
      });

      test('what is committed on main is sent', () async {
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        // The create of the epic rewrote the link in the ticket 003; it
        // was committed when the push began, so it goes on
        expect(out.split('\n'), [
          '✓ created ABC-10 epic $_annaNew',
          '✓ created ABC-11 ticket $_listNew (sprint 42 set)',
          '✓ created ABC-12 ticket $_tidyNew',
          '✓ created ABC-13 ticket $_importNew (sprint 42 set)',
          '✓ updated ABC-10 epic $_annaNew (links changed by this push)',
        ]);
        expect(jira.properties['ABC-11']!['branch'], 'main');

        // The keys are in the files now; until they are committed nothing
        // of them goes again
        _touchTicket(_listNew);
        final (code2, out2) = await _run(['push', '--all', '--write']);
        expect(code2, 1);
        expect(out2, contains('$_listNew — commit it first'));
        git(['add', '.']);
        git(['commit', '--quiet', '-m', 'Take the Jira keys']);
        final (code3, out3) = await _run(['push', '--all', '--write']);
        expect(code3, 0, reason: out3);
        expect(out3, '✓ updated ABC-11 ticket $_listNew');
      });

      group('an issue another branch created', () {
        const path = '$_deT/abc-8-count-the-laps.md';

        setUp(() {
          jira.addIssue('ABC-8', summary: 'Runden zählen');
          jira.properties['ABC-8'] = {
            'repo': _azure,
            'path': path,
            'branch': 'count-laps',
          };
        });

        test('is on a branch: not new, and not to push', () async {
          final (code, status) = await _run(['status']);
          expect(code, 0, reason: status);
          expect(
            status,
            contains(
              'on a branch      ticket  ABC-8      ABC-8 (branch count-laps)',
            ),
          );
          // The property is read for the issues without file only
          expect(
            jira.requests.where((r) => r.endsWith('/properties/pmRepo')),
            unorderedEquals([
              'GET /issue/ABC-7/properties/pmRepo',
              'GET /issue/ABC-8/properties/pmRepo',
              'GET /issue/ABC-9/properties/pmRepo',
            ]),
          );

          final (_, pull) = await _run(['pull', '--write']);
          expect(pull, contains('new in Jira      epic    ABC-9'));
          expect(pull, isNot(contains('ABC-8')));
          expect(pull, isNot(contains('Runden zählen')));

          final (pushCode, push) = await _run(['push', '--all', '--write']);
          expect(pushCode, 0, reason: push);
          expect(push, isNot(contains('ABC-8')));
          final (namedCode, named) = await _run(['push', 'ABC-8', '--write']);
          expect(namedCode, 1);
          expect(named, startsWith('✗ ABC-8 is no epic of'));
        });

        test('is new in Jira on the branch that created it', () async {
          git(['checkout', '--quiet', '-b', 'count-laps']);
          final (_, status) = await _run(['status']);
          expect(status, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8')));
        });

        test('is new in Jira when its property names no branch', () async {
          jira.properties['ABC-8']!.remove('branch');
          final (_, status) = await _run(['status']);
          expect(status, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8')));
          final (_, pull) = await _run(['pull']);
          expect(pull, contains('summary: Runden zählen'));
        });

        test('is new in Jira when a language still has its file', () async {
          File('${repo.path}/$_enT/abc-8-count-the-laps.md')
              .writeAsStringSync('# ABC-8: Count the laps\n');
          final (_, status) = await _run(['status']);
          expect(status, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8')));

          // A path that is not one of a language folder counts as it is
          jira.properties['ABC-8']!['path'] = 'jira.jsonc';
          final (_, status2) = await _run(['status']);
          expect(status2, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8')));
          jira.properties['ABC-8']!['path'] = 'gone.md';
          final (_, status3) = await _run(['status']);
          expect(status3, contains('on a branch      ticket  ABC-8'));
        });

        test('is an entry like any other once its file is merged', () async {
          final text = _read('$_deT/$_list')
              .replaceFirst(RegExp(r'^# [^:]+: '), '# ABC-8: ');
          File('${repo.path}/$path').writeAsStringSync(
            putStatusField(
              text,
              'Jira',
              '[ABC-8](${jira.url}/browse/ABC-8)',
              section: 'Status',
              before: 'Status',
            )!,
          );
          final (_, status) = await _run(['status']);
          expect(
            status,
            matches(
              RegExp(
                r'(changed in repo|conflict|in sync|changed in Jira)\s+'
                r'ticket\s+ABC-8\s+abc-8-count-the-laps\.md',
              ),
            ),
          );
          expect(status, isNot(contains('on a branch')));
        });
      });
    });

    test('an issue of another branch is on a branch without git too, '
        'unless that branch is the main one', () async {
      jira.addIssue('ABC-8', summary: 'Runden zählen');
      jira.properties['ABC-8'] = {'path': '$_deT/gone.md', 'branch': 'laps'};
      final (_, status) = await _run(['status']);
      expect(status, contains('ABC-8 (branch laps)'));
      jira.properties['ABC-8']!['branch'] = 'main';
      final (_, status2) = await _run(['status']);
      expect(status2, matches(RegExp(r'new in Jira\s+ticket\s+ABC-8')));
    });

    test('a repo that is no git work tree is sent as it is', () async {
      expect(Directory('${repo.path}/.git').existsSync(), isFalse);
      _touchTicket(_list);
      final (code, out) = await _run(['push', _list, '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('✓ created ABC-10 ticket'));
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
      expect(out, '✗ nope.md is no epic of $_de and no ticket of $_deT.');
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

    group('statuses and issue types by their id', () {
      // Another user of the same Jira reads the names in his language
      const otherLanguage = {
        'Eingegangen': 'To Do',
        'In Progress': 'In Entwicklung',
        'Done': 'Fertig',
      };

      // ... and the names of the issue types too
      const otherTypes = {...otherLanguage, 'Epic': 'Vorhaben'};

      /// Replaces [from] by [to] in jira.jsonc.
      void config(String from, String to) {
        final file = File('${repo.path}/jira.jsonc');
        final text = file.readAsStringSync();
        expect(text, contains(from));
        file.writeAsStringSync(text.replaceFirst(from, to));
      }

      /// Gives the statuses of jira.jsonc by their ids.
      void statusesById() {
        config('"Entwurf": "Eingegangen"', '"Entwurf": "10210"');
        config('"in Arbeit": "In Progress"', '"in Arbeit": "3"');
        config('"done": ["In Progress", "Done"]', '"done": ["3", 10211]');
      }

      /// Sets the status of the epic Anna in the repo.
      void setStatus(String status) {
        for (final dir in [_de, _en]) {
          final file = File('${repo.path}/$dir/$_annaNew');
          file.writeAsStringSync(
            file.readAsStringSync().replaceFirst(
              RegExp(r'Status:(\s*)\| Entwurf'),
              'Status: | $status',
            ),
          );
        }
      }

      test('a path of ids moves the issue and closes it', () async {
        statusesById();
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(out, isNot(contains('Jira offers no way')));
        expect(jira.fields('ABC-10')['status'], {'name': 'Eingegangen'});
        expect(jira.fields('ABC-12')['status'], {'name': 'Done'});
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-12')));

        setStatus('in Arbeit');
        final (code2, out2) = await _run(['push', '--all', '--write']);
        expect(code2, 0, reason: out2);
        expect(jira.fields('ABC-10')['status'], {'name': 'In Progress'});
      });

      test('a path of names fails for a user of another language', () async {
        jira.translate = otherLanguage;
        final (code, out) = await _run(['push', _tidy, '--write']);
        expect(code, 0, reason: out);
        expect(out, contains('Jira offers no way to "Done"'));
        expect(jira.fields('ABC-10')['status'], {'name': 'Eingegangen'});
      });

      test('a path of ids works for a user of another language', () async {
        statusesById();
        jira.translate = otherLanguage;
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(out, isNot(contains('Jira offers no way')));
        expect(jira.fields('ABC-12')['status'], {'name': 'Done'});
        setStatus('in Arbeit');
        await _run(['push', '--all', '--write']);
        expect(jira.fields('ABC-10')['status'], {'name': 'In Progress'});
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-12')));
      });

      test('an issue synced in one language is in sync in another', () async {
        statusesById();
        await _run(['push', '--all', '--write']);
        final (_, before) = await _run(['status']);
        expect(before, isNot(contains('changed in Jira')));

        jira.translate = otherLanguage;
        final (_, status) = await _run(['status']);
        expect(status, before);
        expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
        expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-12')));
        final (_, push) = await _run(['push', _annaNew, '--write']);
        expect(push, contains('— nothing to send'));

        // And back: what the other user pushed is in sync for the first
        setStatus('in Arbeit');
        await _run(['push', '--all', '--write']);
        jira.translate = {};
        final (_, status2) = await _run(['status']);
        expect(status2, isNot(contains('changed in Jira')));
        expect(status2, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
      });

      test('the snapshot holds the ids, and the names beside them', () async {
        await _run(['push', '--all', '--write']);
        final snap = jira.properties['ABC-10']!['jira'] as Map;
        expect(snap['status'], '10210');
        expect(snap['statusName'], 'Eingegangen');
        expect(snap['type'], '10000');
        expect(snap['typeName'], 'Epic');
      });

      test('a closed item by names stays closed by ids', () async {
        await _run(['push', '--all', '--write']);
        statusesById();
        jira.translate = otherLanguage;
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-12')));
      });

      test('a path of names closes only in its own language', () async {
        await _run(['push', '--all', '--write']);
        final (_, status) = await _run(['status']);
        expect(status, matches(RegExp(r'closed\s+ticket\s+ABC-12')));
        jira.translate = otherLanguage;
        final (_, status2) = await _run(['status']);
        expect(status2, isNot(contains('closed')));
      });

      group('an issue synced up to 0.3.4', () {
        /// Rewrites the issue property of [key] as 0.3.4 wrote it: the
        /// snapshot holds the names of the status and of the issue type.
        void asOf034(String key) {
          final property = jira.properties[key]!;
          final now = property['jira'] as Map<String, dynamic>;
          final old = <String, dynamic>{
            'summary': now['summary'],
            'status': now['statusName'],
            'assignee': now['assignee'],
            'type': now['typeName'],
            'sprint': now['sprint'],
            'labels': now['labels'],
            'description': now['description'],
            'acceptanceCriteria': now['acceptanceCriteria'],
            if (now.containsKey('epicLink')) 'epicLink': now['epicLink'],
          };
          property['jira'] = old;
          property['jiraHash'] = hash({
            ...old,
            'sprint': (old['sprint'] as Map?)?['id'],
          });
        }

        test('stays in sync, and the next push writes the ids', () async {
          await _run(['push', '--all', '--write']);
          final newHash = jira.properties['ABC-10']!['jiraHash'];
          for (final key in ['ABC-10', 'ABC-11']) {
            asOf034(key);
          }
          expect(jira.properties['ABC-10']!['jiraHash'], isNot(newHash));
          final (_, status) = await _run(['status']);
          expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
          expect(status, matches(RegExp(r'in sync\s+ticket\s+ABC-11')));
          final (_, pull) = await _run(['pull']);
          expect(pull, isNot(contains('ABC-10')));

          final file = File('${repo.path}/$_de/$_annaNew');
          file.writeAsStringSync('${file.readAsStringSync()}\nMehr.\n');
          final (code, out) = await _run(['push', _annaNew, '--write']);
          expect(code, 0, reason: out);
          expect(out, contains('✓ updated ABC-10'));
          final property = jira.properties['ABC-10']!;
          expect(property['jiraHash'], newHash);
          expect((property['jira'] as Map)['status'], '10210');
        });

        test('shows only what changed in Jira, by its names', () async {
          await _run(['push', '--all', '--write']);
          asOf034('ABC-10');
          jira.fields('ABC-10')['status'] = {'name': 'In Progress'};
          final (_, status) = await _run(['status']);
          expect(status, matches(RegExp(r'changed in Jira\s+epic\s+ABC-10')));
          final (code, out) = await _run(['pull']);
          expect(code, 0, reason: out);
          expect(out, contains('  status: Eingegangen → In Progress'));
          expect(out, isNot(contains('  type: Epic →')));
        });
      });

      test('pull prints the names of statuses and issue types', () async {
        await _run(['push', '--all', '--write']);
        jira.fields('ABC-10')['status'] = {'name': 'In Progress'};
        jira.fields('ABC-10')['issuetype'] = {'name': 'Story'};
        final (code, out) = await _run(['pull']);
        expect(code, 0, reason: out);
        expect(out, contains('  status: Eingegangen → In Progress'));
        expect(out, contains('  type: Epic → Story'));
        expect(out, contains('(type Story in Jira, expected Epic)'));

        // An issue without file, in the language of the user
        jira.translate = otherTypes;
        final (_, out2) = await _run(['pull']);
        expect(out2, contains('  status: Eingegangen → In Entwicklung'));
        expect(out2, contains('  type: Vorhaben, status: To Do, assignee'));
      });

      test('pull prints the id of a status Jira sends no name for', () async {
        await _run(['push', '--all', '--write']);
        (jira.properties['ABC-10']!['jira'] as Map)['statusName'] = null;
        jira.fields('ABC-10')['status'] = {'name': 'In Progress'};
        final (_, out) = await _run(['pull']);
        expect(out, contains('  status: 10210 → In Progress'));
      });

      test('issue types by their id are created and checked', () async {
        config(
          '"issueTypes": { "epic": "Epic", "ticket": "Story" }',
          '"issueTypes": { "epic": "10000", "ticket": 10001 }',
        );
        jira.translate = otherTypes;
        final (code, out) = await _run(['push', '--all', '--write']);
        expect(code, 0, reason: out);
        expect(jira.created.first['issuetype'], {'id': '10000'});
        expect(jira.created[1]['issuetype'], {'id': '10001'});
        expect(jira.fields('ABC-10')['issuetype'], {'name': 'Epic'});
        expect(jira.fields('ABC-11')['issuetype'], {'name': 'Story'});

        // The type is told apart by its id, whatever its name
        final (_, status) = await _run(['status']);
        expect(status, isNot(contains('in Jira, expected')));
        expect(status, matches(RegExp(r'in sync\s+epic\s+ABC-10')));
        expect(status, matches(RegExp(r'new in Jira\s+epic\s+ABC-9')));

        jira.fields('ABC-10')['issuetype'] = {'name': 'Story'};
        final (_, status2) = await _run(['status']);
        expect(status2, contains('(type Story in Jira, expected 10000)'));
      });

      test('a translated type name fails the type given by name', () async {
        jira.translate = otherTypes;
        final (_, status) = await _run(['status']);
        expect(status, contains('(type Vorhaben in Jira, expected Epic)'));
      });
    });
  });
}

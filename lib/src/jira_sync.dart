// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:gg_log/gg_log.dart';
import 'package:path/path.dart' as p;

import 'jira_client.dart';
import 'jira_config.dart';
import 'jira_exception.dart';
import 'jira_markup.dart';
import 'pm_repo.dart';
import 'story.dart';

// #############################################################################
/// Where a story stands between the repo and Jira.
enum JiraState {
  /// The story has no Jira number yet.
  newInRepo('new in repo'),

  /// The file changed since the last sync.
  changedInRepo('changed in repo'),

  /// The issue changed since the last sync.
  changedInJira('changed in Jira'),

  /// Both changed since the last sync.
  conflict('conflict'),

  /// The story names an issue the sync has never written.
  notLinkedYet('not linked yet'),

  /// An issue with the label of the repo that has no story file.
  newInJira('new in Jira'),

  /// The story names an issue that does not exist.
  missingInJira('missing in Jira'),

  /// Nothing to do.
  inSync('in sync');

  const JiraState(this.label);

  /// How the state is printed.
  final String label;
}

// #############################################################################
/// One story or issue with its [state].
class JiraEntry {
  /// Constructor
  const JiraEntry({
    required this.state,
    this.story,
    this.issue,
    this.property,
    this.snapshot,
  });

  /// A realistic instance; tests pass only what they care about.
  factory JiraEntry.example({JiraState? state}) =>
      JiraEntry(state: state ?? JiraState.newInRepo, story: Story.example());

  // ...........................................................................
  /// Where the story stands.
  final JiraState state;

  /// The story file; `null` for a story that exists only in Jira.
  final Story? story;

  /// The issue; `null` for a story that is not in Jira.
  final JiraJson? issue;

  /// The issue property `pmRepo` the last sync wrote.
  final JiraJson? property;

  /// The snapshot of the issue at the last sync; empty before the first.
  JiraJson get previous => (property?['jira'] as JiraJson?) ?? const {};

  /// What the sync compares on the Jira side, see [JiraSync.snapshot].
  final JiraJson? snapshot;

  /// One line: state, key and file.
  String describe() {
    final name = story?.basename ?? issue!['key'] as String;
    final key = story?.key ?? issue?['key'] as String? ?? story!.number;
    return '${state.label.padRight(16)} ${key.padRight(10)} $name';
  }
}

// #############################################################################
/// Syncs the user stories of a project management repo with Jira, in both
/// directions. Only stories go to Jira; tickets stay in the repo.
class JiraSync {
  /// Constructor
  JiraSync({required this.repo, required this.jira, required this.ggLog});

  /// A realistic instance on the repo at [root].
  factory JiraSync.example({
    required String root,
    JiraClient? jira,
    GgLog? ggLog,
  }) => JiraSync(
    repo: PmRepo.example(root: root),
    jira: jira ?? JiraClient.example(),
    ggLog: ggLog ?? print,
  );

  // ...........................................................................
  /// Lists where each story stands; changes nothing.
  Future<List<JiraEntry>> status() async {
    final entries = await compare();
    if (entries.isEmpty) ggLog('No stories in the repo and none in Jira.');
    for (final e in entries) {
      ggLog(e.describe());
    }
    return entries;
  }

  // ...........................................................................
  /// Shows what changed in Jira and the stories that exist only there;
  /// with [write] takes over sprint and lead into every language copy.
  Future<List<JiraEntry>> pull({bool write = false}) async {
    final entries = await compare();
    const shown = {
      JiraState.changedInJira,
      JiraState.conflict,
      JiraState.newInJira,
      JiraState.notLinkedYet,
    };
    final relevant = entries.where((e) => shown.contains(e.state)).toList();
    if (relevant.isEmpty) ggLog('Nothing changed in Jira.');
    final leads = {for (final e in repo.people.entries) e.value: e.key};
    for (final e in relevant) {
      ggLog('\n${e.describe()}');
      if (e.state == JiraState.newInJira || e.state == JiraState.notLinkedYet) {
        _printNewIssue(e);
        continue;
      }
      final changes = _changesInJira(e);
      _printChanges(e, changes);
      if (write) _takeOver(e, changes, leads);
    }
    if (relevant.isNotEmpty) {
      ggLog(
        '\nWork the remaining changes into every language copy of the story, '
        'then push it with --resolved <file>.',
      );
    }
    return entries;
  }

  // ...........................................................................
  /// Creates and updates the stories in Jira: the [files] and [resolved]
  /// stories; without any, every story that is new or changed in the repo.
  /// Only [write] sends them. Returns `false` when a story was held back.
  Future<bool> push({
    List<String> files = const [],
    List<String> resolved = const [],
    bool write = false,
  }) async {
    final entries = await compare();
    final resolvedNames = resolved.map(_basename).toList();
    final named = [...files.map(_basename), ...resolvedNames];
    for (final n in named) {
      if (!entries.any((e) => e.story?.basename == n)) {
        throw JiraException('$n is not a story of ${repo.storiesDir()}.');
      }
    }
    final selected = entries.where((e) {
      if (e.story == null) return false;
      if (named.isNotEmpty) return named.contains(e.story!.basename);
      return e.state == JiraState.newInRepo ||
          e.state == JiraState.changedInRepo;
    }).toList();
    if (selected.isEmpty) {
      ggLog('Nothing to push.');
      return true;
    }
    var ok = true;
    for (final e in selected) {
      final isResolved = resolvedNames.contains(e.story!.basename);
      if (!_mayPush(e, isResolved)) {
        ok = false;
        continue;
      }
      if (e.state == JiraState.inSync && !isResolved) {
        ggLog('  ${e.describe()} — nothing to send');
        continue;
      }
      final create = e.state == JiraState.newInRepo;
      if (!write) {
        ggLog('→ ${create ? 'create' : 'update'} ${e.describe()}');
        continue;
      }
      await _send(e, create: create);
    }
    if (!write) ggLog('\nDry run. Add --write to send it.');
    return ok;
  }

  /// How many stories [compare] reads from Jira at once.
  static const parallelRequests = 10;

  // ...........................................................................
  /// Compares every story of the repo with its issue, and lists the issues
  /// with the label of the repo that have no story.
  Future<List<JiraEntry>> compare() async {
    final stories = repo.stories();
    final byKey = {for (final i in await jira.labelled()) i['key']: i};
    // A few stories at once, not one after the other, nor all at once
    final result = <JiraEntry>[];
    for (var i = 0; i < stories.length; i += parallelRequests) {
      result.addAll(
        await Future.wait(
          stories.skip(i).take(parallelRequests).map((s) => _entry(s, byKey)),
        ),
      );
    }
    for (final issue in byKey.values) {
      result.add(
        JiraEntry(
          state: JiraState.newInJira,
          issue: issue,
          snapshot: snapshot(issue),
        ),
      );
    }
    return result;
  }

  // ...........................................................................
  /// What the sync compares on the Jira side of [issue]: summary, status,
  /// assignee, the last sprint and the hashes of the texts.
  JiraJson snapshot(JiraJson issue) {
    final f = issue['fields'] as JiraJson;
    final field = config.sprintField;
    final raw = field == null ? null : f[field] as List<dynamic>?;
    final sprints = (raw ?? const <dynamic>[]).map((s) {
      if (s is Map) return {'id': s['id'], 'name': s['name']};
      final text = '$s';
      return {
        'id': int.tryParse(RegExp(r'id=(\d+)').firstMatch(text)?[1] ?? ''),
        'name': RegExp(r'name=([^,\]]*)').firstMatch(text)?[1],
      };
    }).toList();
    final assignee = f['assignee'] as JiraJson?;
    final ac = config.acceptanceCriteriaField;
    return {
      'summary': f['summary'] ?? '',
      'status': (f['status'] as JiraJson?)?['name'] ?? '',
      'assignee': assignee?['name'] ?? assignee?['accountId'],
      'sprint': sprints.isEmpty ? null : sprints.last,
      'description': hash(f['description'] ?? ''),
      'acceptanceCriteria': ac == null ? null : hash(f[ac] ?? ''),
    };
  }

  /// The hash of a [snapshot]: a sprint counts by its id, so a renamed or
  /// started sprint changes nothing.
  String snapshotHash(JiraJson snapshot) =>
      hash({...snapshot, 'sprint': _sprintId(snapshot)});

  /// The issue fields [story] fills.
  JiraJson issueFields(Story story) {
    String? link(String target) => repo.link(story.file, target);
    final description = <String>[
      for (final name in config.descriptionSections)
        if (story.sections[name] case final md? when md.isNotEmpty) ...[
          'h2. $name',
          '',
          markup.toWiki(md, link),
          '',
        ],
      '----',
      config.footer.replaceFirst(
        '{link}',
        '[${story.basename}|${repo.link(story.file)}]',
      ),
    ].join('\n');
    final fields = <String, dynamic>{
      'summary': story.title,
      'description': description,
    };
    final ac = story.sections[config.acceptanceCriteriaSection];
    final acField = config.acceptanceCriteriaField;
    if (acField != null) {
      fields[acField] = markup.toWiki(ac ?? '', link);
    } else if (ac != null && ac.isNotEmpty) {
      fields['description'] =
          'h2. ${config.acceptanceCriteriaSection}\n\n'
          '${markup.toWiki(ac, link)}\n\n$description';
    }
    // No lead clears the assignee; a lead without a Jira name leaves it
    final lead = _lead(story);
    final jiraName = lead == null ? null : repo.people[lead];
    if (jiraName != null) {
      fields['assignee'] = {'name': jiraName};
    } else if (lead == null) {
      fields['assignee'] = null;
    }
    final estimateField = config.estimateField;
    if (estimateField != null) {
      final raw = story.status[config.estimateRow] ?? '';
      final n = double.tryParse(
        RegExp(r'^\s*[\d.]+').firstMatch(raw.replaceFirst(',', '.'))?[0] ?? '',
      );
      if (n != null) fields[estimateField] = n;
    }
    return fields;
  }

  /// The project management repo.
  final PmRepo repo;

  /// The Jira server.
  final JiraClient jira;

  /// Where the output goes.
  final GgLog ggLog;

  /// Converts between Markdown and Jira text.
  static const markup = JiraMarkup();

  /// The settings of the sync.
  JiraConfig get config => repo.config;

  // ######################
  // Private
  // ######################

  // ...........................................................................
  JiraState _state(Story story, JiraJson? property, JiraJson snap) {
    if (property == null) return JiraState.notLinkedYet;
    final repoChanged = property['repoHash'] != hash(story.text);
    final jiraChanged = property['jiraHash'] != snapshotHash(snap);
    if (repoChanged && jiraChanged) return JiraState.conflict;
    if (repoChanged) return JiraState.changedInRepo;
    if (jiraChanged) return JiraState.changedInJira;
    return JiraState.inSync;
  }

  // ...........................................................................
  bool _mayPush(JiraEntry e, bool isResolved) {
    const needsResolve = {
      JiraState.conflict,
      JiraState.changedInJira,
      JiraState.notLinkedYet,
    };
    if (needsResolve.contains(e.state) && !isResolved) {
      ggLog(
        '✗ ${e.describe()} — work in the changes from Jira first (pull), '
        'then push with --resolved',
      );
      return false;
    }
    if (e.state == JiraState.missingInJira) {
      ggLog(
        '✗ ${e.describe()} — the issue does not exist; check the field '
        '${config.jiraRow}',
      );
      return false;
    }
    return true;
  }

  // ...........................................................................
  Future<void> _send(JiraEntry e, {required bool create}) async {
    var story = e.story!;
    var key = story.key;
    if (create) {
      final fields = <String, dynamic>{
        'project': {'key': config.project},
        'issuetype': {'name': config.issueType},
        'summary': story.title,
        'labels': [config.label],
        if (config.sprint != null && config.sprintField != null)
          config.sprintField!: config.sprint,
      };
      final created =
          await jira.call('POST', '/issue', {'fields': fields}) as JiraJson;
      key = created['key'] as String;
      story = repo.readStory(_renumber(story, key));
    } else {
      // An earlier create of this push may have rewritten its links
      story = repo.readStory(story.file);
      final labels = (e.issue!['fields'] as JiraJson)['labels'] as List?;
      if (labels != null && !labels.contains(config.label)) {
        await jira.call('PUT', '/issue/$key', {
          'update': {
            'labels': [
              {'add': config.label},
            ],
          },
        });
      }
    }
    final note = await _sendStory(story, key!);
    ggLog('✓ ${create ? 'created' : 'updated'} $key ${story.basename}$note');
  }

  // ...........................................................................
  Future<String> _sendStory(Story story, String key) async {
    await jira.call('PUT', '/issue/$key', {'fields': issueFields(story)});
    final target = _targetStatus(story);
    final [moved, _] = await Future.wait<Object?>([
      target == null ? Future.value(true) : jira.transitionTo(key, target),
      jira.call('POST', '/issue/$key/remotelink', {
        'globalId': 'pm-repo:${config.label}:$key',
        'object': {
          'url': repo.link(story.file),
          'title': '${config.label}: ${story.basename}',
        },
      }),
    ]);
    final note = moved == true
        ? ''
        : ' (Jira offers no way to "${target!.last}"; move it in Jira, or '
              'give its path in "statuses" of jira.jsonc)';
    final snap = snapshot((await jira.issue(key))!);
    await jira.setProperty(key, {
      'repo': config.repoUrl,
      'path': story.file,
      'repoHash': hash(story.text),
      'jiraHash': snapshotHash(snap),
      'jira': snap,
      'syncedAt': DateTime.now().toUtc().toIso8601String(),
    });
    return note;
  }

  // ...........................................................................
  /// Gives a new story the number Jira gave it: file name, title line,
  /// field Jira and every link to it, in every language.
  String _renumber(Story story, String key) {
    final slug = story.basename.replaceFirst(RegExp(r'^[^-]+-'), '');
    final newBase = '${key.toLowerCase()}-$slug';
    final browse = '${config.baseUrl}/browse/$key';
    for (final file in repo.copies(story.basename)) {
      var text = repo
          .read(file)
          .replaceFirst(RegExp(r'^# [^:]+: '), '# $key: ');
      text = setStatusField(text, config.jiraRow, '[$key]($browse)') ?? text;
      repo
        ..write(file, text)
        ..rename(file, newBase);
    }
    final num = RegExp.escape(story.number);
    final old = RegExp.escape(story.basename);
    for (final file in repo.markdownFiles()) {
      final text = repo.read(file);
      if (!text.contains(story.basename)) continue;
      final next = text
          .replaceAllMapped(
            RegExp('\\[$num\\]\\(([^)]*)$old'),
            (m) => '[$key](${m[1]}$newBase',
          )
          .replaceAllMapped(
            RegExp(
              '^\\|(\\s*)$num(\\s*)\\| (\\[.*\\]\\([^)]*$old)',
              multiLine: true,
            ),
            (m) => '|${m[1]}$key${m[2]}| ${m[3]}',
          )
          .replaceAll(story.basename, newBase);
      repo.write(file, next);
    }
    return '${repo.storiesDir()}/$newBase';
  }

  // ...........................................................................
  String? _lead(Story story) {
    final v = (story.status[config.leadRow] ?? '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
        .trim();
    final none = RegExp(r'^(offen|open|n\. ?n\.|-)$', caseSensitive: false);
    return v.isEmpty || none.hasMatch(v) ? null : v;
  }

  // ...........................................................................
  /// The Jira statuses to walk to for the status of [story].
  List<String>? _targetStatus(Story story) {
    final value = story.status[config.statusRow];
    return value == null ? null : config.statuses[value];
  }

  // ...........................................................................
  /// Compares [story] with its issue; [byKey] holds the issues already
  /// read, and loses the one of [story].
  Future<JiraEntry> _entry(Story story, Map<Object?, JiraJson> byKey) async {
    final key = story.key;
    if (key == null) return JiraEntry(state: JiraState.newInRepo, story: story);
    final known = byKey.remove(key);
    final [issue, property] = await Future.wait([
      known == null ? jira.issue(key) : Future.value(known),
      jira.property(key),
    ]);
    if (issue == null) {
      return JiraEntry(state: JiraState.missingInJira, story: story);
    }
    final snap = snapshot(issue);
    return JiraEntry(
      state: _state(story, property, snap),
      story: story,
      issue: issue,
      property: property,
      snapshot: snap,
    );
  }

  // ...........................................................................
  List<String> _changesInJira(JiraEntry e) {
    final before = e.previous;
    final now = e.snapshot!;
    return [
      for (final k in ['summary', 'status', 'assignee'])
        if (before[k] != now[k]) k,
      if (_sprintId(before) != _sprintId(now)) 'sprint',
      if (before['description'] != now['description']) 'description',
      if (config.acceptanceCriteriaField != null &&
          before['acceptanceCriteria'] != now['acceptanceCriteria'])
        'acceptanceCriteria',
    ];
  }

  Object? _sprintId(JiraJson snapshot) => (snapshot['sprint'] as Map?)?['id'];

  String? _sprintName(Object? sprint) => ((sprint as Map?)?['name'] as String?)
      ?.replaceFirst(RegExp(r'^Sprint\s+', caseSensitive: false), '');

  // ...........................................................................
  void _printNewIssue(JiraEntry e) {
    final f = e.issue!['fields'] as JiraJson;
    final s = e.snapshot!;
    ggLog('  summary: ${f['summary']}');
    ggLog(
      '  status: ${s['status']}, assignee: ${s['assignee'] ?? '—'}, '
      'sprint: ${_sprintName(s['sprint']) ?? '—'}',
    );
    _printIssueText(e, const ['description', 'acceptanceCriteria']);
  }

  // ...........................................................................
  void _printChanges(JiraEntry e, List<String> changes) {
    final before = e.previous;
    for (final c in changes) {
      if (!const ['summary', 'status', 'assignee', 'sprint'].contains(c)) {
        continue;
      }
      final was = c == 'sprint' ? _sprintName(before[c]) : before[c];
      final now = c == 'sprint' ? _sprintName(e.snapshot![c]) : e.snapshot![c];
      ggLog('  $c: ${was ?? '—'} → ${now ?? '—'}');
    }
    _printIssueText(e, changes);
  }

  // ...........................................................................
  void _printIssueText(JiraEntry e, List<String> parts) {
    final f = e.issue!['fields'] as JiraJson;
    final ac = config.acceptanceCriteriaField;
    if (parts.contains('description')) {
      ggLog('  --- description in Jira, as Markdown:');
      ggLog(_indent(markup.toMarkdown(f['description'] as String?)));
    }
    if (parts.contains('acceptanceCriteria') && ac != null) {
      ggLog('  --- ${config.acceptanceCriteriaSection} in Jira, as Markdown:');
      ggLog(_indent(markup.toMarkdown(f[ac] as String?)));
    }
  }

  // ...........................................................................
  /// Takes over sprint and lead from Jira into every language copy.
  void _takeOver(JiraEntry e, List<String> changes, Map<String, String> leads) {
    final s = e.snapshot!;
    final sprint = changes.contains('sprint') ? _sprintName(s['sprint']) : null;
    final lead = changes.contains('assignee') ? leads[s['assignee']] : null;
    final taken = [if (sprint != null) 'sprint', if (lead != null) 'lead'];
    if (taken.isEmpty) return;
    var written = 0;
    for (final file in repo.copies(e.story!.basename)) {
      final before = repo.read(file);
      var text = before;
      void set(String field, String value) {
        final next = setStatusField(text, field, value);
        if (next == null) {
          ggLog('  ✗ $file has no row "$field:" in its status table');
        } else {
          text = next;
        }
      }

      if (sprint != null) {
        // Keep what follows the sprint, e.g. ", primary story"
        final old = statusTable(text)[config.sprintRow] ?? '';
        final comma = old.indexOf(',');
        set(
          config.sprintRow,
          '$sprint${comma < 0 ? '' : old.substring(comma)}',
        );
      }
      if (lead != null) set(config.leadRow, lead);
      if (text == before) continue;
      repo.write(file, text);
      written++;
    }
    ggLog('  ✓ took over ${taken.join(' and ')} into $written file(s)');
  }

  // ...........................................................................
  String _indent(String text) =>
      text.split('\n').map((l) => '    $l').join('\n');

  String _basename(String file) => p.posix.basename(file.replaceAll(r'\', '/'));
}

// #############################################################################
/// The first 16 hex digits of the SHA-256 of [value]; anything but a
/// string is hashed as its JSON.
String hash(Object? value) {
  final text = value is String ? value : jsonEncode(value);
  return sha256.convert(utf8.encode(text)).toString().substring(0, 16);
}

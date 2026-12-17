// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:gg_log/gg_log.dart';
import 'package:path/path.dart' as p;

import 'item.dart';
import 'jira_client.dart';
import 'jira_config.dart';
import 'jira_exception.dart';
import 'jira_markup.dart';
import 'pm_repo.dart';
import 'repo_git.dart';

// #############################################################################
/// Where an epic or ticket stands between the repo and Jira.
enum JiraState {
  /// The item has no Jira key yet.
  newInRepo('new in repo'),

  /// The file changed since the last sync.
  changedInRepo('changed in repo'),

  /// The issue changed since the last sync.
  changedInJira('changed in Jira'),

  /// Both changed since the last sync.
  conflict('conflict'),

  /// The item names an issue the sync has never written.
  notLinkedYet('not linked yet'),

  /// An issue with the label of the repo that has no file.
  newInJira('new in Jira'),

  /// An issue with the label of the repo whose file is on another branch:
  /// a push from that branch created it.
  onBranch('on a branch'),

  /// The item names an issue that does not exist.
  missingInJira('missing in Jira'),

  /// Done in the repo and closed in Jira: the item has left the sync.
  closed('closed'),

  /// Nothing to do.
  inSync('in sync');

  const JiraState(this.label);

  /// How the state is printed.
  final String label;
}

// #############################################################################
/// One epic, ticket or issue with its [state].
class JiraEntry {
  /// Constructor
  const JiraEntry({
    required this.state,
    required this.kind,
    this.item,
    this.issue,
    this.property,
    this.snapshot,
    this.expectedType,
  });

  /// A realistic instance; tests pass only what they care about.
  factory JiraEntry.example({JiraState? state}) => JiraEntry(
    state: state ?? JiraState.newInRepo,
    kind: ItemKind.epic,
    item: PlanItem.example(),
  );

  // ...........................................................................
  /// Where the item stands.
  final JiraState state;

  /// Whether it is an epic or a ticket; for an issue without file, as its
  /// issue type says.
  final ItemKind kind;

  /// The file; `null` for an issue that exists only in Jira.
  final PlanItem? item;

  /// The issue; `null` for an item that is not in Jira.
  final JiraJson? issue;

  /// The issue property `pmRepo` the last sync wrote.
  final JiraJson? property;

  /// The snapshot of the issue at the last sync; empty before the first.
  JiraJson get previous => (property?['jira'] as JiraJson?) ?? const {};

  /// What the sync compares on the Jira side, see [JiraSync.snapshot].
  final JiraJson? snapshot;

  /// The issue type the item needs, as `issueTypes` of `jira.jsonc` gives
  /// it: its id or its name; `null` for an issue without file.
  final String? expectedType;

  /// The name of the issue type in Jira when [expectedType] is neither
  /// its id nor its name, else `null`.
  String? get wrongType {
    final type = snapshot?['type'] as String?;
    final name = snapshot?['typeName'] as String?;
    return expectedType == null ||
            type == null ||
            expectedType == type ||
            expectedType == name
        ? null
        : name ?? type;
  }

  /// One line: state, kind, key and file.
  String describe() {
    final name = item?.basename ?? issue!['key'] as String;
    final key = item?.key ?? issue?['key'] as String? ?? item!.number;
    final wrong = wrongType == null
        ? ''
        : ' (type $wrongType in Jira, expected $expectedType)';
    final branch = state == JiraState.onBranch
        ? ' (branch ${property?['branch']})'
        : '';
    return '${state.label.padRight(16)} ${kind.name.padRight(7)} '
        '${key.padRight(10)} $name$wrong$branch';
  }
}

// #############################################################################
/// Syncs the epics and tickets of a project management repo with Jira, in
/// both directions.
class JiraSync {
  /// Constructor
  ///
  /// - [git] tells the branch of the repo, whether it is pushed and what
  ///   is not committed; by default git in the root of [repo]
  JiraSync({
    required this.repo,
    required this.jira,
    required this.ggLog,
    RepoGit? git,
  }) : git = git ?? RepoGit(root: repo.root);

  /// A realistic instance on the repo at [root].
  factory JiraSync.example({
    required String root,
    JiraClient? jira,
    GgLog? ggLog,
    RepoGit? git,
  }) => JiraSync(
    repo: PmRepo.example(root: root),
    jira: jira ?? JiraClient.example(),
    ggLog: ggLog ?? print,
    git: git,
  );

  // ...........................................................................
  /// Lists where each epic and ticket stands; changes nothing.
  Future<List<JiraEntry>> status() async {
    final entries = await compare();
    if (entries.isEmpty) {
      ggLog('No epics or tickets in the repo and none in Jira.');
    }
    for (final e in entries) {
      ggLog(e.describe());
    }
    return entries;
  }

  // ...........................................................................
  /// Shows what changed in Jira and the issues that exist only there, but
  /// none whose file is on another branch. With [write] takes over sprint,
  /// lead and labels into every language copy, and appends the labels the
  /// label catalogue does not know.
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
        '\nWork the remaining changes into every language copy of the file, '
        'then push it with --resolved <file>.',
      );
    }
    return entries;
  }

  // ...........................................................................
  /// Creates and updates epics and tickets in Jira: the [files] and the
  /// [resolved] ones, and with [all] every one that is new or changed in
  /// the repo; epics before tickets. Without any it sends nothing. Only
  /// [write] sends them. Returns `false` when nothing was named or an item
  /// was held back.
  ///
  /// Only what is committed on the branch `repoBranch` or on a pushed
  /// branch goes to Jira: in a git work tree it throws on another branch
  /// that has no upstream or commits its upstream does not have, and when
  /// no branch is checked out; a file with uncommitted changes is held
  /// back. The links in Jira point to `repoBranch` either way.
  Future<bool> push({
    List<String> files = const [],
    List<String> resolved = const [],
    bool all = false,
    bool write = false,
  }) async {
    final resolvedNames = resolved.map(_basename).toList();
    final named = [...files.map(_basename), ...resolvedNames];
    if (named.isEmpty && !all) {
      ggLog(
        'Nothing pushed. Name the epic and ticket files to push, or pass '
        '--all for every one that is new or changed in the repo.',
      );
      return false;
    }
    final inGit = await git.isWorkTree();
    final main = config.repoBranch;
    final branch = inGit ? await git.branch() : main;
    if (branch == RepoGit.detached) {
      throw JiraException(
        'The repo is on no branch (detached HEAD). Check out $main or a '
        'pushed branch first: only what is on one of them goes to Jira.',
      );
    }
    if (branch != main && !await git.isPushed()) {
      throw JiraException(
        'Push the branch $branch first: only what is pushed goes to Jira.',
      );
    }
    _branch = branch;
    final held = branch == main
        ? 'commit it first; only what is committed goes to Jira'
        : 'commit and push it first; only what is pushed goes to Jira';
    final entries = await compare();
    for (final n in named) {
      if (!entries.any((e) => e.item?.basename == n)) {
        throw JiraException(
          '$n is no epic of ${repo.dir(ItemKind.epic)} and no ticket of '
          '${repo.dir(ItemKind.ticket)}.',
        );
      }
    }
    final selected = entries.where((e) {
      if (e.item == null) return false;
      if (named.contains(e.item!.basename)) return true;
      return all &&
          (e.state == JiraState.newInRepo ||
              e.state == JiraState.changedInRepo);
    }).toList();
    if (selected.isEmpty) {
      ggLog('Nothing to push.');
      return true;
    }
    // A create of this push rewrites files; what is committed is asked
    // before
    final uncommitted = <JiraEntry>{
      if (inGit)
        for (final e in selected)
          if (await git.isUncommitted(repo.copies(e.item!))) e,
    };
    var ok = true;
    final sent = <(String, PlanItem)>[];
    for (final e in selected) {
      final isResolved = resolvedNames.contains(e.item!.basename);
      if (!_mayPush(e, isResolved)) {
        ok = false;
        continue;
      }
      if (uncommitted.contains(e)) {
        ggLog('✗ ${e.describe()} — $held');
        ok = false;
        continue;
      }
      if (e.state == JiraState.closed) {
        ggLog('  ${e.describe()} — done on both sides, nothing to send');
        continue;
      }
      if (e.state == JiraState.inSync && !isResolved) {
        ggLog('  ${e.describe()} — nothing to send');
        continue;
      }
      final create = e.state == JiraState.newInRepo;
      if (!write) {
        ggLog(
          '→ ${create ? 'create' : 'update'} ${e.describe()}'
          '${_sprintChange(e)}',
        );
        continue;
      }
      sent.add(await _send(e, create: create));
    }
    // A later create of this push may have rewritten the links of an item
    // sent before; it goes once more
    for (final (key, item) in sent) {
      final now = repo.readItem(item.file);
      if (now.text == item.text) continue;
      final notes = await _sendItem(now, key);
      ggLog(
        '✓ updated $key ${now.kind.name} ${now.basename}'
        '${_notes(['links changed by this push', ...notes])}',
      );
    }
    if (!write) ggLog('\nDry run. Add --write to send it.');
    return ok;
  }

  /// How many items [compare] reads from Jira at once.
  static const parallelRequests = 10;

  // ...........................................................................
  /// Compares every epic and ticket of the repo with its issue, and lists
  /// the issues with the label of the repo that have no file: as new in
  /// Jira, or as on a branch when a push from another branch created them.
  Future<List<JiraEntry>> compare() async {
    final items = repo.items(warn: ggLog);
    final byKey = {for (final i in await jira.labelled()) i['key']: i};
    // A few items at once, not one after the other, nor all at once
    final result = <JiraEntry>[];
    for (var i = 0; i < items.length; i += parallelRequests) {
      result.addAll(
        await Future.wait(
          items.skip(i).take(parallelRequests).map((s) => _entry(s, byKey)),
        ),
      );
    }
    final alone = byKey.values.toList();
    if (alone.isEmpty) return result;
    final branch = await git.isWorkTree()
        ? await git.branch()
        : config.repoBranch;
    for (var i = 0; i < alone.length; i += parallelRequests) {
      result.addAll(
        await Future.wait(
          alone.skip(i).take(parallelRequests).map((s) => _alone(s, branch)),
        ),
      );
    }
    return result;
  }

  // ...........................................................................
  /// What the sync compares on the Jira side of [issue], an item of
  /// [kind]: summary, status, assignee, issue type, the last sprint, the
  /// labels without the one of the repo, the hashes of the texts and, for
  /// a ticket, the epic link. The status and the issue type are held by
  /// their ids, which are the same for every user; `statusName` and
  /// `typeName` hold the names for printing, in the language of the user
  /// who read the issue.
  JiraJson snapshot(JiraJson issue, ItemKind kind) {
    final f = issue['fields'] as JiraJson;
    final status = f['status'] as JiraJson?;
    final type = f['issuetype'] as JiraJson?;
    final sprints = sprintsOf(issue);
    final assignee = f['assignee'] as JiraJson?;
    final ac = config.acceptanceCriteriaField;
    final epicLink = config.epicLinkField;
    return {
      'summary': f['summary'] ?? '',
      'status': status?['id']?.toString() ?? status?['name'] ?? '',
      'statusName': status?['name'],
      'assignee': assignee?['name'] ?? assignee?['accountId'],
      'type': type?['id']?.toString() ?? type?['name'],
      'typeName': type?['name'],
      'sprint': sprints.isEmpty
          ? null
          : {'id': sprints.last['id'], 'name': sprints.last['name']},
      'labels': [
        for (final l in f['labels'] as List<dynamic>? ?? const <dynamic>[])
          if (l != config.label) '$l',
      ]..sort(),
      'description': hash(f['description'] ?? ''),
      'acceptanceCriteria': ac == null ? null : hash(f[ac] ?? ''),
      if (kind == ItemKind.ticket && epicLink != null) 'epicLink': f[epicLink],
    };
  }

  /// The sprints of [issue] with id, name and state; Jira Data Center
  /// sends each as a string, newer servers as an object.
  List<JiraJson> sprintsOf(JiraJson issue) {
    final field = config.sprintField;
    final f = issue['fields'] as JiraJson;
    final raw = field == null ? null : f[field] as List<dynamic>?;
    return [
      for (final s in raw ?? const <dynamic>[])
        if (s is Map)
          {'id': s['id'], 'name': s['name'], 'state': s['state']}
        else
          {
            'id': int.tryParse(RegExp(r'id=(\d+)').firstMatch('$s')?[1] ?? ''),
            'name': RegExp(r'name=([^,\]]*)').firstMatch('$s')?[1],
            'state': RegExp(r'state=([^,\]]*)').firstMatch('$s')?[1],
          },
    ];
  }

  /// The hash of a [snapshot]: a sprint counts by its id, so a renamed or
  /// started sprint changes nothing; the names of the status and of the
  /// issue type do not count, so the language of the user changes nothing.
  String snapshotHash(JiraJson snapshot) => hash(
    {...snapshot, 'sprint': _sprintId(snapshot)}
      ..remove('statusName')
      ..remove('typeName'),
  );

  /// The labels the row Labels of [item] names, comma-separated, without
  /// links and backticks; none for an empty cell or a placeholder such as
  /// "offen". The label of the repo is not among them.
  List<String> labelsOf(PlanItem item) => {
    for (final l in (_cell(item.status[config.labelsRow]) ?? '').split(','))
      l.replaceAll('`', '').trim(),
  }.where((l) => l.isNotEmpty && l != config.label).toList();

  /// The issue fields [item] fills.
  JiraJson issueFields(PlanItem item) {
    String? link(String target) => repo.link(item.file, target);
    // What holds only placeholders says nothing and is left out
    String wiki(String? md) => markup.toWiki(
      markup.withoutPlaceholders(md ?? '', config.placeholders),
      link,
      project: config.project,
    );
    final description = <String>[
      for (final name in config.descriptionSections(item.kind))
        if (wiki(item.sections[name]) case final text when text.isNotEmpty) ...[
          'h2. $name',
          '',
          text,
          '',
        ],
      '----',
      config.footer.replaceFirst(
        '{link}',
        '[${item.basename}|${repo.link(item.file)}]',
      ),
    ].join('\n');
    final fields = <String, dynamic>{
      'summary': item.title,
      'description': description,
      // Exactly these: a label that left the file leaves the issue
      'labels': [config.label, ...labelsOf(item)],
    };
    final ac = wiki(item.sections[config.acceptanceCriteriaSection]);
    final acField = config.acceptanceCriteriaField;
    if (acField != null) {
      fields[acField] = ac;
    } else if (ac.isNotEmpty) {
      fields['description'] =
          'h2. ${config.acceptanceCriteriaSection}\n\n$ac\n\n$description';
    }
    // No lead clears the assignee; a lead without a Jira name leaves it
    final lead = _lead(item);
    final jiraName = lead == null ? null : repo.people[lead];
    if (jiraName != null) {
      fields['assignee'] = {'name': jiraName};
    } else if (lead == null) {
      fields['assignee'] = null;
    }
    final estimateField = config.estimateField;
    if (estimateField != null) {
      final raw = item.status[config.estimateRow] ?? '';
      final n = double.tryParse(
        RegExp(r'^\s*[\d.]+').firstMatch(raw.replaceFirst(',', '.'))?[0] ?? '',
      );
      if (n != null) fields[estimateField] = n;
    }
    final epicName = config.epicNameField;
    final epicLink = config.epicLinkField;
    if (item.kind == ItemKind.epic && epicName != null) {
      fields[epicName] = item.title;
    }
    if (item.kind == ItemKind.ticket && epicLink != null) {
      fields[epicLink] = _epicKey(item);
    }
    return fields;
  }

  /// The project management repo.
  final PmRepo repo;

  /// The Jira server.
  final JiraClient jira;

  /// Tells the branch of the repo, whether it is pushed and what is not
  /// committed.
  final RepoGit git;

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
  JiraState _state(PlanItem item, JiraJson? property, JiraJson snap) {
    final last = _targetStatus(item)?.last;
    if (_isDone(item) &&
        last != null &&
        (last == snap['status'] || last == snap['statusName'])) {
      return JiraState.closed;
    }
    if (property == null) return JiraState.notLinkedYet;
    final repoChanged = property['repoHash'] != hash(item.text);
    final jiraHash = property['jiraHash'];
    final jiraChanged =
        jiraHash != snapshotHash(snap) && jiraHash != _legacyHash(snap);
    if (repoChanged && jiraChanged) return JiraState.conflict;
    if (repoChanged) return JiraState.changedInRepo;
    if (jiraChanged) return JiraState.changedInJira;
    return JiraState.inSync;
  }

  // ...........................................................................
  /// The hash of [snapshot] as the sync computed it up to 0.3.4, when a
  /// snapshot held the names of the status and of the issue type: an
  /// issue synced back then is still in sync.
  String _legacyHash(JiraJson snapshot) => snapshotHash({
    ...snapshot,
    'status': snapshot['statusName'] ?? '',
    'type': snapshot['typeName'],
  });

  // ...........................................................................
  /// Whether the status of [item] is one of the finished ones.
  bool _isDone(PlanItem item) =>
      config.done.contains(item.status[config.statusRow]);

  // ...........................................................................
  bool _mayPush(JiraEntry e, bool isResolved) {
    if (e.wrongType != null) {
      ggLog(
        '✗ ${e.describe()} — move the issue to the type ${e.expectedType} '
        'in Jira first',
      );
      return false;
    }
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
    for (final label in labelsOf(e.item!)) {
      if (!label.contains(RegExp(r'\s'))) continue;
      ggLog(
        '✗ ${e.describe()} — the label "$label" holds whitespace, which '
        'Jira labels cannot; write it as '
        '${label.toLowerCase().replaceAll(RegExp(r'\s+'), '-')}',
      );
      return false;
    }
    return true;
  }

  // ...........................................................................
  /// Sends [e]; returns its key and the item as sent.
  Future<(String, PlanItem)> _send(JiraEntry e, {required bool create}) async {
    // An earlier create of this push may have rewritten its links
    var item = repo.readItem(e.item!.file);
    var key = item.key;
    if (create) {
      final epicName = config.epicNameField;
      final fields = <String, dynamic>{
        'project': {'key': config.project},
        'issuetype': _typeRef(config.issueType(item.kind)),
        'summary': item.title,
        'labels': [config.label, ...labelsOf(item)],
        if (item.kind == ItemKind.epic && epicName != null)
          epicName: item.title,
      };
      final created =
          await jira.call('POST', '/issue', {'fields': fields}) as JiraJson;
      key = created['key'] as String;
      item = repo.readItem(_renumber(item, key));
    }
    final notes = await _sendItem(item, key!);
    ggLog(
      '✓ ${create ? 'created' : 'updated'} $key ${item.kind.name} '
      '${item.basename}${_notes(notes)}',
    );
    return (key, item);
  }

  /// ` (sprint A → B)` when the ticket of [e] names another sprint than
  /// its issue is in, else empty; B is the backlog when it names that and
  /// its issue is in an active or future sprint A.
  String _sprintChange(JiraEntry e) {
    final name = e.kind == ItemKind.ticket ? _repoSprint(e.item!) : null;
    if (_isBacklog(name)) {
      final open = e.issue == null
          ? const <JiraJson>[]
          : sprintsOf(e.issue!).where(_isOpen);
      return open.isEmpty ? '' : ' (sprint ${_sprintName(open.last)} → $name)';
    }
    final now = _sprintName(e.snapshot?['sprint']);
    if (name == null ||
        name.replaceFirst(_sprintPrefix, '').toLowerCase() ==
            now?.toLowerCase()) {
      return '';
    }
    return ' (sprint ${now ?? '—'} → $name)';
  }

  String _notes(List<String> notes) =>
      notes.isEmpty ? '' : ' (${notes.join('; ')})';

  // ...........................................................................
  /// Sends the fields, sprint, status and link of [item]; returns notes.
  Future<List<String>> _sendItem(PlanItem item, String key) async {
    final fields = issueFields(item);
    final refused = await _putFields(key, fields);
    final notes = <String>[
      ...refused,
      if (config.epicLinkField case final f?
          when item.epicFile != null && fields[f] == null)
        'no Jira key for the epic ${item.epicFile}, so no epic link',
      ...await _putSprint(item, key),
    ];
    // The link goes first: a closed issue may take no changes any more
    await jira.call('POST', '/issue/$key/remotelink', {
      'globalId': 'pm-repo:${config.label}:$key',
      'object': {
        'url': repo.link(item.file),
        'title': '${config.label}: ${item.basename}',
      },
    });
    final target = _targetStatus(item);
    // A lead without a Jira name leaves the assignee as it is: remember
    // it, because a workflow may assign the issue to whoever moves it
    final keepsAssignee = target != null && !fields.containsKey('assignee');
    final assigneeBefore = keepsAssignee
        ? ((await jira.issue(key))!['fields'] as JiraJson)['assignee']
              as JiraJson?
        : null;
    final moved = target == null || await jira.transitionTo(key, target);
    if (!moved) {
      notes.add(
        'Jira offers no way to "${target.last}"; move it in Jira, or give '
        'its path in "statuses" of jira.jsonc',
      );
    }
    try {
      // A workflow may assign the issue to whoever moves it; the lead wins
      if (target != null && fields.containsKey('assignee')) {
        notes.addAll(await _putFields(key, {'assignee': fields['assignee']}));
      } else if (keepsAssignee) {
        notes.addAll(
          await _putFields(key, {
            'assignee': assigneeBefore == null
                ? null
                : {'name': assigneeBefore['name']},
          }),
        );
      }
      final snap = snapshot((await jira.issue(key))!, item.kind);
      await jira.setProperty(key, {
        'repo': config.repoUrl,
        'path': item.file,
        'branch': _branch ?? config.repoBranch,
        'repoHash': hash(item.text),
        'jiraHash': snapshotHash(snap),
        'jira': snap,
        'syncedAt': DateTime.now().toUtc().toIso8601String(),
      });
    } on JiraException catch (e) {
      // The move closed the issue, and its workflow makes it read-only
      if (e.status != 403 || !moved || !_isDone(item)) rethrow;
      notes.add('closed in Jira; it takes no further changes');
    }
    return notes;
  }

  // ...........................................................................
  /// Sets [fields] of the issue [key]. Fields Jira refuses for the issue,
  /// e.g. the assignee of a closed one, are left out and named in a note.
  Future<List<String>> _putFields(String key, JiraJson fields) async {
    try {
      await jira.call('PUT', '/issue/$key', {'fields': fields});
      return const [];
    } on JiraException catch (e) {
      final refused = e.refusedFields.keys.where(fields.containsKey).toList();
      if (refused.isEmpty) rethrow;
      final rest = {...fields}..removeWhere((k, _) => refused.contains(k));
      if (rest.isNotEmpty) {
        await jira.call('PUT', '/issue/$key', {'fields': rest});
      }
      return ['Jira does not take ${refused.join(', ')} for this issue'];
    }
  }

  // ...........................................................................
  /// Puts the ticket [item] into the sprint its row Sprint names when that
  /// sprint is active or future on the board of jira.jsonc; else, when the
  /// issue is in no active or future sprint, into the sprint of
  /// jira.jsonc. A ticket that names the backlog goes into none, and is
  /// taken out of an active or future one. Creates no sprint. Returns
  /// notes.
  Future<List<String>> _putSprint(PlanItem item, String key) async {
    final field = config.sprintField;
    if (item.kind != ItemKind.ticket || field == null) return const [];
    Future<void> put(Object? sprint) => jira.call('PUT', '/issue/$key', {
      'fields': {field: sprint},
    });
    final open = sprintsOf((await jira.issue(key))!).where(_isOpen).toList();
    final notes = <String>[];
    final name = _repoSprint(item);
    if (_isBacklog(name)) {
      if (open.isEmpty) return const [];
      await put(null);
      return const ['moved to the backlog'];
    }
    final board = config.board;
    if (name != null && board == null) {
      notes.add('set "board" in jira.jsonc to plan by sprint name');
    } else if (name != null) {
      final found = _findSprint(
        await (_boardSprints ??= jira.sprints(board!)),
        name,
      );
      if (found == null) {
        notes.add(
          'sprint "$name" does not exist in Jira; no sprint is created',
        );
      } else if (!_isOpen(found)) {
        notes.add('sprint "$name" is not open in Jira');
      } else {
        if (open.any((s) => s['id'] == found['id'])) return const [];
        await put(found['id']);
        return ['sprint $name set'];
      }
    }
    final sprint = config.sprint;
    // A finished ticket is not planned into the sprint the team plans from
    if (open.isNotEmpty || sprint == null || _isDone(item)) return notes;
    await put(sprint);
    return [...notes, 'sprint $sprint set'];
  }

  /// The branch the push runs on; `null` before a push.
  String? _branch;

  /// The sprints of the board, read once per sync.
  Future<List<JiraJson>>? _boardSprints;

  bool _isOpen(JiraJson sprint) =>
      const ['ACTIVE', 'FUTURE'].contains('${sprint['state']}'.toUpperCase());

  /// The sprint of [sprints] called [name], exact before any case; a
  /// leading "Sprint" counts on neither side. An open one comes first.
  JiraJson? _findSprint(List<JiraJson> sprints, String name) {
    String bare(Object? n) => '$n'.replaceFirst(_sprintPrefix, '');
    final wanted = bare(name);
    var matches = sprints.where((s) => bare(s['name']) == wanted).toList();
    if (matches.isEmpty) {
      matches = sprints
          .where((s) => bare(s['name']).toLowerCase() == wanted.toLowerCase())
          .toList();
    }
    return matches.where(_isOpen).firstOrNull ?? matches.firstOrNull;
  }

  /// The sprint the row Sprint of [item] names, before the first comma;
  /// `null` when it names none.
  String? _repoSprint(PlanItem item) =>
      _cell(item.status[config.sprintRow], beforeComma: true);

  /// Whether [sprint], as [_repoSprint] gives it, is one of the words of
  /// jira.jsonc for the backlog, in any case.
  bool _isBacklog(String? sprint) =>
      sprint != null &&
      config.backlog.any((w) => w.toLowerCase() == sprint.toLowerCase());

  // ...........................................................................
  /// The Jira key of the epic the ticket [item] contributes to; `null`
  /// when it names none or the epic has no key yet.
  String? _epicKey(PlanItem item) {
    final name = item.epicFile;
    if (name == null) return null;
    final file = '${repo.dir(ItemKind.epic)}/$name';
    return repo.exists(file) ? repo.readItem(file).key : null;
  }

  // ...........................................................................
  /// Gives a new item the key Jira gave it: file name, title line, row
  /// Jira and every link to it, in every language.
  String _renumber(PlanItem item, String key) {
    final newBase = item.basenameFor(key);
    final browse = '${config.baseUrl}/browse/$key';
    for (final file in repo.copies(item)) {
      var text = repo
          .read(file)
          .replaceFirst(RegExp(r'^# [^:]+: '), '# $key: ');
      text =
          putStatusField(
            text,
            config.jiraRow,
            '[$key]($browse)',
            section: config.statusSection,
            before: config.statusRow,
          ) ??
          text;
      repo
        ..write(file, text)
        ..rename(file, newBase);
    }
    final num = RegExp.escape(item.number);
    final old = RegExp.escape(item.basename);
    for (final file in repo.markdownFiles()) {
      final text = repo.read(file);
      if (!text.contains(item.basename)) continue;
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
          .replaceAll(item.basename, newBase);
      repo.write(file, next);
    }
    return '${repo.dir(item.kind)}/$newBase';
  }

  // ...........................................................................
  String? _lead(PlanItem item) => _cell(item.status[config.leadRow]);

  /// The text of the status cell [raw] without links, with [beforeComma]
  /// only what comes before the first comma; `null` for an empty cell or
  /// a placeholder such as "offen".
  String? _cell(String? raw, {bool beforeComma = false}) {
    var v = (raw ?? '').replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]*\)'),
      (m) => m[1]!,
    );
    if (beforeComma) v = v.split(',').first;
    v = v.trim();
    final none = RegExp(r'^(offen|open|n\. ?n\.|-)$', caseSensitive: false);
    return v.isEmpty || none.hasMatch(v) ? null : v;
  }

  // ...........................................................................
  /// The issue [type] of `jira.jsonc` as Jira takes it: an id or a name.
  JiraJson _typeRef(String type) =>
      JiraClient.isId(type) ? {'id': type} : {'name': type};

  // ...........................................................................
  /// The Jira statuses to walk to for the status of [item].
  List<String>? _targetStatus(PlanItem item) {
    final value = item.status[config.statusRow];
    return value == null ? null : config.statuses[value];
  }

  // ...........................................................................
  /// Compares [item] with its issue; [byKey] holds the issues already
  /// read, and loses the one of [item].
  Future<JiraEntry> _entry(PlanItem item, Map<Object?, JiraJson> byKey) async {
    final key = item.key;
    final kind = item.kind;
    if (key == null) {
      return JiraEntry(state: JiraState.newInRepo, kind: kind, item: item);
    }
    final known = byKey.remove(key);
    final [issue, property] = await Future.wait([
      known == null ? jira.issue(key) : Future.value(known),
      jira.property(key),
    ]);
    if (issue == null) {
      return JiraEntry(state: JiraState.missingInJira, kind: kind, item: item);
    }
    final snap = snapshot(issue, kind);
    return JiraEntry(
      state: _state(item, property, snap),
      kind: kind,
      item: item,
      issue: issue,
      property: property,
      snapshot: snap,
      expectedType: config.issueType(kind),
    );
  }

  // ...........................................................................
  /// The entry of [issue], which has the label of the repo and no file,
  /// with the repo on [branch]: on a branch when its issue property names
  /// another branch and a file that is in no language of this tree, else
  /// new in Jira.
  Future<JiraEntry> _alone(JiraJson issue, String branch) async {
    final f = issue['fields'] as JiraJson;
    final type = f['issuetype'] as JiraJson?;
    final kind = JiraClient.names(config.epicIssueType, type)
        ? ItemKind.epic
        : ItemKind.ticket;
    final property = await jira.property(issue['key'] as String);
    final from = property?['branch'];
    final path = property?['path'];
    final elsewhere =
        from is String && from != branch && path is String && !_inTree(path);
    return JiraEntry(
      state: elsewhere ? JiraState.onBranch : JiraState.newInJira,
      kind: kind,
      issue: issue,
      property: property,
      snapshot: snapshot(issue, kind),
    );
  }

  /// Whether [path] of an issue property, e.g. `pm/de/2026-Q4/epics/a.md`,
  /// exists in the tree, in the language it names or in another one.
  bool _inTree(String path) {
    final parts = p.posix.split(path);
    if (parts.length < 3 || parts.first != 'pm') return repo.exists(path);
    return repo.languages.any(
      (lang) => repo.exists(p.posix.joinAll(['pm', lang, ...parts.skip(2)])),
    );
  }

  // ...........................................................................
  List<String> _changesInJira(JiraEntry e) {
    final before = e.previous;
    final now = e.snapshot!;
    return [
      for (final k in ['summary', 'status', 'assignee', 'type', 'epicLink'])
        if (_held(before, k) != _held(now, k, as: before)) k,
      if (_sprintId(before) != _sprintId(now)) 'sprint',
      if (_labels(before) != _labels(now)) 'labels',
      if (before['description'] != now['description']) 'description',
      if (config.acceptanceCriteriaField != null &&
          before['acceptanceCriteria'] != now['acceptanceCriteria'])
        'acceptanceCriteria',
    ];
  }

  /// What [snapshot] holds for [k], in the shape of the snapshot [as]:
  /// one of up to 0.3.4 holds the names of the status and of the issue
  /// type, not their ids.
  Object? _held(JiraJson snapshot, String k, {JiraJson? as}) =>
      _named.contains(k) && !(as ?? snapshot).containsKey('${k}Name')
      ? _name(snapshot, k)
      : snapshot[k];

  /// The name of the status or issue type [k] of [snapshot] for printing;
  /// what it holds for [k] when it knows no name.
  Object? _name(JiraJson snapshot, String k) =>
      snapshot['${k}Name'] ?? snapshot[k];

  /// The entries of a snapshot that come with a name beside their id.
  static const _named = ['status', 'type'];

  Object? _sprintId(JiraJson snapshot) => (snapshot['sprint'] as Map?)?['id'];

  /// The labels of [snapshot] as they are printed; `null` without any, as
  /// in a snapshot of before the labels were synced.
  String? _labels(JiraJson snapshot) {
    final labels = snapshot['labels'] as List<dynamic>? ?? const <dynamic>[];
    return labels.isEmpty ? null : labels.join(', ');
  }

  String? _sprintName(Object? sprint) =>
      ((sprint as Map?)?['name'] as String?)?.replaceFirst(_sprintPrefix, '');

  static final _sprintPrefix = RegExp(r'^Sprint\s+', caseSensitive: false);

  // ...........................................................................
  void _printNewIssue(JiraEntry e) {
    final f = e.issue!['fields'] as JiraJson;
    final s = e.snapshot!;
    ggLog('  summary: ${f['summary']}');
    ggLog(
      '  type: ${_name(s, 'type') ?? '—'}, '
      'status: ${_name(s, 'status')}, assignee: ${s['assignee'] ?? '—'}, '
      'sprint: ${_sprintName(s['sprint']) ?? '—'}, '
      'labels: ${_labels(s) ?? '—'}',
    );
    _printIssueText(e, const ['description', 'acceptanceCriteria']);
  }

  // ...........................................................................
  void _printChanges(JiraEntry e, List<String> changes) {
    final before = e.previous;
    for (final c in changes) {
      const shown = ['summary', 'status', 'assignee', 'type', 'epicLink'];
      const named = ['sprint', 'labels'];
      if (!shown.contains(c) && !named.contains(c)) continue;
      Object? show(JiraJson s) => switch (c) {
        'sprint' => _sprintName(s[c]),
        'labels' => _labels(s),
        'status' || 'type' => _name(s, c),
        _ => s[c],
      };
      ggLog('  $c: ${show(before) ?? '—'} → ${show(e.snapshot!) ?? '—'}');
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
  /// Takes over sprint, lead and labels from Jira into every language
  /// copy, and appends the labels no label catalogue knows to it. A
  /// ticket that names a sprint and whose issue is in none any more gets
  /// the first word of jira.jsonc for the backlog.
  void _takeOver(JiraEntry e, List<String> changes, Map<String, String> leads) {
    final s = e.snapshot!;
    final sprint = changes.contains('sprint')
        ? _sprintName(s['sprint']) ?? _backlogFor(e)
        : null;
    final lead = changes.contains('assignee') ? leads[s['assignee']] : null;
    final labels = changes.contains('labels')
        ? (s['labels'] as List<dynamic>).cast<String>()
        : null;
    final taken = [
      if (sprint != null) 'sprint',
      if (lead != null) 'lead',
      if (labels != null) 'labels',
    ];
    if (taken.isEmpty) return;
    var written = 0;
    for (final file in repo.copies(e.item!)) {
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
        // Keep what follows the sprint, e.g. ", primary epic"
        final old = statusTable(text)[config.sprintRow] ?? '';
        final comma = old.indexOf(',');
        set(
          config.sprintRow,
          '$sprint${comma < 0 ? '' : old.substring(comma)}',
        );
      }
      if (lead != null) set(config.leadRow, lead);
      // No row is added for no labels
      final row = config.labelsRow;
      if (labels != null &&
          (labels.isNotEmpty || statusTable(text).containsKey(row))) {
        final next = putStatusField(
          text,
          row,
          labels.join(', '),
          section: config.statusSection,
          after: config.statusRow,
        );
        if (next == null) {
          ggLog('  ✗ $file has no status table for the row "$row:"');
        } else {
          text = next;
        }
      }
      if (text == before) continue;
      repo.write(file, text);
      written++;
    }
    final last = taken.removeLast();
    final what = [if (taken.isNotEmpty) taken.join(', '), last].join(' and ');
    ggLog('  ✓ took over $what into $written file(s)');
    for (final label in labels ?? const <String>[]) {
      var added = false;
      for (final lang in repo.languages) {
        added = repo.addLabel(label, lang) || added;
      }
      if (added) ggLog('  ✓ added label $label to labels.md');
    }
  }

  // ...........................................................................
  /// The word for the backlog when the ticket of [e] names a sprint and
  /// its issue is in none any more, else `null`.
  String? _backlogFor(JiraEntry e) {
    final name = e.kind == ItemKind.ticket ? _repoSprint(e.item!) : null;
    return name == null || _isBacklog(name) ? null : config.backlog.firstOrNull;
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

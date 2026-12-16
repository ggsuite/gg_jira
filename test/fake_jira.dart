// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// A Jira server that keeps its issues in memory and speaks the part of
/// the REST API v2 the sync uses. Answers 401 unless the token is
/// `secret`. Custom fields: 100 acceptance criteria, 200 sprint, 300 Epic
/// Name — required on a new epic, as in Jira Data Center —, 400 Epic Link.
/// Speaks the sprint listing of the Agile REST API for the boards of
/// [boards]. Keeps the status and the issue type of an issue by their
/// names and answers them as Jira does, with their ids of [statusIds] and
/// [typeIds] and the names in the language of [translate].
class FakeJira {
  late HttpServer _server;
  final issues = <String, Map<String, dynamic>>{};
  final properties = <String, Map<String, dynamic>>{};
  final remoteLinks = <String, Map<String, Map<String, dynamic>>>{};
  final requests = <String>[];

  /// The fields of each create, in order.
  final created = <Map<String, dynamic>>[];

  /// The statuses in which an issue takes no changes at all, like a
  /// workflow that makes closed issues read-only.
  final readOnlyStatuses = <String>{};

  /// The fields an issue in a status refuses, like a screen of a closed
  /// issue that does not hold the assignee: status name -> field names.
  final lockedFields = <String, Set<String>>{};

  /// The user a transition assigns the issue to, like a workflow post
  /// function that assigns the issue to whoever moves it; `null`: none.
  Map<String, dynamic>? assignOnTransition;

  /// The sprints of each agile board, as the Agile REST API lists them.
  final boards = <int, List<Map<String, dynamic>>>{
    313: [
      {'id': 30, 'name': 'Sprint ABC-2026-45/46', 'state': 'closed'},
      {'id': 50, 'name': 'Sprint ABC-2026-49/50', 'state': 'active'},
      {'id': 42, 'name': 'MM', 'state': 'future'},
      {'id': 51, 'name': 'Sprint ABC-2026-51/52', 'state': 'future'},
      {'id': 52, 'name': 'Sprint Abc-2026-53/54', 'state': 'future'},
    ],
  };

  /// The issue and sprint id of each issue put into a sprint, in order.
  final sprintPuts = <String>[];

  /// The issues taken out of their sprints, in order.
  final sprintClears = <String>[];

  /// How many sprints a page of the sprint listing holds at most.
  var sprintPageSize = 2;
  var _next = 10;

  /// The id of each status; the same for every user.
  static const statusIds = {
    'Eingegangen': '10210',
    'In Progress': '3',
    'Done': '10211',
    'Codereview': '10010',
  };

  /// The id of each issue type; the same for every user.
  static const typeIds = {'Epic': '10000', 'Story': '10001', 'Bug': '1'};

  /// The names of statuses and issue types in the language of the user
  /// who asks, e.g. `{'Eingegangen': 'To Do'}`; Jira translates them per
  /// user. Empty: the names as they are kept.
  var translate = <String, String>{};

  /// The status or issue type [name] of [ids] as Jira answers it.
  Map<String, dynamic> _ref(Map<String, String> ids, Object? name) => {
    'id': ids[name],
    'name': translate[name] ?? name,
  };

  /// [issue] as Jira answers it: status and issue type with id and name.
  Map<String, dynamic> _answer(Map<String, dynamic> issue) {
    final f = issue['fields'] as Map<String, dynamic>;
    return {
      ...issue,
      'fields': {
        ...f,
        'status': _ref(statusIds, f['status']['name']),
        'issuetype': _ref(typeIds, f['issuetype']['name']),
      },
    };
  }

  // Eingegangen → In Progress → Done, and back
  static const _workflow = {
    'Eingegangen': ['In Progress'],
    'In Progress': ['Eingegangen', 'Done'],
    'Done': ['In Progress'],
  };

  String get url => 'http://${_server.address.host}:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close(force: true);

  Map<String, dynamic> addIssue(
    String key, {
    required String summary,
    List<String> labels = const ['sample_pm'],
    String description = '',
    String type = 'Story',
  }) {
    final issue = {
      'key': key,
      'fields': <String, dynamic>{
        'summary': summary,
        'description': description,
        'status': {'name': 'Eingegangen'},
        'assignee': null,
        'labels': labels,
        'issuetype': {'name': type},
        'customfield_100': '',
        'customfield_200': null,
        'customfield_300': null,
        'customfield_400': null,
      },
    };
    issues[key] = issue;
    return issue;
  }

  Map<String, dynamic> fields(String key) =>
      issues[key]!['fields'] as Map<String, dynamic>;

  void setSprint(String key, int id, String name, {String state = 'FUTURE'}) {
    fields(key)['customfield_200'] = [
      'com.atlassian.greenhopper.service.sprint.Sprint@1[id=$id,'
          'rapidViewId=313,state=$state,name=$name,goal=]',
    ];
  }

  Future<void> _handle(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    final path = req.uri.path.replaceFirst('/rest/api/2', '');
    final q = req.uri.queryParameters;
    requests.add('${req.method} $path');
    final res = req.response..headers.contentType = ContentType.json;

    if (req.headers.value('authorization') != 'Bearer secret') {
      res.statusCode = 401;
      return res.close();
    }
    final input = body.isEmpty ? null : jsonDecode(body);

    Future<void> send(Object? json, [int status = 200]) {
      res.statusCode = status;
      if (json != null) res.write(jsonEncode(json));
      return res.close();
    }

    final board = RegExp(r'^/rest/agile/1.0/board/(\d+)/sprint$')
        .firstMatch(path);
    if (req.method == 'GET' && board != null) {
      final sprints = boards[int.parse(board[1]!)];
      if (sprints == null) return send(null, 404);
      if (q['state'] != 'active,future,closed') {
        return send({'error': 'state ${q['state']}'}, 400);
      }
      final start = int.parse(q['startAt']!);
      final size = min(int.parse(q['maxResults']!), sprintPageSize);
      final values = sprints.skip(start).take(size).toList();
      return send({
        'startAt': start,
        'maxResults': size,
        'isLast': start + values.length >= sprints.length,
        'values': values,
      });
    }
    if (req.method == 'GET' && path == '/search') {
      final label = RegExp(r'labels = "([^"]+)"')
          .firstMatch(req.uri.queryParameters['jql']!)!
          .group(1);
      final found = issues.values
          .where((i) => (i['fields']['labels'] as List).contains(label))
          .toList();
      return send({
        'total': found.length,
        'issues': found.map(_answer).toList(),
      });
    }
    if (req.method == 'POST' && path == '/issue') {
      final f = (input as Map)['fields'] as Map;
      // An issue type goes by its name or by its id
      final named = f['issuetype'] as Map;
      final type =
          named['name'] as String? ??
          typeIds.keys.firstWhere((n) => typeIds[n] == named['id']);
      if (type == 'Epic' && f['customfield_300'] == null) {
        return send({
          'errors': {'customfield_300': 'Epic Name is required.'},
        }, 400);
      }
      final key = 'ABC-${_next++}';
      created.add(f.cast<String, dynamic>());
      addIssue(
        key,
        summary: f['summary'] as String,
        labels: (f['labels'] as List).cast<String>(),
        type: type,
      );
      fields(key)['customfield_300'] = f['customfield_300'];
      return send({'key': key, 'id': '1'}, 201);
    }

    final m = RegExp(r'^/issue/([A-Z]+-\d+)(/[a-z]+)?(/pmRepo)?$')
        .firstMatch(path);
    if (m == null) return send({'error': 'unknown $path'}, 400);
    final key = m.group(1)!;
    final sub = m.group(2);
    final issue = issues[key];
    if (issue == null) return send(null, 404);

    if (sub == null && req.method == 'GET') return send(_answer(issue));
    if (const ['PUT', 'POST'].contains(req.method) &&
        sub != '/transitions' &&
        readOnlyStatuses.contains(fields(key)['status']['name'])) {
      return send({
        'errorMessages': [
          'You do not have permission to edit issues in this project.',
        ],
        'errors': <String, String>{},
      }, 403);
    }
    if (sub == null && req.method == 'PUT') {
      final f = (input as Map)['fields'] as Map? ?? {};
      final locked = lockedFields[fields(key)['status']['name']] ?? const {};
      if (locked.contains('*')) {
        return send({
          'errorMessages': ['The issue is read only.'],
          'errors': <String, String>{},
        }, 400);
      }
      final refused = f.keys.where(locked.contains).toList();
      if (refused.isNotEmpty) {
        return send({
          'errorMessages': <String>[],
          'errors': {
            for (final k in refused)
              k:
                  "Field '$k' cannot be set. It is not on the appropriate "
                  'screen, or unknown.',
          },
        }, 400);
      }
      for (final e in f.entries) {
        if (e.key == 'customfield_200' && e.value is int) {
          final id = e.value as int;
          sprintPuts.add('$key $id');
          final s = boards.values
              .expand((b) => b)
              .firstWhere((s) => s['id'] == id);
          setSprint(
            key,
            id,
            s['name'] as String,
            state: (s['state'] as String).toUpperCase(),
          );
          continue;
        }
        if (e.key == 'customfield_200' && e.value == null) {
          sprintClears.add(key);
        }
        fields(key)[e.key as String] = e.key == 'assignee' && e.value != null
            ? {'name': (e.value as Map)['name']}
            : e.key == 'labels'
            // Jira keeps the labels of an issue sorted
            ? ((e.value as List).cast<String>().toList()..sort())
            : e.value;
      }
      return send(null, 204);
    }
    if (sub == '/properties' && req.method == 'GET') {
      final p = properties[key];
      return p == null ? send(null, 404) : send({'key': 'pmRepo', 'value': p});
    }
    if (sub == '/properties' && req.method == 'PUT') {
      properties[key] = (input as Map).cast<String, dynamic>();
      return send(null, 200);
    }
    if (sub == '/transitions' && req.method == 'GET') {
      final from = fields(key)['status']['name'] as String;
      return send({
        'transitions': [
          for (final to in _workflow[from]!)
            {'id': to, 'name': 'to $to', 'to': _ref(statusIds, to)},
        ],
      });
    }
    if (sub == '/transitions' && req.method == 'POST') {
      fields(key)['status'] = {'name': (input as Map)['transition']['id']};
      if (assignOnTransition case final user?) fields(key)['assignee'] = user;
      return send(null, 204);
    }
    if (sub == '/remotelink' && req.method == 'POST') {
      final map = (input as Map).cast<String, dynamic>();
      remoteLinks.putIfAbsent(key, () => {})[map['globalId'] as String] = map;
      return send({'id': 1}, 201);
    }
    return send({'error': 'unknown ${req.method} $path'}, 400);
  }
}

/// The sample project management repo the tests work on.
const sampleRepo = 'test/sample_folder/jira_sync/pm_repo';

/// Copies [sampleRepo] into a new temporary folder and returns it.
Directory copySampleRepo() {
  final to = Directory.systemTemp.createTempSync('gg_jira_test_');
  final from = Directory(sampleRepo);
  for (final e in from.listSync(recursive: true).whereType<File>()) {
    final rel = e.path.substring(from.path.length + 1);
    File('${to.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(e.readAsStringSync());
  }
  return to;
}

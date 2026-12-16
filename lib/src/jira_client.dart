// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'jira_config.dart';
import 'jira_exception.dart';
import 'jira_token_guide.dart';

/// A JSON object as Jira sends it.
typedef JiraJson = Map<String, dynamic>;

// #############################################################################
/// Talks to the REST API v2 of Jira Data Center or Server with a personal
/// access token.
class JiraClient {
  /// Constructor
  ///
  /// - [token] the personal access token; empty or `null` fails with the
  ///   guide that tells how to create one
  /// - [command] how the user calls the sync, for the guide
  /// - [client] sends the requests; by default `http.Client()`, which
  ///   keeps the connections open until [close]
  JiraClient({
    required this.config,
    required String? token,
    this.command = 'jira',
    http.Client? client,
  }) : _token = token ?? '',
       _client = client ?? http.Client() {
    if (_token.isEmpty) {
      throw JiraException('$jiraTokenVariable is not set.\n\n$_guide');
    }
  }

  /// A realistic instance; tests pass only what they care about.
  factory JiraClient.example({
    JiraConfig? config,
    String? token,
    http.Client? client,
  }) => JiraClient(
    config: config ?? JiraConfig.example(),
    token: token ?? 'secret',
    client: client,
  );

  /// Closes the connections to Jira.
  void close() => _client.close();

  // ...........................................................................
  /// Sends [body] with [method] to [route] below `/rest/api/2` and returns
  /// the decoded answer; `null` for an empty answer or a GET of something
  /// that does not exist.
  Future<Object?> call(String method, String route, [Object? body]) =>
      _send(method, '/rest/api/2', route, body);

  /// Sends [method] to [route] below [api], e.g. `/rest/api/2`, as [call].
  Future<Object?> _send(
    String method,
    String api,
    String route, [
    Object? body,
  ]) async {
    final request =
        http.Request(method, Uri.parse('${config.baseUrl}$api$route'))
          ..headers.addAll({
            'Authorization': 'Bearer $_token',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          });
    if (body != null) request.body = jsonEncode(body);
    final int status;
    final String text;
    try {
      final res = await http.Response.fromStream(await _client.send(request));
      status = res.statusCode;
      text = utf8.decode(res.bodyBytes, allowMalformed: true);
    } on Object catch (e) {
      throw JiraException(
        'Jira at ${config.baseUrl} is not reachable: $e. Check baseUrl in '
        'jira.jsonc and the network.',
      );
    }
    if (status == 401) {
      throw JiraException(
        'Jira rejected the token (401). Create a new personal access token '
        'and set $jiraTokenVariable.\n\n$_guide',
      );
    }
    if (status == 404 && method == 'GET') return null;
    if (status < 200 || status >= 300) {
      final shown = text.length > 400 ? text.substring(0, 400) : text;
      throw JiraException(
        'Jira answered $method $route with $status: $shown',
        status: status,
        body: text,
      );
    }
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      throw JiraException(
        'Jira answered $method $route with something else than JSON, e.g. '
        'the login page of a proxy. Check baseUrl in jira.jsonc and the '
        'token.\n\n$_guide',
      );
    }
  }

  // ...........................................................................
  /// The issue [key] with the fields the sync compares; `null` when Jira
  /// has none.
  Future<JiraJson?> issue(String key) async =>
      await call('GET', '/issue/$key?fields=$_fieldList') as JiraJson?;

  /// All issues of the project that carry the label of the repo.
  Future<List<JiraJson>> labelled() async {
    final jql = Uri.encodeQueryComponent(
      'project = "${config.project}" AND labels = "${config.label}" '
      'ORDER BY key',
    );
    final out = <JiraJson>[];
    for (var start = 0; ; start += 100) {
      final page = await call(
        'GET',
        '/search?jql=$jql&startAt=$start&maxResults=100'
            '&fields=$_fieldList',
      ) as JiraJson;
      final issues = (page['issues'] as List<dynamic>).cast<JiraJson>();
      out.addAll(issues);
      if (issues.isEmpty || start + issues.length >= (page['total'] as int)) {
        break;
      }
    }
    return out;
  }

  /// What the last sync wrote into the issue property `pmRepo` of [key].
  Future<JiraJson?> property(String key) async {
    final p = await call('GET', '/issue/$key/properties/$propertyKey');
    return (p as JiraJson?)?['value'] as JiraJson?;
  }

  /// Writes [value] into the issue property `pmRepo` of [key].
  Future<void> setProperty(String key, JiraJson value) =>
      call('PUT', '/issue/$key/properties/$propertyKey', value);

  /// Walks the issue [key] along the statuses of [path], one transition
  /// each; `false` when Jira does not offer a step. A status of [path] is
  /// its id or its name, see [names].
  Future<bool> transitionTo(String key, List<String> path) async {
    final issue = await call('GET', '/issue/$key?fields=status') as JiraJson;
    final current = (issue['fields'] as JiraJson)['status'] as JiraJson?;
    final at = path.lastIndexWhere((s) => names(s, current));
    for (final target in path.skip(at + 1)) {
      final answer = await call('GET', '/issue/$key/transitions') as JiraJson;
      final transition = (answer['transitions'] as List<dynamic>)
          .cast<JiraJson>()
          .where((t) => names(target, t['to'] as JiraJson?))
          .firstOrNull;
      if (transition == null) return false;
      await call('POST', '/issue/$key/transitions', {
        'transition': {'id': transition['id']},
      });
    }
    return true;
  }

  /// Whether [value] of `jira.jsonc` names the status or issue type [ref]
  /// of Jira: by its id, which is the same for every user, or by its
  /// name, which Jira translates into the language of the user.
  static bool names(String value, JiraJson? ref) =>
      ref != null && (value == ref['id']?.toString() || value == ref['name']);

  /// Whether [value] of `jira.jsonc` is an id: nothing but digits.
  static bool isId(String value) => _digits.hasMatch(value);

  /// The sprints of the agile [board] in every state, as the Agile REST
  /// API lists them: `id`, `name` and `state`, e.g. `active`, `future`
  /// or `closed`.
  Future<List<JiraJson>> sprints(Object board) async {
    final out = <JiraJson>[];
    for (var start = 0; ;) {
      final page = await _send(
        'GET',
        '/rest/agile/1.0',
        '/board/$board/sprint?state=active,future,closed'
            '&startAt=$start&maxResults=50',
      ) as JiraJson?;
      if (page == null) {
        throw JiraException(
          'Jira knows no agile board $board. Check "board" in jira.jsonc.',
        );
      }
      final values = (page['values'] as List<dynamic>).cast<JiraJson>();
      out.addAll([
        for (final s in values)
          {'id': s['id'], 'name': s['name'], 'state': s['state']},
      ]);
      if (page['isLast'] != false || values.isEmpty) break;
      start += values.length;
    }
    return out;
  }

  /// The settings of the sync.
  final JiraConfig config;

  /// How the user calls the sync, e.g. `jira`; the guide names it.
  final String command;

  /// The issue property that holds the state of the last sync.
  static const propertyKey = 'pmRepo';

  // ######################
  // Private
  // ######################

  static final _digits = RegExp(r'^\d+$');

  final String _token;
  final http.Client _client;

  String get _guide =>
      jiraTokenGuide(baseUrl: config.baseUrl, command: command);

  // ...........................................................................
  String get _fieldList => [
    'summary',
    'description',
    'status',
    'assignee',
    'labels',
    'issuetype',
    ?config.acceptanceCriteriaField,
    ?config.sprintField,
    ?config.epicNameField,
    ?config.epicLinkField,
  ].join(',');
}

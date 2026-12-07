// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'jira_config.dart';
import 'jira_exception.dart';
import 'jira_token_guide.dart';
import 'jira_transport.dart';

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
  JiraClient({
    required this.config,
    required String? token,
    JiraTransport? transport,
  }) : _token = token ?? '',
       _transport = transport ?? JiraTransport.current {
    if (_token.isEmpty) {
      throw JiraException(
        '$jiraTokenVariable is not set.\n\n'
        '${jiraTokenGuide(baseUrl: config.baseUrl)}',
      );
    }
  }

  /// A realistic instance; tests pass only what they care about.
  factory JiraClient.example({
    JiraConfig? config,
    String? token,
    JiraTransport? transport,
  }) => JiraClient(
    config: config ?? JiraConfig.example(),
    token: token ?? 'secret',
    transport: transport,
  );

  // ...........................................................................
  /// Sends [body] with [method] to [route] below `/rest/api/2` and returns
  /// the decoded answer; `null` for an empty answer or a GET of something
  /// that does not exist.
  Future<Object?> call(String method, String route, [Object? body]) async {
    final JiraResponse res;
    try {
      res = await _transport.send(
        method: method,
        url: Uri.parse('${config.baseUrl}/rest/api/2$route'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: body == null ? null : jsonEncode(body),
      );
    } on Object catch (e) {
      throw JiraException(
        'Jira at ${config.baseUrl} is not reachable: $e. Check baseUrl in '
        'jira.jsonc and the network.',
      );
    }
    if (res.status == 401) {
      throw JiraException(
        'Jira rejected the token (401). Create a new personal access token '
        'and set $jiraTokenVariable.\n\n'
        '${jiraTokenGuide(baseUrl: config.baseUrl)}',
      );
    }
    if (res.status == 404 && method == 'GET') return null;
    if (res.status < 200 || res.status >= 300) {
      final text = res.body.length > 400
          ? res.body.substring(0, 400)
          : res.body;
      throw JiraException(
        'Jira answered $method $route with ${res.status}: '
        '$text',
      );
    }
    return res.body.isEmpty ? null : jsonDecode(res.body);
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
  /// each; `false` when Jira does not offer a step.
  Future<bool> transitionTo(String key, List<String> path) async {
    final issue = await call('GET', '/issue/$key?fields=status') as JiraJson;
    final current = (issue['fields'] as JiraJson)['status']['name'] as String;
    final at = path.lastIndexOf(current);
    for (final target in path.skip(at + 1)) {
      final answer = await call('GET', '/issue/$key/transitions') as JiraJson;
      final transition = (answer['transitions'] as List<dynamic>)
          .cast<JiraJson>()
          .where((t) => (t['to'] as JiraJson)['name'] == target)
          .firstOrNull;
      if (transition == null) return false;
      await call('POST', '/issue/$key/transitions', {
        'transition': {'id': transition['id']},
      });
    }
    return true;
  }

  /// The settings of the sync.
  final JiraConfig config;

  /// The issue property that holds the state of the last sync.
  static const propertyKey = 'pmRepo';

  // ######################
  // Private
  // ######################

  final String _token;
  final JiraTransport _transport;

  // ...........................................................................
  String get _fieldList => [
    'summary',
    'description',
    'status',
    'assignee',
    'labels',
    ?config.acceptanceCriteriaField,
    ?config.sprintField,
  ].join(',');
}

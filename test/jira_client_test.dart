// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

/// Answers every request with the next of [answers] and records it.
class _Transport extends JiraTransport {
  _Transport(this.answers);

  final List<Object> answers;
  final requests = <String>[];
  final headers = <Map<String, String>>[];

  @override
  Future<JiraResponse> send({
    required String method,
    required Uri url,
    required Map<String, String> headers,
    String? body,
  }) async {
    requests.add('$method $url${body == null ? '' : ' $body'}');
    this.headers.add(headers);
    final answer = answers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as JiraResponse;
  }
}

JiraResponse _json(Object? json, [int status = 200]) =>
    JiraResponse(status: status, body: jsonEncode(json));

const _empty = JiraResponse(status: 204, body: '');

JiraClient _client(_Transport t) => JiraClient.example(transport: t);

Matcher _fails(Object message) =>
    throwsA(isA<JiraException>().having((e) => e.message, 'message', message));

void main() {
  group('JiraClient', () {
    test('needs a token and tells how to set it up', () {
      expect(
        () => JiraClient(config: JiraConfig.example(), token: null),
        _fails(
          allOf(
            startsWith('JIRA_TOKEN is not set.'),
            contains('https://jira.example.com/secure/ViewProfile.jspa'),
          ),
        ),
      );
    });

    test(
      'sends JSON with the token as bearer and decodes the answer',
      () async {
        final t = _Transport([
          _json({'a': 1}),
          _empty,
        ]);
        final c = _client(t);
        expect(await c.call('POST', '/issue', {'x': 1}), {'a': 1});
        expect(await c.call('PUT', '/issue/ABC-1'), isNull);
        expect(t.requests, [
          'POST https://jira.example.com/rest/api/2/issue {"x":1}',
          'PUT https://jira.example.com/rest/api/2/issue/ABC-1',
        ]);
        expect(t.headers.first, {
          'Authorization': 'Bearer secret',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        });
      },
    );

    test('turns the answers of Jira into messages', () async {
      final c = _client(
        _Transport([
          Exception('offline'),
          const JiraResponse(status: 401, body: ''),
          const JiraResponse(status: 404, body: 'gone'),
          const JiraResponse(status: 404, body: 'gone'),
          JiraResponse(status: 500, body: 'x' * 500),
        ]),
      );
      await expectLater(
        c.call('GET', '/a'),
        _fails(contains('is not reachable: Exception: offline')),
      );
      await expectLater(
        c.call('GET', '/a'),
        _fails(
          allOf(
            startsWith('Jira rejected the token (401)'),
            contains('How to set up the Jira token'),
          ),
        ),
      );
      expect(await c.call('GET', '/a'), isNull);
      await expectLater(
        c.call('PUT', '/a', {}),
        _fails('Jira answered PUT /a with 404: gone'),
      );
      await expectLater(
        c.call('GET', '/a'),
        _fails('Jira answered GET /a with 500: ${'x' * 400}'),
      );
    });

    test('reads an issue with the fields the sync compares', () async {
      final t = _Transport([
        _json({'key': 'ABC-1'}),
      ]);
      expect(await _client(t).issue('ABC-1'), {'key': 'ABC-1'});
      expect(
        t.requests.single,
        endsWith(
          '/issue/ABC-1?fields=summary,description,status,assignee,labels,'
          'customfield_100,customfield_200',
        ),
      );
    });

    test('reads the labelled issues page by page', () async {
      final page1 = [
        for (var i = 0; i < 100; i++) {'key': 'ABC-$i'},
      ];
      final t = _Transport([
        _json({'total': 101, 'issues': page1}),
        _json({
          'total': 101,
          'issues': [
            {'key': 'ABC-100'},
          ],
        }),
      ]);
      final issues = await _client(t).labelled();
      expect(issues, hasLength(101));
      expect(t.requests.first, contains('jql=project+%3D+%22ABC%22+AND'));
      expect(t.requests.last, contains('startAt=100'));

      final t2 = _Transport([
        _json({'total': 5, 'issues': <Object>[]}),
      ]);
      expect(await _client(t2).labelled(), isEmpty);
    });

    test('reads and writes the issue property pmRepo', () async {
      final t = _Transport([
        const JiraResponse(status: 404, body: ''),
        _json({
          'key': 'pmRepo',
          'value': {'a': 1},
        }),
        _empty,
      ]);
      final c = _client(t);
      expect(await c.property('ABC-1'), isNull);
      expect(await c.property('ABC-1'), {'a': 1});
      await c.setProperty('ABC-1', {'b': 2});
      expect(t.requests.last, endsWith('/properties/pmRepo {"b":2}'));
    });

    group('transitionTo', () {
      JiraResponse status(String name) => _json({
        'fields': {
          'status': {'name': name},
        },
      });
      JiraResponse offers(List<String> to) => _json({
        'transitions': [
          for (final t in to)
            {
              'id': 'id-$t',
              'to': {'name': t},
            },
        ],
      });

      test('does nothing at the end of the path', () async {
        final t = _Transport([status('Done')]);
        expect(await _client(t).transitionTo('A-1', ['Doing', 'Done']), true);
        expect(t.requests, hasLength(1));
      });

      test('walks the path step by step', () async {
        final t = _Transport([
          status('Open'),
          offers(['Doing']),
          _empty,
          offers(['Open', 'Done']),
          _empty,
        ]);
        expect(await _client(t).transitionTo('A-1', ['Doing', 'Done']), true);
        expect(t.requests[2], endsWith('{"transition":{"id":"id-Doing"}}'));
        expect(t.requests[4], endsWith('{"transition":{"id":"id-Done"}}'));
      });

      test('is false when Jira offers no step', () async {
        final t = _Transport([
          status('Open'),
          offers(['Closed']),
        ]);
        expect(await _client(t).transitionTo('A-1', ['Done']), false);
      });
    });
  });
}

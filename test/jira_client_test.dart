// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:gg_jira/gg_jira.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Answers every request with the next of [answers] and records it.
class _Transport {
  _Transport(this.answers);

  final List<Object> answers;
  final requests = <String>[];
  final headers = <Map<String, String>>[];

  late final client = MockClient((request) async {
    requests.add(
      '${request.method} ${request.url}'
      '${request.body.isEmpty ? '' : ' ${request.body}'}',
    );
    headers.add(request.headers);
    final answer = answers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as http.Response;
  });
}

http.Response _json(Object? json, [int status = 200]) =>
    http.Response(jsonEncode(json), status);

http.Response _answer(int status, String body) => http.Response(body, status);

final _empty = _answer(204, '');

JiraClient _client(_Transport t) => JiraClient.example(client: t.client);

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

    test('closes its connections', () {
      final client = _Closable();
      JiraClient.example(client: client).close();
      expect(client.closed, isTrue);
    });

    test('turns the answers of Jira into messages', () async {
      final c = _client(
        _Transport([
          Exception('offline'),
          _answer(401, ''),
          _answer(404, 'gone'),
          _answer(404, 'gone'),
          _answer(500, 'x' * 500),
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

    test('tells when Jira answers with something else than JSON', () async {
      final c = JiraClient(
        config: JiraConfig.example(),
        token: 'secret',
        client: _Transport([_answer(200, '<!DOCTYPE html>')]).client,
        command: 'gg jira',
      );
      expect(c.command, 'gg jira');
      await expectLater(
        c.call('GET', '/search'),
        _fails(
          allOf(
            startsWith('Jira answered GET /search with something else'),
            contains('Check it with: gg jira status'),
          ),
        ),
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
          'issuetype,customfield_100,customfield_200,customfield_300,'
          'customfield_400',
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
        _answer(404, ''),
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

    test('reads the sprints of a board page by page', () async {
      final t = _Transport([
        _json({
          'isLast': false,
          'values': [
            {'id': 1, 'name': 'A', 'state': 'closed', 'goal': ''},
            {'id': 2, 'name': 'B', 'state': 'active'},
          ],
        }),
        _json({
          'isLast': true,
          'values': [
            {'id': 3, 'name': 'C', 'state': 'future'},
          ],
        }),
      ]);
      expect(await _client(t).sprints(313), [
        {'id': 1, 'name': 'A', 'state': 'closed'},
        {'id': 2, 'name': 'B', 'state': 'active'},
        {'id': 3, 'name': 'C', 'state': 'future'},
      ]);
      const board = 'https://jira.example.com/rest/agile/1.0/board/313';
      const url = 'GET $board/sprint?state=active,future,closed';
      expect(t.requests, [
        '$url&startAt=0&maxResults=50',
        '$url&startAt=2&maxResults=50',
      ]);

      // An empty page ends the listing, too
      final t2 = _Transport([
        _json({'isLast': false, 'values': <Object>[]}),
      ]);
      expect(await _client(t2).sprints(313), isEmpty);
    });

    test('names a board Jira does not know', () async {
      final t = _Transport([_answer(404, '')]);
      await expectLater(
        _client(t).sprints(7),
        _fails('Jira knows no agile board 7. Check "board" in jira.jsonc.'),
      );
    });

    test('names: a status or type by its id or its name', () {
      const ref = {'id': '10210', 'name': 'Eingegangen'};
      expect(JiraClient.names('10210', ref), isTrue);
      expect(JiraClient.names('Eingegangen', ref), isTrue);
      expect(JiraClient.names('To Do', ref), isFalse);
      expect(JiraClient.names('10210', {'id': 10210}), isTrue);
      expect(JiraClient.names('null', {'name': 'Open'}), isFalse);
      expect(JiraClient.names('Open', null), isFalse);
    });

    test('isId: nothing but digits', () {
      expect(JiraClient.isId('10210'), isTrue);
      expect(JiraClient.isId('3'), isTrue);
      expect(JiraClient.isId('Done'), isFalse);
      expect(JiraClient.isId('3 Done'), isFalse);
      expect(JiraClient.isId(''), isFalse);
    });

    group('transitionTo', () {
      http.Response status(String name) => _json({
        'fields': {
          'status': {'name': name},
        },
      });
      http.Response offers(List<String> to) => _json({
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

      group('with statuses that have ids', () {
        http.Response status(String id, String name) => _json({
          'fields': {
            'status': {'id': id, 'name': name},
          },
        });
        http.Response offers(Map<String, String> to) => _json({
          'transitions': [
            for (final t in to.entries)
              {
                'id': 'id-${t.key}',
                'to': {'id': t.key, 'name': t.value},
              },
          ],
        });

        test('walks a path of ids, whatever the names', () async {
          final t = _Transport([
            status('1', 'Offen'),
            offers({'3': 'In Arbeit'}),
            _empty,
            offers({'1': 'Offen', '5': 'Erledigt'}),
            _empty,
          ]);
          expect(await _client(t).transitionTo('A-1', ['3', '5']), true);
          expect(t.requests[2], endsWith('{"transition":{"id":"id-3"}}'));
          expect(t.requests[4], endsWith('{"transition":{"id":"id-5"}}'));
        });

        test('finds the current status by its id or its name', () async {
          final t = _Transport([status('3', 'In Arbeit')]);
          expect(await _client(t).transitionTo('A-1', ['1', '3']), true);
          expect(t.requests, hasLength(1));

          final t2 = _Transport([
            status('3', 'Doing'),
            offers({'5': 'Done'}),
            _empty,
          ]);
          expect(await _client(t2).transitionTo('A-1', ['Doing', '5']), true);
          expect(t2.requests[2], endsWith('{"transition":{"id":"id-5"}}'));
        });

        test('is false when the names are translated', () async {
          final t = _Transport([
            status('1', 'Offen'),
            offers({'5': 'Erledigt'}),
          ]);
          expect(await _client(t).transitionTo('A-1', ['Done']), false);
        });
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

/// A client that only remembers whether it was closed.
class _Closable extends http.BaseClient {
  var closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();

  @override
  void close() => closed = true;
}

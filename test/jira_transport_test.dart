// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

void main() {
  group('JiraResponse', () {
    test('example', () {
      final r = JiraResponse.example();
      expect(r.status, 200);
      expect(r.body, '{}');
    });
  });

  group('IoJiraTransport', () {
    test('is the default transport', () {
      expect(JiraTransport.current, isA<IoJiraTransport>());
    });

    test('sends method, headers and body and returns the answer', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        req.response
          ..statusCode = 201
          ..write('${req.method} ${req.headers.value('x-a')} $body ä');
        await req.response.close();
      });
      try {
        final url = Uri.parse('http://127.0.0.1:${server.port}/x');
        final r = await const IoJiraTransport().send(
          method: 'POST',
          url: url,
          headers: {'x-a': 'b'},
          body: 'ü',
        );
        expect(r.status, 201);
        expect(r.body, 'POST b ü ä');

        final r2 = await const IoJiraTransport().send(
          method: 'GET',
          url: url,
          headers: const {},
        );
        expect(r2.body, 'GET null  ä');
      } finally {
        await server.close(force: true);
      }
    });
  });
}

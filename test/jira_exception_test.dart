// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

void main() {
  group('JiraException', () {
    test('prints its message', () {
      expect('${JiraException.example()}', 'jira.jsonc is missing.');
      expect(JiraException.example(message: 'x').message, 'x');
    });

    test('names the fields a 400 answer refuses', () {
      const body = '{"errorMessages":[],"errors":{"assignee":"no screen"}}';
      expect(const JiraException('x', status: 400, body: body).refusedFields, {
        'assignee': 'no screen',
      });
      expect(
        const JiraException('x', status: 500, body: body).refusedFields,
        isEmpty,
      );
      expect(const JiraException('x', status: 400).refusedFields, isEmpty);
      expect(
        const JiraException('x', status: 400, body: '<html>').refusedFields,
        isEmpty,
      );
      expect(
        const JiraException('x', status: 400, body: '{}').refusedFields,
        isEmpty,
      );
    });
  });
}

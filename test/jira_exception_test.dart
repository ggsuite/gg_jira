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
  });
}

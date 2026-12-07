// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart' show expect, group, test;

void main() {
  group('GgJira', () {
    test('greets with the greeting', () {
      expect(const GgJira(greeting: 'Hi').greet('Ada'), 'Hi, Ada!');
    });

    test('example() greets with Hello', () {
      expect(GgJira.example().greet('Ada'), 'Hello, Ada!');
      expect(GgJira.example(greeting: 'Hey').greeting, 'Hey');
    });
  });
}

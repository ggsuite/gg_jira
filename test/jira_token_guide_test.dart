// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

void main() {
  group('jiraTokenGuide', () {
    test('tells how to create and set the token', () {
      final guide = jiraTokenGuide();
      expect(guide, contains('Profile → Personal Access Tokens'));
      expect(guide, contains('export JIRA_TOKEN=<token>'));
      expect(guide, contains("SetEnvironmentVariable('JIRA_TOKEN'"));
      expect(guide, contains('Never write the token into the repo'));
    });

    test('names the command the user calls', () {
      final guide = jiraTokenGuide(command: 'gg jira');
      expect(guide, contains('Check it with: gg jira status'));
      expect(jiraTokenGuide(), contains('Check it with: jira status'));
    });

    test('links the token page of a known Jira', () {
      expect(
        jiraTokenGuide(baseUrl: 'https://jira.example.com'),
        contains(
          'https://jira.example.com/secure/ViewProfile.jspa?selectedTab='
          'com.atlassian.pats.pats-plugin:jira-user-personal-access-tokens',
        ),
      );
    });
  });
}

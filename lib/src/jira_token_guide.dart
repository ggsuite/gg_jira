// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

/// The environment variable that holds the Jira token.
const jiraTokenVariable = 'JIRA_TOKEN';

/// The environment variable that replaces `baseUrl` of `jira.jsonc`.
const jiraUrlVariable = 'JIRA_URL';

/// How to create a personal access token in Jira and set it as
/// [jiraTokenVariable].
///
/// - [baseUrl] the Jira server; with it the guide links the token page
/// - [command] how the user calls the sync
String jiraTokenGuide({String? baseUrl, String command = 'jira'}) {
  final page = baseUrl == null
      ? 'your avatar (top right) → Profile → Personal Access Tokens'
      : '$baseUrl/secure/ViewProfile.jspa?selectedTab='
            'com.atlassian.pats.pats-plugin:jira-user-personal-access-tokens';
  return '''
How to set up the Jira token:

1. Open $page
2. Create token: name it, e.g. "$command", set an expiry date and copy
   the token — Jira shows it only once
3. Set it as the environment variable $jiraTokenVariable:
   - macOS, Linux: add the line
       export $jiraTokenVariable=<token>
     to ~/.zshrc (bash: ~/.bashrc), then open a new terminal
   - Windows: Settings → System → About → Advanced system settings →
     Environment Variables → New, name $jiraTokenVariable; or in PowerShell
       [Environment]::SetEnvironmentVariable('$jiraTokenVariable', '<token>', 'User')
     then open a new terminal
4. Check it with: $command status

Never write the token into the repo, a commit or a chat. The sync works
with Jira Data Center and Server; Jira Cloud is not supported.''';
}

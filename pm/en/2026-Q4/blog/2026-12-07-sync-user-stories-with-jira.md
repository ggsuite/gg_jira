<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Sync the user stories of a PM repo with Jira

## Motivation

- The stories of a project are planned as Markdown files in a project
  management repo. The stakeholders read them and plan the sprints in Jira.
- Until now a Node script inside the DNA kept both sides in step. It could
  not be tested with the Dart tools, had no version of its own and ran only
  where Node was installed.
- This package brings the sync to Dart: tested, versioned and usable from
  any command line built on `gg_args`.

## Strategy

- Port the script one to one, so the hashes it stored in Jira stay valid
  and every story synced before counts as in sync.
- Split the work into small parts: configuration, story parser, markup
  converter, Jira client and the sync itself.
- Keep the repo the source of truth: a story reaches Jira only on push, and
  nothing changed in Jira is overwritten unnoticed.
- Explain the token wherever it is missing or rejected.

## The command GgJira

- `jira status` lists what is new, changed in the repo, changed in Jira or
  changed on both sides.
- `jira pull [--write]` shows what changed in Jira; `--write` takes over
  sprint and lead into the status table of the story.
- `jira push [files] [--write]` creates and updates the issues. A new
  story gets its Jira key as number, and the links of the other stories
  are renumbered with it. `--resolved <file>` sends a story after a
  conflict was resolved by hand.
- `jira token` prints how to create a personal access token in Jira and
  how to set `JIRA_TOKEN` on macOS, Linux and Windows.
- `--repo` names the repo; the default is the current folder.

## Configuration and stories

- `jira.jsonc` at the root of the repo names the Jira URL, project, label,
  board and fields. Comments and trailing commas are allowed; commas
  inside strings are kept.
- `JIRA_URL` overrides the URL of the file; an empty value is ignored.
- `Story` reads title, sections and the status table of a story file.
- `PmRepo` lists the stories of the current quarter and reads
  `team/people.md` once to map names to Jira users.

## Markup

- `JiraMarkup.toWiki` turns quotes, lists, checkboxes, tables, links and
  inline marks into Jira wiki markup. Relative links become links to the
  file in the git remote.
- `JiraMarkup.toMarkdown` turns wiki markup and HTML from Jira back into
  Markdown, for the diff of `pull`.

## Jira client

- Every request goes through `package:http`, one client per command, closed
  at its end. A program without `dart:io` sockets supplies its own client
  with `runWithClient`.
- A rejected token, a missing token and an answer that is not JSON, from a
  login page of a proxy say, all end with the token guide.
- Other errors name the status code and at most 400 characters of the
  answer.
- At most 10 stories are read at once; issue and property of a story are
  read together.

## How changes are detected

- After each push the issue property `pmRepo` stores a hash of the file and
  a hash of the Jira side: summary, status, assignee, sprint, description
  and acceptance criteria.
- `status` compares both hashes with the current state and tells which side
  changed.

## Open Points

- Jira Data Center and Server only; Jira Cloud needs another kind of token.
- Only the stories of the current quarter are synced.
- No sprints and no epics are created; only the sprint of a new story is
  set.

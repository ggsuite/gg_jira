<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# gg_jira

English | [Deutsch](README.de.md)

[![CI](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml/badge.svg)](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml)
[![pub package](https://img.shields.io/pub/v/gg_jira.svg)](https://pub.dev/packages/gg_jira)

Syncs the epics and tickets of a project management repo with Jira in both
directions: status, pull and push over the Jira REST API.

## Motivation

The epics and tickets of a project are planned in the repo, but the
stakeholders read them and plan the sprints in Jira. `gg_jira` keeps both
sides in step: the repo stays the source of truth, nothing changed in Jira
is lost, and nothing reaches Jira unless someone sends it.

## Installation

```bash
dart pub add gg_jira
```

## Usage

`GgJira` is a command with four subcommands. Run in the repo:

```bash
jira status                        # what is new, changed or in conflict
jira pull [--write]                # what changed in Jira; --write takes over sprint, lead and labels
jira push [files] [--all] [--write] # create and update epics and tickets; --resolved <file>
jira token                         # how to create and set the Jira token
```

The items are the files of `pm/<lang>/<yyyy>-Q<n>/epics` and
`pm/<lang>/<yyyy>-Q<n>/tickets` of the newest quarter, without `000-*`.
Their first line is `# <number>: <title>`.

`push` sends only what it is told: the named files, epics or tickets, or
with `--all` every one that is new or changed in the repo, epics first.
Without files and without `--all` it sends nothing and exits with 1.
Without `--write` it only shows what it would send.

Only what is committed on the main branch or on a pushed branch goes to
Jira, so a ticket is synced as soon as its branch is pushed. When the repo
is a git work tree, `push` — the dry run too — runs on `repoBranch` of
`jira.jsonc` (default `main`) and on every other branch that is pushed: it
has an upstream that holds every commit of it. On a branch without
upstream, or with commits its upstream does not have, it stops before any
request: `Push the branch <branch> first: only what is pushed goes to
Jira.` With no branch checked out it stops with `The repo is on no branch
(detached HEAD). Check out main or a pushed branch first: only what is on
one of them goes to Jira.` A file with uncommitted changes in one of its
language copies is held back, on the main branch with `commit it first;
only what is committed goes to Jira`, on another branch with `commit and
push it first; only what is pushed goes to Jira`; the other files go on
and the push exits with 1. `status` and `pull` run on every branch. A repo
that is no git work tree is not checked.

A push that creates issues renames their files to the Jira keys. On a
branch as on the main branch these changes are uncommitted afterwards:
commit them, and on a branch push it again, before the files go to Jira
once more.

The links in Jira — in the description, the footer and the remote link —
always lead to `repoBranch`, whatever branch the push ran on: they work
once the branch is merged.

An issue remembers the branch it was pushed from. In a tree that does not
hold its file, on the main branch before the merge say, `status` shows it
as `on a branch`, with `(branch <name>)`: it is no new issue, `pull` does
not list it, and no file is to be written for it. It comes with its
branch. An issue with the label of the repo that no push created, or that
was pushed before the branch was remembered, stays `new in Jira`.

An epic or ticket that is done in the repo, its status is in `done`, and
has reached the last Jira status of its path in `statuses`, is `closed`:
it has left the sync, `pull` does not list it and `push` does not send it.
One that is done in the repo and has no Jira key yet is `new in repo` like
any other: the push creates it, moves it to that last status, and it is
`closed` from then on.
The push that closes an issue does not fail when the workflow makes the
closed issue read-only; it notes `closed in Jira; it takes no further
changes`. A field Jira refuses for an issue is left out and named.

- A new item gets its Jira key: file name, title line, row `Jira` — added
  above the row `Status` when missing — and every link in the current
  quarter and the READMEs. `004-x.md` becomes `abc-12-x.md`,
  `2026-12-05-004-x.md` becomes `2026-12-05-abc-12-x.md`
- The key of an item is its row `Jira`, else the number of its title line
  or its file name when it is a key of the project
- A ticket links its epic: the first link to `epics/<file>.md` in its
  section "Contributes to"
- A ticket goes into the sprint its row `Sprint` names — the part before
  the first comma, e.g. `ABC-2026-49/50` of `ABC-2026-49/50, primary
  story` — when that sprint is active or future on the board `board` of
  `jira.jsonc`; the name matches exactly or in any case, with or without a
  leading `Sprint`
- A ticket without a sprint, with a placeholder (`offen`, `open`, `-`,
  `n. n.`) or with a sprint that is closed or does not exist stays in its
  active or future sprint, else it goes into `sprint` of `jira.jsonc`, on
  every push. A closed or unknown sprint is noted, never created; without
  `board` the push notes that a sprint is named but not sent
- A ticket whose row `Sprint` says `Backlog` — in any case, the part
  before the first comma — is in no sprint: the push looks up no sprint,
  never puts it into `sprint` of `jira.jsonc`, and takes the issue out of
  an active or future sprint it is in, with the note
  `moved to the backlog`. `backlog` of `jira.jsonc` lists the words that
  mean the backlog, by default `Backlog`
- A finished ticket (status in `done`) does not go into `sprint` of
  `jira.jsonc`; a sprint its row names is still set when it is active or
  future
- Epics never get a sprint, and no sprint is ever created. Without
  `--write` the push shows a ticket whose sprint changes as
  `(sprint A → B)`, and one it would take out of its sprint as
  `(sprint A → Backlog)`
- An issue taken out of its sprint in Jira is `changed in Jira`:
  `pull --write` writes `Backlog`, the first word of `backlog`, into the
  row `Sprint` of a ticket that names a sprint
- The labels of an item are the comma-separated names of its row `Labels`,
  e.g. `| Labels: | devops, next-sprint |`; links and backticks around a
  name do not count, and an empty row, a missing one or a placeholder
  means none. A push makes the labels of the issue exactly these plus the
  label of the repo, which is always kept and never written into the row:
  a label that left the row leaves the issue
- Jira labels hold no whitespace: a file with such a label is refused with
  the hyphenated lower-case form to write instead, e.g. `nice-to-have`
  for `Nice to have`; the other files go on
- A label set or removed in Jira makes the issue `changed in Jira`. `pull`
  shows `labels: a, b → a, c`; `pull --write` writes the labels into the
  row `Labels` of every language copy — a missing row is added below the
  row `Status` — and appends every label the label catalogue does not
  know to the catalogue of every language. The file changed, so it is
  pushed with `--resolved`, as after a sprint or lead taken over
- The label catalogue is `pm/<lang>/<yyyy>-Q<n>/labels.md`: one heading
  `## <label>` per label, with a line of description below when wanted.
  `pull --write` only ever appends `## <label>` to it, creates it with
  the title `# Labels` when it is missing and never removes a label
- In the text sent to Jira a link whose text is an issue key of the
  project, e.g. `[ABC-12](../tickets/abc-12-x.md)`, becomes the plain key
  `ABC-12`, which Jira links itself; every other link stays a link
- What holds nothing is not sent: a section of the description, or the
  acceptance criteria, whose list items and paragraphs are all
  placeholders is left out, and so is a list item whose sub-items are all
  placeholders, e.g. `- Requirements` above `  - None assigned yet`. A
  group that also holds something else is sent whole. A placeholder is a
  text of `placeholders` in `jira.jsonc`, with or without a trailing
  period, in any case. The files are never changed by this
- A finished item (status in `done`) without Jira key is synced like any
  other new one: the push creates its issue, sets its fields and its link
  and moves it along `statuses` to its last status, which closes it
- An issue whose type does not fit the kind is refused; move it to the
  right type in Jira first

The settings are in `jira.jsonc` at the root of the repo, the personal
access token in the environment variable `JIRA_TOKEN`. Without a token,
or with one Jira rejects, every command prints the token guide.

```jsonc
{
  "baseUrl": "https://jira.example.com",
  "project": "ABC",
  "label": "my_pm",
  "repoUrl": "https://github.com/example/my_pm",
  "repoBranch": "main", // the default: the main branch, where the links in Jira lead
  "sprint": 4711, // the sprint of tickets in no active or future sprint
  "board": 313, // the agile board whose sprints tickets may name
  // The words in the row Sprint that mean "in no sprint"; the default
  "backlog": ["Backlog"],
  // The issue type of each kind, by its name (the defaults) or its id
  "issueTypes": { "epic": "Epic", "ticket": "Story" },
  // The Jira status of each status of the repo, by its id; a list is the
  // path to walk when Jira offers no direct way
  "statuses": {
    "Draft": "10210", // Eingegangen
    "in progress": "3", // In Progress
    "done": ["3", "10211"], // In Progress, then Done
  },
  // The status values of a finished item (the default): `closed` once
  // its issue is, and a finished ticket goes into no fallback sprint
  "done": ["done", "Done"],
  "fields": {
    "acceptanceCriteria": "customfield_100",
    "sprint": "customfield_200",
    "estimate": "customfield_300",
    "epicName": "customfield_400", // "Epic Name", set to the title
    "epicLink": "customfield_500", // "Epic Link" of a ticket
  },
  "sections": {
    "status": "Status",
    "acceptanceCriteria": "Acceptance criteria",
    "contributesTo": "Contributes to",
    "epic": ["Epic", "Not yet", "Tickets", "Contributes to", "Questions"],
    "ticket": [
      "Task",
      "Not yet",
      "Work steps",
      "Affected repos",
      "Contributes to",
      "Questions",
    ],
  },
  "statusFields": {
    "jira": "Jira",
    "status": "Status",
    "sprint": "Sprint",
    "lead": "Lead",
    "estimate": "Estimate",
    "labels": "Labels", // the row with the labels of the item
  }, // the defaults
  // What stands for "nothing" in a section; the default
  "placeholders": [
    "Bisher keine zugeordnet",
    "Bisher nichts benannt",
    "Bisher keine",
    "Kein Epic",
    "Keine",
    "None assigned yet",
    "None assigned so far",
    "Nothing named yet",
    "No epic",
    "None",
    "offen",
    "open",
    "-",
    "n. n.",
  ],
}
```

Give the statuses of `statuses` by their ids. Jira translates the names
of statuses and issue types into the language of each user's profile: one
user reads `Eingegangen` and `In Progress`, another `To Do` and
`In Entwicklung` for the same two statuses. A path of names moves the
issue only for users of one language; the ids are the same for everyone.
An entry of `statuses` matches a Jira status when it equals its id or its
name, so names keep working where everyone reads the same ones. The same
holds for `issueTypes`: a value of nothing but digits is an id, and a new
issue is created with it.

The ids of the statuses of each issue type are listed by
`<baseUrl>/rest/api/2/project/<project>/statuses`, the ids of the issue
types of the project by `<baseUrl>/rest/api/2/project/<project>`.

`issueType` and `sections.description` of 0.1 are refused with a hint.

The converters work on their own:

```dart
import 'package:gg_jira/gg_jira.dart';

Future<void> main() async {
  // The Markdown of an epic as it goes to Jira
  const md =
      '- [x] The list shows the first **10** runners\n'
      '- [ ] Export as `PDF`';
  print(const JiraMarkup().toWiki(md, (target) => target));
}
```

It prints:

```text
* ☑ The list shows the first *10* runners
* ☐ Export as {{PDF}}
```

## Limitations

- Jira Data Center and Server only; Jira Cloud needs another kind of token
- Only the epics and tickets of the current quarter are synced
- Creates no sprints; moves a ticket only into an active or future sprint
  of `board`, into the sprint of `jira.jsonc`, or out of its sprint into
  the backlog
- Sends only committed files, from the branch `repoBranch` or from a
  pushed branch; the check needs `git` on the path
- A link in Jira to a ticket pushed from a branch leads nowhere until the
  branch is merged
- Never removes a label from `labels.md`

## How it works

- An epic or ticket is one issue that carries the label of the repo
- The Jira side that is compared holds summary, status, assignee, issue
  type, sprint, the labels without the one of the repo, the texts and the
  epic link. Status and issue type count by their ids, so an issue one
  user synced is in sync for a user of another language; their names are
  kept beside the ids for printing only. An issue synced up to 0.3.4,
  when the names counted, stays in sync, and the next push writes the ids
- After each push the issue property `pmRepo` keeps a hash of the file and
  of the Jira side; `status` compares both to tell what changed where. It
  also keeps the path of the file and the branch of the push, by which an
  issue without file is told `on a branch` from `new in Jira`; the
  property is read for these issues only
- Every request goes through `package:http`, with one connection per
  command; a program without network in `dart:io`, compiled to
  WebAssembly say, supplies a client of its own with `runWithClient`

## Status

Before 1.0 — the API may change between minor versions.

## License

MIT — see [LICENSE](LICENSE).

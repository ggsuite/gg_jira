<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Push the sprint of a ticket to Jira

## Motivation

- Sprints flowed from Jira into the repo only: `pull --write` wrote the
  sprint of an issue into the file. A sprint planned in the file never
  reached Jira; every unplanned ticket landed in the sprint of
  `jira.jsonc`.
- The sync must not create sprints: they are planned in Jira.

## Strategy

- Find the sprint a ticket's file names by its name among the sprints of
  one agile board, read once per run through the Agile REST API.
- Move the issue only into a sprint that exists and is active or future;
  report everything else.

## What changed

- New optional `board` in `jira.jsonc`: the agile board whose sprints are
  planned.
- On push, the `Sprint` row of a ticket, the part before the first comma,
  is looked up on the board; a leading `Sprint ` is ignored.
  - Active or future: the issue moves there unless it is in it already.
  - Closed or unknown: a note says so, and no sprint is created; the
    ticket stays in its planned sprint or goes into the sprint of
    `jira.jsonc`, as before.
  - A placeholder like `offen` keeps the behaviour of before.
- The dry run shows `(sprint A → B)` for a ticket that would move.
- Epics stay in no sprint.

## Result

- Planning a ticket into a sprint works in the file and in Jira, both
  ways, and the coding agent never creates a sprint.

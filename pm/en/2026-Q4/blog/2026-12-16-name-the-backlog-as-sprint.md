<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Name the backlog as the sprint of a ticket

## Motivation

- A ticket could name a sprint, but not say "in no sprint". An empty row
  `Sprint` or a placeholder like `offen` means "not decided": the issue
  stays where it is, or lands in `sprint` of `jira.jsonc`.
- So a ticket that was deliberately put back could not leave its sprint
  from the repo, and an issue taken out of its sprint in Jira came back
  into a sprint with the next push.

## What changed

- `Backlog` in the row `Sprint` of a ticket, in any case, the part before
  the first comma, means: in no sprint.
  - No sprint is looked up on the board, and the ticket never goes into
    `sprint` of `jira.jsonc`.
  - An issue in an active or future sprint is taken out of it; the push
    notes `moved to the backlog`. An issue in none gets no request.
  - A new ticket is created without a sprint.
- New optional `backlog` in `jira.jsonc`: the words that mean the
  backlog, by default `["Backlog"]`.
- The dry run shows `(sprint A → Backlog)` for a ticket that would be
  taken out.
- `pull --write` writes `Backlog` into the row of a ticket that names a
  sprint when Jira took its issue out of every sprint. A sprint Jira
  gives the issue later comes into the row as before.
- Epics stay untouched.

## Result

- "Not planned yet" and "planned for later" are two different values of
  the row `Sprint`, and both survive a round trip through Jira.

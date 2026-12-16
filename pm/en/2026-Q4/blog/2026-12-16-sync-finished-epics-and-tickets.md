<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Sync finished epics and tickets

## Motivation

- An epic or ticket that was finished in the repo before it ever got a
  Jira key was left out of the sync: `status` did not list it and `push`
  refused its file. Work that was done never showed up in Jira.

## What changed

- A finished file without Jira key is `new in repo` like any other. The
  push creates its issue, sets the fields and the link, and moves it
  along `statuses` of `jira.jsonc` to its last status.
- With that last status reached the item is `closed` and has left the
  sync, as a finished item with a Jira key does already. A workflow that
  makes the closed issue read-only does not stop the push.
- A finished ticket does not go into `sprint` of `jira.jsonc`, the sprint
  the team plans from. A sprint its row `Sprint` names is still set when
  it is active or future.
- `done` of `jira.jsonc` now only names the status values of a finished
  item, for the state `closed` and for the sprint rule.

## Result

- Jira holds all the work of the repo, the finished part included, and
  closed issues do not fill the sprint that is planned next.
- Breaking: a `push --all --write` now also creates the finished files
  that were skipped so far.

<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Closed issues leave the sync

## Motivation

- A workflow may make a closed issue read-only. The push that closed a
  ticket then failed right after the move, when it stored what it had
  synced, and the ticket stayed "in conflict" for good.

## What changed

- New state `closed`: the file is done in the repo and the issue has
  reached the last Jira status of its path. `status` shows it, `pull`
  leaves it out, `push` does not send it.
- The push that closes an issue writes the fields and the link first,
  moves the status and then accepts that Jira refuses anything further;
  it notes "closed in Jira; it takes no further changes".

## Result

- Finished work stops showing up as changed, and a closed issue no
  longer stops a push.

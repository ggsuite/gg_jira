<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Leave out the fields Jira refuses

## Motivation

- A closed issue does not take an assignee any more: Jira answers the
  update with 400, "not on the appropriate screen". The push stopped
  there, and every file after it stayed unsent.

## What changed

- When Jira refuses single fields of an update, the push leaves them out,
  sends the rest and adds a note: "Jira does not take assignee for this
  issue".
- An answer that refuses nothing the push sent still stops the run.
- `JiraException` carries the status and the body of the answer;
  `refusedFields` reads the refused fields from it.

## Result

- Finished tickets and epics stay in sync, and one closed issue no longer
  blocks the others.

<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Tell Jira statuses apart by their id

## Motivation

- Jira Data Center translates the names of statuses and issue types into
  the language of each user's profile. For the statuses with the ids
  `10210` and `3`, one user reads `Eingegangen` and `In Progress`,
  another `To Do` and `In Entwicklung`.
- The sync knew a status only by its name:
  - A path in `statuses` of `jira.jsonc` worked for one language only.
    For everyone else no step matched, and the push noted
    `Jira offers no way to …`.
  - The snapshot of the Jira side held the name, so an issue one user had
    synced was `changed in Jira` for the other, without any change.
  - `closed` was told by the name of the last status of the path.

## What changed

- A status in a path of `statuses` may be given by its id, a string of
  digits: `"done": ["3", "10211"]`. An entry matches a Jira status when
  it equals its id or its name, so paths of names keep working.
- `issueTypes` may hold ids too. A value of nothing but digits creates
  the issue by the id of its type; the type check accepts id or name.
- The snapshot holds the status and the issue type by their ids. The
  names stand beside them as `statusName` and `typeName`, for printing
  only: `pull` still shows `status: Eingegangen → In Progress`.
- No re-sync after the upgrade: the `jiraHash` an issue got up to 0.3.4
  is still accepted, and the next push writes the new shape.
- The ids are listed by `/rest/api/2/project/<project>/statuses`.

## Result

- With ids in `jira.jsonc`, every user of the repo moves, closes and
  compares the same issues the same way, whatever language Jira speaks
  to them.
- A path or type given by name still depends on the language: give ids
  where the team does not share one.

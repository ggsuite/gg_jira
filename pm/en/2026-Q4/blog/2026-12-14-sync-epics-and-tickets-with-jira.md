<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Sync epics and tickets with Jira

## Motivation

- A project management repo now plans in epics instead of user stories:
  an epic bundles several tickets and should fit into one sprint where
  possible.
- The team plans the sprints in Jira, ticket by ticket. Syncing only the
  stories left the tickets, the actual work, outside of Jira.
- A full sync on every call is risky: it may send files nobody meant to
  send. The caller shall name what goes to Jira.

## Strategy

- Treat epics and tickets as one kind of item with two kinds, `epic` and
  `ticket`, read from `epics/` and `tickets/` of the current quarter.
- Link each ticket to its epic through the Jira field "Epic Link", taken
  from the epic the ticket names under "Contributes to".
- Never create a sprint; only assign tickets that are not planned yet to
  the sprint of `jira.jsonc`.
- Keep the repo the source of truth, as before.

## What changed

- `PlanItem` with `ItemKind` replaces `Story`. A ticket without `Jira`
  row gets one on its first push; a date-prefixed ticket keeps its date
  in the new file name, `<date>-<key>-<title>.md`.
- Epics become issues of the type `Epic` with their title as "Epic
  Name", tickets issues of the type of `issueTypes.ticket`, default
  `Story`.
- Epics are sent before tickets, so a new ticket gets the key of an epic
  created in the same push. Items whose links changed during the push are
  sent once more at its end.
- Finished items without Jira key, status in `done`, stay out.
- An issue of the wrong type, e.g. a former story that is an epic now, is
  shown and refused until it is moved in Jira.
- `jira push` sends only the named files, or with `--all` every new or
  changed item; without either it sends nothing and exits with 1.

## Sprints

```mermaid
flowchart LR
  push[push of a ticket] --> check{active or future sprint in Jira?}
  check -- yes --> keep[keep it]
  check -- no --> set[set the sprint of jira.jsonc]
```

- Epics get no sprint.

## jira.jsonc

- New: `issueTypes`, `done`, `fields.epicName`, `fields.epicLink`,
  `sections.epic`, `sections.ticket`, `sections.contributesTo`.
- `issueType` and `sections.description` are gone; the sync names their
  replacement when it finds them.

## Result

- Epics and tickets reach Jira together, linked, and unplanned tickets
  land in the sprint the team plans from.
- Issues synced before carry a snapshot without type and epic link; they
  show as "changed in Jira" once and need `--resolved`.

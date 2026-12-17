# Changelog

## Unreleased

- Keep the assignee of an issue whose lead has no Jira name, also when
the workflow assigns the issue to whoever moves its status

### Added

- The issue property `pmRepo` holds `branch`, the branch of the push
- The state `on a branch`: an issue with the label of the repo and
without file whose property names another branch than the checked-out
one and a path that is in no language of the tree. `status` shows it
with `(branch <name>)`, `pull` does not list it and `push` cannot send
it. Without property, or with one that names no branch, the issue stays
`new in Jira`
- `RepoGit.isPushed` and `RepoGit.detached`

### Changed

- Changed behaviour: `push` no longer waits for the main branch. In a git
work tree it runs on `repoBranch` as before and now also on every other
branch that is pushed, i.e. has an upstream that holds every commit of
it. On a branch without upstream or with commits its upstream does not
have it stops before any request with `Push the branch <branch> first: only what is pushed goes to Jira.`; this replaces `Only <repoBranch> goes to Jira; the repo is on <branch> …`
- With no branch checked out `push` stops with `The repo is on no branch (detached HEAD). …`
- A file with uncommitted changes is held back with `commit it first; only what is committed goes to Jira` on the main branch and with `commit and push it first; only what is pushed goes to Jira` on another branch,
no longer with `commit and merge it first; …`
- The links in Jira lead to `repoBranch` as before, also for a push from
another branch: they work once the branch is merged
- Push to Jira from a pushed branch

A ticket syncs as soon as its branch is pushed, not only from the main branch
The issue remembers its branch; status shows it as on a branch elsewhere

## 0.3.5 - 2026-12-16

### Added

- A status in a path of `statuses` in `jira.jsonc` may be given by its
id, e.g. `"done": ["3", "10211"]`; an entry matches a Jira status when
it equals its id or its name. Ids are recommended: Jira translates the
names per user, the ids are the same for everyone
- `issueTypes` may hold ids too; a value of nothing but digits creates
the issue by the id of its type

### Changed

- The snapshot of the Jira side holds the status and the issue type by
their ids, with the names beside them (`statusName`, `typeName`) for
printing; the names are not hashed, so an issue synced by one user is
no longer `changed in Jira` for a user of another language
- An issue synced up to 0.3.4 stays in sync: its `jiraHash` of the old
shape is still accepted, and the next push writes the new one
- Tell Jira statuses apart by their id

### Fixed

- The push found no way through the workflow (`Jira offers no way to …`)
and `closed` was not told for a user whose Jira language differs from
the names in `statuses`: give the statuses by their ids

## 0.3.4 - 2026-12-16

### Added

- A ticket may name the backlog as its sprint: `Backlog` in the row
`Sprint`, in any case, puts it into no sprint — no sprint is looked up,
it never goes into `sprint` of `jira.jsonc`, and the push takes its
issue out of an active or future sprint (`moved to the backlog`); the
dry run shows `(sprint A → Backlog)`
- New key `backlog` in `jira.jsonc`: the words that mean the backlog, by
default `["Backlog"]`
- `pull --write` writes `Backlog` into the row `Sprint` of a ticket that
names a sprint when Jira took its issue out of every sprint

### Changed

- Let a ticket name the backlog as its sprint

## 0.3.3 - 2026-12-16

- Breaking: finished epics and tickets without Jira key are synced too:
the push creates them and closes them in Jira; a finished ticket goes
into no fallback sprint

### Changed

- Sync finished epics and tickets too

## 0.3.2 - 2026-12-15

- An epic or ticket that is done in the repo and closed in Jira is
`closed` and leaves the sync; the push that closes an issue no longer
fails when its workflow makes the closed issue read-only

### Changed

- Let closed epics and tickets leave the sync

## 0.3.1 - 2026-12-15

- Leave out the fields Jira refuses for an issue, e.g. the assignee of a
closed one, send the rest and name them in a note, instead of stopping
the push

### Changed

- Leave out the fields Jira refuses for an issue

## 0.3.0 - 2026-12-15

### Added

- Sync labels in both directions: the row `Labels` of the status table
(`statusFields.labels`) names them, comma-separated; a push makes the
labels of the issue exactly these plus the label of the repo
- Refuse a label with whitespace and propose its hyphenated form
- Show a label set or removed in Jira with `pull`; `pull --write` writes
the labels into every language copy and appends unknown ones to the label
catalogue `labels.md` of every language
- Push only from the branch `repoBranch` and only committed files, when the
repo is a git work tree; `RepoGit` asks git
- Take the setting `placeholders` from `jira.jsonc`
- `JiraMarkup.withoutPlaceholders`, `PmRepo.labels`, `PmRepo.addLabel`,
`JiraSync.labelsOf`; `putStatusField` inserts below a row with `after`

### Changed

- Write a link whose text is an issue key of the project as the plain key
in the text sent to Jira
- Leave out sections, acceptance criteria and list groups that hold only
placeholders
- Set the labels of an issue instead of only adding the label of the repo:
a label that is not in the file is removed in Jira
- Issues synced before show `changed in Jira` once, because the snapshot
now holds the labels; pull them and push each with `--resolved`. Pull
first: a label that is only in Jira would be removed by the push
- Sync labels both ways and send only what is on main

## 0.2.2 - 2026-12-14

### Added

- Read the sprints of an agile board with `JiraClient.sprints`
- Take the setting `board` from `jira.jsonc`: the agile board whose sprints
the tickets name
- Put a ticket into the sprint its row Sprint names when the sprint is
active or future on the board; note a closed or unknown sprint and keep
the ticket in its sprint or the one of `sprint`; never create a sprint
- Show `(sprint A → B)` in the dry run of push

### Changed

- Put a ticket into the sprint its file names

## 0.2.1 - 2026-12-14

- Set the assignee again after a status transition: a Jira workflow may
assign the issue to whoever moves it, and the lead of the file wins

### Changed

- Set the assignee again after a status transition

## 0.2.0 - 2026-12-14

### Added

- Take the Jira key from the title line or the file name; insert the row
Jira into a ticket without one; keep the date of a date-prefixed ticket
- Set Epic Name on epics and Epic Link on tickets, from the first link to
an epic in "Contributes to"
- Put a ticket in no active or future sprint into the sprint of
`jira.jsonc`; epics get no sprint
- Leave out finished items without Jira key (`done`)
- Refuse an issue of another type than its kind needs
- Skip a ticket that does not parse, with a warning

### Changed

- Breaking: sync epics (`epics/`) and tickets (`tickets/`) instead of user
stories; `Story` is now `PlanItem` with `ItemKind`
- Breaking: `push` sends only the named files, or with `--all` every new or
changed epic and ticket; without either it sends nothing and exits with 1
- Breaking: `jira.jsonc` takes `issueTypes` instead of `issueType` and
`sections.epic` / `sections.ticket` instead of `sections.description`;
the old keys fail with a hint
- Breaking: the snapshot holds the issue type and the epic link, so items
synced with 0.1 show as changed in Jira once
- Sync epics and tickets with Jira

## 0.1.0 - 2026-12-07

### Added

- Add the initial version

### Changed

- Sync the user stories of a PM repo with Jira

### Fixed

- Send the requests with package:http; fix review findings

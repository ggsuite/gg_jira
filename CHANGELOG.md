# Changelog

## Unreleased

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

Read the sprints of the agile board &quot;board&quot; of jira.jsonc once per run
Set an active or future sprint named in the row Sprint; note a closed or unknown one and never create a sprint
Show (sprint A → B) in the dry run of push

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

# Changelog

## Unreleased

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

Epics become issues of the type Epic, tickets issues linked to their epic
Finished items without Jira key stay out
push takes the files or --all; without either it sends nothing
A ticket in no active or future sprint goes into the sprint of jira.jsonc
jira.jsonc: issueTypes, done, fields.epicName, fields.epicLink, sections.epic, sections.ticket, sections.contributesTo

## 0.1.0 - 2026-12-07

### Added

- Add the initial version

### Changed

- Sync the user stories of a PM repo with Jira

### Fixed

- Send the requests with package:http; fix review findings

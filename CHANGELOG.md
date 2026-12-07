# Changelog

## Unreleased

### Added

- Add the initial version

### Changed

- Sync the user stories of a PM repo with Jira

### Fixed

- Send the requests with package:http; fix review findings

Use package:http with one client per command instead of JiraTransport
Send the current text of a story whose links a create of the same push rewrote
Ignore an empty JIRA_URL; refuse files for status and pull
Report an answer that is not JSON with the token guide
Read at most 10 stories at once, issue and property together
Keep commas in strings when parsing jira.jsonc
Name the command the user calls in the token guide
Read team/people.md once; share the --repo option of all commands

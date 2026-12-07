<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# gg_jira

English | [Deutsch](README.de.md)

[![CI](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml/badge.svg)](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml)
[![pub package](https://img.shields.io/pub/v/gg_jira.svg)](https://pub.dev/packages/gg_jira)

Syncs the user stories of a project management repo with Jira in both
directions: status, pull and push over the Jira REST API.

## Motivation

The stories of a project are planned in the repo, but the stakeholders read
them and plan the sprints in Jira. `gg_jira` keeps both sides in step: the
repo stays the source of truth, nothing changed in Jira is lost, and a new
story reaches Jira only when someone sends it.

## Installation

```bash
dart pub add gg_jira
```

## Usage

`GgJira` is a command with four subcommands. Run in the repo:

```bash
jira status                  # what is new, changed or in conflict
jira pull [--write]          # what changed in Jira; --write takes over sprint and lead
jira push [files] [--write]  # create and update the stories; --resolved <file>
jira token                   # how to create and set the Jira token
```

The settings are in `jira.jsonc` at the root of the repo, the personal
access token in the environment variable `JIRA_TOKEN`. Without a token,
or with one Jira rejects, every command prints the token guide.

The converters work on their own:

```dart
import 'package:gg_jira/gg_jira.dart';

Future<void> main() async {
  // The Markdown of a story as it goes to Jira
  const md =
      '- [x] The list shows the first **10** runners\n'
      '- [ ] Export as `PDF`';
  print(const JiraMarkup().toWiki(md, (target) => target));
}
```

It prints:

```text
* ☑ The list shows the first *10* runners
* ☐ Export as {{PDF}}
```

## Limitations

- Jira Data Center and Server only; Jira Cloud needs another kind of token
- Only the stories of the current quarter are synced
- Creates no sprints and no epics; sets the sprint of a new story only

## How it works

- A story is one issue that carries the label of the repo
- After each push the issue property `pmRepo` keeps a hash of the file and
  of the Jira side; `status` compares both to tell what changed where
- Every request goes through `package:http`, with one connection per
  command; a program without network in `dart:io`, compiled to
  WebAssembly say, supplies a client of its own with `runWithClient`

## Status

Before 1.0 — the API may change between minor versions.

## License

MIT — see [LICENSE](LICENSE).

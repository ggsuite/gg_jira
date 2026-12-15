<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Sync labels and push only from the main branch

## Motivation

- Tickets are grouped by labels in the repo; Jira knew nothing of them.
- A ticket pushed from a feature branch gave Jira a link to a file the
  main branch did not have yet.
- Jira links issue keys itself, and sections that hold only "None
  assigned yet" made the descriptions longer than they had to be.

## Strategy

- Treat the row `Labels` of the status table like lead and sprint: a
  field both sides may change, compared by a snapshot.
- Check the branch and the working tree with git before anything is
  sent.
- Clean the text on its way to Jira; never change the files for it.

## What changed

- **Labels, both ways.** Push sets the labels of the issue to the labels
  of the row plus the label of the repo. A label set or removed in Jira
  makes the issue "changed in Jira"; `pull --write` writes the row in
  every language copy and appends a new label to `labels.md`. A label
  with whitespace is refused with the hyphenated name as proposal.
- **Main branch only.** `push` stops on any branch but `repoBranch`, and
  holds back a file with uncommitted changes. `status` and `pull` are
  free. Outside a git work tree the check is skipped.
- **Text.** A link whose text is an issue key of the project becomes the
  plain key. Sections and list groups that hold only a placeholder are
  left out; `placeholders` in `jira.jsonc` lists the texts.

## Result

- Labels follow the tickets to Jira and back.
- Jira only ever sees what is merged.
- Issues synced before show as "changed in Jira" once: pull first, then
  push with `--resolved`.

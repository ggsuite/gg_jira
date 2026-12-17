<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Sync from the pushed ticket branch

## Motivation

- `push` ran on the main branch only. An epic or ticket written on a
  branch reached Jira only after the merge, and only when someone then
  remembered to send it.
- Whoever writes the file is done when the branch is pushed. The merge
  often happens later and by someone else, so tickets stayed out of Jira.
- The reason for the main branch was the link: Jira should never show a
  file the main branch does not have.

## Strategy

- Send what is pushed, not only what is merged. A pushed branch is
  shared and will not change under the issue unnoticed.
- Keep the links on the main branch. They lead nowhere until the merge,
  and are right from then on without another push.
- Let the issue remember its branch, so other branches do not take it
  for an issue someone made in Jira.

## What changed

- **Push from a pushed branch.** In a git work tree `push`, the dry run
  too, runs on `repoBranch` as before, and on every other branch that
  has an upstream holding all its commits. Otherwise it stops before any
  request: `Push the branch <branch> first: only what is pushed goes to
  Jira.` With no branch checked out it stops too.
- **Uncommitted files** are still held back. The message is now `commit
  it first; only what is committed goes to Jira` on the main branch and
  `commit and push it first; only what is pushed goes to Jira` elsewhere.
- **The renamed files.** A push that creates issues renames the files to
  their Jira keys. They are uncommitted on the branch then: commit and
  push the branch again before they go once more.
- **Links.** Description, footer and remote link lead to `repoBranch`,
  whatever branch the push ran on.
- **The branch in the issue.** The issue property `pmRepo` holds
  `branch` beside `path`.
- **On a branch.** An issue with the label of the repo and no file used
  to be `new in Jira`, and `pull` asked for a file. When its property
  names another branch than the checked-out one and a path the tree does
  not have in any language, it is `on a branch` now: `status` shows it
  with `(branch <name>)`, `pull` leaves it out, `push` cannot send it.
  The property is read for issues without file only, a few at once.

## Result

- A ticket is in Jira as soon as its branch is pushed.
- On the main branch, and on every other branch, the issue of a ticket
  that is not merged yet shows as `on a branch`, not as work to do.
- Issues pushed before this change hold no branch: they stay
  `new in Jira` in a tree without their file until their branch is
  merged or they are pushed again.
- `Only main goes to Jira; …` is gone. A script that waited for it gets
  `Push the branch …` on a branch that is not pushed, and a real push on
  one that is.

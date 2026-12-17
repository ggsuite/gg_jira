// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

/// Runs a program as `Process.run` does.
typedef RunProcess = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

// #############################################################################
/// What the Jira sync asks git about a project management repo: the branch
/// it is on, whether that branch is pushed and whether files have
/// uncommitted changes.
class RepoGit {
  /// Constructor
  ///
  /// - [root] the root folder of the repo
  /// - [run] runs git; by default `Process.run`
  const RepoGit({required this.root, this.run = Process.run});

  /// A realistic instance on the repo at [root].
  factory RepoGit.example({required String root, RunProcess? run}) =>
      RepoGit(root: root, run: run ?? Process.run);

  // ...........................................................................
  /// Whether [root] is in a git work tree; `false` also without git.
  Future<bool> isWorkTree() async {
    try {
      final result = await _git(['rev-parse', '--is-inside-work-tree']);
      return result.exitCode == 0 && '${result.stdout}'.trim() == 'true';
    } on ProcessException {
      return false;
    }
  }

  /// What [branch] answers when no branch is checked out.
  static const detached = 'HEAD';

  /// The branch that is checked out; [detached] when none is.
  Future<String> branch() async =>
      '${(await _git(['rev-parse', '--abbrev-ref', 'HEAD'])).stdout}'.trim();

  /// Whether the branch that is checked out is pushed: it has an upstream
  /// that holds every commit of it. `false` without upstream, with commits
  /// the upstream does not have yet, and when no branch is checked out.
  Future<bool> isPushed() async {
    final result = await _git(['rev-list', '--count', '@{u}..HEAD']);
    return result.exitCode == 0 && '${result.stdout}'.trim() == '0';
  }

  /// Whether one of [files], relative to [root], is new, changed or
  /// deleted and not committed.
  Future<bool> isUncommitted(List<String> files) async {
    final result = await _git(['status', '--porcelain', '--', ...files]);
    return '${result.stdout}'.trim().isNotEmpty;
  }

  /// The root folder of the repo.
  final String root;

  /// Runs git.
  final RunProcess run;

  // ######################
  // Private
  // ######################

  Future<ProcessResult> _git(List<String> args) =>
      run('git', args, workingDirectory: root);
}

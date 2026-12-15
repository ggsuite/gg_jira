// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

import 'fake_jira.dart';

late Directory root;

void _git(List<String> args) {
  final result = Process.runSync('git', [
    '-c',
    'user.name=Anna',
    '-c',
    'user.email=anna@example.com',
    '-c',
    'commit.gpgsign=false',
    '-c',
    'core.hooksPath=/dev/null',
    ...args,
  ], workingDirectory: root.path);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

void main() {
  setUp(() => root = copySampleRepo());
  tearDown(() => root.deleteSync(recursive: true));

  group('RepoGit', () {
    const ticket = 'pm/de/2026-Q4/tickets/003-build-the-list.md';
    const epic = 'pm/de/2026-Q4/epics/001-anna-can-see-results.md';

    test('tells a folder that is no git work tree', () async {
      expect(await RepoGit.example(root: root.path).isWorkTree(), isFalse);
    });

    test('takes a machine without git for no work tree', () async {
      _git(['init', '--quiet']);
      final git = RepoGit.example(
        root: root.path,
        run: (executable, arguments, {workingDirectory}) =>
            throw ProcessException(executable, arguments, 'not found', 2),
      );
      expect(await git.isWorkTree(), isFalse);
    });

    test('tells the branch and what is not committed', () async {
      _git(['init', '--quiet', '--initial-branch=main']);
      final git = RepoGit(root: root.path);
      expect(await git.isWorkTree(), isTrue);
      // Nothing is committed yet
      expect(await git.isUncommitted([ticket]), isTrue);

      _git(['add', '.']);
      _git(['commit', '--quiet', '-m', 'Plan the quarter']);
      expect(await git.branch(), 'main');
      expect(await git.isUncommitted([ticket, epic]), isFalse);

      File('${root.path}/$ticket')
          .writeAsStringSync('x', mode: FileMode.append);
      expect(await git.isUncommitted([ticket, epic]), isTrue);
      expect(await git.isUncommitted([epic]), isFalse);

      _git(['checkout', '--quiet', '-b', 'more-tickets']);
      expect(await git.branch(), 'more-tickets');
      _git(['checkout', '--quiet', '--detach']);
      expect(await git.branch(), 'HEAD');
    });
  });
}

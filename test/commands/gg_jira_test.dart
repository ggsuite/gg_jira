// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:gg_jira/gg_jira.dart';
import 'package:gg_process/gg_process.dart';
import 'package:test/test.dart';

import '../fake_jira.dart';

late FakeJira jira;
late Directory repo;

/// Runs `gg jira <args>` on the copy of the sample repo; returns the exit
/// code — 64 for a usage error — and the output.
Future<(int, String)> _run(
  List<String> args, {
  String? token = 'secret',
  bool withJiraUrl = true,
  bool withRepo = true,
}) async {
  final out = <String>[];
  ggExitCode = 0;
  final runner = CommandRunner<void>('gg', 'gg')
    ..addCommand(
      GgJira(
        ggLog: out.add,
        environment: () => {
          if (withJiraUrl) jiraUrlVariable: jira.url,
          jiraTokenVariable: ?token,
        },
      ),
    );
  try {
    await runner.run([
      'jira',
      args.first,
      if (withRepo) ...['--repo', repo.path],
      ...args.skip(1),
    ]);
  } on UsageException catch (e) {
    out.add(e.message);
    return (64, out.join('\n'));
  }
  return (ggExitCode, out.join('\n'));
}

void main() {
  setUp(() async {
    jira = FakeJira();
    await jira.start();
    jira.addIssue('ABC-7', summary: 'MM | Ben importiert Rennen', type: 'Epic');
    repo = copySampleRepo();
  });

  tearDown(() async {
    await jira.stop();
    repo.deleteSync(recursive: true);
  });

  group('GgJira', () {
    test('has the subcommands status, pull, push and token', () {
      final gg = GgJira.example();
      expect(gg.name, 'jira');
      expect(gg.description, contains('Jira'));
      expect(gg.subcommands.keys, ['status', 'pull', 'push', 'token']);
      for (final c in gg.subcommands.values) {
        expect(c.description, isNotEmpty);
      }
    });

    test('status lists where each epic and ticket stands', () async {
      final (code, out) = await _run(['status']);
      expect(code, 0, reason: out);
      expect(out, contains('new in repo'));
      expect(out, contains('not linked yet'));
    });

    test('pull shows what changed in Jira', () async {
      final (code, out) = await _run(['pull', '--write']);
      expect(code, 0, reason: out);
      expect(out, contains('not linked yet'));
    });

    test('push sends the named items and fails on a held one', () async {
      final (code, out) = await _run(['push', 'abc-7-ben-imports-races.md']);
      expect(code, 1);
      expect(out, contains('work in the changes from Jira first'));

      final (code2, out2) = await _run([
        'push',
        '--resolved',
        'abc-7-ben-imports-races.md',
        '--write',
      ]);
      expect(code2, 0, reason: out2);
      expect(out2, contains('✓ updated ABC-7'));
    });

    test('push sends nothing without files or --all', () async {
      final (code, out) = await _run(['push', '--write']);
      expect(code, 1);
      expect(out, contains('Nothing pushed.'));
      expect(jira.issues.keys, ['ABC-7']);

      final (code2, out2) = await _run(['push', '--all', '--write']);
      expect(code2, 0, reason: out2);
      expect(out2, contains('✓ created ABC-10 epic'));
      expect(out2, contains('✓ created ABC-11 ticket'));
    });

    test('push names its files in the usage', () {
      final runner = CommandRunner<void>('gg', 'gg')
        ..addCommand(GgJira.example());
      final push = runner.commands['jira']!.subcommands['push']!;
      expect(push.invocation, 'gg jira push [files] [--all]');
    });

    test('says what to do when the token is missing or rejected', () async {
      final (code, out) = await _run(['status'], token: null);
      expect(code, 1);
      expect(out, contains('✗ JIRA_TOKEN is not set'));
      expect(out, contains('How to set up the Jira token'));

      final (code2, out2) = await _run(['status'], token: 'wrong');
      expect(code2, 1);
      expect(out2, contains('✗ Jira rejected the token (401)'));
      expect(out2, contains('How to set up the Jira token'));
    });

    test('status and pull take no files', () async {
      for (final command in ['status', 'pull']) {
        final (code, out) = await _run([command, 'a.md']);
        expect(code, 64);
        expect(out, contains('$command takes no files: a.md'));
      }
    });

    test('names gg jira in the guide when run by gg', () async {
      final (_, out) = await _run(['status'], token: null);
      expect(out, contains('Check it with: gg jira status'));
      expect(
        jiraCommand(JiraStatusCommand(ggLog: print, environment: () => {})),
        'jira',
      );
    });

    test('says when an option misses its value', () async {
      final (code, out) = await _run(['push', '--write', '--resolved']);
      expect(code, 64);
      expect(out, contains('Missing argument for "--resolved".'));
    });

    test('says what to do when jira.jsonc is missing', () async {
      File('${repo.path}/jira.jsonc').deleteSync();
      final (code, out) = await _run(['status']);
      expect(code, 1);
      expect(out, contains('jira.jsonc is missing'));
    });

    test('token links the token page of the Jira of the repo', () async {
      final (code, out) = await _run(['token']);
      expect(code, 0);
      expect(out, contains('${jira.url}/secure/ViewProfile'));

      File('${repo.path}/jira.jsonc').deleteSync();
      final (_, out2) = await _run(['token']);
      expect(out2, contains('${jira.url}/secure/ViewProfile'));

      final (_, out3) = await _run(['token'], withJiraUrl: false);
      expect(out3, contains('Check it with: gg jira status'));
      expect(out3, contains('Profile → Personal Access Tokens'));
    });

    test('reads the environment of the platform delegate by default', () async {
      final out = <String>[];
      ggExitCode = 0;
      GgPlatformDelegate.current = _Env({
        jiraUrlVariable: jira.url,
        jiraTokenVariable: 'secret',
      });
      try {
        final runner = CommandRunner<void>('gg', 'gg')
          ..addCommand(GgJira(ggLog: out.add));
        await runner.run(['jira', 'status', '--repo', repo.path]);
      } finally {
        GgPlatformDelegate.current = null;
      }
      expect(out.join('\n'), contains('not linked yet'));
    });
  });
}

/// A platform with the environment [environment].
class _Env extends GgPlatformDelegate {
  _Env(this._environment);

  final Map<String, String> _environment;

  @override
  Map<String, String> get environment => _environment;
}

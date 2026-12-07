// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:args/command_runner.dart';
import 'package:gg_log/gg_log.dart';
import 'package:gg_process/gg_process.dart';
import 'package:path/path.dart' as p;

import '../jira_client.dart';
import '../jira_config.dart';
import '../jira_exception.dart';
import '../jira_sync.dart';
import '../jira_token_guide.dart';
import '../pm_repo.dart';

/// Returns the environment variables the commands read.
typedef JiraEnvironment = Map<String, String> Function();

// #############################################################################
/// `jira`: syncs the user stories of a project management repo with Jira.
class GgJira extends Command<void> {
  /// Constructor
  ///
  /// - [environment] where `JIRA_TOKEN` and `JIRA_URL` come from; default
  ///   the environment of the process
  GgJira({required this.ggLog, JiraEnvironment? environment}) {
    final env = environment ?? () => GgPlatformDelegate.current.environment;
    addSubcommand(JiraStatusCommand(ggLog: ggLog, environment: env));
    addSubcommand(JiraPullCommand(ggLog: ggLog, environment: env));
    addSubcommand(JiraPushCommand(ggLog: ggLog, environment: env));
    addSubcommand(JiraTokenCommand(ggLog: ggLog, environment: env));
  }

  /// A realistic instance; tests pass only what they care about.
  factory GgJira.example({GgLog? ggLog, JiraEnvironment? environment}) =>
      GgJira(ggLog: ggLog ?? print, environment: environment);

  // ...........................................................................
  @override
  String get name => 'jira';

  @override
  String get description =>
      'Syncs the user stories of a project management repo with Jira.';

  /// Where the output goes.
  final GgLog ggLog;
}

// #############################################################################
/// The part all sync commands share: the `--repo` option, reading the
/// settings and printing a [JiraException] as `✗ <message>`.
abstract class JiraSyncCommand extends Command<void> {
  /// Constructor
  JiraSyncCommand({required this.ggLog, required this.environment}) {
    argParser.addOption(
      'repo',
      abbr: 'r',
      help: 'The project management repo.',
      defaultsTo: '.',
    );
  }

  // ...........................................................................
  @override
  Future<void> run() async {
    try {
      final env = environment();
      final root = p.absolute(argResults!['repo'] as String);
      final config = JiraConfig.load(root, jiraUrl: env[jiraUrlVariable]);
      final sync = JiraSync(
        repo: PmRepo(root: root, config: config),
        jira: JiraClient(config: config, token: env[jiraTokenVariable]),
        ggLog: ggLog,
      );
      if (!await exec(sync)) ggExitCode = 1;
    } on JiraException catch (e) {
      ggLog('✗ $e');
      ggExitCode = 1;
    }
  }

  /// Runs the command; `false` makes the exit code 1.
  Future<bool> exec(JiraSync sync);

  /// Where the output goes.
  final GgLog ggLog;

  /// Where `JIRA_TOKEN` and `JIRA_URL` come from.
  final JiraEnvironment environment;
}

// #############################################################################
/// `jira status`: where each story stands.
class JiraStatusCommand extends JiraSyncCommand {
  /// Constructor
  JiraStatusCommand({required super.ggLog, required super.environment});

  // ...........................................................................
  @override
  String get name => 'status';

  @override
  String get description =>
      'Lists what is new, changed or in conflict; changes nothing.';

  @override
  Future<bool> exec(JiraSync sync) async {
    await sync.status();
    return true;
  }
}

// #############################################################################
/// `jira pull`: what changed in Jira.
class JiraPullCommand extends JiraSyncCommand {
  /// Constructor
  JiraPullCommand({required super.ggLog, required super.environment}) {
    argParser.addFlag(
      'write',
      negatable: false,
      help: 'Take over sprint and lead into every language copy.',
    );
  }

  // ...........................................................................
  @override
  String get name => 'pull';

  @override
  String get description =>
      'Shows what changed in Jira and the stories that exist only there.';

  @override
  Future<bool> exec(JiraSync sync) async {
    await sync.pull(write: argResults!['write'] as bool);
    return true;
  }
}

// #############################################################################
/// `jira push [files]`: creates and updates the stories in Jira.
class JiraPushCommand extends JiraSyncCommand {
  /// Constructor
  JiraPushCommand({required super.ggLog, required super.environment}) {
    argParser
      ..addFlag('write', negatable: false, help: 'Send it to Jira.')
      ..addMultiOption(
        'resolved',
        splitCommas: false,
        help: 'A story whose Jira changes were worked into the file.',
      );
  }

  // ...........................................................................
  @override
  String get name => 'push';

  @override
  String get invocation => '${runner?.executableName} jira push [files]';

  @override
  String get description =>
      'Creates and updates the stories in Jira; without files every story '
      'that is new or changed in the repo.';

  @override
  Future<bool> exec(JiraSync sync) => sync.push(
    files: argResults!.rest,
    resolved: argResults!['resolved'] as List<String>,
    write: argResults!['write'] as bool,
  );
}

// #############################################################################
/// `jira token`: how to set up the Jira token.
class JiraTokenCommand extends Command<void> {
  /// Constructor
  JiraTokenCommand({required this.ggLog, required this.environment}) {
    argParser.addOption(
      'repo',
      abbr: 'r',
      help: 'The project management repo, for the link to its Jira.',
      defaultsTo: '.',
    );
  }

  // ...........................................................................
  @override
  String get name => 'token';

  @override
  String get description => 'Tells how to create and set the Jira token.';

  @override
  void run() {
    final jiraUrl = environment()[jiraUrlVariable];
    String? baseUrl;
    try {
      final root = p.absolute(argResults!['repo'] as String);
      baseUrl = JiraConfig.load(root, jiraUrl: jiraUrl).baseUrl;
    } on JiraException {
      // Without jira.jsonc only JIRA_URL can name the Jira
      baseUrl = jiraUrl;
    }
    ggLog(jiraTokenGuide(baseUrl: baseUrl));
  }

  /// Where the output goes.
  final GgLog ggLog;

  /// Where `JIRA_URL` comes from.
  final JiraEnvironment environment;
}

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

/// How the user calls `jira`, below [command]'s runner: e.g. `gg jira`.
String jiraCommand(Command<void> command) =>
    [?command.runner?.executableName, 'jira'].join(' ');

// #############################################################################
/// `jira`: syncs the epics and tickets of a project management repo with
/// Jira.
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
      'Syncs the epics and tickets of a project management repo with Jira.';

  /// Where the output goes.
  final GgLog ggLog;
}

// #############################################################################
/// The part all `jira` commands share: the `--repo` option, the output and
/// the environment.
abstract class JiraCommand extends Command<void> {
  /// Constructor
  JiraCommand({
    required this.ggLog,
    required this.environment,
    String repoHelp = 'The project management repo.',
  }) {
    argParser.addOption('repo', abbr: 'r', help: repoHelp, defaultsTo: '.');
  }

  /// Where the output goes.
  final GgLog ggLog;

  /// Where `JIRA_TOKEN` and `JIRA_URL` come from.
  final JiraEnvironment environment;

  /// The absolute path of the project management repo.
  String get root => p.absolute(argResults!['repo'] as String);

  /// `JIRA_URL`; `null` when it is not set or empty.
  String? get jiraUrl {
    final url = environment()[jiraUrlVariable];
    return url == null || url.isEmpty ? null : url;
  }
}

// #############################################################################
/// The part all sync commands share: reading the settings and printing a
/// [JiraException] as `✗ <message>`.
abstract class JiraSyncCommand extends JiraCommand {
  /// Constructor
  JiraSyncCommand({required super.ggLog, required super.environment});

  // ...........................................................................
  @override
  Future<void> run() async {
    if (!acceptsFiles && argResults!.rest.isNotEmpty) {
      usageException('$name takes no files: ${argResults!.rest.join(' ')}');
    }
    JiraClient? jira;
    try {
      final config = JiraConfig.load(root, jiraUrl: jiraUrl);
      jira = JiraClient(
        config: config,
        token: environment()[jiraTokenVariable],
        command: jiraCommand(this),
      );
      final sync = JiraSync(
        repo: PmRepo(root: root, config: config),
        jira: jira,
        ggLog: ggLog,
      );
      if (!await exec(sync)) ggExitCode = 1;
    } on JiraException catch (e) {
      ggLog('✗ $e');
      ggExitCode = 1;
    } finally {
      jira?.close();
    }
  }

  /// Runs the command; `false` makes the exit code 1.
  Future<bool> exec(JiraSync sync);

  /// Whether the command takes epic and ticket files as arguments.
  bool get acceptsFiles => false;
}

// #############################################################################
/// `jira status`: where each epic and ticket stands.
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
      help:
          'Take over sprint, lead and labels into every language copy; '
          'add unknown labels to labels.md.',
    );
  }

  // ...........................................................................
  @override
  String get name => 'pull';

  @override
  String get description =>
      'Shows what changed in Jira and the issues that exist only there.';

  @override
  Future<bool> exec(JiraSync sync) async {
    await sync.pull(write: argResults!['write'] as bool);
    return true;
  }
}

// #############################################################################
/// `jira push [files]`: creates and updates epics and tickets in Jira.
/// Without files and without `--all` it sends nothing and exits with 1.
class JiraPushCommand extends JiraSyncCommand {
  /// Constructor
  JiraPushCommand({required super.ggLog, required super.environment}) {
    argParser
      ..addFlag('write', negatable: false, help: 'Send it to Jira.')
      ..addFlag(
        'all',
        negatable: false,
        help: 'Every epic and ticket that is new or changed in the repo.',
      )
      ..addMultiOption(
        'resolved',
        splitCommas: false,
        help: 'An epic or ticket whose Jira changes were worked into the file.',
      );
  }

  // ...........................................................................
  @override
  String get name => 'push';

  @override
  String get invocation => '${jiraCommand(this)} push [files] [--all]';

  @override
  bool get acceptsFiles => true;

  @override
  String get description =>
      'Creates and updates the named epics and tickets in Jira; with --all '
      'every one that is new or changed in the repo, epics first. Only what '
      'is committed on the main branch or on a pushed branch of the repo '
      'is sent.';

  @override
  Future<bool> exec(JiraSync sync) => sync.push(
    files: argResults!.rest,
    resolved: argResults!['resolved'] as List<String>,
    all: argResults!['all'] as bool,
    write: argResults!['write'] as bool,
  );
}

// #############################################################################
/// `jira token`: how to set up the Jira token.
class JiraTokenCommand extends JiraCommand {
  /// Constructor
  JiraTokenCommand({required super.ggLog, required super.environment})
    : super(repoHelp: 'The project management repo, for the link to its Jira.');

  // ...........................................................................
  @override
  String get name => 'token';

  @override
  String get description => 'Tells how to create and set the Jira token.';

  @override
  void run() {
    String? baseUrl;
    try {
      baseUrl = JiraConfig.load(root, jiraUrl: jiraUrl).baseUrl;
    } on JiraException {
      // Without jira.jsonc only JIRA_URL can name the Jira
      baseUrl = jiraUrl;
    }
    ggLog(jiraTokenGuide(baseUrl: baseUrl, command: jiraCommand(this)));
  }
}

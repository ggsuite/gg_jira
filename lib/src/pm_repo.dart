// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'jira_config.dart';
import 'jira_exception.dart';
import 'story.dart';

// #############################################################################
/// The files of a project management repo the Jira sync reads and writes:
/// the stories of the current quarter in every language.
class PmRepo {
  /// Constructor
  PmRepo({required this.root, required this.config})
    : languages = _languages(root) {
    language = config.language ?? languages.first;
    if (!languages.contains(language)) {
      throw JiraException(
        'jira.jsonc: language "$language" has no folder pm/$language.',
      );
    }
    quarter = _currentQuarter(root, language);
  }

  /// A realistic instance on the repo at [root].
  factory PmRepo.example({required String root, JiraConfig? config}) =>
      PmRepo(root: root, config: config ?? JiraConfig.example());

  // ...........................................................................
  /// The stories folder of [lang], relative to the root.
  String storiesDir([String? lang]) =>
      'pm/${lang ?? language}/$quarter/stories';

  /// The stories of the language that goes to Jira, sorted by file name.
  List<Story> stories() {
    final dir = Directory(p.join(root, storiesDir()));
    if (!dir.existsSync()) return [];
    final names =
        dir
            .listSync()
            .whereType<File>()
            .map((f) => p.basename(f.path))
            .where((n) => n.endsWith('.md') && !n.startsWith('000-'))
            .toList()
          ..sort();
    return [for (final n in names) readStory('${storiesDir()}/$n')];
  }

  /// Reads and parses the story [file].
  Story readStory(String file) => Story.parse(file, read(file), config);

  /// The language copies of the story [basename] that exist.
  List<String> copies(String basename) => [
    for (final lang in languages)
      if (File(p.join(root, storiesDir(lang), basename)).existsSync())
        '${storiesDir(lang)}/$basename',
  ];

  /// Reads [file], relative to the root.
  String read(String file) => File(p.join(root, file)).readAsStringSync();

  /// Writes [text] into [file], relative to the root.
  void write(String file, String text) =>
      File(p.join(root, file)).writeAsStringSync(text);

  /// Renames [file] to [basename] in the same folder.
  void rename(String file, String basename) =>
      File(p.join(root, file))
          .renameSync(p.join(root, p.posix.dirname(file), basename));

  /// The Markdown files that may link a story: the current quarter of every
  /// language and the READMEs. Older quarters are never changed.
  List<String> markdownFiles() {
    final out = <String>[];
    for (final lang in languages) {
      final dir = Directory(p.join(root, 'pm', lang, quarter));
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (f.path.endsWith('.md')) {
          out.add(p.posix.joinAll(p.split(p.relative(f.path, from: root))));
        }
      }
    }
    for (final f in Directory(root).listSync().whereType<File>()) {
      final name = p.basename(f.path);
      if (RegExp(r'^README(\.[a-z]+)?\.md$').hasMatch(name)) out.add(name);
    }
    return out;
  }

  /// The Jira name of each person of `team/people.md`, read once.
  late final Map<String, String> people = _readPeople();

  Map<String, String> _readPeople() {
    final file = File(
      p.join(root, 'pm', language, quarter, 'team', 'people.md'),
    );
    final map = <String, String>{};
    if (!file.existsSync()) return map;
    String? name;
    for (final line in file.readAsLinesSync()) {
      name = _heading.firstMatch(line)?[1] ?? name;
      final jira = _jiraName.firstMatch(line)?[1];
      if (jira != null && name != null) map[name] = jira;
    }
    return map;
  }

  static final _heading = RegExp(r'^## (.+?)\s*$');
  static final _jiraName = RegExp(r'^- Jira:\s*(\S+)');

  /// The URL of [target], linked from [file], in the web view of the repo;
  /// `null` for a link to an anchor of the same file.
  String? link(String file, [String? target]) {
    target ??= p.posix.basename(file);
    if (RegExp(r'^[a-z]+:', caseSensitive: false).hasMatch(target)) {
      return target;
    }
    final rel = target.split('#').first;
    if (rel.isEmpty) return null;
    final abs = p.posix.normalize(p.posix.join(p.posix.dirname(file), rel));
    final url = config.repoUrl;
    final branch = config.repoBranch;
    if (RegExp(r'dev\.azure\.com|visualstudio\.com').hasMatch(url)) {
      return '$url?path=/$abs&version=GB$branch&_a=preview';
    }
    return '${url.replaceFirst(RegExp(r'\.git$'), '')}/blob/$branch/$abs';
  }

  /// The root folder of the repo.
  final String root;

  /// The settings of the sync.
  final JiraConfig config;

  /// The language folders under `pm`, sorted.
  final List<String> languages;

  /// The language whose copy goes to Jira.
  late final String language;

  /// The current quarter, e.g. `2026-Q4`.
  late final String quarter;

  // ######################
  // Private
  // ######################

  // ...........................................................................
  static List<String> _languages(String root) {
    final pm = Directory(p.join(root, 'pm'));
    if (!pm.existsSync()) {
      throw JiraException('$root has no pm folder; is it a PM repo?');
    }
    final langs =
        pm
            .listSync()
            .whereType<Directory>()
            .map((d) => p.basename(d.path))
            .toList()
          ..sort();
    if (langs.isEmpty) throw JiraException('$root/pm has no language folder.');
    return langs;
  }

  // ...........................................................................
  static String _currentQuarter(String root, String lang) {
    final quarters =
        Directory(p.join(root, 'pm', lang))
            .listSync()
            .whereType<Directory>()
            .map((d) => p.basename(d.path))
            .where((d) => RegExp(r'^\d{4}-Q[1-4]$').hasMatch(d))
            .toList()
          ..sort();
    if (quarters.isEmpty) {
      throw JiraException('pm/$lang has no quarter folder.');
    }
    return quarters.last;
  }
}

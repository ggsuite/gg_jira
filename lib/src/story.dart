// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:path/path.dart' as p;

import 'jira_config.dart';
import 'jira_exception.dart';

// #############################################################################
/// A user story of a project management repo: one Markdown file in the
/// `stories` folder of a quarter.
class Story {
  /// Constructor
  const Story({
    required this.file,
    required this.number,
    required this.title,
    required this.sections,
    required this.status,
    required this.key,
    required this.text,
  });

  /// Parses the [text] of the story [file], relative to the repo root.
  factory Story.parse(String file, String text, JiraConfig config) {
    final lines = text.split(RegExp(r'\r?\n'));
    final head = RegExp(r'^# ([^:]+): (.*)$').firstMatch(lines.first);
    if (head == null) {
      throw JiraException(
        '$file: the first line must be "# <number>: <title>", it is '
        '"${lines.first}".',
      );
    }
    final collected = <String, List<String>>{};
    List<String>? current;
    for (final line in lines.skip(1)) {
      final h = RegExp(r'^## (.*?)\s*$').firstMatch(line);
      if (h != null) {
        current = collected[h[1]!] = [];
      } else {
        current?.add(line);
      }
    }
    final sections = {
      for (final e in collected.entries) e.key: e.value.join('\n').trim(),
    };
    final status = statusTable(sections[config.statusSection] ?? '');
    final key = RegExp('\\b${RegExp.escape(config.project)}-\\d+\\b')
        .firstMatch(status[config.jiraRow] ?? '')?[0];
    return Story(
      file: file,
      number: head[1]!,
      title: head[2]!,
      sections: sections,
      status: status,
      key: key,
      text: text,
    );
  }

  /// A realistic instance; tests pass only what they care about.
  factory Story.example({String? text}) => Story.parse(
    'pm/en/2026-Q4/stories/001-anna-can-see-results.md',
    text ??
        '# 001: Anna can see results\n\n'
            '## Story\n\n> Anna wants to see the results.\n\n'
            '## Status\n\n| Field | Value |\n| ---: | --- |\n'
            '| Jira: | |\n| Status: | Draft |\n| Lead: | Anna |\n',
    JiraConfig.example(),
  );

  // ...........................................................................
  /// The path of the file, relative to the repo root, with `/`.
  final String file;

  /// The number of the title line: preliminary, or the Jira key.
  final String number;

  /// The title, prefix included.
  final String title;

  /// The text of each `##` section, by its name.
  final Map<String, String> sections;

  /// The rows of the status table, by their name.
  final Map<String, String> status;

  /// The Jira key the story names, `null` before its first push.
  final String? key;

  /// The whole file.
  final String text;

  /// The file name without its folder.
  String get basename => p.posix.basename(file);
}

// #############################################################################
/// The rows of the status table in [md], by their name.
Map<String, String> statusTable(String md) => {
  for (final line in md.split('\n'))
    if (RegExp(r'^\|\s*([^|]+?):\s*\|\s*(.*?)\s*\|\s*$').firstMatch(line)
        case final m?)
      m[1]!: m[2]!,
};

/// Sets the row [field] of the status table in [text] to [value];
/// `null` when the table has no such row.
String? setStatusField(String text, String field, String value) {
  final re = RegExp(
    '^(\\|\\s*${RegExp.escape(field)}:\\s*\\|\\s*)(.*?)(\\s*\\|\\s*)\$',
    multiLine: true,
  );
  if (!re.hasMatch(text)) return null;
  return text.replaceFirstMapped(re, (m) => '${m[1]}$value${m[3]}');
}

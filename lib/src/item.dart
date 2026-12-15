// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:path/path.dart' as p;

import 'jira_config.dart';
import 'jira_exception.dart';

// #############################################################################
/// The kinds of items of a project management repo that go to Jira.
enum ItemKind {
  /// An epic: one file in the folder `epics` of a quarter.
  epic,

  /// A ticket: one file in the folder `tickets` of a quarter.
  ticket;

  /// The folder of a quarter that holds the items of this kind.
  String get folder => '${name}s';
}

// #############################################################################
/// An epic or a ticket of a project management repo: one Markdown file in
/// the folder `epics` or `tickets` of a quarter.
class PlanItem {
  /// Constructor
  const PlanItem({
    required this.kind,
    required this.file,
    required this.number,
    required this.title,
    required this.sections,
    required this.status,
    required this.key,
    required this.epicFile,
    required this.text,
  });

  /// Parses the [text] of the item [file], relative to the repo root.
  factory PlanItem.parse(
    String file,
    String text,
    JiraConfig config, {
    required ItemKind kind,
  }) {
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
    final number = head[1]!;
    final project = RegExp.escape(config.project);
    final basename = p.posix.basename(file);
    final key =
        RegExp('\\b$project-\\d+\\b')
            .firstMatch(status[config.jiraRow] ?? '')?[0] ??
        RegExp(
          '^($project-\\d+)\$',
          caseSensitive: false,
        ).firstMatch(number)?[1]?.toUpperCase() ??
        RegExp(
          '^(?:\\d{4}-\\d{2}-\\d{2}-)?($project-\\d+)-',
          caseSensitive: false,
        ).firstMatch(basename)?[1]?.toUpperCase();
    final epicFile = RegExp(r'\]\(([^)#\s]*/)?epics/([^/)#\s]+\.md)[)#]')
        .firstMatch(sections[config.contributesToSection] ?? '')?[2];
    return PlanItem(
      kind: kind,
      file: file,
      number: number,
      title: head[2]!,
      sections: sections,
      status: status,
      key: key,
      epicFile: kind == ItemKind.ticket ? epicFile : null,
      text: text,
    );
  }

  /// A realistic instance; tests pass only what they care about.
  factory PlanItem.example({String? text, ItemKind kind = ItemKind.epic}) =>
      PlanItem.parse(
        kind == ItemKind.epic
            ? 'pm/en/2026-Q4/epics/001-anna-can-see-results.md'
            : 'pm/en/2026-Q4/tickets/003-build-the-list.md',
        text ??
            (kind == ItemKind.epic
                ? '# 001: Anna can see results\n\n'
                      '## Epic\n\n> Anna wants to see the results.\n\n'
                      '## Status\n\n| Field | Value |\n| ---: | --- |\n'
                      '| Jira: | |\n| Status: | Draft |\n| Lead: | Anna |\n'
                : '# 003: Build the list\n\n'
                      '## Task\n\nBuild the list.\n\n'
                      '## Status\n\n| Field | Value |\n| ---: | --- |\n'
                      '| Status: | Draft |\n| Lead: | Anna |\n\n'
                      '## Contributes to\n\n'
                      '- [001](../epics/001-anna-can-see-results.md)\n'),
        JiraConfig.example(),
        kind: kind,
      );

  // ...........................................................................
  /// Whether the item is an epic or a ticket.
  final ItemKind kind;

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

  /// The Jira key of the item, `null` before its first push: the row Jira
  /// of the status table, else the number of the title line or the file
  /// name when it is a key of the project.
  final String? key;

  /// The file name of the epic a ticket contributes to: the first link to
  /// a file in `epics` of its section "Contributes to"; `null` for epics.
  final String? epicFile;

  /// The whole file.
  final String text;

  /// The file name without its folder.
  String get basename => p.posix.basename(file);

  /// The file name the item gets with the Jira [key]: the preliminary
  /// number is replaced by the key, a leading date is kept.
  String basenameFor(String key) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2}-)?(.*)$').firstMatch(basename)!;
    final rest = m[2]!;
    final number = '${this.number.toLowerCase()}-';
    final slug = rest.toLowerCase().startsWith(number)
        ? rest.substring(number.length)
        : rest.replaceFirst(RegExp(r'^[^-]+-'), '');
    return '${m[1] ?? ''}${key.toLowerCase()}-$slug';
  }
}

// #############################################################################
/// The rows of the status table in [md], by their name.
Map<String, String> statusTable(String md) => {
  for (final line in md.split('\n'))
    if (_row.firstMatch(line) case final m?) m[1]!: m[2]!,
};

// A row `| <name>: | <value> |`, not the rule below the header
final _row = RegExp(r'^\|\s*(?![-:\s]*\|)([^|]+?):\s*\|\s*(.*?)\s*\|\s*$');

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

/// Sets the row [field] of the status table in [text] to [value]. Without
/// such a row inserts it in the table of the section [section]: below the
/// row [after] when given, else as the last row; without [after] above the
/// row [before], else as the first row. `null` when that section has no
/// table.
String? putStatusField(
  String text,
  String field,
  String value, {
  required String section,
  String? before,
  String? after,
}) {
  final set = setStatusField(text, field, value);
  if (set != null) return set;
  final lines = text.split('\n');
  final start = lines.indexWhere((l) => l.trim() == '## $section');
  if (start < 0) return null;
  var end = lines.indexWhere((l) => l.startsWith('## '), start + 1);
  if (end < 0) end = lines.length;
  final rows = [
    for (var i = start + 1; i < end; i++)
      if (_row.firstMatch(lines[i]) case final m?) (i, m[1]!),
  ];
  if (rows.isEmpty) return null;
  final int at;
  if (after != null) {
    at = (rows.where((r) => r.$2 == after).firstOrNull ?? rows.last).$1 + 1;
  } else {
    at = (rows.where((r) => r.$2 == before).firstOrNull ?? rows.first).$1;
  }
  lines.insert(at, '| $field: | $value |');
  return lines.join('\n');
}

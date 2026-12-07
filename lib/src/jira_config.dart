// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'jira_exception.dart';

// #############################################################################
/// The settings of the Jira sync, read from `jira.jsonc` at the root of a
/// project management repo.
class JiraConfig {
  /// Constructor
  const JiraConfig({
    required this.baseUrl,
    required this.project,
    required this.label,
    required this.repoUrl,
    this.issueType = 'Story',
    this.language,
    this.sprint,
    this.repoBranch = 'main',
    this.acceptanceCriteriaField,
    this.sprintField,
    this.estimateField,
    this.statusSection = 'Status',
    this.acceptanceCriteriaSection = 'Acceptance criteria',
    this.descriptionSections = const [
      'Story',
      'Not yet',
      'Tickets',
      'Contributes to',
      'Questions',
    ],
    this.jiraRow = 'Jira',
    this.statusRow = 'Status',
    this.sprintRow = 'Sprint',
    this.leadRow = 'Lead',
    this.estimateRow = 'Estimate',
    this.statuses = const {},
    this.footer = 'Source: {link} in the project management repo.',
  });

  /// A realistic instance; tests pass only what they care about.
  factory JiraConfig.example({String? baseUrl, String? language}) => JiraConfig(
    baseUrl: baseUrl ?? 'https://jira.example.com',
    project: 'ABC',
    label: 'sample_pm',
    repoUrl: 'https://github.com/example/sample_pm',
    language: language,
    acceptanceCriteriaField: 'customfield_100',
    sprintField: 'customfield_200',
  );

  /// Builds the settings from the parsed [json] of `jira.jsonc`.
  ///
  /// - [jiraUrl] replaces `baseUrl` when set, e.g. from `JIRA_URL`
  factory JiraConfig.fromJson(Map<String, dynamic> json, {String? jiraUrl}) {
    for (final key in ['baseUrl', 'project', 'label', 'repoUrl']) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw JiraException('jira.jsonc: "$key" is missing.');
      }
    }
    final fields = _map(json['fields']);
    final sections = _map(json['sections']);
    final rows = _map(json['statusFields']);
    const d = JiraConfig(baseUrl: '', project: '', label: '', repoUrl: '');
    return JiraConfig(
      baseUrl:
          (jiraUrl == null || jiraUrl.isEmpty
                  ? json['baseUrl'] as String
                  : jiraUrl)
              .replaceFirst(RegExp(r'/+$'), ''),
      project: json['project'] as String,
      label: json['label'] as String,
      repoUrl: json['repoUrl'] as String,
      issueType: json['issueType'] as String? ?? d.issueType,
      language: json['language'] as String?,
      sprint: json['sprint'],
      repoBranch: json['repoBranch'] as String? ?? d.repoBranch,
      acceptanceCriteriaField: fields['acceptanceCriteria'] as String?,
      sprintField: fields['sprint'] as String?,
      estimateField: fields['estimate'] as String?,
      statusSection: sections['status'] as String? ?? d.statusSection,
      acceptanceCriteriaSection:
          sections['acceptanceCriteria'] as String? ??
          d.acceptanceCriteriaSection,
      descriptionSections:
          (sections['description'] as List<dynamic>?)?.cast<String>() ??
          d.descriptionSections,
      jiraRow: rows['jira'] as String? ?? d.jiraRow,
      statusRow: rows['status'] as String? ?? d.statusRow,
      sprintRow: rows['sprint'] as String? ?? d.sprintRow,
      leadRow: rows['lead'] as String? ?? d.leadRow,
      estimateRow: rows['estimate'] as String? ?? d.estimateRow,
      statuses: {
        for (final e in _map(json['statuses']).entries)
          e.key: e.value is List
              ? (e.value as List<dynamic>).cast<String>()
              : [e.value as String],
      },
      footer: json['footer'] as String? ?? d.footer,
    );
  }

  /// Reads `jira.jsonc` from the repo at [root].
  ///
  /// - [jiraUrl] replaces `baseUrl` when set, e.g. from `JIRA_URL`
  factory JiraConfig.load(String root, {String? jiraUrl}) {
    final file = File(p.join(root, fileName));
    if (!file.existsSync()) {
      throw JiraException(
        '${file.path} is missing. Create it as the Jira sync guide '
        '(doc/en/guides/jira-sync-guide.md) says.',
      );
    }
    final json = parseJsonc(file.readAsStringSync());
    if (json is! Map<String, dynamic>) {
      throw const JiraException('jira.jsonc must hold an object.');
    }
    return JiraConfig.fromJson(json, jiraUrl: jiraUrl);
  }

  // ...........................................................................
  /// The name of the settings file at the root of the repo.
  static const fileName = 'jira.jsonc';

  /// The Jira server, without a trailing slash.
  final String baseUrl;

  /// The key of the Jira project.
  final String project;

  /// The label that marks the issues of this repo.
  final String label;

  /// The repo the links in Jira lead to: Azure DevOps or GitHub.
  final String repoUrl;

  /// The issue type of a story.
  final String issueType;

  /// The language copy whose text goes to Jira; `null`: the first one.
  final String? language;

  /// The sprint a new story goes into, as Jira expects it; `null`: none.
  final Object? sprint;

  /// The branch the links in Jira lead to.
  final String repoBranch;

  /// The custom field of the acceptance criteria; `null`: description.
  final String? acceptanceCriteriaField;

  /// The custom field of the sprint.
  final String? sprintField;

  /// The custom field of the estimate.
  final String? estimateField;

  /// The section that holds the status table.
  final String statusSection;

  /// The section that holds the acceptance criteria.
  final String acceptanceCriteriaSection;

  /// The sections that make up the description, in this order.
  final List<String> descriptionSections;

  /// The row of the status table with the Jira key.
  final String jiraRow;

  /// The row of the status table with the status.
  final String statusRow;

  /// The row of the status table with the sprint.
  final String sprintRow;

  /// The row of the status table with the lead.
  final String leadRow;

  /// The row of the status table with the estimate.
  final String estimateRow;

  /// The Jira statuses to walk to for each status of a story.
  final Map<String, List<String>> statuses;

  /// The last line of the description; `{link}` is the link to the file.
  final String footer;

  // ######################
  // Private
  // ######################

  // ...........................................................................
  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : const {};
}

// #############################################################################
/// Parses JSON with `//` and `/* */` comments and trailing commas.
Object? parseJsonc(String text) {
  final withoutComments = _scanJson(text, (text, i) {
    if (text.startsWith('//', i)) {
      final end = text.indexOf('\n', i);
      return end < 0 ? text.length : end;
    }
    if (text.startsWith('/*', i)) {
      final end = text.indexOf('*/', i + 2);
      return end < 0 ? text.length : end + 2;
    }
    return null;
  });
  final json = _scanJson(withoutComments, (text, i) {
    // A trailing comma, easily left behind when a line is deleted
    return text[i] == ',' && _closes.matchAsPrefix(text, i + 1) != null
        ? i + 1
        : null;
  });
  try {
    return jsonDecode(json);
  } on FormatException catch (e) {
    throw JiraException('jira.jsonc is no valid JSON: ${e.message}');
  }
}

final _closes = RegExp(r'\s*[}\]]');

/// Copies [text], strings verbatim; outside of strings [skip] may return
/// the end of a part to leave out.
String _scanJson(String text, int? Function(String text, int i) skip) {
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (c == '"') {
      var end = i + 1;
      while (end < text.length && text[end] != '"') {
        end += text[end] == r'\' ? 2 : 1;
      }
      end = end < text.length ? end + 1 : text.length;
      out.write(text.substring(i, end));
      i = end;
    } else if (skip(text, i) case final end?) {
      i = end;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

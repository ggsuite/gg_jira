// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

// #############################################################################
/// A problem the user can fix: printed with `✗` and without a stack trace.
class JiraException implements Exception {
  /// Constructor
  ///
  /// - [status] the HTTP status Jira answered with, if it answered
  /// - [body] what Jira answered
  const JiraException(this.message, {this.status, this.body});

  /// A realistic instance; tests pass only what they care about.
  factory JiraException.example({String? message}) =>
      JiraException(message ?? 'jira.jsonc is missing.');

  // ...........................................................................
  /// What went wrong and what to do about it.
  final String message;

  /// The HTTP status of the answer of Jira; `null` when there was none.
  final int? status;

  /// The answer of Jira; `null` when there was none.
  final String? body;

  /// The fields Jira refused in a 400 answer, by their name.
  Map<String, String> get refusedFields {
    if (status != 400 || body == null) return const {};
    try {
      final errors = (jsonDecode(body!) as Map<String, dynamic>)['errors'];
      return {
        for (final e in (errors as Map<String, dynamic>).entries)
          e.key: '${e.value}',
      };
    } on Object {
      return const {};
    }
  }

  @override
  String toString() => message;
}

// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

// #############################################################################
/// A problem the user can fix: printed with `✗` and without a stack trace.
class JiraException implements Exception {
  /// Constructor
  const JiraException(this.message);

  /// A realistic instance; tests pass only what they care about.
  factory JiraException.example({String? message}) =>
      JiraException(message ?? 'jira.jsonc is missing.');

  // ...........................................................................
  /// What went wrong and what to do about it.
  final String message;

  @override
  String toString() => message;
}

// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

// #############################################################################
/// The answer of the Jira server to one request.
class JiraResponse {
  /// Constructor
  const JiraResponse({required this.status, required this.body});

  /// A realistic instance; tests pass only what they care about.
  factory JiraResponse.example({int? status, String? body}) =>
      JiraResponse(status: status ?? 200, body: body ?? '{}');

  // ...........................................................................
  /// The HTTP status code.
  final int status;

  /// The body, decoded as UTF-8; empty when there is none.
  final String body;
}

// #############################################################################
/// Sends one HTTP request to Jira.
///
/// [JiraTransport.current] uses `dart:io` by default. A program that runs
/// where `dart:io` has no network — compiled to WebAssembly, say — assigns
/// a transport of its own.
abstract class JiraTransport {
  /// Constructor
  const JiraTransport();

  // ...........................................................................
  /// Sends [body] with [method] to [url] and returns the answer.
  Future<JiraResponse> send({
    required String method,
    required Uri url,
    required Map<String, String> headers,
    String? body,
  });

  /// The transport every Jira request goes through.
  static JiraTransport current = const IoJiraTransport();
}

// #############################################################################
/// Sends the requests with the `HttpClient` of `dart:io`.
class IoJiraTransport extends JiraTransport {
  /// Constructor
  const IoJiraTransport();

  // ...........................................................................
  @override
  Future<JiraResponse> send({
    required String method,
    required Uri url,
    required Map<String, String> headers,
    String? body,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(method, url);
      headers.forEach(request.headers.set);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close();
      return JiraResponse(
        status: response.statusCode,
        body: await utf8.decoder.bind(response).join(),
      );
    } finally {
      client.close();
    }
  }
}

#!/usr/bin/env dart

// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_jira/gg_jira.dart';

Future<void> main() async {
  // The Markdown of a story as it goes to Jira
  const md =
      '- [x] The list shows the first **10** runners\n'
      '- [ ] Export as `PDF`';
  print(const JiraMarkup().toWiki(md, (target) => target));
}

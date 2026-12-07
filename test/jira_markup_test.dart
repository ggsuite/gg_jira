// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

// HTML is joined from pieces without spaces on purpose
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'package:gg_jira/gg_jira.dart';
import 'package:test/test.dart';

String? _link(String target) =>
    target.startsWith('#') ? null : 'https://x/$target';

void main() {
  final markup = JiraMarkup.example();

  group('JiraMarkup', () {
    group('toWiki', () {
      test('converts quotes, lists, checkboxes and inline marks', () {
        expect(
          markup.toWiki(
            '> Anna, [Zeitnehmerin](roles.md#z), will\n'
            '> mehr.\n\n'
            '- [ ] ersten **10** Läufer\n'
            '  - [x] in `2` Sekunden\n'
            '1. Eins mit [Anker](#a) und [a|b](c.md)\n\n'
            'Absatz\nweiter',
            _link,
          ),
          '{quote}Anna, [Zeitnehmerin|https://x/roles.md#z], will mehr.'
          '{quote}\n\n'
          '* ☐ ersten *10* Läufer\n'
          '** ☑ in {{2}} Sekunden\n'
          '* Eins mit Anker und [a-b|https://x/c.md]\n\n'
          'Absatz weiter',
        );
      });

      test('converts tables, keeps escaped pipes and empty cells', () {
        expect(
          markup.toWiki(
            '| Ticket | Titel |\n| ---: | --- |\n| [003](t.md) | a \\| b |\n'
            '| x | |',
            _link,
          ),
          '||Ticket||Titel||\n|[003|https://x/t.md]|a &#124; b|\n|x| |',
        );
      });
    });

    group('toMarkdown', () {
      test('is empty for no text', () {
        expect(markup.toMarkdown(null), '');
        expect(markup.toMarkdown(''), '');
      });

      test('turns wiki markup into Markdown', () {
        expect(
          markup.toMarkdown(
            'h2. Story\n\n{quote}Anna\nwill{quote}\n'
            '* ☐ eins\n** ☑ zwei\n* [Link|https://x] {{code}}\n'
            '||A||B||\n|1|a &#124; b|',
          ),
          '## Story\n\n> Anna\n> will\n'
          '- [ ] eins\n  - [x] zwei\n- [Link](https://x) `code`\n'
          '| A | B |\n| --- | --- |\n|1|a \\| b|',
        );
      });

      test('turns HTML into Markdown', () {
        expect(
          markup.toMarkdown(
            '<div><h2>Story</h2><blockquote> Anna </blockquote>'
            '<p>Anna braucht <strong>alle</strong> <b>L</b> '
            '<code>c</code> <tt>t</tt><br/>'
            '<a class="x" href="https://x">Link</a> &amp; &lt;&gt; '
            '&quot;q&quot;&nbsp;!</p><ul><li>eins</li></ul>'
            '<table><tr><th>A</th><td>1</td></tr></table></div>',
          ),
          '## Story\n\n> Anna\n'
          'Anna braucht **alle** **L** `c` `t`\n'
          '[Link](https://x) & <> "q" !\n\n'
          '- eins\n'
          ' | A | 1',
        );
      });
    });
  });
}

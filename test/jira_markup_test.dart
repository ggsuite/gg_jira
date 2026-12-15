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

    group('toWiki with a project', () {
      String wiki(String md) => markup.toWiki(md, _link, project: 'ABC');

      test('writes a link named by an issue key as the plain key', () {
        expect(
          wiki(
            '> See [ABC-12](../tickets/abc-12-x.md).\n\n'
            '- [ABC-7](https://jira.example.com/browse/ABC-7): Import\n\n'
            '| [ABC-3](t.md) | a |\n\n'
            'Also [ABC-12](#a) here',
          ),
          '{quote}See ABC-12.{quote}\n\n'
          '* ABC-7: Import\n\n'
          '||ABC-3||a||\n\n'
          'Also ABC-12 here',
        );
      });

      test('keeps every other link', () {
        expect(
          wiki(
            '[ABC-12 list](x.md) [XYZ-1](y.md) [abc-12](z.md) [ABC-](a.md) '
            '[ABCD-1](b.md) [003](t.md)',
          ),
          '[ABC-12 list|https://x/x.md] [XYZ-1|https://x/y.md] '
          '[abc-12|https://x/z.md] [ABC-|https://x/a.md] '
          '[ABCD-1|https://x/b.md] [003|https://x/t.md]',
        );
        expect(
          markup.toWiki('[ABC-12](x.md)', _link),
          '[ABC-12|https://x/x.md]',
        );
      });
    });

    group('withoutPlaceholders', () {
      const placeholders = ['Bisher keine zugeordnet', 'Keine', 'n. n.', '-'];
      String strip(String md) => markup.withoutPlaceholders(md, placeholders);

      test('is empty for nothing and for placeholders only', () {
        expect(strip(''), '');
        expect(strip('\n\n'), '');
        expect(strip('Keine'), '');
        expect(strip('keine.\n'), '');
        expect(strip('- KEINE\n'), '');
        expect(strip('* [ ] _Keine._\n1. n. n.\n\n-\n'), '');
        expect(strip('- Ziele\n  - Keine\n'), '');
        expect(strip('- Ziele\n  - Mehr\n    - Keine\n\n- A\n\n  - n. n.'), '');
        expect(strip('Bisher keine\nzugeordnet.'), '');
      });

      test('drops the list groups that hold only placeholders', () {
        expect(
          strip(
            '- Anforderungen\n'
            '  - Bisher keine zugeordnet\n'
            '- Ziele\n'
            '  - [X](x.md)\n',
          ),
          '- Ziele\n  - [X](x.md)',
        );
        expect(
          strip(
            'Vorweg.\n\n'
            '- A\n'
            '  - Keine\n\n'
            '- B\n'
            '  - C\n'
            '    - Keine.\n'
            '  - D\n'
            '    - d\n\n'
            '- E\n'
            '  - keine\n\n'
            'Danach.',
          ),
          'Vorweg.\n\n- B\n  - D\n    - d\n\nDanach.',
        );
      });

      test('keeps a group that also holds something else', () {
        const mixed = '- Ziele\n  - Keine\n  - [X](x.md)';
        expect(strip(mixed), mixed);
        const flat = '- Keine\n- Eins';
        expect(strip(flat), flat);
        const text = 'Keine\n\nDoch.';
        expect(strip(text), text);
        const table = '- Keine\n\n| a |';
        expect(strip(table), table);
        const sentence = '- Ziele\n  - Keine Ahnung';
        expect(strip(sentence), sentence);
        const below = '- Ziele\n\nKeine';
        expect(strip(below), below);
      });

      test('knows no placeholder without a list', () {
        expect(markup.withoutPlaceholders('Keine', const []), 'Keine');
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

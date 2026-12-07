// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

/// Turns a link target of a story into a URL; `null` drops the link.
typedef JiraLink = String? Function(String target);

// #############################################################################
/// Converts the Markdown of a story into Jira wiki markup, and Jira text
/// back into a Markdown draft.
class JiraMarkup {
  /// Constructor
  const JiraMarkup();

  /// A realistic instance; tests pass only what they care about.
  factory JiraMarkup.example() => const JiraMarkup();

  // ...........................................................................
  /// Turns [md] into Jira wiki markup, every link through [link].
  String toWiki(String md, JiraLink link) {
    final out = <String>[];
    String? quote;
    void flushQuote() {
      if (quote != null) out.add('{quote}${_inline(quote!, link)}{quote}');
      quote = null;
    }

    for (final line in _blocks(md)) {
      final q = RegExp(r'^>\s?(.*)$').firstMatch(line);
      if (q != null) {
        quote = quote == null ? q[1] : '$quote ${q[1]}';
        continue;
      }
      flushQuote();
      if (line.trim().isEmpty) {
        out.add('');
        continue;
      }
      final item = RegExp(r'^(\s*)(?:[-*]|\d+\.) (\[([ xX])\] )?(.*)$')
          .firstMatch(line);
      if (item != null) {
        final depth = item[1]!.length ~/ 2 + 1;
        final box = item[2] == null ? '' : (item[3] == ' ' ? '☐ ' : '☑ ');
        out.add('${'*' * depth} $box${_inline(item[4]!, link)}');
        continue;
      }
      if (RegExp(r'^\s*\|').hasMatch(line)) {
        if (RegExp(r'^\s*\|[\s|:-]+\|\s*$').hasMatch(line)) continue;
        final cells = line
            .trim()
            .replaceFirst(RegExp(r'^\|'), '')
            .replaceFirst(RegExp(r'\|$'), '')
            .split(RegExp(r'(?<!\\)\|'))
            .map((c) {
              final cell = _inline(c.trim(), link);
              return cell.isEmpty ? ' ' : cell;
            });
        final header = out.isEmpty || !out.last.startsWith('|');
        out.add(header ? '||${cells.join('||')}||' : '|${cells.join('|')}|');
        continue;
      }
      out.add(_inline(line.trim(), link));
    }
    flushQuote();
    return out.join('\n').trim();
  }

  // ...........................................................................
  /// Turns Jira text — wiki markup or HTML — into a Markdown draft.
  String toMarkdown(String? text) {
    if (text == null || text.isEmpty) return '';
    return RegExp(r'^\s*<').hasMatch(text)
        ? _htmlToMarkdown(text)
        : _wikiToMarkdown(text);
  }

  // ######################
  // Private
  // ######################

  // ...........................................................................
  String _inline(String md, JiraLink link) => md
      .replaceAll(r'\|', '&#124;')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), (m) {
        final url = link(m[2]!);
        return url == null ? m[1]! : '[${m[1]!.replaceAll('|', '-')}|$url]';
      })
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => '{{${m[1]}}}')
      .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => '*${m[1]}*');

  // ...........................................................................
  /// One line per paragraph, list item or table row.
  List<String> _blocks(String md) {
    final out = <String>[];
    for (final line in md.split('\n')) {
      final starts =
          RegExp(r'^\s*([-*]|\d+\.) ').hasMatch(line) ||
          RegExp(r'^\s*[|>]').hasMatch(line) ||
          line.trim().isEmpty ||
          out.isEmpty ||
          out.last.trim().isEmpty;
      if (starts) {
        out.add(line);
      } else {
        out.last = '${out.last} ${line.trim()}';
      }
    }
    return out;
  }

  // ...........................................................................
  String _wikiToMarkdown(String wiki) => wiki
      .replaceAllMapped(
        RegExp(r'^h([1-6])\.\s*', multiLine: true),
        (m) => '${'#' * int.parse(m[1]!)} ',
      )
      .replaceAllMapped(
        RegExp(r'\{quote\}([\s\S]*?)\{quote\}'),
        (m) => m[1]!.trim().split('\n').map((l) => '> $l').join('\n'),
      )
      .replaceAllMapped(
        RegExp(r'^(\*+) ', multiLine: true),
        (m) => '${'  ' * (m[1]!.length - 1)}- ',
      )
      .replaceAllMapped(
        RegExp(r'^(\s*- )☐ ', multiLine: true),
        (m) => '${m[1]}[ ] ',
      )
      .replaceAllMapped(
        RegExp(r'^(\s*- )☑ ', multiLine: true),
        (m) => '${m[1]}[x] ',
      )
      .replaceAllMapped(
        RegExp(r'\[([^|\]]+)\|([^\]]+)\]'),
        (m) => '[${m[1]}](${m[2]})',
      )
      .replaceAllMapped(RegExp(r'\{\{([^}]+)\}\}'), (m) => '`${m[1]}`')
      .replaceAllMapped(RegExp(r'^\|\|(.*)\|\|\s*$', multiLine: true), (m) {
        final cells = m[1]!.split('||');
        final rule = cells.map((_) => ' --- |').join();
        return '| ${cells.join(' | ')} |\n|$rule';
      })
      .replaceAll('&#124;', r'\|');

  // ...........................................................................
  String _htmlToMarkdown(String html) {
    RegExp re(String pattern) => RegExp(pattern, caseSensitive: false);
    return html
        .replaceAll(re(r'<br\s*/?>'), '\n')
        .replaceAllMapped(
          re(r'<h([1-6])[^>]*>([\s\S]*?)</h\1>'),
          (m) => '\n${'#' * int.parse(m[1]!)} ${m[2]}\n',
        )
        .replaceAllMapped(
          re(r'<blockquote[^>]*>([\s\S]*?)</blockquote>'),
          (m) => '\n> ${m[1]!.trim()}\n',
        )
        .replaceAll(re(r'<li[^>]*>'), '\n- ')
        .replaceAllMapped(
          re(r'<a [^>]*href="([^"]*)"[^>]*>([\s\S]*?)</a>'),
          (m) => '[${m[2]}](${m[1]})',
        )
        .replaceAllMapped(
          re(r'<(strong|b)>([\s\S]*?)</\1>'),
          (m) => '**${m[2]}**',
        )
        .replaceAllMapped(re(r'<(code|tt)>([\s\S]*?)</\1>'), (m) => '`${m[2]}`')
        .replaceAll(re(r'</(p|div|ul|ol|tr|table)>'), '\n')
        .replaceAll(re(r'<t[hd][^>]*>'), ' | ')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}

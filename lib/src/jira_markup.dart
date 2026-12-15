// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

/// Turns a link target of an item into a URL; `null` drops the link.
typedef JiraLink = String? Function(String target);

// #############################################################################
/// Converts the Markdown of an item into Jira wiki markup, and Jira text
/// back into a Markdown draft.
class JiraMarkup {
  /// Constructor
  const JiraMarkup();

  /// A realistic instance; tests pass only what they care about.
  factory JiraMarkup.example() => const JiraMarkup();

  // ...........................................................................
  /// Turns [md] into Jira wiki markup, every link through [link].
  ///
  /// - [project] the key of the Jira project: a link whose text is one of
  ///   its issue keys, e.g. `[ABC-12](x.md)`, becomes the plain key, which
  ///   Jira links itself
  String toWiki(String md, JiraLink link, {String? project}) {
    final out = <String>[];
    final key = project == null
        ? null
        : RegExp('^${RegExp.escape(project)}-\\d+\$');
    String inline(String md) => _inline(md, link, key);
    String? quote;
    void flushQuote() {
      if (quote != null) out.add('{quote}${inline(quote!)}{quote}');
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
      final item = _item.firstMatch(line);
      if (item != null) {
        final depth = item[1]!.length ~/ 2 + 1;
        final box = item[2] == null ? '' : (item[3] == ' ' ? '☐ ' : '☑ ');
        out.add('${'*' * depth} $box${inline(item[4]!)}');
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
              final cell = inline(c.trim());
              return cell.isEmpty ? ' ' : cell;
            });
        final header = out.isEmpty || !out.last.startsWith('|');
        out.add(header ? '||${cells.join('||')}||' : '|${cells.join('|')}|');
        continue;
      }
      out.add(inline(line.trim()));
    }
    flushQuote();
    return out.join('\n').trim();
  }

  // ...........................................................................
  /// Leaves out of [md] what holds nothing: a list item whose sub-items
  /// are all [placeholders], with them, e.g. `- Goals` above
  /// `  - None assigned yet`. Returns the empty text when only
  /// placeholders or nothing is left.
  ///
  /// A placeholder is a list item or a paragraph whose text is one of
  /// [placeholders], without a trailing period and in any case.
  String withoutPlaceholders(String md, List<String> placeholders) {
    final known = {for (final p in placeholders) _bare(p)};
    final lines = _blocks(md);
    // The indent of each list item and its text; null for other lines
    final items = [
      for (final line in lines)
        if (_item.firstMatch(line) case final m?)
          (m[1]!.length, m[4]!)
        else
          null,
    ];
    // Where what is below the list item at i ends
    int end(int i) {
      var end = i + 1;
      for (var j = i + 1; j < lines.length; j++) {
        if (items[j] case (final indent, _) when indent > items[i]!.$1) {
          end = j + 1;
        } else if (lines[j].trim().isNotEmpty) {
          break;
        }
      }
      return end;
    }

    bool isLeaf(int i) => end(i) == i + 1;
    bool isPlaceholder(int i) =>
        known.contains(_bare(items[i]?.$2 ?? lines[i]));
    final kept = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final last = items[i] == null ? i : end(i) - 1;
      final leaves = [
        for (var j = i + 1; j <= last; j++)
          if (items[j] != null && isLeaf(j)) j,
      ];
      if (leaves.isNotEmpty && leaves.every(isPlaceholder)) {
        i = last;
      } else {
        kept.add(i);
      }
    }
    final said = kept.where((i) => lines[i].trim().isNotEmpty);
    if (said.every(isPlaceholder)) return '';
    return kept
        .map((i) => lines[i])
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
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

  // A list item: indent, checkbox and text
  static final _item = RegExp(r'^(\s*)(?:[-*]|\d+\.) (\[([ xX])\] )?(.*)$');

  /// [text] as placeholders are compared: without emphasis, a trailing
  /// period and case.
  static String _bare(String text) => text
      .trim()
      .replaceAll(RegExp(r'^[*_`]+|[*_`]+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .trim()
      .toLowerCase();

  // ...........................................................................
  String _inline(String md, JiraLink link, RegExp? key) => md
      .replaceAll(r'\|', '&#124;')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), (m) {
        if (key != null && key.hasMatch(m[1]!)) return m[1]!;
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

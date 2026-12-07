<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# gg_jira

[English](README.md) | Deutsch

[![CI](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml/badge.svg)](https://github.com/ggsuite/gg_jira/actions/workflows/quick_check.yaml)
[![pub package](https://img.shields.io/pub/v/gg_jira.svg)](https://pub.dev/packages/gg_jira)

Gleicht die User Stories eines Projektmanagement-Repos in beide Richtungen
mit Jira ab: status, pull und push über die REST-API von Jira.

## Motivation

Die Stories eines Projekts werden im Repo geplant, die Stakeholder lesen
sie aber in Jira und planen dort die Sprints. `gg_jira` hält beide Seiten
gleich: Das Repo bleibt die Quelle der Wahrheit, keine Änderung in Jira
geht verloren, und eine neue Story kommt erst nach Jira, wenn jemand sie
schickt.

## Installation

```bash
dart pub add gg_jira
```

## Verwendung

`GgJira` ist ein Befehl mit vier Unterbefehlen. Im Repo ausführen:

```bash
jira status                  # was neu, geändert oder im Konflikt ist
jira pull [--write]          # was sich in Jira geändert hat; --write übernimmt Sprint und Lead
jira push [files] [--write]  # Stories anlegen und aktualisieren; --resolved <file>
jira token                   # wie man das Jira-Token erstellt und setzt
```

Die Einstellungen stehen in `jira.jsonc` im Wurzelordner des Repos, das
persönliche Zugriffstoken in der Umgebungsvariable `JIRA_TOKEN`. Ohne
Token, oder mit einem, das Jira ablehnt, gibt jeder Befehl die Anleitung
zum Token aus.

Die Umwandlungen lassen sich auch einzeln nutzen:

```dart
import 'package:gg_jira/gg_jira.dart';

Future<void> main() async {
  // Das Markdown einer Story, wie es nach Jira geht
  const md =
      '- [x] The list shows the first **10** runners\n'
      '- [ ] Export as `PDF`';
  print(const JiraMarkup().toWiki(md, (target) => target));
}
```

Ausgabe:

```text
* ☑ The list shows the first *10* runners
* ☐ Export as {{PDF}}
```

## Grenzen

- Nur Jira Data Center und Server; Jira Cloud braucht eine andere Art Token
- Nur die Stories des aktuellen Quartals werden abgeglichen
- Legt keine Sprints und keine Epics an; setzt nur den Sprint einer neuen
  Story

## Funktionsweise

- Eine Story ist ein Issue mit dem Label des Repos
- Nach jedem Push hält die Issue-Property `pmRepo` einen Hash der Datei und
  der Jira-Seite; `status` vergleicht beide und erkennt, was sich wo
  geändert hat
- Jede Anfrage läuft über `package:http`, mit einer Verbindung je Befehl;
  ein Programm ohne Netz in `dart:io`, etwa nach WebAssembly übersetzt,
  setzt mit `runWithClient` einen eigenen Client

## Status

Vor 1.0 — die API kann sich zwischen Minor-Versionen ändern.

## Lizenz

MIT — siehe [LICENSE](LICENSE).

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

Gleicht die Epics und Tickets eines Projektmanagement-Repos in beide
Richtungen mit Jira ab: status, pull und push über die REST-API von Jira.

## Motivation

Die Epics und Tickets eines Projekts werden im Repo geplant, die
Stakeholder lesen sie aber in Jira und planen dort die Sprints. `gg_jira`
hält beide Seiten gleich: Das Repo bleibt die Quelle der Wahrheit, keine
Änderung in Jira geht verloren, und nichts kommt nach Jira, ohne dass
jemand es schickt.

## Installation

```bash
dart pub add gg_jira
```

## Verwendung

`GgJira` ist ein Befehl mit vier Unterbefehlen. Im Repo ausführen:

```bash
jira status                        # was neu, geändert oder im Konflikt ist
jira pull [--write]                # was sich in Jira geändert hat; --write übernimmt Sprint, Lead und Labels
jira push [files] [--all] [--write] # Epics und Tickets anlegen und aktualisieren; --resolved <file>
jira token                         # wie man das Jira-Token erstellt und setzt
```

Abgeglichen werden die Dateien in `pm/<lang>/<yyyy>-Q<n>/epics` und
`pm/<lang>/<yyyy>-Q<n>/tickets` des neuesten Quartals, ohne `000-*`. Ihre
erste Zeile ist `# <Nummer>: <Titel>`.

`push` schickt nur, was man ihm sagt: die genannten Dateien, Epics oder
Tickets, oder mit `--all` alle, die im Repo neu oder geändert sind, Epics
zuerst. Ohne Dateien und ohne `--all` schickt es nichts und endet mit 1.
Ohne `--write` zeigt es nur, was es schicken würde.

Nach Jira geht nur, was auf dem Hauptzweig oder auf einem gepushten Zweig
eingecheckt ist; ein Ticket wird also abgeglichen, sobald sein Zweig
gepusht ist. Ist das Repo ein git-Arbeitsverzeichnis, läuft `push` — auch
der Probelauf — auf `repoBranch` aus `jira.jsonc` (Vorgabe `main`) und auf
jedem anderen Zweig, der gepusht ist: Er hat einen Upstream, der jeden
seiner Commits enthält. Auf einem Zweig ohne Upstream oder mit Commits,
die der Upstream noch nicht hat, bricht es vor der ersten Anfrage ab:
`Push the branch <branch> first: only what is pushed goes to Jira.` Ist
kein Zweig ausgecheckt, bricht es ab mit `The repo is on no branch
(detached HEAD). Check out main or a pushed branch first: only what is on
one of them goes to Jira.` Eine Datei mit nicht eingecheckten Änderungen
in einer ihrer Sprachkopien wird zurückgehalten, auf dem Hauptzweig mit
`commit it first; only what is committed goes to Jira`, auf einem anderen
Zweig mit `commit and push it first; only what is pushed goes to Jira`;
die anderen Dateien gehen weiter und der Push endet mit 1. `status` und
`pull` laufen auf jedem Zweig. Ein Repo, das kein git-Arbeitsverzeichnis
ist, wird nicht geprüft.

Ein Push, der Vorgänge anlegt, benennt ihre Dateien auf die Jira-Schlüssel
um. Auf einem Zweig wie auf dem Hauptzweig sind diese Änderungen danach
nicht eingecheckt: einchecken und, auf einem Zweig, erneut pushen, bevor
die Dateien wieder nach Jira gehen.

Die Links in Jira — in der Beschreibung, in der Fußzeile und der
Remote-Link — führen immer auf `repoBranch`, gleich von welchem Zweig der
Push lief: Sie funktionieren, sobald der Zweig gemergt ist.

Ein Vorgang merkt sich den Zweig, von dem er gepusht wurde. In einem
Arbeitsverzeichnis, das seine Datei nicht enthält, etwa auf dem Hauptzweig
vor dem Merge, zeigt `status` ihn als `on a branch`, mit `(branch <name>)`:
Er ist kein neuer Vorgang, `pull` listet ihn nicht, und für ihn wird keine
Datei geschrieben. Er kommt mit seinem Zweig. Ein Vorgang mit dem Label
des Repos, den kein Push angelegt hat oder der gepusht wurde, bevor der
Zweig gemerkt wurde, bleibt `new in Jira`.

Ein Epic oder Ticket, das im Repo fertig ist, sein Status steht in `done`,
und in Jira den letzten Status seines Wegs aus `statuses` erreicht hat, ist
`closed`: Es hat den Sync verlassen, `pull` listet es nicht und `push`
überträgt es nicht. Eines, das im Repo fertig ist und noch keinen
Jira-Schlüssel hat, ist `new in repo` wie jedes andere: Der Push legt es
an, schiebt es auf diesen letzten Status, und von da an ist es `closed`.
Der Push, der einen Vorgang schließt, scheitert nicht
daran, dass der Workflow den geschlossenen Vorgang schreibschützt; er merkt
`closed in Jira; it takes no further changes` an. Ein Feld, das Jira für
einen Vorgang ablehnt, wird weggelassen und genannt.

- Ein neues Element bekommt seinen Jira-Schlüssel: Dateiname, Titelzeile,
  Zeile `Jira` — fehlt sie, über der Zeile `Status` eingefügt — und jeder
  Link im aktuellen Quartal und in den READMEs. Aus `004-x.md` wird
  `abc-12-x.md`, aus `2026-12-05-004-x.md` wird `2026-12-05-abc-12-x.md`
- Der Schlüssel eines Elements ist seine Zeile `Jira`, sonst die Nummer
  seiner Titelzeile oder sein Dateiname, wenn sie ein Schlüssel des
  Projekts ist
- Ein Ticket verweist auf sein Epic: der erste Link auf `epics/<Datei>.md`
  in seinem Abschnitt „Contributes to"
- Ein Ticket kommt in den Sprint, den seine Zeile `Sprint` nennt — den Teil
  vor dem ersten Komma, z. B. `ABC-2026-49/50` aus `ABC-2026-49/50,
  Primärstory` —, wenn dieser Sprint auf dem Board `board` aus
  `jira.jsonc` aktiv oder künftig ist; der Name passt genau oder ohne
  Rücksicht auf Groß- und Kleinschreibung, mit oder ohne führendes `Sprint`
- Ein Ticket ohne Sprint, mit einem Platzhalter (`offen`, `open`, `-`,
  `n. n.`) oder mit einem geschlossenen oder unbekannten Sprint bleibt bei
  jedem Push in seinem aktiven oder künftigen Sprint, sonst kommt es in
  `sprint` aus `jira.jsonc`. Ein geschlossener oder unbekannter Sprint wird
  gemeldet, nie angelegt; ohne `board` meldet der Push, dass ein Sprint
  genannt, aber nicht gesendet wird
- Ein Ticket, dessen Zeile `Sprint` `Backlog` nennt — ohne Rücksicht auf
  Groß- und Kleinschreibung, der Teil vor dem ersten Komma —, ist in
  keinem Sprint: Der Push sucht keinen Sprint, setzt es nie in `sprint`
  aus `jira.jsonc` und nimmt das Issue aus einem aktiven oder künftigen
  Sprint heraus, in dem es steckt, mit dem Hinweis
  `moved to the backlog`. `backlog` in `jira.jsonc` nennt die Wörter, die
  für das Backlog stehen, Vorgabe `Backlog`
- Ein fertiges Ticket (Status in `done`) kommt nicht in `sprint` aus
  `jira.jsonc`; ein Sprint, den seine Zeile nennt, wird weiterhin gesetzt,
  wenn er aktiv oder künftig ist
- Epics bekommen nie einen Sprint, und es wird nie ein Sprint angelegt.
  Ohne `--write` zeigt der Push ein Ticket, dessen Sprint sich ändert, mit
  `(sprint A → B)`, und eines, das er aus seinem Sprint nähme, mit
  `(sprint A → Backlog)`
- Ein Issue, das in Jira aus seinem Sprint genommen wurde, ist
  `changed in Jira`: `pull --write` schreibt `Backlog`, das erste Wort aus
  `backlog`, in die Zeile `Sprint` eines Tickets, das einen Sprint nennt
- Die Labels eines Elements sind die durch Komma getrennten Namen seiner
  Zeile `Labels`, z. B. `| Labels: | devops, next-sprint |`; Links und
  Backticks um einen Namen zählen nicht, und eine leere Zeile, eine
  fehlende oder ein Platzhalter heißt: keine. Ein Push macht die Labels
  des Issues zu genau diesen plus dem Label des Repos, das immer bleibt
  und nie in die Zeile geschrieben wird: ein Label, das die Zeile
  verlässt, verlässt das Issue
- Jira-Labels enthalten keine Leerzeichen: eine Datei mit einem solchen
  Label wird abgelehnt, mit der klein geschriebenen Form mit
  Bindestrichen, die stattdessen zu schreiben ist, z. B. `nice-to-have`
  für `Nice to have`; die anderen Dateien gehen weiter
- Ein in Jira gesetztes oder entferntes Label macht das Issue
  `changed in Jira`. `pull` zeigt `labels: a, b → a, c`; `pull --write`
  schreibt die Labels in die Zeile `Labels` jeder Sprachkopie — fehlt die
  Zeile, wird sie unter der Zeile `Status` eingefügt — und hängt jedes
  Label, das der Label-Katalog nicht kennt, an den Katalog jeder Sprache
  an. Die Datei hat sich geändert, also wird sie mit `--resolved`
  gepusht, wie nach einem übernommenen Sprint oder Lead
- Der Label-Katalog ist `pm/<lang>/<yyyy>-Q<n>/labels.md`: eine
  Überschrift `## <Label>` je Label, bei Bedarf mit einer Zeile
  Beschreibung darunter. `pull --write` hängt nur `## <Label>` an, legt
  die Datei mit dem Titel `# Labels` an, wenn sie fehlt, und entfernt nie
  ein Label
- Im Text, der nach Jira geht, wird ein Link, dessen Text ein
  Issue-Schlüssel des Projekts ist, z. B.
  `[ABC-12](../tickets/abc-12-x.md)`, zum bloßen Schlüssel `ABC-12`, den
  Jira selbst verlinkt; jeder andere Link bleibt ein Link
- Was nichts enthält, wird nicht geschickt: ein Abschnitt der
  Beschreibung oder die Akzeptanzkriterien, deren Listenpunkte und
  Absätze alle Platzhalter sind, entfallen, ebenso ein Listenpunkt, dessen
  Unterpunkte alle Platzhalter sind, z. B. `- Anforderungen` über
  `  - Bisher keine zugeordnet`. Eine Gruppe, die auch anderes enthält,
  geht ganz nach Jira. Ein Platzhalter ist ein Text aus `placeholders` in
  `jira.jsonc`, mit oder ohne Punkt am Ende, ohne Rücksicht auf Groß- und
  Kleinschreibung. Die Dateien werden dadurch nie geändert
- Ein fertiges Element (Status in `done`) ohne Jira-Schlüssel wird wie
  jedes andere neue abgeglichen: Der Push legt den Vorgang an, setzt
  Felder und Link und schiebt ihn entlang `statuses` auf seinen letzten
  Status, was ihn schließt
- Ein Issue, dessen Typ nicht zur Art passt, wird abgelehnt; erst in Jira
  auf den richtigen Typ verschieben

Die Einstellungen stehen in `jira.jsonc` im Wurzelordner des Repos, das
persönliche Zugriffstoken in der Umgebungsvariable `JIRA_TOKEN`. Ohne
Token, oder mit einem, das Jira ablehnt, gibt jeder Befehl die Anleitung
zum Token aus.

Die Status in `statuses` gehören mit ihren Ids hinein, z. B.
`"Entwurf": "10210"` oder als Weg `"done": ["3", "10211"]`. Jira übersetzt
die Namen von Status und Issue-Typen in die Profilsprache jedes Nutzers:
Der eine liest `Eingegangen` und `In Progress`, der andere `To Do` und
`In Entwicklung` für dieselben zwei Status. Ein Weg aus Namen schiebt den
Vorgang nur für Nutzer einer Sprache; die Ids sind für alle gleich. Ein
Eintrag von `statuses` passt auf einen Jira-Status, wenn er dessen Id oder
dessen Name ist, Namen gehen also weiter, wo alle dieselben lesen. Für
`issueTypes` gilt dasselbe: Ein Wert nur aus Ziffern ist eine Id, und ein
neuer Vorgang wird mit ihr angelegt. Die Ids der Status je Issue-Typ
listet `<baseUrl>/rest/api/2/project/<project>/statuses`, die Ids der
Issue-Typen des Projekts `<baseUrl>/rest/api/2/project/<project>`.

Die Schlüssel von `jira.jsonc` mit ihren Vorgaben stehen in
der [englischen README](README.md#usage), darunter `statusFields.labels`
(Vorgabe `Labels`), die Zeile mit den Labels, `placeholders`, die Texte,
die für „nichts" stehen, `backlog` (Vorgabe `["Backlog"]`), die Wörter
der Zeile `Sprint`, die „in keinem Sprint" bedeuten, und `repoBranch`
(Vorgabe `main`), der Hauptzweig, auf den die Links in Jira führen;
`issueType` und `sections.description` aus
0.1 werden mit einem Hinweis abgelehnt.

Die Umwandlungen lassen sich auch einzeln nutzen:

```dart
import 'package:gg_jira/gg_jira.dart';

Future<void> main() async {
  // Das Markdown eines Epics, wie es nach Jira geht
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
- Nur die Epics und Tickets des aktuellen Quartals werden abgeglichen
- Legt keine Sprints an; setzt ein Ticket nur in einen aktiven oder
  künftigen Sprint von `board`, in den Sprint aus `jira.jsonc` oder aus
  seinem Sprint ins Backlog
- Schickt nur eingecheckte Dateien, vom Zweig `repoBranch` oder von einem
  gepushten Zweig; die Prüfung braucht `git` im Pfad
- Ein Link in Jira auf ein Ticket, das von einem Zweig gepusht wurde, führt
  ins Leere, bis der Zweig gemergt ist
- Entfernt nie ein Label aus `labels.md`

## Funktionsweise

- Ein Epic oder Ticket ist ein Issue mit dem Label des Repos
- Die verglichene Jira-Seite umfasst Zusammenfassung, Status, Bearbeiter,
  Issue-Typ, Sprint, die Labels ohne das des Repos, die Texte und den
  Epic-Link. Status und Issue-Typ zählen mit ihren Ids, ein Vorgang, den
  ein Nutzer abgeglichen hat, ist also auch für einen Nutzer mit anderer
  Sprache `in sync`; ihre Namen stehen nur zum Anzeigen daneben. Ein
  Vorgang, der bis 0.3.4 abgeglichen wurde, als die Namen zählten, bleibt
  `in sync`, und der nächste Push schreibt die Ids
- Nach jedem Push hält die Issue-Property `pmRepo` einen Hash der Datei und
  der Jira-Seite; `status` vergleicht beide und erkennt, was sich wo
  geändert hat. Sie hält außerdem den Pfad der Datei und den Zweig des
  Pushs; daran wird ein Vorgang ohne Datei als `on a branch` von
  `new in Jira` unterschieden. Nur für diese Vorgänge wird sie gelesen
- Jede Anfrage läuft über `package:http`, mit einer Verbindung je Befehl;
  ein Programm ohne Netz in `dart:io`, etwa nach WebAssembly übersetzt,
  setzt mit `runWithClient` einen eigenen Client

## Status

Vor 1.0 — die API kann sich zwischen Minor-Versionen ändern.

## Lizenz

MIT — siehe [LICENSE](LICENSE).

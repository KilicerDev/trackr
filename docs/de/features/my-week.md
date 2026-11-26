---
title: Meine Woche
description: Meine Woche ist ein persönliches Planungsboard. Plane Aufgaben auf Tage und behalte die Summe deiner Schätzungen gegen einen 8-Stunden-Tag und eine 40-Stunden-Woche im Blick.
order: 2
updated: 2026-11-26
---

## So funktioniert es

Meine Woche zeigt sieben Tage (Montag bis Sonntag) plus einen Bereich **Ungeplant** mit drei Reitern: _vergangen_ für geplante Tage, die vorbei sind, _meine_ für deine eigenen offenen Aufgaben und _andere_ für jede weitere offene Aufgabe, die du sehen kannst. Die Planung ist persönlich: Dieselbe Aufgabe kann bei verschiedenen Personen auf verschiedenen Tagen liegen.

Wechsle in der Werkzeugleiste zwischen **Liste** und **Board**. Trackr speichert deine Auswahl in deinen Ansichtseinstellungen. Das Board zeigt für jeden der sieben Tage eine Spalte, gefolgt von **Ungeplant**. Scrolle horizontal, um die weiteren Spalten zu erreichen.

- Den geplanten Tag einer Aufgabe setzt du über **Planen für** im Detailbereich der Aufgabe, oder du legst mit **Aufgabe hinzufügen** direkt in einem Tag eine neue an.
- Die Kapazität wird gegen die `estimate` jeder Aufgabe gerechnet. Aufgaben ohne Schätzung zählen **60 Minuten**; wurde Zeit gebucht, zählt stattdessen die gebuchte Zeit.
- Die Kapazität ist fest **8 Stunden pro Tag** und **40 Stunden pro Woche** (Montag bis Freitag). Der Kopf zeigt die geplanten Stunden gegen die Woche, jeder Tag seine eigene Auslastung.
- Überschreitet ein Tag die Kapazität, wird sein Balken rot.

> [!WARNING]
> **Kapazität ist eine weiche Grenze**
>
> Trackr warnt, blockiert aber nie. Du kannst dich immer übernehmen. Ziel ist Sichtbarkeit, nicht Durchsetzung.

## Schnellerfassung

In der Ansicht **Liste** versteht der Composer **Aufgabe hinzufügen** in jedem Tag etwas Kurzschrift: Titel tippen, `+SCM` für ein Projekt, `!high` für eine Priorität, `@name` zum Zuweisen und `~2h` oder `~30m` für eine Schätzung. Die Aufgabe wird auf den Tag geplant, dessen Composer du geöffnet hast.

Wähle im **Board** die Schaltfläche **Aufgabe hinzufügen** in einer Tagesspalte. Im Aufgabenformular sind dieser Tag und du als zuständige Person bereits ausgewählt.

## Navigation

- Wechsle Wochen mit den Pfeilen oder springe per `?week=2026-09-07` in der URL zu einer Woche. Jedes Datum funktioniert; es springt auf den Montag dieser Woche.
- Trackr merkt sich die zuletzt angesehene Woche, sodass du beim Öffnen dort weitermachst.
- Die iOS-App plant mit Uhrzeiten, siehe unten.

## Zeitraster (iOS-App)

In der iOS-App ist Meine Woche ein Zeitraster: auf dem iPad Montag bis Freitag nebeneinander (Samstag und Sonntag erscheinen, wenn dort etwas geplant ist), auf dem iPhone ein Tag nach dem anderen.

- **Aufgabe reinziehen.** Halte eine Karte unter **Nicht eingeplant** gedrückt und zieh sie ins Raster. Sie bekommt die Länge dessen, was von ihrer Schätzung übrig ist (ohne Schätzung 1 Stunde), auf 15 Minuten gerundet. Tippst du eine Karte an, setzt **Einplanen** sie in die nächste freie Lücke des Tages.
- **Verschieben, Länge ändern, teilen.** Halte einen Block gedrückt, um ihn auf eine andere Zeit oder einen anderen Tag zu ziehen; am Griff unten änderst du seine Länge. Lässt du nach dem Gedrückthalten los, ohne zu ziehen, öffnet sich sein Menü: Aufgabe öffnen, Timer starten, **Teilen** (in zwei Hälften, die du einzeln verschieben kannst) oder aus dem Plan nehmen. Eine Aufgabe kann mehrere Blöcke haben, auch über mehrere Tage.
- **Eigene Blöcke.** Mit **+ Block** legst du einen Termin (mit Ort oder Link, etwa Teams), eine Pause oder Fokuszeit an. Die gehören nur dir, niemand sonst sieht sie.
- **Kapazität** zählt die eingeplante Zeit von Aufgaben-Blöcken und Terminen gegen 8 Stunden pro Tag; Pausen und Fokuszeit zählen nicht. Die rote Linie zeigt die aktuelle Uhrzeit.

Wer eine Aufgabe ins Raster legt, plant sie damit auch auf diesen Tag, sodass die Tagesansicht im Web sie dort zeigt. Die Uhrzeiten gelten nur für dich: Dieselbe Aufgabe kann bei verschiedenen Personen zu verschiedenen Zeiten liegen.

Die App liest und schreibt das Raster über `GET /api/v1/week?start=YYYY-MM-DD`, `POST /api/v1/week/blocks` und `PATCH`/`DELETE /api/v1/week/blocks/:id`.

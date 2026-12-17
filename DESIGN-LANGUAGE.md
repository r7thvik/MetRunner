# MetRunner design language

MetRunner is a dark rehearsal instrument. The interface has two jobs: help someone find a place in the show, then make the beat readable at a glance. Carry that hierarchy into other projects. Give the main task the strongest visual treatment and let context recede.

## Color

| Role | Reference | Use |
| --- | --- | --- |
| Ink | `#1A1A1A` | Full-screen canvas, grid gutters, text on lime or silver |
| Panel | `#282828` | Resting dock buttons and quiet control surfaces |
| Grid | `#3C3C3C` | Inactive playback cells |
| Silver | `#C2C2C2` | Supporting labels, inactive beat numbers, and the Stop button |
| White | `#FFFFFF` | Primary text and normal click flashes |
| Turf lime | `#C7FF30` | Play, advance, active states, accent beats, timing markers and section rules |
| Black | `#000000` | Muted click squares, with a visible white outline |
| System red | Platform destructive color | Delete actions and swipe reveal |

Hex values are rounded from the SwiftUI tokens. Use ink text on lime fills. Carry state through icons, words, shapes or a value as well as color. A silent playback beat uses a gray flash around `#9C9C9C`, while a muted square in the editor stays black.

## Typography and iconography

- Use Helvetica Neue Bold for identity, show and set names, and large numeric readouts. In MetRunner, the wordmark starts at 20 pt, the show name at 46 pt and set names at 21 pt. These three labels scale relative to system text styles. Tracking is slightly tight.
- Use the system font for controls, forms and supporting copy. Use monospaced digits for values that update or line up, including measure numbers, BPM and percentages.
- Reserve tracked uppercase for short instrumentation labels and status. Use sentence case for actions. Keep metadata compact, as in `8 counts · mm. 1–2`.
- Use familiar platform symbols for play, stop, settings, speaker, undo and overflow. The four lime bars beside the wordmark are decorative. Hide decorative marks from assistive technology.

## Layout and controls

- Use a flat, edge-to-edge dark canvas. Reserve rounded, grouped surfaces for native forms, sheets and system menus. Use thin dividers for rows and 2 pt lime rules to mark major sections.
- Start with an 18 pt horizontal inset on primary content. On the show screen, use a fixed 44 pt number or Play column and align child rows and add actions on a 52 pt inset. Indentation shows the part → set → measure hierarchy.
- Give important controls at least 44 pt of hit area. The main Play tile is a square lime button with a dark triangle. Full-width transport buttons are at least 56 pt tall. Advance is lime and Stop is silver.
- Keep frequently used settings in a persistent dock. MetRunner uses four equal-width, 78 pt tall tiles with a symbol over a short label. Active modes reverse to ink on lime. The speaker route and contextual Undo sit beneath them.
- Use native navigation, form controls and confirmation alerts for secondary tasks. A measure’s three dots open its editor directly. Keep primary actions visible on the main screen, and put infrequent editing actions where their object is clear.

## Timing, states and motion

- Make the live beat grid the largest element during playback. Use flat rectangular cells and dark gutters. Keep other information to a short status line, compact stats and a transport edge.
- Use square marks consistently in previews, count-ins and editors. Off uses black with a minus, click uses white with a dot, and accent uses lime with a chevron. Add numbers and a legend when the marks are editable.
- In playback, use lime for an accented beat, white for a regular beat, gray for silence and a thin lime edge mark for boundaries. Scale the grid to the count. When numbered cells become too small, show the current number prominently.
- Make pause, count-in, hold and stop legible in labels. Use motion for direct feedback. Sets expand with a short snappy transition of about 220 ms. A swiped measure follows the finger and reveals a red trash affordance. It resets in about 200 ms and asks before deletion. Undo only highlights when it can act.
- On a precision control like the BPM dial, pair the lime pointer, numbered ticks and large center value with explicit plus and minus buttons and an adjustable accessibility action. Gestures are shortcuts.

## Applying this to another project

Name the one action or reading the screen serves. Give it the strongest contrast, support it with a short context line, and keep secondary controls in predictable places. Reuse the hierarchy, state colors, compact labels and responsive feedback. Reuse the grid or dial only when that control fits the task. Check the design on a small screen, at larger text sizes, in a disabled state, and with assistive technology.

Implementation references: [show screen and tokens](MetRunner/App.swift), [editor and dial](MetRunner/Editor.swift), [rehearsal and beat grid](MetRunner/Rehearsal.swift).

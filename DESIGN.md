# Luma design system

Luma pairs an open lake at dawn with a twelve-petal blue flower. The same vector flower identifies the application, marks each assistant response and appears on the home screen. The Mac app draws all three sizes in SwiftUI. The landscape is an original generated illustration. Content screens use solid surfaces so the artwork never competes with a document.

## Color tokens

The source of truth is `Sources/Luma/Design.swift`. All hex values use sRGB.

| Ink | Value | Purpose |
| --- | --- | --- |
| primary | #1C2840 | Main text and headings |
| muted | #606E84 | Secondary text and symbols |
| faint | #808BA0 | Hints and shortcuts |
| blue | #4265E3 | Action controls, selected text |
| selected | #E6EDFE | Selected navigation, user messages |
| rail | #F5F7FB | Sidebar and source badges |
| canvas | #FCFDFF | Workspace |
| rule | primary at 10% | Dividers and outlines |
| good | #29856C | Completed tasks |
| accent | #587AF5 → #3E5ED9 | Vertical primary button gradient |

Bloom uses twelve ellipses rotated in 30° increments. Each ellipse uses a diagonal #9EE4FF → #598AFF → #644BDD gradient with multiply blending inside an isolated compositing group.

## Type and dimensions

| Token | Specification |
| --- | --- |
| display | System serif medium, 44 pt greeting, 36 pt page, 26 pt dialog |
| label | System medium, 14 pt |
| body | System regular, 15 pt with 5 pt additional message leading |
| small | System medium, 12 pt |
| rail | 224 pt wide |
| column | 680 pt maximum message and composer width |
| card | 16 pt corner radius |
| pill | 10 pt corner radius for compact controls |

The main window opens at 1130 × 766 pt with an 860 × 610 pt minimum. Its home column uses 40 pt side gutters. The greeting and flower shrink at compact sizes. Primary commands use both symbols and labels. The composer has a 22 pt radius and two soft navy shadows. A light appearance is intentional across macOS appearance settings.

## Assistant and work states

Briefing, Work and the browser use the same rail and canvas tokens as chat. Briefing reuses the lake art behind its date and counts with a left-to-right fade. A single check-in on Home leaves the composer clear. A small count beside Briefing groups due tasks, follow-ups and unread research results.

| State | Treatment |
| --- | --- |
| Suggested task | Sparkles symbol, blue label and a white card with Add, Edit and Dismiss |
| Online request | Blue globe in the composer with an explicit review screen |
| Browser in progress | Blue status dot, activity log, Take control and Stop |
| Manual review | Green status dot and controls to read the page, watch it or review form fields |
| Work connection | Provider symbol in a 38 pt tile, 11 pt corner radius, provider tint at 10% opacity |
| Optional cloud answer | Cloud marker and model ID in the conversation |
| Draft with a possible promise | Warning symbol, #99520C text on #FFF4DE |

The browser takes 49% of the workspace above 835 pt of available content width. At smaller widths it replaces the conversation temporarily. Chat and Browser controls preserve the current page when switching. A browser session closes with the × control.

Provider accents distinguish Google Workspace (#C75245), Microsoft 365 (blue), Apple Mail (#2586BF), published calendars (#8059B7), GitHub (primary) and the sample workspace (good). Provider names, data types, status labels and explicit action text accompany the colors.

---
version: alpha
name: "Lookout"
colors:
  primary: "#1F5FBF"
  on-primary: "#FFFFFF"
  surface: "#FFFFFF"
  surface-variant: "#F1F1F1"
  outline: "#767676"
  outline-variant: "#DBDBDB"
  text: "#222222"
  text-secondary: "#5E5E5E"
  success: "#1E7D3A"
  success-container: "#E8F4EC"
  warning: "#A15C00"
  warning-container: "#FDF0DF"
  info: "#1F5FBF"
  info-container: "#E8EFFA"
  error: "#B3261E"
  on-error: "#FFFFFF"
  error-container: "#F9DEDC"
  on-error-container: "#410E0B"
  highlight: "#FFE680"
  on-highlight: "#222222"
  chart-line: "#222222"
  chart-median: "#737373"
  chart-target: "#1F5FBF"
  chart-point: "#1E7D3A"
  primary-dark: "#A8C7FA"
  on-primary-dark: "#0A2F6B"
  surface-dark: "#121418"
  surface-variant-dark: "#22262C"
  outline-dark: "#8C9199"
  outline-variant-dark: "#3A3F46"
  text-dark: "#E6E7EA"
  text-secondary-dark: "#B5B9C0"
  success-dark: "#7DD497"
  success-container-dark: "#163A22"
  warning-dark: "#F2B45A"
  warning-container-dark: "#3D2A0C"
  info-dark: "#A8C7FA"
  info-container-dark: "#1B2E4D"
  error-dark: "#F2B8B5"
  on-error-dark: "#601410"
  error-container-dark: "#8C1D18"
  on-error-container-dark: "#F9DEDC"
  highlight-dark: "#E9CC55"
  on-highlight-dark: "#1C1B17"
  chart-line-dark: "#E6E7EA"
  chart-median-dark: "#9AA0A8"
  chart-target-dark: "#A8C7FA"
  chart-point-dark: "#7DD497"
typography:
  display-price:
    fontFamily: "Roboto"
    fontSize: 40px
    letterSpacing: -0.5px
    fontWeight: 700
    lineHeight: 1.1
  headline:
    fontFamily: "Roboto"
    fontSize: 32px
    fontWeight: 700
    lineHeight: 1.2
  title:
    fontFamily: "Roboto"
    fontSize: 22px
    fontWeight: 700
    lineHeight: 1.27
  subtitle:
    fontFamily: "Roboto"
    fontSize: 16px
    fontWeight: 500
    lineHeight: 1.4
  body:
    fontFamily: "Roboto"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 1.5
  button:
    fontFamily: "Roboto"
    fontSize: 16px
    letterSpacing: 0.1px
    fontWeight: 500
    lineHeight: 1.25
  label:
    fontFamily: "Roboto"
    fontSize: 14px
    letterSpacing: 0.1px
    fontWeight: 500
    lineHeight: 1.43
  caption:
    fontFamily: "Roboto"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.43
rounded:
  card: 12px
  chip: 999px
  button: 24px
  field: 8px
  panel: 8px
  highlight: 4px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  xxl: 32px
  touch-target: 48px
elevation:
  card: 0
  nav-bar: 0
  sheet: 1
  fab: 3
  dialog: 6
---

# Lookout design

Source: the 9 approved wireframes, PDF page 3 of `docs/proposal/COMP4768_Project_Proposal_mzahmed.pdf`.
No storyboard exists, so the front matter is hand-written in the `export_tokens.py` format. For
`scripts/gen_tokens.dart`: kebab-case keys become lowerCamel names, `-dark` keys fill the dark theme,
sizes are dp, and `elevation` (dp) is an extra group that `export_tokens.py` does not write.

## Overview
Calm and trustworthy: white cards with thin grey lines, dense lists, prices as the hero type, one filled
blue action per screen as drawn. Status colour (green Good deal, blue On sale, amber Needs attention, grey
No change) always comes with a word. Material 3; light and dark from the same tokens, following the system.

## Colors
- primary / on-primary: filled buttons, links, text and outlined-button labels, selected nav item,
  Settings headers. surface: screens and cards. surface-variant: grey panels (watch card editor,
  Confirm value product box, join-code banner), "No change" chip, selected "All" chip.
- outline: text-field and outlined-chip borders (3:1). outline-variant: card borders and dividers only.
- text / text-secondary: main text / meta lines and Settings values. text-secondary is darker than the
  wireframe #737373 (only 4.20:1 on #F1F1F1); outline replaces the wireframe field border #B2B2B2 (2.12:1).
- success, warning, info (+ `-container`): status text and chip fills; info equals primary in light mode
  as drawn but stays its own token. error set: form errors and error banners. highlight: only the found
  value on Confirm value. chart-*: price chart. Other M3 roles come from `ColorScheme.fromSeed(primary)`.

Contrast (WCAG, computed; light / dark). Text needs 4.5:1, UI parts and chart lines 3:1. success and
warning on their containers are near 4.5: re-check before changing either.

| Pair | Light | Dark |
|---|---|---|
| text on surface / surface-variant | 15.91 / 14.09 | 14.91 / 12.29 |
| text-secondary on surface / surface-variant | 6.48 / 5.74 | 9.36 / 7.72 |
| primary on surface / surface-variant; on-primary on primary | 6.09 / 5.39; 6.09 | 10.72 / 8.84; 7.49 |
| success on surface / success-container | 5.19 / 4.59 | 10.30 / 7.06 |
| warning on surface / warning-container | 5.19 / 4.62 | 10.05 / 7.46 |
| info on surface / info-container | 6.09 / 5.27 | 10.72 / 7.91 |
| error on surface; on-error on error; on-error-container on error-container | 6.54; 6.54; 12.77 | 10.80; 7.66; 7.17 |
| on-highlight on highlight | 12.79 | 10.86 |
| outline on surface / surface-variant (3:1) | 4.54 / 4.02 | 5.82 / 4.80 |
| chart-median / chart-target / chart-point on surface (3:1) | 4.74 / 6.09 / 5.19 | 7.00 / 10.72 / 10.30 |

## Typography
Platform default Roboto (Android system font). No `google_fonts`, no bundled fonts: nothing is downloaded
at runtime (ADR-0003). Prices use `FontFeature.tabularFigures()`. display-price: big price on Watch
details. headline: "Lookout" wordmark. title: app-bar titles, highlighted value. subtitle: card titles,
section headings. body: text, card second lines, fields. button: button labels. label: chips, nav
labels, Settings headers. caption: meta lines, chart labels, hints.

## Layout
Screen padding lg; gap between cards sm; card padding md x lg; between sections xl. Buttons 48 high; every
tappable thing at least touch-target 48 x 48. Phone first (Pixel 9a, portrait); wider screens centre
content at 600 max width.

## Elevation & Depth
Flat as drawn: cards have no shadow, only a 1 px outline-variant border or a surface-variant fill. Nav bar
0 with a top divider; FAB 3; sheets 1; dialogs 6 (tonal in dark mode).

## Shapes
card 12 (watch, board, target, chart cards); chip 999; button 24 (48-high pill); field 8; panel 8 (grey
panels, join-code banner); highlight 4 (found-value box). No motifs.

## Components
| Component | Flutter widget | Notes |
|---|---|---|
| Watch card | `WatchCard` (custom, `Card.outlined` + `InkWell`) | subtitle title (2 lines max, ellipsis); second line "$129.99 · Good deal" in the status colour (wireframe style), Needs attention adds a leading `error_outline` 16 icon; trailing `chevron_right` in text-secondary; min height 64; whole card one tap target with merged semantics. |
| Status chip | `StatusChip` (custom) | Good deal = success on success-container; On sale = info on info-container; No change = text-secondary on surface-variant; Needs attention = warning on warning-container + icon. Inline form (coloured text) in cards, contained form (32 high, radius chip, padding md) on Watch details. Not interactive. |
| Filter chip row | `FilterChip` x3 in `WatchFilterBar` | All / Deals / Needs attention, single select, scrolls sideways at large text. Unselected: outlined (All outline, Deals success, Needs attention warning border and text). Selected: container fill (surface-variant / success-container / warning-container) + check icon. Tap target padded to 48. |
| Primary pill button | `FilledButton` | primary / on-primary, radius button, 48 high, button style. Full width on forms. One per screen as drawn. |
| Outlined pill button | `OutlinedButton` | 1 px primary border, primary label: Edit, Pause, Pick another value, Join with code. |
| Text button | `TextButton` | primary: Create an account, Share, Sign out. "Forgot password?" uses text-secondary. |
| Ask / Add target button | `FloatingActionButton.extended` | "+ Ask", "+ Add target": `StadiumBorder`, primary, elevation fab, bottom right above the nav bar. |
| Text field | `TextField` | `OutlineInputBorder` radius field, outline border, 2 px primary when focused, error colour + `errorText` on error; always a visible label (Email, Password, Link); request box is multi-line (min 3 lines). |
| Watch card editor | `WatchCardEditor` (custom) | panel fill surface-variant, radius panel, padding md; heading "Watch card (check and edit)"; rows Type, Source, Alert, Checks as label + value; Edit (outlined) and Next (filled) side by side. Edit turns rows into fields (Type is a dropdown). |
| Highlighted value box | `HighlightedValue` (custom) | highlight fill, on-highlight text in title style, radius highlight, padding sm x xs; was-price beside it in caption text-secondary with strikethrough. Semantics "Found price $129.99, was $179.99". |
| Price chart | `PriceChart` (`fl_chart` `LineChart`) | 160 high in an outlined card. Line chart-line 2 px, straight segments, no fill, no dots except the final point (5 radius, status colour; chart-point for Good deal). Median: chart-median 1 px dash 6/4, label "median $169" (caption, text-secondary) top right. Target: chart-target 1 px dash 4/4, label "target $150" (caption, chart-target) left. No grid, axes hidden. Canvas in `ExcludeSemantics`, wrapped in a `Semantics` text summary. |
| Board card | `BoardCard` (custom) | Same frame as Watch card: name (subtitle) + "8 members · 3 targets" (caption, text-secondary) + chevron. Board targets reuse it as `TargetCard` with a status-coloured second line. |
| Join-code banner | `JoinCodeBanner` (custom) | panel fill, radius panel; "Join code: K7P-29Q" (body, code in weight 500) + Share text button. Code is read letter by letter by TalkBack. |
| Settings section | `SettingsSection` + `SettingsRow` | Header in label style, primary colour. Rows: label (body) left, value (body, text-secondary) right, min 48 high, wrap to two lines when long. Boolean rows ("Download on Wi-Fi only") use `SwitchListTile`. |
| Bottom navigation | `NavigationBar` in `AppShell` (`StatefulShellRoute`) | Watches, Boards, Settings; outlined icons + always-visible labels; selected label/icon primary with info-container indicator; on screens 2, 7, 9 only. |
| State views | `LoadingList`, `EmptyState`, `ErrorBanner` | See "Empty, loading and error". |

### Empty, loading and error
All user-facing copy for these states lives in `SPEC.md` section 2 (the "States" line of each screen);
this file defines only how they look. If a string here and in SPEC.md ever differ, SPEC.md wins.
- Loading: lists show 3 static skeleton cards (surface-variant); a busy button shows a 20 dp spinner
  and is disabled. Never a blank screen. Working text, when a screen has one, is SPEC copy (New watch,
  Confirm value).
- Empty: centred 48 icon (text-secondary), the screen's empty text from SPEC.md in body style, then the
  screen's action. Watches (All / Deals / Needs attention): SPEC 2 screen 2; Boards: screen 7; Board
  details no targets (owner / member): screen 8; chart with fewer than 2 checks: screen 5.
- Error: `ErrorBanner` (error-container, error_outline icon, the SPEC text, then the SPEC button label:
  "Retry" on list and detail screens, "Try again" / "Back" on Confirm value) above cached data. AI
  failure: SPEC screen 3; page error and no values found: SPEC screen 4; check failure snackbar: SPEC
  screen 5; sign-in and join errors: SPEC screens 1 and 7. Never show exception text, page text or full
  URLs.

## Icons and images
Flutter `Icons` (bundled Material Icons, no download), outlined: arrow_back, chevron_right, add,
share_outlined, error_outline, check, visibility_outlined, groups_outlined, settings_outlined. No remote
images (privacy boundary, hostile pages). App icon and notification small icon are not designed yet.

## Screens
| Code | Screen | Route | Device | States | Wireframe notes |
|---|---|---|---|---|---|
| 1 | Sign in | /sign-in | phone | full drawn; error, loading | Wordmark "Lookout", "Watches the web for you", Email, Password, Sign in (filled), Create an account, Forgot password?. No nav bar. |
| 2 | Watches | /watches | phone | full drawn; empty, loading, error | App bar "Watches"; chips All / Deals / Needs attention; watch cards; "+ Ask"; nav bar. |
| 3 | New watch | /watches/new | phone | full drawn; AI loading, AI error | Back; "What are you waiting for?" box; Link field; "Create watch with on-device AI" (filled); watch card editor (Edit, Next). |
| 4 | Confirm value | /watches/new/confirm | phone | full drawn; loading, no value | Back; "Is this the price you mean?"; product box with highlighted price, was-price, "In stock · Ships to NL"; "Found in: product data (JSON-LD)"; "The number appears in the page." (success); "Yes, save watch" (filled), "Pick another value" (outlined). |
| 5 | Watch details | /watches/:id | phone | full drawn; few checks, error | Back + title; display price + Good deal chip; price chart; "Why: lowest price in 41 days and 23% below the 60-day median." (subtitle); last check and source (caption); Check now (filled), Edit, Pause (outlined, side by side). |
| 6 | Notification | Android shade; deep link /watches/:id or /boards/:id | system | 3 examples drawn | `flutter_local_notifications` BigText: title "Sony WH-1000XM5: $129.99", body "Lowest in 41 days, 23% below median"; board and needs-attention examples as in the wireframe. Accent colour primary. Tap opens the payload route. |
| 7 | Boards | /boards | phone | full drawn; empty, loading, error | "Join with code" (outlined) + "+ Create board" (filled); board cards; footnote "Join codes come from the board owner." (caption); nav bar. |
| 8 | Board details | /boards/:id | phone | full drawn; no targets, error | Back + board name; join-code banner; "Targets" heading; target cards; "Members (8)" row; owner-only note; "+ Add target" (owner only). |
| 9 | Settings | /settings | phone | full drawn; model not downloaded | Sections Alerts, On-device AI, Sources, Account with label/value rows; "Sign out"; nav bar. |

Declare `/watches/new` before `/watches/:id` in go_router so "new" is not read as an id.

## Flows
- 1 Sign in -> 2 Watches: tap Sign in (success). Signed-in users start at 2 (auth gate).
- 2 Watches -> 3 New watch: tap "+ Ask". 2 Watches -> 5 Watch details: tap a watch card.
- 3 New watch -> 4 Confirm value: tap Next on the watch card.
- 4 Confirm value -> 2 Watches: tap "Yes, save watch" (Save arrow; the new card appears at the top).
- 6 Notification -> 5 Watch details: tap a watch alert; a board alert -> 8 Board details.
- 7 Boards -> 8 Board details: tap a board card.
- Nav bar switches 2 / 7 / 9; back arrows on 3, 4, 5, 8 go up one level; Sign out -> 1.

## Accessibility and motion
- Text 4.5:1 and UI parts 3:1 in both themes (table above). Status is never colour alone: always the
  word, plus an icon for Needs attention. Touch targets 48 x 48 dp (chips: `MaterialTapTargetSize.padded`).
- Icon buttons have tooltips / semantic labels ("Back", "Share join code"). Cards merge into one node:
  "Sony WH-1000XM5, $129.99, Good deal. Opens details." Chart summary built from the numbers: "Price
  history, 46 checks. Now $129.99, median $169, target $150. Lowest in 41 days."
- No overflow at 1.3x text scale: titles ellipsize after 2 lines, label/value rows wrap, button rows
  stack. Reading order follows the visual order; forms announce `errorText`.
- Motion is subtle: 150 ms chip and button states, 250 ms page transitions (Material standard easing),
  one 400 ms chart draw-in; nothing loops except progress indicators. If `MediaQuery.disableAnimations`
  (Android "Remove animations"), durations are zero and the chart appears already drawn.

## Do's and Don'ts
- Do keep wireframe labels word for word ("+ Ask", "Create watch with on-device AI", "Yes, save watch",
  "Pick another value", "Join with code", "+ Create board", "+ Add target", "Check now").
- Do use only these tokens (through the generated theme); no raw colours or sizes in widgets.
- Don't add shadows, gradients or decorative colour; don't load fonts or images from the network.

## Not drawn
Dark theme; empty, loading and error states (above); Create an account; Forgot password?; Join with code
and Create board input; Add target; Members list; board target details; editing a saved watch; Settings
pickers.

## Open questions
1. Not-drawn steps (account, password reset, join, create board, add target, members, Settings
   pickers): proposed as dialogs or bottom sheets on the drawn screens, no new routes. Owner to confirm.
2. Edit on Watch details: reuse the New watch editor pre-filled (/watches/:id/edit) or a bottom sheet?
3. "Share" needs the Android share sheet, but `share_plus` is not in the stack: add it, or copy to clipboard?
4. On sale uses the action-button blue, as drawn. Keep, or give info its own hue?
5. Which chip do a paused watch and target met / back in stock / page changed show? Proposed: "Paused"
   in the No change style; the rest per SPEC.md.
6. The nav bar adds outlined icons to the drawn text labels (M3 NavigationBar). Confirm.
7. Board target cards on 8 have a chevron, but target details are not drawn. Proposed: reuse the Watch
   details layout (5) with "seen by N" lines and no Pause, at /boards/:id/targets/:tid.

## Resolved by SPEC.md (manager, 2026-11-29)
- Q1: not-drawn steps are dialogs or bottom sheets on the 9 drawn routes; no new routes.
- Q2: Edit on Watch details is a bottom sheet (type and link cannot change).
- Q3: default `share_plus` (added in the boards slice T10) for Share; still an open owner decision
  (share sheet vs copy to clipboard), listed in PLAN.md section 5. The Android share target for links is
  added in T07.
- Q5: chip labels are Good deal, On sale, No change, Needs attention, Paused, Target met, Back in stock,
  Changed. Paused uses the No change style.
- Q7: no `/boards/:id/targets/:tid` route. A board target opens a "Shared history" bottom sheet on Board
  details (8) that reuses the chart component. This keeps the app inside the approved 9 routes.
- Q4 and Q6 stay open for the owner; the defaults above (On sale blue, outlined nav icons) are used
  until the owner says otherwise.

---
name: NoMoreX
description: Sleek Orange v3, a quiet, tap-first strength-training log in light and dark.
colors:
  bg-0-dark: "#121212"
  bg-1-dark: "#171717"
  bg-2-dark: "#1C1C1C"
  bg-3-dark: "#262626"
  border-subtle-dark: "#262626"
  border-default-dark: "#333333"
  border-control-dark: "#6B6B6B"
  fg-1-dark: "#EDEDED"
  fg-2-dark: "#A1A1A1"
  fg-3-dark: "#8F8F8F"
  primary-dark: "#C8470F"
  primary-hover-dark: "#B8420F"
  primary-border-dark: "#DD6A35"
  primary-text-dark: "#F5814A"
  primary-subtle-dark: "rgba(200, 71, 15, 0.16)"
  info-dark: "#6AA6F8"
  info-subtle-dark: "rgba(106, 166, 248, 0.16)"
  danger-dark: "#C93434"
  danger-hover-dark: "#B52E2E"
  danger-text-dark: "#FF7B72"
  danger-subtle-dark: "rgba(255, 123, 114, 0.10)"
  bg-0-light: "#FAFAFA"
  bg-1-light: "#FFFFFF"
  bg-2-light: "#FFFFFF"
  bg-3-light: "#F0F0F0"
  border-subtle-light: "#EBEBEB"
  border-default-light: "#DEDEDE"
  border-control-light: "#8F8F8F"
  fg-1-light: "#171717"
  fg-2-light: "#525252"
  fg-3-light: "#6B6B6B"
  primary-light: "#C2410C"
  primary-hover-light: "#AD3A0B"
  primary-border-light: "#9A3412"
  primary-text-light: "#C2410C"
  primary-subtle-light: "rgba(194, 65, 12, 0.08)"
  info-light: "#1F63D6"
  info-subtle-light: "rgba(31, 99, 214, 0.08)"
  danger-light: "#C62828"
  danger-hover-light: "#AD2121"
  danger-text-light: "#C62828"
  danger-subtle-light: "rgba(198, 40, 40, 0.06)"
  on-primary: "#FFFFFF"
  on-danger: "#FFFFFF"
typography:
  display:
    fontFamily: "Inter"
    fontSize: "32px"
    fontWeight: 600
    lineHeight: "38px"
    letterSpacing: "-0.64px"
  title-1:
    fontFamily: "Inter"
    fontSize: "24px"
    fontWeight: 600
    lineHeight: "30px"
    letterSpacing: "-0.36px"
  title-2:
    fontFamily: "Inter"
    fontSize: "18px"
    fontWeight: 600
    lineHeight: "24px"
    letterSpacing: "-0.18px"
  title-3:
    fontFamily: "Inter"
    fontSize: "15px"
    fontWeight: 600
    lineHeight: "22px"
    letterSpacing: "-0.07px"
  body:
    fontFamily: "Inter"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: "20px"
  body-small:
    fontFamily: "Inter"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: "18px"
  button:
    fontFamily: "Inter"
    fontSize: "14px"
    fontWeight: 500
    lineHeight: "20px"
  button-sm:
    fontFamily: "Inter"
    fontSize: "13px"
    fontWeight: 500
    lineHeight: "18px"
  caption:
    fontFamily: "Inter"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "16px"
  nav:
    fontFamily: "Inter"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: "14px"
  stepper-value:
    fontFamily: "Inter"
    fontSize: "24px"
    fontWeight: 600
    lineHeight: "30px"
    letterSpacing: "-0.24px"
    fontFeature: "tnum"
  stat:
    fontFamily: "Inter"
    fontSize: "20px"
    fontWeight: 600
    lineHeight: "26px"
    letterSpacing: "-0.2px"
    fontFeature: "tnum"
  timer:
    fontFamily: "Inter"
    fontSize: "40px"
    fontWeight: 600
    lineHeight: "48px"
    letterSpacing: "-0.8px"
    fontFeature: "tnum"
  focus-reps:
    fontFamily: "Inter"
    fontSize: "48px"
    fontWeight: 600
    lineHeight: "56px"
    letterSpacing: "-0.96px"
    fontFeature: "tnum"
  focus-load:
    fontFamily: "JetBrains Mono"
    fontSize: "48px"
    fontWeight: 500
    lineHeight: "56px"
    letterSpacing: "-1.4px"
    fontFeature: "tnum"
  focus-reps-wide:
    fontFamily: "Inter"
    fontSize: "64px"
    fontWeight: 600
    lineHeight: "72px"
    letterSpacing: "-1.28px"
    fontFeature: "tnum"
  focus-load-wide:
    fontFamily: "JetBrains Mono"
    fontSize: "64px"
    fontWeight: 500
    lineHeight: "72px"
    letterSpacing: "-1.9px"
    fontFeature: "tnum"
  weight:
    fontFamily: "JetBrains Mono"
    fontSize: "14px"
    fontWeight: 500
    lineHeight: "20px"
    fontFeature: "tnum"
  weight-md:
    fontFamily: "JetBrains Mono"
    fontSize: "16px"
    fontWeight: 500
    lineHeight: "22px"
    letterSpacing: "-0.16px"
    fontFeature: "tnum"
  weight-lg:
    fontFamily: "JetBrains Mono"
    fontSize: "20px"
    fontWeight: 500
    lineHeight: "26px"
    letterSpacing: "-0.2px"
    fontFeature: "tnum"
  weight-sm:
    fontFamily: "JetBrains Mono"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: "16px"
    fontFeature: "tnum"
  weight-xs:
    fontFamily: "JetBrains Mono"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: "16px"
    fontFeature: "tnum"
  eyebrow:
    fontFamily: "JetBrains Mono"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: "16px"
    letterSpacing: "0.66px"
rounded:
  sm: "4px"
  md: "6px"
  lg: "10px"
  xl: "14px"
  full: "999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "20px"
  2xl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.primary-dark}"
    textColor: "{colors.on-primary}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    padding: "0 16px"
    height: "44px"
  button-primary-hover:
    backgroundColor: "{colors.primary-hover-dark}"
  button-secondary:
    backgroundColor: "{colors.bg-2-dark}"
    textColor: "{colors.fg-1-dark}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    padding: "0 16px"
    height: "44px"
  button-secondary-hover:
    backgroundColor: "{colors.bg-3-dark}"
  button-danger:
    backgroundColor: "{colors.danger-dark}"
    textColor: "{colors.on-danger}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    padding: "0 16px"
    height: "44px"
  button-outlined:
    backgroundColor: "{colors.bg-2-dark}"
    textColor: "{colors.fg-1-dark}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    padding: "0 12px"
    height: "36px"
  stepper-increment:
    backgroundColor: "{colors.primary-dark}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.md}"
    size: "40px"
  stepper-decrement:
    backgroundColor: "{colors.bg-2-dark}"
    textColor: "{colors.fg-1-dark}"
    rounded: "{rounded.md}"
    size: "40px"
  text-field:
    backgroundColor: "{colors.bg-2-dark}"
    textColor: "{colors.fg-1-dark}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "12px"
  list-group:
    backgroundColor: "{colors.bg-1-dark}"
    rounded: "{rounded.lg}"
  list-row:
    textColor: "{colors.fg-1-dark}"
    padding: "12px 16px"
  list-row-hover:
    backgroundColor: "{colors.bg-3-dark}"
  list-header:
    backgroundColor: "{colors.bg-0-dark}"
    textColor: "{colors.fg-3-dark}"
    typography: "{typography.eyebrow}"
    padding: "8px 12px 8px 16px"
  card:
    backgroundColor: "{colors.bg-1-dark}"
    rounded: "{rounded.lg}"
    padding: "12px 16px"
  dialog:
    backgroundColor: "{colors.bg-2-dark}"
    rounded: "{rounded.xl}"
    padding: "20px"
  badge:
    textColor: "{colors.fg-2-dark}"
    typography: "{typography.caption}"
    rounded: "{rounded.full}"
    padding: "2px 8px"
  app-bar:
    backgroundColor: "{colors.bg-0-dark}"
    textColor: "{colors.fg-1-dark}"
    typography: "{typography.title-3}"
    height: "52px"
  sidebar:
    backgroundColor: "{colors.bg-1-dark}"
    width: "232px"
  sidebar-rail:
    backgroundColor: "{colors.bg-1-dark}"
    width: "76px"
  nav-item-selected:
    backgroundColor: "{colors.bg-3-dark}"
    textColor: "{colors.primary-text-dark}"
    rounded: "{rounded.md}"
---

# Design System: NoMoreX

## Overview

**Creative North Star: "The Chalk Line"**

NoMoreX is used on the gym floor: chalky hands, a minute between sets, the phone propped on a bench, read at arm's length. The Chalk Line is that floor made into an interface. It's plain and sturdy. Gray surfaces separated by hairlines stay out of the way, and one orange mark says what to do next. Every common action is a tap: steppers instead of text fields, a checkbox and a "Log" chip instead of a form, one obvious primary button per screen. The same system has to hold up at a desk, where coaches and athletes author multi-week programs on a wider screen, so it scales by layout (bottom bar below 600px, a sidebar above) rather than by changing character.

Inside that, the rule is **quiet chrome, loud data**. Loads, reps, percentages and PRs are what you see first: weights are set in mono so they line up down a list, counts and timers use tabular figures so digits don't jump. Precision shows up in alignment and exact numbers, never in density: when a bigger tap target and one more row on screen compete, the tap target wins.

The world is literal and functional. The gym is in how the app is used, not in how it's decorated: no chalk textures, plates, grit, gradients, glows or glass.

**Key Characteristics:**
- Tap-first: steppers, switches and single-purpose buttons for anything done mid-session; 44px controls, 48px hit areas.
- Neutral gray surfaces in four close steps; 1px hairlines do the separating.
- One accent (orange), on one main action per screen and the current place in the app.
- Small, even Inter type scale; weights in JetBrains Mono; tabular figures on every changing number.
- Flat in flow; only overlays cast a shadow.
- Light and dark themes, following the device.

## Colors

Near-neutral grays with a single toned-down orange and two information hues that are never used as fills, except red for destructive actions and a blue wash behind a current-max achievement's heading. Every color comes in a dark and a light value (suffix `-dark` / `-light`); both themes are built from one set of component rules in `lib/core/theme/app_theme.dart` (`NomorexPalette`).

### Primary
- **Chalk-line Orange** (`primary`): fills the one main button on a screen, the stepper's + and the switch's on track, always edged in `primary-border`. Labels on it are `on-primary` white in both themes.
- **Pressed Orange** (`primary-hover`): a shade *darker* than the fill, never lighter, so the white label keeps its contrast on hover and press.
- **Orange Ink** (`primary-text`): orange as text: links, snackbar actions, the selected nav icon, today's date in the picker.
- **Orange Wash** (`primary-subtle`): a faint translucent wash behind `primary-text`: the selected unit, a selected segment, today's program day, the header band of a program day's main lift or an editor's exercise card. A band or row tint, never a whole-card fill.

### Secondary
- **Resolved Blue** (`info`): text, and the current max wherever it's drawn. It marks a weight resolved from the viewer's own or an estimated 1RM, e.g. a percentage set on someone else's public workout. The one other use is the plan label on the sidebar's account card ("Free"); a paid plan there will take `primary-text` instead. Never a button.
- **Blue Wash** (`info-subtle`): only the header band of a current-max achievement card, inside an `info` border. Orange stays for all-time PRs, so the two are told apart at a glance.

### Tertiary
- **Warning Red** (`danger` / `danger-hover`): destructive button fills only ("Discard", "Delete permanently"); hover darkens.
- **Error Ink** (`danger-text`, with `danger-subtle` wash): validation messages, invalid field outlines, destructive menu items. This is what `ColorScheme.error` carries.

### Neutral
- **Floor** (`bg-0`): page, app bar, bottom nav, and recessed strips inside a container (list headers, dialog footers).
- **Mat** (`bg-1`): cards, list containers, the sidebar.
- **Bench** (`bg-2`): overlays, text-field fills, secondary buttons, icon tiles, the stepper's − button.
- **Raised** (`bg-3`): hover and pressed rows, the selected nav item, snackbars, the switch's off track, disabled fills.
- **Hairline** (`border-subtle`): lines between areas and around cards.
- **Edge** (`border-default`): edges of pressable things and overlays, badges.
- **Control Edge** (`border-control`): field outlines, checkbox and stepper − outlines; 3:1 or better on `bg-0`…`bg-2`.
- **Ink 1 / 2 / 3** (`fg-1`, `fg-2`, `fg-3`): titles and values / body and descriptions / dates, captions, chevrons, inactive nav. All three pass 4.5:1 on every surface, `bg-3` included.

### Named Rules
**The One Mark Rule.** Orange fills appear on one main action per screen plus the current-place indicator (the selected nav icon). Everything else is neutral. If two orange buttons are visible, one of them is the secondary style.

**The Secondary Is Orange Trap Rule.** `ColorScheme.secondary`, `tertiary` and every `*Container` role are pinned to orange so stock Material widgets never fall back to purple or teal. Reaching for `colorScheme.secondary` to get "another color" gets orange. Anything without a stock slot is read from `NomorexTokens.of(context)`.

**The White-on-White Rule.** In light mode `bg-1` and `bg-2` are both white. Never rely on one against the other to separate anything; use a border.

## Typography

**Body Font:** Inter (bundled in `assets/fonts/`, never fetched at runtime)
**Numeric/Label Font:** JetBrains Mono (bundled)

**Character:** Inter carries every word at a small, even scale, with headings set apart by weight and tight tracking rather than size or capitals. JetBrains Mono is reserved for loads and the caps eyebrow labels, so a column of weights reads like a ruled ledger.

### Hierarchy
- **Display** (600, 32/38, −0.64px): rare; the largest heading.
- **Title 1** (600, 24/30, −0.36px): screen-level headings.
- **Title 2** (600, 18/24, −0.18px): dialog titles, section headings.
- **Title 3** (600, 15/22, −0.07px): app-bar titles, card titles.
- **Body** (400, 14/20): all UI text; `body-strong` is 14/500 (list-row titles). **Body small** (400, 13/18, `fg-2`; `NomorexTokens.bodySmall`) for row details, card bodies, empty-state messages and snackbars. It is not `TextTheme.bodySmall`, which is the 12px caption.
- **Button** (500, 14/20); **Button small** (500, 13/18; `NomorexTokens.buttonSmall`) for small in-card buttons and segments.
- **Caption** (400, 12/16): dates, helper text, badges.
- **Nav** (500, 11/14): collapsed-sidebar and bottom-bar labels. Nothing is smaller than 11px.
- **Weight / Weight md / Weight lg** (JetBrains Mono 500, 14 / 16 / 20, tabular): a load inline, in a PR row, on its own. **Weight sm** (12) for a secondary number beside a weight ("e1RM 112.5"); **Weight xs** (11) for unit tags and chart axis labels.
- **Eyebrow** (JetBrains Mono 500, 11/16, 0.66px tracking, upper-cased by the caller): list-group headers ("RECENT PRS"), the ARCHIVED pill.
- **Stepper value / Stat / Timer** (Inter 600, 24 / 20 / 40, tabular): the number in every stepper, counts and durations in summaries, the running workout clock.
- **Focus reps / Focus load** (Inter 600 and JetBrains Mono 500, 48/56 on a phone, 64/72 from 600px, tabular): focus mode's one set, and nothing else.

### Named Rules
**The Theme Styles Only Rule.** Text takes a `TextTheme` or `NomorexTokens` style, optionally with `copyWith(color: …)`. No `TextStyle(fontSize: …)` at a call site: a new size is a new token.

**The Mono Load Rule.** Every weight renders in a `weight*` mono style, with its unit ("140 kg"), so loads line up down a list. Estimated values end in " (est.)".

**The Steady Digits Rule.** Any number that changes while you look at it (steppers, stats, timers) uses tabular figures, so it never shifts or re-fits.

**The Sentence Case Rule.** Titles, buttons, tabs and app bars are sentence case. Capitals appear only in mono eyebrows, which are a label style, not shouting.

## Layout

A 4px grid with a 2px half-step. List rows pad 12px × 16px; cards pad 16px; dialogs pad 20px (actions 20px sides, 16px bottom). Mobile screens use 16px side gutters and 24px between sections.

Sizes are touch-first: primary, secondary and danger buttons are full width by default at 44px (`control-height-lg`); from 600px up a screen's main action in the page flow sizes to its label instead (`PageAction`, below), every control keeps a 48px hit area, stepper buttons are 40px squares beside an 80px value. Outlined and text buttons use 36px (`control-height`). App bar 52px, nav bar 56px.

Below 600px (`kMobileBreakpoint`) the shell is a bottom bar of Home, Training, Community and New, with nothing floating over the page; at 600px and above every signed-in page sits beside a sidebar on `bg-1`, which collapses to a rail. Both carry Home, Training and Community, in that order. Phone and desktop are equal citizens: the desktop layout gets more room, not more density. List and detail screens cap their content at 840px (`kContentMaxWidth`), centered, via `contentPadding()` / `shellListPadding()` in `responsive_layout.dart`. The cap is scroll-view padding, not a `ConstrainedBox`, so scrolling still works across the whole window. Forms cap at 520px.

### Named Rules
**The Arm's-Length Rule.** Anything done mid-session must be operable with one thumb at arm's length: 44px controls, 48px hit areas, no target packed tighter to fit another row.

## Elevation & Depth

Flat by default. Depth comes from the four surface steps and hairline borders, not shadows. Every in-flow surface (cards, app bar, buttons) has elevation 0 and a transparent surface tint. Only overlays (dialogs, bottom sheets, menus, snackbars) cast a shadow, in `overlayShadow`: strong in dark (`rgba(0,0,0,0.55)`), soft in light (`rgba(0,0,0,0.08)`), at Material elevation 8 (menus, snackbars) or 12 (dialogs, sheets).

### Named Rules
**The Floor Stays Flat Rule.** If it scrolls with the page, it has no shadow. Shadows mean "this is above the page."

## Shapes

Gently squared. Small radii keep the hairline look crisp.
- **Small** (4px): checkboxes, the unit toggle, segments.
- **Medium** (6px): buttons, fields, stepper buttons, icon tiles, snackbars, list tiles, tooltips, the selected nav indicator.
- **Large** (10px): cards and list containers.
- **Extra large** (14px): dialogs and bottom-sheet tops.
- **Full**: badges and pills, the switch.

Borders are always 1px, except focused fields (1.5px) and checkbox edges (1.5px).

## Components

The stock Material widgets are themed rather than wrapped; custom shared widgets live in `lib/shared/widgets/`.

### Buttons
Sturdy and plain: solid fills with a 1px edge in the fill's own family, no ripple (overlay transparent).
- **Shape:** medium radius (6px), 44px tall, full width unless placed in a `Row`/`Expanded`.
- **Page action** (`PageAction`, `lib/shared/widgets/page_action.dart`): a screen's main action in the page flow, such as Start program. Full width on a phone, with its one-line hint centered underneath. From 600px up it sizes to its label, aligned with the content's left edge, and the hint sits beside it, because an 840px-wide fill reads as a banner, not a button.
- **Primary** (`FilledButton`): `primary` fill, `primary-border` edge, white 14/500 label. Hover/press: `primary-hover`.
- **Secondary** (`NomorexTokens.secondaryButtonStyle`): same size, `bg-2` fill, `border-default` edge, `fg-1` label; hover `bg-3`. The equal-weight alternate beside a primary ("Pause" beside "Finish", "Cancel").
- **Danger** (`dangerButtonStyle`): same shape in `danger`, for an irreversible action.
- **Outlined / Text:** 36px, `fg-1` label, `bg-3` on hover; outlined adds a `bg-2` fill and `border-default` edge.
- **Disabled:** `bg-3` fill, `fg-3` label, `border-subtle` edge. Prefer an enabled control that explains what's missing.
- **Keyboard focus:** filled buttons and segmented buttons get a 2px `fg-1` edge, which stands out on orange, neutral and red fills in both themes. Rows, tiles, nav items, text, outlined and icon buttons fill with `bg-3`. Checkboxes and switches show a `primary-subtle` halo.

### Number Stepper (signature)
The heart of tap-first logging (`NumberStepperField`). A 40px − button (`bg-2` fill, `border-control` edge), an 80px borderless value in `stepper-value` (24/600 tabular, still typeable), and a 40px + button (`primary` fill, `primary-border` edge), 8px apart. Floored at a sensible minimum; buttons are named "Decrease <label>" / "Increase <label>" for screen readers. Reps, %1RM, weight, sets and RPE all use it; ranges reveal a second "Max" stepper behind a switch.

### List Groups and Rows
Related rows go in one bordered `ListGroup` (`bg-1`, 10px radius, `border-subtle`) with hairline dividers, not a card each. An optional header strip sits on `bg-0` with a mono eyebrow. Rows (`GroupableTile`) pad 12×16 and fill `bg-3` on hover/press; outside a group the same row renders as its own card. Today's row can take a `primary-subtle` fill.

### Summary Card
The row for a workout or program, read top to bottom in priority order:
- a 32px icon tile (`bg-2`, `border-default`, 6px radius, 18px `fg-2` icon). A program row's tile carries the program's length instead ("6wk" in `weight-xs`, `fg-2`; a dash when it has no weeks yet), with a 2px `fg-2` bar along its foot for the weeks a run has done, so near-identical names still read apart;
- the name in title-3 (15/600), the thing the row is scanned for;
- the run state right under it (a running program shows the 8px status dot, orange with a `primary-subtle` halo while in progress and `fg-3` while upcoming or once its schedule has finished, then where it is in caption, "Week 2 of 6", or "Week 2 of 6 · Rest day · next session tomorrow", state word in `fg-1`; after the last week a `fg-2` check replaces the dot, "Schedule finished");
- an optional `fg-3` caption and badge;
- a 13px `fg-2` description, clamped to two lines;
- the facts chips 8px below, each a 14px `fg-3` icon and caption: what a program asks for ("5 days/wk"; its length is on the tile) or, for a run, the workouts done ("8 of 36 workouts"), never a day count that includes rest days;
- a `fg-3` chevron or the overflow menu.

The whole row is one button to a screen reader, named by what it says; the trailing menu or Restore sits beside it as its own control.

The Programs list leaves out the created date: the program screen shows it. It lists current programs first under a CURRENT eyebrow (their rows open the run, and drop the description), then the LIBRARY, most recently run first, with programs that have no weeks yet last, each marked by an "Empty" chip. A current program's row can end in a foot, under a hairline from the text column: "Today · Day 3" on a training day, or "Complete program" once its schedule is over, each named for its program to a screen reader. One foot takes the page's orange (today's training first); while any program is current, the wide layout's New program is the secondary button. Archived rows mute the title to `fg-2` and swap in the archive icon.

### Program Weeks
A program's screen lists its weeks as collapsible sections. Each heading is "Week 1 · <label>" in title-3 (15/600), so the open week's days carry the weight. Under it sits a caption summary ("6 days · 5 workouts") and an `expand_more` chevron that turns to open. Only the week that matters opens: the week holding today for a running program, otherwise week 1. An "Expand all" / "Collapse all" text button sits above the first week. Each day row names its lifts ("Back squat · Clean · Bench  +3 more", `exercisePreview()`), clamped to two lines, and a live run marks today's day with the `primary-subtle` wash and TODAY pill. A live run also leads with that day as its own row above "View progress", tapping straight into the scheduled workout. An unstarted program says what Start does underneath it ("Schedules 30 workouts from the date you pick."). The description above is `fg-2` and clamps at four lines, with a `primary-text` "Show more".

### Program Day (session brief)
The read-only view of one program day, laid out as a session brief, capped at 640px so reps read straight across to load.
- **Shape first:** three stat tiles (`bg-1`, hairline, 10px radius): lifts, sets and peak intensity, values in `stat` (20/600 tabular). Only the peak is orange (`primary-text`); with no percentage sets it shows the top fixed load instead.
- **Main lift:** a card with a `primary-border` edge. A `primary-subtle` header band holds an orange index, the name in title-2 and the note. The body is `bg-1`.
  - **Headline:** the load range in 28px blue mono, with the unit at 14px `fg-2` beside it. To the right sits "6 × 3 / 70–75% of 80 kg PR".
  - **Set-group ledger:** below, identical consecutive sets collapse to "3 × 3 · 70% · 56 kg", with loads right-aligned on one edge.
  - **No 1RM:** the headline becomes the prescription ("70–75%" in `fg-1`), with "No 1RM yet · set PR" under it.
- **The rest:** a numbered `ListGroup`, with indices in Inter tabular (`fg-3`).
  - **Each row:** a one-line summary ("4 × 3 · 50–70% of Snatch") and the note, clamped to 2 lines, with the load range on the right. Percentage-resolved loads are `info` blue; fixed loads are `fg-1`; open sets read "choose load".
  - **Missing 1RM:** a row links "set <lift> PR", naming the basis lift when it isn't the row's own. When the main lift already offers that link, the row reads "needs <lift> PR" in `fg-3` instead of linking twice.

### Exercise Picker
Adding an exercise to a workout or program day opens one shared picker (`showExercisePickerSheet`): a 92%-height bottom sheet on a phone, a 560px centered panel on wider screens. The search field is pinned under the title and focused on open; results fill the rest, so the keyboard only covers the end of the list.
- **Empty search:** a "RECENT" section (the last 8 distinct lifts used in any workout or program), then "ALL EXERCISES" A–Z, under mono eyebrows. Custom lifts carry a "CUSTOM" pill; lifts already in this workout or day read "Added" in `fg-3` and stay pickable.
- **Typing:** names that start with the query first, then those containing it, with the matched part in `primary-text` 600. Without an exact match, a `primary-subtle` row offers **Create "<name>"** below the matches, which finds or creates the lift by name.
- **Saving:** one tap saves. The row spins until the insert lands, then the sheet closes; a failure keeps it open with a `danger-text` line.

### Add Sets Sheet
"Add sets (%)" and "Add sets (weight)" open one sheet (a bottom sheet on a phone, a 440px panel wider), titled "Add sets · <lift>".
- **Preview first:** a `bg-1` card reads the batch back as a coach writes it, "3 × 8–10 @ 70–75% · RPE 7": count and reps in `fg-1` 20/600, the load in `primary-text` (mono for a fixed weight), RPE in `fg-2`. A percentage batch adds the resolved load in blue mono ("98–105 kg each set") or "No 1RM recorded for this lift".
- **Fields as rows:** "Based on" is a pill picker with the basis 1RM on the right; Sets, Reps, %1RM (or weight with its unit toggle under the label) and RPE are hairline-divided rows with a compact stepper on the right. Reps, %1RM and RPE carry a small mono ONE | RANGE toggle beside the label; a range drops to a second line of two steppers joined by "to". Target RPE starts as an "Add target RPE" link.
- **Footer:** Cancel (secondary) and "Add 3 sets" (primary, twice as wide) on `bg-0`, pinned below the scrolling fields.

### Exercise Editor Card
Each exercise in the workout and program editors is a `bg-1` card whose header band is `primary-subtle`, holding the drag handle, the orange mono position number, the name in title-3 and delete. The body holds the notes field and the set ledger, one row per run of identical sets, under a WARM-UP / WORKING / COOL-DOWN eyebrow per run of one type (none when every set is working):
- a `drag_indicator` handle (40×48) and a ⋯ button, both aligned with the row's first line;
- "3 × 3" (count by reps, title-small `fg-1` tabular) in a fixed 64px column, then the prescription (percentages and "Choose load" in Inter, fixed loads in mono);
- for a percentage group with a 1RM, the resolved load in `info` blue mono, ending the line when it fits and dropping under the prescription, indented to the same edge, when it doesn't.

Tapping the row reopens the sets sheet filled in ("Save 3 sets"); the sheet stays open with a spinner on its button until the save lands, and a failure shows in `danger-text` above the buttons with everything still entered. A percentage group with no 1RM says "No 1RM yet · set PR" in `fg-3` under its prescription. The ⋯ menu is a bottom sheet of actions in sections divided by hairlines: edit (and edit the last set only, which hides the Sets stepper), mark as another type, move up or down, then Remove in `danger-text`, which asks first for more than one set and offers Undo afterwards. Groups drag within their type, and type runs stay in order: a new or retyped group joins the end of its type's run. The list sits in the page's centered content column. "Add sets (%)" and "Add sets (weight)" are compact secondary buttons. A just-added card is scrolled to and edged in `primary-border` for 1.6s before fading back. This is the one place every card carries the band: in an editor, each card is where the work happens.

### Live Set Row
A set on the workout screen reads the way the bar gets loaded (`SetPrescriptionLines`):
- **Main line, read first:** "3 × 165 lbs / 75 kg", reps in `stat` (20/600 tabular) and the load in `weight-lg` mono, `info` blue when it's resolved from a %1RM and `fg-1` when fixed. An open-load set reads "3 × choose load" in `fg-3`; a percentage with no 1RM reads "3 × 75%".
- **Second line:** the prescription in body-small `fg-2` ("75% of 1RM · RPE 8", or "No 1RM yet · set PR" with the inline link).
- **Checkbox:** a standalone 48px control before the main line, centered on it. Ticking marks the set done as prescribed. A done set dims its reps to `fg-2`; the load stays readable, never struck through.
- **Log chip:** a compact secondary button (32px to look at, 48px to hit): "Log" in button-small `fg-2`, then what was logged in `weight-sm` ("3/3 · RPE 7", the weight on an open-load set). It opens one "Log set" sheet: Reps, the weight on an open-load set, and RPE behind "Add RPE", over Cancel and "Save and mark done". On a phone the chip ends the second line; from 520px it ends the main line. A finished session shows the logged values as plain `weight-sm` text.
- **Run headers:** a mono eyebrow above each run of one type, never inside a row, so every row's reps line up. Community shows the same lines without the checkbox or chip.

### Your 1RM Row
The max an exercise's percentages come from, as its own row between the exercise's name and its first set, never a line of its description (`ExerciseMaxRow`): "Your 1RM" in 14/500 `fg-2` on the left, the weight in `weight-md` `fg-1` on the right with its " (est.)". Not blue, which is the load to lift. A basis on another lift names it ("Your Clean & Jerk 1RM"), and "+10 kg since Dec 2" sits under the label. At least 48px tall. With no 1RM there's no row, and a finished session never shows one. In focus mode the same row sits in its own `bg-1` box with a `border-default` edge.

### PRs and Current Max
Two numbers that never share a list: the **all-time PR** (orange, trophy) and the **current max** (blue when drawn).
- **PR history:** the all-time PR at 24px mono under a trophy, then the orange Add PR, the screen's one call to action. The current max follows as plain text, `weight-md` with an 18px `fg-2` pencil after the number and no card or button, so it reads as a fact to edit rather than something to do; the whole block is the tap target. It sits in a 280px column beside the PR when there's room. A lift with no current max keeps a secondary Set button. "What's the difference?" is centered under it on a phone, left-aligned in the column. Then the graph, and "Every time you beat your best" as one `ListGroup`, each row with what it added ("+10 lbs").
- **Graph:** the PR is a solid `primary-text` staircase that only climbs; the current max is a dashed `info` one, drawn only where the two differ. The dash, not just the color, tells them apart.
- **Maxes card:** the PR in `weight-lg` beside the trophy, a hairline, then the current max in body-small. The "What's the difference?" line is centered above the first card and scrolls with the list.
- **Workout times** (Finish screen): the total in the `timer` style, then Started and Finished as two cells of one bordered row, each a whole-cell tap target with a quiet `fg-2` pencil, never a button. The date appears under both only when they differ. A total that looks wrong adds a reminder card: `primary-subtle` fill, `primary-border` edge and an orange warning icon, as for "1 set needs a weight". It never blocks Save.
- **Wheel picker** (`WheelPicker`, the time sheet): hour, minute and AM/PM wheels sharing one `bg-3` band behind the chosen row. Rows are 44px in the `stepper-value` style, `fg-1` when chosen and `fg-3` otherwise. For a time of day only; a count or a weight stays a stepper. It also takes a tap on a row, a mouse wheel and the arrow keys (a `primary-border` ring marks the focused wheel).
- **Achievement card** (Finish screen): a `primary-subtle` band and `primary-border` edge with the trophy for a PR, an `info-subtle` band and `info` edge with the medal for a best that isn't one. The weight at 24px, one line of detail, the climb, then the current-max question with secondary buttons, because Save is the screen's one orange fill. Answering replaces the question with what Save will do and Undo.

### Focus Mode
A started workout one set at a time, full screen at every width (`FocusWorkoutScreen`). Top to bottom: exit, clock and pause; a progress bar with one piece per exercise, as wide as its share of the sets, `primary` for the current one and `fg-2` for the rest; the exercise's name, notes and 1RM; "Set 4 of 6" over the set numbers; the set in `focus-reps` and `focus-load`; the Next card; then Skip set and Log set, 52px tall.
- **The middle stays empty.** It's kept for information to come, so nothing else moves in without a reason. Reps, weight and effort are entered in the log sheet, which "Log set" opens every time; its own button, "Log and next" or "Log and finish", is what saves and moves on.
- **The accent means "this exercise is ending":** "Last set" in `primary-text`, and the Next card takes the `primary-subtle` wash and `primary-border` when a new exercise is next. Otherwise the card is plain `bg-1` with the weight change on the right ("+8 lbs", "Same weight").
- **Nothing jumps:** the header keeps its height without a 1RM, and a long set shrinks to fit its line.
- **Wide:** one 560px column, centered, with the buttons following the set. On a phone they stay at the bottom. With large text or on a phone on its side, the Next card scrolls with the set and only the buttons stay fixed.
- **Failures** go above the buttons in `danger-text`, not in a snackbar, which would cover them.

### Cards / Containers
- **Corner Style:** 10px.
- **Background:** `bg-1`.
- **Shadow Strategy:** none (see Elevation).
- **Border:** 1px `border-subtle`.
- **Internal Padding:** 12px × 16px for rows, 16px for content cards.

### Inputs / Fields
- **Style:** `bg-2` fill, 1px `border-control` outline, 6px radius, 12px padding, 14px text, `fg-3` hint, `fg-2` label.
- **Focus:** outline turns `primary` at 1.5px.
- **Error:** `danger-text` outline and 12px message. **Disabled:** `border-subtle` outline.

### Badges and Toggles
- **Pills** (`CopiedFromBadge`, `ArchivedPill`): full radius, 1px `border-default`, no fill; 12px `fg-2` text with a 14px icon, or a mono eyebrow.
- **Unit toggle:** a 4px-radius bordered track; the selected unit takes `primary-subtle` with `primary-text`, in 11px mono. The track stays small, but each segment's tap area is a full 48px tall, and each segment is a button ("Kilograms" / "Pounds") with a selected state.
- **Segmented button:** `bg-3` track, selected segment `primary-subtle` with `primary-text`, 13/500.
- **Switch:** on = `primary` track with white thumb; off = `bg-3` track, `fg-3` thumb, `border-default` outline.

### Navigation
- **App bar:** `bg-0`, 52px, hairline bottom border, left-aligned 15/600 title, `fg-2` icons, no elevation.
- **Mobile:** a 56px bottom bar on `bg-0` with four equal items: Home, Training, Community and New. New opens a bottom sheet of the same entries as the sidebar's New menu. Each item is a 20px icon over an 11px nav label; selected, the icon is filled `primary-text` and the label `fg-1`; otherwise both are `fg-3`. No FAB: nothing floats over page content.
- **Training:** one destination for the user's programs, workouts and PRs. Under its app bar, a tab bar (Programs / Workouts / PRs, styled as under Tabs) picks the view: full width on a phone, at most 420px with its labels packed from the content's left edge beside the sidebar. It reopens on the view used last. The app bar's History action follows the view (none on PRs). Breadcrumbs on detail screens name the view, "Programs › ZT 6 Week Program".
- **Desktop / tablet: the sidebar** (`AppSidebar`), on `bg-1` with a hairline right edge, beside every signed-in page, detail and edit screens included. 232px expanded; 76px collapsed to a rail. Tablets (600–1023px, `kSidebarExpandedBreakpoint`) open collapsed and wider windows open expanded. The toggle beside the wordmark (or `[`) switches it, the choice is saved on the device per side of 1024px, and expanding always pushes the page over rather than covering it. Top to bottom:
  - **Header**, 52px like the app bar: the "NoMoreX" wordmark (title-3, the X in `primary-text`) and the collapse toggle; collapsed, "NX" and the expand toggle.
  - **New**: a secondary-style button, not an orange fill, so each page's own main action stays the one orange fill. It opens a menu: new personal best, workout, program, then "Import" while imports are on. `N` opens it. On the rail it opens to the button's right.
  - **Destinations**: 44px rows, 20px icon and 14/500 label. Selected: `bg-3` fill (6px radius), filled `primary-text` icon, `fg-1` label; unselected: `fg-3` icon, `fg-2` label. On the rail the label sits under the icon in the nav style.
  - **Running**: a mono eyebrow, then a row per live session (title, "Session in progress" or "Paused", the clock in `weight-sm`) and per program run ("Today · Week 2", "Starts Nov 20"), each led by the 8px status dot. Empty, it says so in one `fg-3` caption line.
  - **Footer**: Admin (admins only), then the account card: a 36px avatar, the display name or email, and the role pill plus plan label ("Free" in `info`). It opens Profile.
- **Breadcrumbs:** beside the sidebar, detail screens lead their app-bar title with the section in `fg-2` ("Programs › ZT 6 Week Program"), which goes back to the section's list. The back arrow stays, because it returns to wherever the page was opened from. Phones keep the plain title.
- **Phone program editor:** below 600px, editing a program goes one level per screen: the program (a details row, then a card per week, dragged by the handle at its left to reorder, listing each day in full over its first two lifts with a "+N" that never truncates), a week (a card per day, also dragged by its handle, listing every exercise as "4 × 3 · 20 kg"), then a day (a drag-to-reorder list; tapping an exercise opens it in a bottom sheet with Done pinned under its list). The week and day screens title themselves with the level above in 12px `fg-3` over the name, and a **selector strip** under the app bar switches weeks (W1 W2 …) or days (Day 1 with "6 ex" under it) in place: 36px-tall bordered buttons, the selected one `bg-3` with a `border-control` edge, and a + at the end. In the exercise sheet, sets are **set groups**: one row per run of identical sets, a drag handle, "10 × 1" (title-small, tabular) over its prescription ("80% of Clean · RPE 7", a fixed load in `weight`, open load in `fg-3`), the load it resolves to in `info` on the right, and ⋯. Tapping a group reopens the sets sheet filled in, reading "Save 10 sets". Each card and row is announced as a button; ⋯ menus are bottom sheets of actions, the destructive one in `danger-text`.
- **Tabs:** sentence-case 14/500 labels, `fg-1` selected / `fg-2` unselected, a 2px `fg-2` underline (not orange).
- **Archived toggle** (`ArchivedToggle`): beside the search field on Training's Programs and Workouts views, a 48px-tall bordered button, "Archived" in 13/500 with the archive icon and the count in a mono eyebrow; below 400px it drops the word and keeps the icon and count, still named "Archived" to a screen reader. On, it takes `primary-subtle` with a `primary-border` edge and `primary-text`, and the list shows archived items ("Search archived programs..."). It replaces a second row of tabs under the switcher.
- **Adding from Training** (`TrainingAddControls`): beside the search field on all three views, so it never moves down as a list grows. On a phone it's a 48px bordered "+" (`bg-2`, `border-default`) named "Add a program", "Add a workout" or "Add a PR"; it opens a sheet of Build, Import (while imports are available) and Find in Community, except on PRs, where the sheet ("Add PRs") offers Add a PR and Import PRs, or goes straight to logging one while imports are unavailable. From 600px it's a labelled New program / New workout / New PR button, with a bordered Import icon button before it. Archived lists show neither.
- **Empty Training lists:** the dashed empty card, then on Programs and Workouts an "Add a …" list group (`TrainingStartOptions`): Import, Build (phone only) and Find in Community. The group appears only while the list is empty. An empty PRs view leads with "Bring your PRs with you" over a list group of Import PRs and, on a phone, Add a PR (`PrStartOptions`); while imports are unavailable it keeps its card with one link.
- **Import screen:** a segmented button above the file buttons picks "Program or workout" or "PRs"; both share the file buttons and Your imports. A PR import is reviewed at up to 880px: any open question for the whole file first (kg or lbs, which way round its dates go), then the undated card, one row per PR (checkbox, name, mono weight × reps, date, pencil), current maxes and what wasn't imported. `primary-text` marks only what needs a look: a missing or approximate date, a missing unit, an unknown lift. The one orange fill is Save, disabled with its reason above it.
- **AI assistant's provider boxes:** one list group row per provider, opened and closed by its name row (a chevron, never a radio: opening chooses nothing). Only the provider in use has the `primary-subtle` band, on its name row, with an "In use" pill in `primary-text`; the others say "Key saved" in a neutral pill. Inside: the key, then the **model picker**, a field-shaped button ("Recommended" over the model's name, or the model over "Stays on this model") that opens radio options in a sheet on a phone and a menu from 600px. "Testing" pills are neutral, never `info`. "Use X for imports" is the box's orange button, shown only while another provider is in use.
- **A picked model that's gone** (`AiModelMovedNotice`): a neutral card, not an error, naming the old model in `fg-1` and the one that runs now, with OK; on the Import screen it leads the page with Change model beside OK.
- **Training search:** each field has a clear button once there's text. No results names what was searched ("No programs match \"x\".") over Clear search and, on active programs and workouts, Find in Community, which opens that Community tab.

### Overlays
Dialogs and sheets on `bg-2` with a `border-default` edge and 14px radius (sheets round the top only, with a 36×4 drag handle); menus `bg-2` at 10px; snackbars floating, `bg-3`, 6px radius, `primary-text` action. Tooltips invert: `fg-1` fill, `bg-0` text.

## Do's and Don'ts

### Do:
- **Do** make every mid-session action a tap: a stepper, switch, checkbox or single-purpose button (the "Log" chip). Typing is the fallback.
- **Do** keep small controls' hit areas at 48px even when they look smaller (the unit toggle, the inline "set PR" link's padded target).
- **Do** keep controls 44px tall with a 48px hit area, and give every icon-only control a tooltip or semantics label.
- **Do** read colors from `NomorexTokens.of(context)` / the theme; add a new token to `NomorexPalette` rather than hardcoding a `Color`.
- **Do** put related rows in one `ListGroup` rather than a card each.
- **Do** render weights in the mono `weight*` styles with their unit, and estimated values with " (est.)".
- **Do** use tabular figures for every number that changes on screen.
- **Do** darken on hover and press (`primary-hover`, `danger-hover`, `bg-3`), never lighten.
- **Do** use Material Icons, outlined at rest (`Icons.*_outlined`), 18–20px, `fg-2` beside text and `fg-3` for chevrons.

### Don't:
- **Don't** put a second orange fill on a screen; use the secondary button.
- **Don't** use `colorScheme.secondary` expecting a second color: it's orange.
- **Don't** use `info` blue for a button, or `info-subtle` for anything but a current-max achievement, or `primary-subtle` as a whole-card background (a header band or a row tint is fine).
- **Don't** add a shadow to anything in the page flow, or use gradients, glows, glassmorphism or gym-themed textures.
- **Don't** fetch fonts at runtime (`google_fonts`); Inter and JetBrains Mono are bundled.
- **Don't** pack controls tighter on desktop to fit more; wider screens get more room, not more density.
- **Don't** put a separate button inside a `ListTile`'s `trailing`; place it beside the tile in a `Row`.
- **Don't** set text below 11px or use capitals outside mono eyebrows.

### Not yet implemented
The Sleek Orange Design System artifact also specifies the following, which the code doesn't do yet. The code is the source of truth until they ship:
- Material Symbols Outlined at weight 300 (the app uses stock Material Icons).
- The artifact's 2px `primary` focus ring with a 2px `bg-0` gap, and a 3px `primary-subtle` halo on focused fields. The app uses the focus treatment under Buttons instead: Flutter has no ring-with-gap, and a `primary` ring is invisible on a `primary` fill.
- 120–200ms ease-out motion tokens for hover, press and sheets (the app uses Flutter defaults).

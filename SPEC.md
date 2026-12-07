# Lookout: product spec

Source of truth: the approved proposal (`docs/proposal/COMP4768_Project_Proposal_mzahmed.pdf`; text copy
`docs/proposal/PROPOSAL.md`; wireframes on PDF page 3). This spec adds no screens or features. Open
product questions go to "Owner decisions" in `ops/state:STATE.md`, never into this file. Visual tokens and
components: `design/DESIGN.md`. Build order, data model and access table: `PLAN.md`. This file is the
only source of user-facing copy; DESIGN.md refers to it and never restates strings differently.

## 1. Purpose and users
Lookout watches the web for you. A user says in plain words what they are waiting for (a lower price,
cheaper event tickets, an item back in stock, a change on a web page). A small model on the phone turns
the request into a watch card. The app checks each watch about once a day, even when closed, and notifies
only when the condition is met or the price is a real deal, with a reason computed from the numbers.
Audience: MUN students and newcomers in St. John's. Student groups share boards ("Textbooks, Winter 2027").

| User type | What they can do |
|---|---|
| User (signed in) | Create watches by typing a request or sharing a link. Confirm the value the app found. See the history and deal score. Get alerts. Edit, pause or delete watches. |
| Board member | Join a board with a code. See its targets and shared history. Add their own checks. Get board alerts. Leave the board. |
| Board owner | Create a board and share its join code. Add and remove targets. Remove members and bad checks. The owner is also a member of their board. |

Signed-out visitors see only Sign in.

## 2. Screens
The auth gate shows Sign in when signed out and the shell (start: Watches) when signed in. Screens 2, 7
and 9 share the bottom nav **Watches / Boards / Settings**. Screens 3, 4, 5 and 8 are full screen with a
back arrow and no nav. Steps the wireframes do not draw are dialogs or bottom sheets on these routes; there
are no other routes.

| # | Screen | Route |
|---|---|---|
| 1 | Sign in | `/sign-in` |
| 2 | Watches | `/watches` |
| 3 | New watch | `/watches/new` (`?board=<bid>` when adding a board target) |
| 4 | Confirm value | `/watches/new/confirm` (`?watch=<wid>` to confirm again, `?board=<bid>` for a target) |
| 5 | Watch details | `/watches/:id` |
| 6 | Notification | Android notification; tap opens `/watches/:id` or `/boards/:id` |
| 7 | Boards | `/boards` |
| 8 | Board details | `/boards/:id` |
| 9 | Settings | `/settings` |

### 1 Sign in `/sign-in`
- Elements: title "Lookout"; subtitle "Watches the web for you"; Email; Password (obscured); "Sign in"
  (filled); "Create an account" (link); "Forgot password?" (link).
- Sign in: validates, signs in, opens Watches. Create an account: creates an account from the same two
  fields, then opens Watches. Forgot password?: sends a reset email to the Email value and always says
  "If an account exists for that email, a reset link is on its way." (never reveals whether it exists).
- Validation: "Enter your email" / "Enter a valid email" / "Password must be at least 6 characters".
- Loading: spinner in the pressed button; fields and links disabled. Errors (one line above Sign in):
  "Wrong email or password." · "An account with this email already exists." · "No connection. Try again." ·
  "Too many tries. Wait a few minutes and try again."

### 2 Watches `/watches`
- Elements: title "Watches"; filter chips **All** (default) / **Deals** / **Needs attention**; watch cards
  (title, status line, chevron), newest first; "+ Ask" button; bottom nav.
- Status line: price "$129.99 · Good deal" / "$140.00 · Target met" / "$184.00"; tickets "From $79 · On
  sale" / "Not on sale yet"; stock "In stock" / "Back in stock" / "Out of stock"; page "No change · 6 h ago"
  / "Changed · 2 h ago"; any type "! Needs attention", "Paused".
- Deals = watches that are a good deal or whose target is met now. Needs attention = status needsAttention.
- Actions: tap card -> `/watches/:id`; "+ Ask" -> `/watches/ask` (Ask Lookout, 3a); tap chip -> filter.
- First run (owner decision 2026-12-07): right after sign-in, when no model is installed, a dialog
  "Set up on-device AI" offers "Download now" / "Not now", at most once per sign-in.
- States: loading (placeholder cards); empty All "No watches yet. Tap + Ask and tell Lookout what you are
  waiting for."; empty Deals "No deals right now."; empty Needs attention "Every watch is working.";
  error "Could not load your watches." + Retry; banner "Notifications are off, so Lookout cannot alert
  you." + "Turn on" only while Android notification permission is denied.

### 3a Ask Lookout `/watches/ask` (owner decision 2026-12-07)
- Elements: back + "Ask Lookout"; "Use the form" (-> `/watches/new`); chat bubbles; a message box
  (max 300 chars) and Send.
- A request is drafted by the same on-device cascade as New watch and shown as a watch card in the chat
  (Type, Source, Alert, Checks) with **Next** (-> Confirm value). If only the link is missing, Lookout asks
  for it and a link in the next message fills the card (with or without https:// or www., e.g. costco.ca/product). A question about "my" watches ("any deals?",
  "how much is my Sony?") is answered from saved numbers only.
- Messages live only in memory on the phone (ADR-0003); nothing in the chat is stored or sent.

### 3 New watch `/watches/new`
- Elements: back + "New watch" ("New target" with `?board=`); "What are you waiting for?" multi-line box
  (max 300 chars); Link field; "Create watch with on-device AI" (filled); "Watch card (check and edit)"
  with rows **Type**, **Source**, **Alert**, **Checks** ("about once a day"); "Edit" and "Next".
- Wireframe example: request "Tell me when these headphones drop under $150 or are a real deal", link
  `bestbuy.ca/...sony-wh1000` -> Type: Price · Source: bestbuy.ca product page · Alert: at most $150 or
  good deal · Checks: about once a day.
- Create: runs the on-device cascade (section 5) and fills the card. Edit: makes the card editable in place
  (type, title, link, alert kind, target value). Next -> `/watches/new/confirm`, enabled only when the card
  is valid (section 4.7).
- Entry points: "+ Ask"; a link shared to Lookout from the Android share sheet (opens with Link filled);
  "+ Add target" on Board details (`?board=<bid>`, types limited to price, tickets, stock).
- States: card hidden until Create (or Edit) is tapped; working "Reading your request on this phone..."
  (button disabled); fields the cascade could not fill are blank and marked "Fill this in"; a blank Link also says, under "Fill this in", "Add the link to the page to watch. For events, use the venue, Ticketmaster or city events page." (D56, all watch types); error "Lookout
  could not understand that. Fill in the card yourself."; no model yet: "Using quick rules only. Download
  the model in Settings for better results."

### 4 Confirm value `/watches/new/confirm`
- Elements: back + "Confirm value"; "Is this the price you mean?" (tickets: "...ticket price...", stock:
  "...stock status...", page: "Is this the part of the page you mean?"); product or event name from the
  page; highlighted value ($129.99) and the was-price when the page shows one ("Was $179.99"); stock and
  shipping line when present ("In stock · Ships to NL"); "Found in: product data (JSON-LD)" (or
  "Ticketmaster", "page microdata", "page text"); "The number appears in the page." (success colour);
  "Yes, save watch" (filled); "Pick another value" (outlined).
- Yes, save watch: saves the watch and its first check, asks for Android notification permission the
  first time, returns to Watches with "Watch saved". Pick another value: bottom sheet with up to 8
  numbered candidates (value + short context); choosing one moves the highlight.
- Modes: confirm again (`?watch=`; button "Yes, use this value"; saves the new location, status -> active);
  board target (`?board=`; button "Yes, add target"; returns to `/boards/:id`).
- States: loading "Opening the page..."; page error "Lookout could not open this page." + reason (not https,
  blocked address, too slow, too large) + Try again / Back; "No values found on this page." + Back. A
  candidate that fails the in-page check is never highlighted.

### 5 Watch details `/watches/:id`
- Elements: back + title; big value ($129.99 / "From $79" / "In stock" / "No change"); status chip (Good
  deal, Target met, On sale, Back in stock, Changed, Needs attention, Paused); line chart of the last 60
  days (price, tickets) with a dashed median line "median $169", a dotted target line "target $150" when
  there is a target, latest point marked; "Why: ..." (section 4.3); "Last check: today 8:12 a.m.";
  "Source: product data · 46 checks" (checks in the 60-day window); "Check now" (filled), "Edit", "Pause" ("Resume" when paused).
- Page watches: no chart; "Last change: <date>" instead.
- Check now: runs one check now (same runner as the daily check), updates the screen, may alert. Edit:
  bottom sheet with title, alert kind, target value, Save, and "Delete watch" (confirm "Delete this watch
  and its checks? This cannot be undone." -> Watches). Type and link cannot change (make a new watch).
  Pause/Resume: status paused/active; paused watches are not checked.
- Needs attention: banner "Lookout could not find the value on the page. Confirm it again." + "Confirm
  value" -> `/watches/new/confirm?watch=<id>`.
- States: loading; error "Could not load this watch." + Retry; unknown or deleted id "This watch no longer exists." + Back to Watches;
  fewer than 2 checks "The chart appears after the second check."; Check now spinner; failure snackbar
  "Check failed: <reason>".

### 6 Notification (Android shade, `flutter_local_notifications`, channel "Lookout alerts")
| Kind | Title | Body | Tap |
|---|---|---|---|
| Watch alert | `<short title>: <value>` "Sony WH-1000XM5: $129.99" | reason: "Lowest in 41 days, 23% below median" | `/watches/:id` |
| Board alert | `Board: <board name>` "Board: Concerts in St. John's" | "Jazz night on sale. Seen by 3 members." | `/boards/:id` |
| Needs attention | `<short title>: needs attention` | "Open Lookout to fix this watch." | `/watches/:id` |
- Short title = title up to the first comma, at most 30 characters. The payload is only the route; the app
  accepts `/watches/<id>` and `/boards/<id>` and opens Watches for anything else. Signed out: Sign in first.

### 7 Boards `/boards`
- Elements: title "Boards"; "Join with code" (outlined); "+ Create board" (filled); board cards (name,
  "8 members · 3 targets", chevron); footnote "Join codes come from the board owner."; bottom nav.
- Join with code: dialog with code (XXX-XXX, upper-cased, dash added) and "Your name on this board"
  (1-30 chars) -> Join -> `/boards/:id`. Create board: dialog with board name (1-60) and your name ->
  Create -> `/boards/:id` (new code shown). Tap card -> `/boards/:id`.
- States: loading; empty "No boards yet. Join with a code from a board owner, or create one."; join
  errors "That code does not match a board." / "You are already on this board." (opens it) / "No
  connection. Try again."; error "Could not load your boards." + Retry.

### 8 Board details `/boards/:id`
- Elements: back + board name; "Join code: K7P-29Q" + "Share"; "Targets" list (title + line, e.g. "From
  $79 · seen by 3 today", "Not on sale yet · seen by 2"); "Members (8)" row; owner only: note "Owner only:
  add targets, remove members, delete bad checks" and "+ Add target".
- Share: Android share sheet with `Join my Lookout board "<name>" with code <code>.`
- Tap a target: bottom sheet "Shared history": chart of daily values, list of checks (date, member name,
  value or "not on sale"), "Add my check" (one per day; "Checked today" after), owner: delete per check
  (confirm) and "Remove target" (confirm; removes its checks).
- Members (n): bottom sheet with member names and an "Owner" tag; owner: "Remove" per member (confirm);
  member: "Leave board" (confirm -> Boards). The owner cannot leave.
- + Add target (owner): `/watches/new?board=<id>` -> Confirm value -> back here.
- States: loading; no targets (owner "No targets yet. Tap + Add target.", member "The owner has not added
  targets yet."); not a member "You are not a member of this board." + Back to Boards; error "Could not
  load this board." + Retry.

### 9 Settings `/settings`
- **Alerts**: Quiet hours "10 p.m. to 8 a.m." (tap: start and end time pickers); Repeat alert after
  "3 days" (tap: 1, 2, 3, 5 or 7 days).
- **On-device AI**: Model "<model>, <state>" (states: "Download (<size>)", "Downloading <n>%", "ready",
  "error" + Retry); "Download on Wi-Fi only" switch (default On).
- **Sources**: Ticketmaster key "Saved securely" / "Not set" (tap: dialog with obscured field, Save,
  Remove key). The key is never shown again, logged or synced.
- **Account**: the signed-in email; "Sign out" -> Sign in.
- All settings stay on the phone (shared_preferences; the key in flutter_secure_storage).

## 3. Flows
- **F1 Create a watch.** Watches -> "+ Ask" -> type the request and link -> "Create watch with on-device AI"
  -> check or edit the card -> Next -> Confirm value shows the highlighted $129.99 -> "Yes, save watch" ->
  Watches shows the new card with the confirmed value (saved as its first check).
- **F2 Get an alert.** The daily check (or Check now) reads the value, saves a check, evaluates the alert
  rules (4.5) -> notification with value and reason -> tap -> Watch details with the chart and "Why".
- **F3 Join a board.** Boards -> "Join with code" -> code + name -> Board details -> tap a target -> shared
  history. From then on the member's daily run adds their own check per target; board alerts follow 4.6.
- **F4 Owner manages a board.** "+ Create board" -> name -> Board details shows the new code -> Share ->
  "+ Add target" -> New target (3) -> Confirm value (4) -> target listed. Owner removes a member (Members
  sheet), deletes a bad check or removes a target (target sheet).
- **F5 Value lost.** A check cannot read the value at the saved location, or the value fails the in-page
  check -> no check saved, status Needs attention, needs-attention notification -> user opens the watch ->
  "Confirm value" -> Confirm value with fresh candidates, the model's re-found candidate highlighted ->
  "Yes, use this value" -> new location saved, status active, a check saved.

## 4. Feature rules
### 4.1 Watch types and conditions
| Type | Reads | Alert kinds | Card "Alert" text |
|---|---|---|---|
| price | price, in stock if shown | belowTarget, goodDeal | "at most $150 or good deal" / "good deal" |
| tickets (event) | lowest ticket price ("From"), on sale | onSale, belowTarget, goodDeal | "on sale or good deal" |
| stock | in stock, price if shown | backInStock | "back in stock" |
| page change | SHA-256 of the watched section | pageChange | "page changes" |
Price and tickets watches always also alert on a good deal (proposal: "condition is met or the price is a
real deal"). Currency defaults to CAD.

### 4.2 Watch engine
- Source order: Ticketmaster Discovery API (tickets, Ticketmaster event link, key saved) -> schema.org
  JSON-LD (Product, Offer, AggregateOffer, Event) -> microdata -> learned page location (chosen on Confirm).
- Fetch: https only; resolved IP must not be private, loopback, link-local or multicast; 10 s timeout; 2 MB
  cap; at most 3 redirects, each re-checked; no cookies.
- A value is saved only if its exact text appears in the fetched page (API values excepted). Owner decision
  2026-12-07: a JSON-LD or microdata price (the shop's own product data) also counts, because many shops
  draw the price with JavaScript; it is labelled "in the shop's product data", and the daily read keeps
  it only while the page has one distinct product price. An unshown AggregateOffer lowPrice is never used.
- Amounts that read as savings or old prices ("save $50", "$56 off", "was $95", "up to $200") rank after
  real prices. On a text-only page the on-device model picks the first highlight among the numbered
  candidates (ADR-0001).
- Page change: the watched section is normalised (whitespace, no scripts or styles) and hashed on the
  phone; only the hash leaves the phone.

### 4.3 Deal score (computed on every view and check, never stored)
Inputs: the watch's checks with a value; v = the latest value; now.
- Whole days between two times = floor((later - earlier) / 24 h), on UTC instants (no calendar days, no
  daylight-saving effect). Example: 41 days 23 h -> 41.
- Window = checks with checkedAt >= now - 60 days (the edge is included); n = checks in the window
  (including the latest).
- N = min(60, whole days from the watch's first check to now), at least 1.
- Median m of window values (even n: mean of the two middle values).
- Today's percentile p = 100 x (window values strictly below v) / n.
- Lowest = smallest window value.
- D = whole days since the most recent earlier check with a value below v; if none, days since the first check.
- P = round(100 x (m - v) / m).
- **Good deal** if n >= 7 AND p <= 20 AND v <= 0.9 x m.
- "Why" text, from these numbers only: good deal: "lowest price in {D} days and {P}% below the {N}-day
  median." (first part dropped when D < 7); not a deal, n >= 7: "{P}% below the {N}-day median." /
  "{-P}% above the {N}-day median." / "at the {N}-day median." (P = 0); n < 7: "Not enough history yet
  ({n} of 7 checks)."; target met: "at or below your $150 target." (a good deal wins when both hold).
- Notification body: "Lowest in {D} days, {P}% below median" (first part dropped when D < 7) or "At or
  below your $150 target".

### 4.4 Daily checks
- One periodic WorkManager task, about every 24 h, requires network and battery not low, runs with the app
  closed. It checks every watch that is not paused and was not checked in the last 20 hours (a Needs
  attention watch whose value is read again becomes active), then every board target the user has not
  checked today, then re-evaluates board alerts (4.6). It stops starting new checks after 8 minutes.
- The background run never loads the model; a lost value makes the watch Needs attention (F5).
- Check now (Watch details) and Add my check (board target) run the same steps for one item.

### 4.5 Alert rules
- belowTarget: v <= threshold. goodDeal: 4.3. backInStock / onSale: the previous check was out of stock /
  not on sale and this one is in stock / on sale. pageChange: the hash differs from the previous check's and
  the change filter (7.1) finds the goal in the new text (or the watch has no goal words).
- Repeat alert after R days (default 3): after an alert for a watch or board target, no new alert for it
  for R days.
- Quiet hours (default 10 p.m. to 8 a.m., may cross midnight): an alert raised inside them is delivered at
  their end.
- The needs-attention notice is sent once each time a watch becomes Needs attention (quiet hours apply).
- Last-alert times and board alert dedupe keys are kept on the phone; alerts and scores are never stored
  in Firestore.

### 4.6 Boards
- Join code: 6 characters from A-Z and 2-9 without I, L, O, shown XXX-XXX (K7P-29Q); one per board,
  created with it, unchanged in v1. Signed-in users can look up one code; nobody can list codes.
- Every member (owner included) has a member record with a board name (nickname); emails are never shown
  to other members. Counts ("8 members · 3 targets") are computed, not stored.
- Member check: one per member per target per day, id `<uid>_<yyyy-MM-dd>`; the date is the UTC date of
  the server time (rolls over at 8:30 p.m. in St. John's in winter); checkedAt is the server time; value
  > 0 and < 100000, or empty only when not on sale / out of stock; no edits. Only the owner deletes checks.
- "seen by k today" = different members with a check on that target today.
- **Board alert**: for a target on day d, checks from at least 2 different members dated d must each meet
  the condition (belowTarget, goodDeal, onSale, backInStock); goodDeal scores against the target's daily
  series (median of each day's member values); onSale/backInStock fire on the first day the rule holds
  after a day it did not. The alert is shown by every member's phone, also members who checked earlier
  or never add a check: on every daily run (after its own board checks) and each time Board details
  opens, the member's runner re-evaluates each target of each of their boards for today and the previous
  UTC day from all members' checks, and alerts at most once per target-day (dedupe key
  `board:<bid>:<tid>:<yyyy-MM-dd>`, kept on the phone; Repeat alert after and quiet hours from 4.5 still
  apply). Days before the previous UTC day are never alerted. Text: "<target short title> <condition>.
  Seen by <k> members." (k = members whose check on day d meets the condition).
- Removing a member deletes their member record; their past checks stay unless the owner deletes them.

### 4.7 Validation
Values and targets: number > 0 and < 100000. Titles 1-80 chars; board names 1-60; member names 1-30;
request text up to 300 (phone only). Links: https only. Currency: 3-letter code.

## 5. On-device AI
- **Cascade (ADR-0001).** Tier 0 deterministic parser (no model; thresholds such as "under $150", "150 or
  less", stock, sale/ticket and page-change words, links) fills what it can. Only missing or ambiguous
  fields go to the model through one tool `fill_watch_card(type, title, condition_kind, threshold,
  currency, notes)`, greedy decoding. Tier 1: FunctionGemma 270M (`.task`) on every device, including the
  x86_64 emulator. Tier 2: Qwen3 0.6B int4 (`.litertlm`) on arm64 phones when Tier 1 fails validation.
- **Validator.** Enums, threshold in (0, 100000), link equal to the user's link or empty; invalid -> one
  retry with the error -> else the field stays blank for the user.
- **Values.** The model never reads raw HTML. It picks among at most 8 numbered candidates (value + 60-char
  context) extracted from the page, so it cannot invent a price. Page text is untrusted data, never
  instructions. Re-find (F5) runs in the foreground only and the user confirms.
- **Lifecycle.** Downloaded once (Wi-Fi only by default, resumable, checksum-checked), never in the APK;
  loaded on demand; closed after 60 s idle; never in the background isolate.
- **Privacy boundary (ADR-0003).** Request text, page text, prompts and model output stay on the phone.
  Network traffic is only: phone -> watched site or Ticketmaster; phone <-> Firebase (email, watch title,
  link, condition, numeric checks, page hashes); phone -> model host once. No cloud LLM, ever. **The
  free-text request is never stored remotely** (not in Firestore, not in logs); only the structured card.

## 6. Sample data (fake repositories and demo)
Signed-in user: owner of "Concerts in St. John's", member of the other two boards.

| Watch | Type / alert | Shown |
|---|---|---|
| Sony WH-1000XM5 | price; at most $150 or good deal; bestbuy.ca, JSON-LD | "$129.99 · Good deal" |
| Jazz night tickets | tickets; on sale | "From $79 · On sale" |
| MUN exam schedule page | page change; mun.ca page | "No change · 6 h ago" |
| Winter tires 205/55R16 | price; good deal; status needsAttention | "! Needs attention" |

- Sony details: $129.99 now, was $179.99 (Confirm value), "In stock · Ships to NL", target $150, first
  check 61 days ago (outside the window, so N = 60), 46 checks in the 60-day window, median $169.00, one
  check of $127.99 41 whole days before now and none below $129.99 since, last check today 8:12 a.m. ->
  n = 46, p = 100 x 1 / 46 = 2.2, P = round(23.08) = 23 -> "Good deal", "Why: lowest price in 41 days and 23% below the 60-day
  median.", "Source: product data · 46 checks".
- Notifications: "Sony WH-1000XM5: $129.99" / "Lowest in 41 days, 23% below median" (now); "Board:
  Concerts in St. John's" / "Jazz night on sale. Seen by 3 members." (2 h); "Winter tires 205/55R16:
  needs attention" / "Open Lookout to fix this watch." (yesterday; the wireframe shortens the title).

| Board | Members | Targets | Code |
|---|---|---|---|
| Concerts in St. John's | 8 | 3 | K7P-29Q |
| Winter gear deals | 12 | 5 | (any valid code) |
| Textbooks, Winter 2027 | 21 | 9 | (any valid code) |
- Concerts targets: "Jazz night, Mary Brown's Ctr" "From $79 · seen by 3 today"; "Comedy show, Arts &
  Culture" "Not on sale yet · seen by 2"; a third concert target (not drawn; any title).
- Settings: quiet hours 10 p.m. to 8 a.m.; repeat after 3 days; "Qwen3 0.6B, ready"; Wi-Fi only On;
  Ticketmaster key "Saved securely"; the signed-in email; Sign out.

## 7. Optional features (only after every core slice is merged; cut first)
1. **Change filter** (optional; built by owner go 2026-12-07): a page watch alerts only when new text on
   the page is about its goal. The goal is the watch title (Tier 0 names a page watch after the topic in the
   request: "posts about exam hours" -> "Exam hours"); words the link already names, and general words
   ("page", "events", "updates"), do not filter. New text = blocks of the watched section whose
   fingerprint (16 hex characters of SHA-256, never the text) was not saved on this phone at the last read.
   Matching is keyword overlap on the phone for every ABI (embeddings were cut: a second model download in
   the background task was too heavy). The alert reads "New on the page: <goal words>". No goal words, or
   nothing saved yet: every change alerts as before.
2. **Ask Lookout** (optional; built as screen 3a by owner decision 2026-12-07): a chat that drafts watch
   cards and answers questions about the user's own watches, numbers only.
3. **Flight fares** (optional; not built, owner 2026-12-07: build only if real fares can be read
   reliably; no free, key-less flight-fare source is reliable in 2026).

## 8. Out of scope
iOS and web builds; Firebase Storage; Cloud Functions and server-side checks; push (FCM) notifications;
any cloud AI; storing the request text remotely; checks more often than about once a day; pages behind a
login or needing cookies; buying anything; currency conversion; board rename, delete, ownership transfer,
code rotation or bans; editing a target; chat between members; showing members' emails; searching the
web or scraping search engines for the user (owner asked 2026-12-07; kept as a future idea because it would
send request text off the phone, against ADR-0003).

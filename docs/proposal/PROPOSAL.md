# Lookout: approved proposal (text copy)

Text copy of `COMP4768_Project_Proposal_mzahmed.pdf` so agents can read it cheaply. The PDF is the
source of truth; open it to see the wireframes (page 3). Do not change scope without the owner.

- Student: Md. Zubayer Ahmed (MUN `mzahmed`, GitHub `mdzubayer-ahmed`)
- Repository: `comp4768-project-mzahmed`

## App
**Lookout** watches the web for you. Users say in plain words what they are waiting for: a lower price,
cheaper event tickets, an item back in stock, or a new post on a web page. An AI model on the phone turns
the request into a watch. The app checks it about once a day and notifies the user only when the
condition is met or the price is a real deal, with the reason.

**Who it helps:** MUN students and newcomers in St. John's who wait for good prices and for local events to
go on sale but have no time to check websites every day. Student groups can share boards, such as
"Textbooks, Winter 2027."

## User types
| User type | What they can do |
|---|---|
| User (signed in) | Create watches by typing a request or sharing a link. Confirm the value the app found. See the history and deal score. Get alerts. Edit, pause, or delete watches. |
| Board member | Join a board with a code. See its targets and shared history. Add their own checks. Get board alerts. Leave the board. |
| Board owner | Create a board and share its join code. Add and remove targets. Remove members and bad checks. |

## App flow
1. **Create a watch.** Tap + Ask and type "Tell me when these headphones drop under $150 or are a real deal"
   with the link. Check the watch card, confirm the highlighted price, and save. If the site changes, the
   user confirms the value again.
2. **Get an alert.** Lookout checks about once a day. When the condition is met, a notification shows the
   price and the reason. Tap it to see the watch and its chart.
3. **Join a board.** Open Boards, tap Join with code, and enter the owner's code. Open a target to see the
   shared history and board alerts.

## Core features
1. **Plain-language watches.** The user types a request or shares a link. An on-device model (Qwen3 0.6B,
   flutter_gemma) uses function calling to fill in a watch card: type, source, and condition. The user
   edits and saves the card.
2. **Watch engine.** The app reads each value from an API (Ticketmaster), schema.org data, or a page
   location that the AI learned. It saves a value only if the number is in the page, and the AI finds it
   again if a page changes. No API keys are in the code.
3. **Daily checks and alerts.** WorkManager checks each watch about once a day, even when the app is
   closed. Notifications appear only when a condition is met: target price, good deal, back in stock, on
   sale, or a matching page change.
4. **Deal score with reasons.** The app calculates the median, today's percentile, and the lowest price. A
   good deal is at or below the 20th percentile and at least 10% below the median. Alerts give the reason,
   such as "lowest in 41 days," written only from these numbers.
5. **Shared boards.** Owners share join codes. Members add checks to a shared history. A board alert needs
   checks from two members, so one member cannot fake it.

## Optional features
1. **Change filter.** On-device text embeddings ignore page changes that do not match the request.
2. **Ask Lookout.** Users ask about their data, such as "lowest price this month?"
3. **Flight fares.** One fare adapter. Free flight APIs are limited in 2026, so the demo uses test data.

## Feature learned on my own
`workmanager`, `flutter_local_notifications`, and `flutter_gemma` (now published as `flutter_edge_ai`).
WorkManager runs the checks in the background and flutter_local_notifications alerts the user only when a
condition is met (core feature 3). flutter_gemma runs a small language model on the phone with no server
(core features 1 and 2).

## Firestore collections
| Collection | Main fields | Who can read | Who can write |
|---|---|---|---|
| `users/{uid}/watches/{wid}` | title, source, condition | The user | The user |
| `.../checks/{id}` | value, inStock, checkedAt | The user | The user (no edits) |
| `boards/{bid}` | name, ownerId | Members | The owner |
| `boards/{bid}/members/{uid}` | role, code, joinedAt | Members | The user (with code) |
| `joinCodes/{code}` | boardId | Signed-in | The owner |
| `boards/{bid}/targets/{tid}` | title, source, condition | Members | The owner |
| `.../checks/{uid_date}` | value, inStock, checkedAt | Members | Members (no edits) |

A board check's ID is the member's UID plus the date (one check per day). Its value must be above 0 and
below 100,000, and checkedAt must be the server time. The owner can remove members and checks. Users can
get one join code but not list them. Deal scores and alerts are calculated, not stored, so users cannot
edit them. Firebase Storage is not used: all data is text and numbers.

## Wireframes (PDF page 3): 9 screens
1. **Sign in**: Lookout title, "Watches the web for you", Email, Password, Sign in, Create an account,
   Forgot password? -> sign in opens Watches.
2. **Watches** (bottom nav: Watches, Boards, Settings): filter chips All / Deals / Needs attention; cards
   e.g. "Sony WH-1000XM5 $129.99 · Good deal", "Jazz night tickets From $79 · On sale", "MUN exam schedule
   page No change · 6 h ago", "Winter tires 205/55R16 ! Needs attention"; + Ask button. Tap a watch -> 5.
   Tap + Ask -> 3.
3. **New watch**: "What are you waiting for?" text box, Link field, "Create watch with on-device AI"
   button, Watch card (check and edit): Type, Source, Alert, Checks; Edit and Next -> 4.
4. **Confirm value**: "Is this the price you mean?" product name, highlighted price ($129.99) and was-price,
   stock/shipping line, "Found in: product data (JSON-LD)", "The number appears in the page."; "Yes, save
   watch" (-> 2) and "Pick another value".
5. **Watch details**: title, big price, Good deal chip, line chart with median line and target line, "Why:
   lowest price in 41 days and 23% below the 60-day median.", last check, source and number of checks;
   Check now, Edit, Pause.
6. **Notification** (Android shade): "Sony WH-1000XM5: $129.99 — Lowest in 41 days, 23% below median";
   "Board: Concerts in St. John's — Jazz night on sale. Seen by 3 members."; "Winter tires: needs attention
   — Open Lookout to fix this watch." Tap -> 5 (board alert -> 8).
7. **Boards**: Join with code, + Create board; board cards with member and target counts; "Join codes come
   from the board owner." Tap a board -> 8.
8. **Board details**: Join code K7P-29Q with Share; Targets (e.g. "Jazz night, Mary Brown's Ctr — From $79 ·
   seen by 3 today"); Members (8); owner only: add targets, remove members, delete bad checks; + Add target.
9. **Settings**: Alerts (Quiet hours 10 p.m. to 8 a.m., Repeat alert after 3 days), On-device AI (Model
   Qwen3 0.6B ready, Download on Wi-Fi only On), Sources (Ticketmaster key Saved securely), Account (email,
   Sign out).

## AI coding agent
Claude Code with the Dart and Firebase MCP servers.

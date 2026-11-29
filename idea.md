# Lookout

## Problem
MUN students and newcomers in St. John's wait for good prices (textbooks, headphones, winter tires) and
for local events to go on sale, but have no time to check websites every day. Price-tracker sites miss
local stores and events, need accounts on every site, and alert on any change rather than a real deal.

## Idea
The user types what they are waiting for in plain words, with a link. A small language model on the
phone turns it into a watch card. The app checks each watch about once a day in the background and alerts
only when the condition is met or the price is a real deal, with a reason computed from the price history.
Groups share boards so members pool their checks.

## Users
- User (signed in): create, confirm, edit, pause and delete watches; see history and deal score; get alerts.
- Board member: join with a code; see targets and shared history; add their own checks; get board alerts; leave.
- Board owner: create a board and share its code; add and remove targets; remove members and bad checks.

## Must have
- Plain-language watches filled by an on-device model (function calling).
- Watch engine: Ticketmaster API, schema.org data, or a learned page location; value saved only if it is in the page.
- Daily background checks (WorkManager) and local notifications only when a condition is met.
- Deal score: median, percentile, lowest, with reasons from the numbers.
- Shared boards with join codes; board alerts need checks from two members.

## Not in version 1
- iOS. Push notifications from a server (all alerts are local). Firebase Storage. Cloud AI of any kind.
- Optional if time allows: change filter (embeddings), Ask Lookout, flight fares (test data).

## Tech
Flutter, go_router, Riverpod, course MVVM, Firebase Auth, Cloud Firestore, Security Rules,
flutter_edge_ai (on-device LLM), workmanager, flutter_local_notifications.

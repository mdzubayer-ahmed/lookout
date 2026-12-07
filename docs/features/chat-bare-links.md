# Ask Lookout: links without https:// (issue #67)

Branch `feature/chat-bare-links`. Owner decision D56 (copy) applies.

## What it does for the user
When Ask Lookout drafts a card and is waiting for the link, the user can answer with a plain link such as
`costco.ca/product` or `bestbuy.ca/site/sony/123`. No `https://` or `www.` is needed, and the link can sit in a
short sentence ("here it is: costco.ca."). The card then shows it in its Source row (for example
"bestbuy.ca product page").

The ask-for-link message now reads: "Send me the link to the page to watch (costco.ca/product is fine, no https://
needed). For events, use the venue, Ticketmaster or city events page."

The blank Link text in New watch reads: "Add the link to the page to watch. For events, use the venue, Ticketmaster or
city events page." (D56).

## How it works
- View: `lib/ui/chat/widgets/chat_screen.dart` shows the cards; copy is in `lib/ui/chat/chat_copy.dart`
  (`ChatCopy.askLink`) and `lib/ui/new_watch/new_watch_copy.dart` (`NewWatchCopy.linkNeeded`).
- View model: `ChatViewModel.send` in `lib/ui/chat/view_models/chat_view_model.dart`. Only when a card is open and
  needs only its link, it calls `LinkRules.findLink(text)`. If a link is found and the rest of the message is under
  25 characters, the card is copied with that link and re-validated with `WatchDraftValidator.errorsOf`.
  Otherwise the message is handled as before (a longer message is a new request).
- Domain: `LinkRules.findLink` in `lib/domain/link_rules.dart` (pure Dart, no repository or service involved).
  It returns `(raw, link)`: `raw` is the span as typed, `link` has `https://` put in front.
  - Words are trimmed of leading quotes or brackets and trailing punctuation. A link glued to a label
    (`link:https://x.ca/p`) or inside `<...>` is found.
  - A typed `http://` or `https://` word is returned as typed, so `LinkRules.problem` shows the usual link error on
    the card for refused hosts (such as `localhost`).
  - A word without a scheme must look like a host and start with `www.` or end in a TLD from a short list (`ca`, `com`,
    `net`, `org`, `edu`, `gov`, `io`, `co`, `us`, `uk`, `info`, and a few more; the list is `_tlds`).
    It is skipped when it is a price, an e-mail address, an IP address, `localhost`, or a file name such as
    `notes.txt`. `LinkRules.problem` must accept it, so a refused bare host does not fill the card.

## Data
Nothing is stored or sent. Chat text stays in memory on the phone (ADR-0003); the link only becomes part of the card
draft.

## Limits
- Only for a card waiting for its link. A first chat message still needs `https://` or `www.`, and the New watch
  request text needs `https://` (the New watch Link field accepts `costco.ca`, B82). A bare link in a first message
  is not passed to the model as the link.
- A TLD outside the list (for example `ikea.de`) is not found as a bare link. Use `www.ikea.de` or
  `https://ikea.de`.
- Non-ASCII hosts and hosts with a port are not found as bare links.
- If two links are in one message, the first is used.

## Tests
- `test/domain/link_rules_test.dart`: groups "findLink" and "findLink adversarial".
- `test/ui/chat/chat_screen_test.dart`: group "bare links fill a waiting card" (B1 to B5, labels and `<>`).
- `test/ui/new_watch/new_watch_view_model_test.dart`: "D56 the blank Link copy is exact".

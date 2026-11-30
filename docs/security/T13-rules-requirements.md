# T13 rules requirements (boards)

> PLAN.md section 3 wins (D22). Where this checklist allows board rename, board delete, member name update
> or owner deletion of joinCodes, those are denied in v1.

Source: security review of the T10 boards slice (fake data). This is a facts
checklist for T13 (`firestore.rules` and emulator tests) and T12 (the Firestore
board repository). Tick each item when its rule and test exist.

## Rules (T13)

- [ ] **a. Default.** Deny by default. Every operation requires `request.auth != null`.
- [ ] **b. `boards/{bid}`.**
  - Read: members only.
  - Create: `ownerId == request.auth.uid`; `name` 1-60; `joinCode` matches
    `^[A-HJKMNP-Z2-9]{3}-[A-HJKMNP-Z2-9]{3}$`; `createdAt == request.time`;
    `keys().hasOnly([...])`. The same batch must create `joinCodes/{code}` and
    `members/{owner}` with role `owner` (check with `getAfter` / `existsAfter`).
  - Update: owner only; `ownerId`, `joinCode` and `createdAt` immutable
    (`diff().affectedKeys().hasOnly(['name'])`).
  - Delete: owner only, or not allowed in v1.
- [ ] **c. `joinCodes/{code}`.**
  - `get` for any signed-in user; never `list`.
  - Create only if the doc does not exist and, with
    `getAfter(/databases/$(database)/documents/boards/$(bid))`,
    `.data.ownerId == request.auth.uid` and `.data.joinCode == code`
    (`bid` comes from the new doc; the board is created in the same batch).
  - No update. Delete only by the board owner.
- [ ] **d. `members/{uid}`.**
  - Create: `uid == request.auth.uid`; `role == 'member'`; the code resolves to
    `bid` and equals the board's `joinCode`; `joinedAt == request.time`;
    `name` passes the shared name check (see "Names and titles" below);
    `keys().hasOnly(['uid','name','role','code','joinedAt'])`.
  - Nobody creates a role `owner` member except in the board create batch.
  - Update: no role change; only the member themself, only `name`.
  - Delete: self when not owner, or the board owner when the target is not
    owner. The owner doc is never deleted.
  - Read: members only.
  - Name uniqueness uses a reservation doc (a joiner cannot read `members`
    before joining, so a transaction cannot check it):
    `boards/{bid}/names/{key}`, where `key` is the normalised name
    (`DisplayName.key`: NFKD, marks and forbidden characters dropped,
    lower-case). It is created in the same batch as the member doc and is
    create-only; its `uid == request.auth.uid`. The member create requires
    `existsAfter(.../boards/$(bid)/names/$(key))` with that doc's `uid`
    equal to the member uid. The owner's name doc is created in the board
    create batch. The name doc is deleted on leave (by the member) and on
    removal (by the owner) in the same batch as the member doc. A member
    name change deletes the old key and creates the new one in one batch.
    Rules cannot compute NFKD, so the client sends `key` and rules only
    check that it is lower-case, within the size bound and not equal to
    another existing name doc; the T12 repository computes it with
    `DisplayName.key`.
- [ ] **e. `targets/{tid}`.**
  - Read: members.
  - Create/update: owner only; `type` in `[price, tickets, stock]`; `title` 1-80;
    `sourceUrl` matches `^https://.{1,2040}$`; `locator.path` <= 300;
    `index` int >= 0; `condition` enum; `threshold` a number in (0, 100000) or null;
    `createdAt == request.time`; `keys().hasOnly([...])`.
  - Delete: owner only.
- [ ] **f. `checks/{cid}`.**
  - Read: members.
  - Create: by a current member; `uid == request.auth.uid`;
    `cid == uid + '_' + <UTC yyyy-MM-dd of request.time>` (or check a `day` field);
    must not already exist; `checkedAt == request.time`; `value` null or a number
    in (0, 100000) (this rejects NaN); `inStock` bool; `keys().hasOnly([...])`;
    the target exists in this board. A removed member cannot create.
  - No update. Delete: board owner only.
  - A check is only valid under its own board's target (the fake repository now
    refuses cross-board reads, removals and deletes; rules must do the same
    through the path).
- [ ] **Names and titles.** Every name or title field (board `name`, member
  `name` on create AND update, target `title`) uses the same RE2 character
  class as `DisplayName` (reject, in `matches()`, any of: `\p{Cc}`, `\p{Cf}`,
  `\p{Cs}`, `\p{Co}`, `\p{Cn}`, U+034F, U+115F, U+1160, U+2800, U+3164,
  U+FE00-FE0F, U+FFA0, U+E0100-E01EF). Size bounds in rules count code points
  and are `size() <= 120` (member), `<= 240` (board), with the 1-30 / 1-60 /
  1-80 grapheme caps enforced on the client only. The value must equal its
  trimmed form with no double spaces (`name == name.trim()` and
  `!name.matches('.*  .*')`).
- [ ] **g. Counts** are computed (member and target counts), never client counters.
- [ ] **h. Rules tests** for:
  - non-member reading guessed check ids
  - writing as another uid
  - forged owner role
  - wrong or absent code
  - a `joinCodes` doc for someone else's board
  - a second same-day check
  - backdated `checkedAt`
  - NaN, 0, 100000 and string values
  - a removed member writing
  - the owner deleting their own member doc
  - `list` on `joinCodes`
  - a second member with the same case-folded name is refused (name doc exists)
  - names with invisible, control, filler or combining-mark-only content refused on create and update, for boards, members and target titles

## T12 repository notes

- Generate codes with `JoinCode.generate(Random.secure())`.
- Join code uniqueness via the `joinCodes/{code}` doc created in the board
  transaction, with retry on collision.
- Board target fetches must go through the T06 `PageFetchService` guard.
- `addMyCheck` uses the member's own fetch; never copy other members' values.
- Mirror `DisplayName` (lib/domain/display_name.dart) for board and member names.

## Accepted risks (record in the threat model)

- Join-code brute force: about 29.7 bits. Mitigations: App Check, client
  backoff after 5 failed joins, code rotation in v1.1.
- D4: a removed member can rejoin with the code.
- Self-reported check values: two accounts can trigger a board alert.

## T13 implementation notes (after the security audit)

- Size caps in rules count code points; the client enforces grapheme caps: watch title 1-80 graphemes (rules 320 code points), target title 320, member name 120, board name 240.

- Member docs carry `nameKey`. Member create requires `getAfter(names/$(nameKey)).uid == me`; names create
  requires `getAfter(members/$(me)).nameKey == key`. This closes squatting (A1), joining with no name doc
  (A2) and owner-undeletable squat docs (A17). Removal deletes member and name doc in one batch.
- Rename is denied in v1 (PLAN: members and boards are never updated), stricter than the checklist above.
- RE2 has no `\p{Cn}`: unassigned code points are only refused on the client. Rules also reject `\p{Zl}`,
  `\p{Zp}`, leading, trailing or doubled `\p{Z}`, marks-only names and runs of three combining marks.
- Watch and target type must match the alert kind (SPEC 4.1). Check ids are `uid_yyyy-MM-dd` checked by
  size, prefix and date, without building a regex from the uid.
- Accepted risks: no member-count cap; a removed member can rejoin with the code (D4).

## T13 round 2

- Leave or removal must delete the member's name doc in the same batch (member delete requires
  `!existsAfter(names/$(nameKey))`). A stale name doc (member gone) may be deleted by its uid or the owner.
- For printable-ASCII names rules require `nameKey == name.lower()` (this equals `DisplayName.key`, since a
  clean name has no edge or double spaces). Accepted risk: for non-ASCII names rules cannot compute NFKD, so a
  client can pick a `nameKey` unrelated to its name (limited to one reservation doc per member).
- `nameKey` may not contain `/` or control characters.

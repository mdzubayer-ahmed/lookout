# T13 rules requirements (boards)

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
  - Create only if the doc does not exist, the board `bid` has
    `ownerId == request.auth.uid`, and the code equals that board's `joinCode`.
  - No update. Delete only by the board owner.
- [ ] **d. `members/{uid}`.**
  - Create: `uid == request.auth.uid`; `role == 'member'`; the code resolves to
    `bid` and equals the board's `joinCode`; `joinedAt == request.time`;
    `name` 1-30 plus a character regex (no controls, no U+200B-U+200F,
    U+202A-U+202E, U+2066-U+2069, U+FEFF; see `lib/domain/display_name.dart`);
    `keys().hasOnly(['uid','name','role','code','joinedAt'])`.
  - Nobody creates a role `owner` member except in the board create batch.
  - Update: no role change; only the member themself, only `name`.
  - Delete: self when not owner, or the board owner when the target is not
    owner. The owner doc is never deleted.
  - Read: members only.
  - Name uniqueness (case-folded) per board cannot be enforced in rules; the
    repository checks it in a transaction (T12) and the fake already refuses it.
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

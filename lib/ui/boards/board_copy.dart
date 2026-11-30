/// User-facing text for screens 7 and 8, word for word from SPEC.md unless
/// marked "invented" (listed in the T10 report for the owner).
abstract final class BoardCopy {
  // Screen 7 (SPEC).
  static const boardsTitle = 'Boards';
  static const joinWithCode = 'Join with code';
  static const createBoard = '+ Create board';
  static const footnote = 'Join codes come from the board owner.';
  static const empty =
      'No boards yet. Join with a code from a board owner, or create one.';
  static const loadError = 'Could not load your boards.';
  static const retry = 'Retry';
  static const codeNotFound = 'That code does not match a board.';
  static const alreadyMember = 'You are already on this board.';
  static const yourName = 'Your name on this board';

  // Dialogs (invented: SPEC names only the buttons Join and Create).
  static const joinTitle = 'Join with code';
  static const createTitle = 'Create board';
  static const codeLabel = 'Code';
  static const codeHint = 'XXX-XXX';
  static const boardNameLabel = 'Board name';
  static const invalidCode = 'Enter a valid code';
  static const nameTaken = 'That name is taken on this board.';
  static const nameRequired = 'Enter your name';
  static const boardNameRequired = 'Enter a board name';
  static const cancel = 'Cancel';
  static const join = 'Join';
  static const create = 'Create';

  // Screen 8 (SPEC).
  static const joinCodePrefix = 'Join code: ';
  static const share = 'Share';
  static const targets = 'Targets';
  static const ownerNote =
      'Owner only: add targets, remove members, delete bad checks';
  static const addTarget = '+ Add target';
  static const couldNotRead = 'Could not read the value today.';
  static const noTargetsOwner = 'No targets yet. Tap + Add target.';
  static const noTargetsMember = 'The owner has not added targets yet.';
  static const notMember = 'You are not a member of this board.';
  static const backToBoards = 'Back to Boards';
  static const detailsError = 'Could not load this board.';
  static const sharedHistory = 'Shared history';
  static const addMyCheck = 'Add my check';
  static const checkedToday = 'Checked today';
  static const removeTarget = 'Remove target';
  static const notOnSale = 'Not on sale yet';
  static const notOnSaleCheck = 'not on sale';
  static const owner = 'Owner';
  static const remove = 'Remove';
  static const leaveBoard = 'Leave board';

  // Invented (no SPEC wording).
  static const noChecksToday = 'No checks today';
  static const noValueToday = 'No value today';
  static const formerMember = 'Former member';
  static const shareCopied = 'Join text copied. Paste it into a message.';
  static const notAllowed = 'Only the owner can do that.';
  static const ownerCannotLeave = 'The owner cannot leave the board.';
  static const targetRemoved = 'This target was removed.';
  static const back = 'Back';
  static const shareJoinCode = 'Share join code';
  static String joinCodeSemantics(String code) =>
      'Join code ${code.replaceAll('-', '').split('').join(', ')}';
  static String deleteCheckBy(String name) => 'Delete check by $name';
  static const fewDays = 'The chart appears after the second day.';
  static const delete = 'Delete';
  static const deleteCheckConfirm = 'Delete this check?';
  static const removeTargetConfirm = 'Remove this target and its checks?';
  static const leaveConfirm = 'Leave this board?';
  static String removeMemberConfirm(String name) =>
      'Remove $name from this board?';

  /// `Join my Lookout board "<name>" with code <code>.` (SPEC screen 8).
  static String shareText(String name, String code) =>
      'Join my Lookout board "$name" with code $code.';

  static String members(int n) => n == 1 ? '1 member' : '$n members';
  static String targetsCount(int n) => n == 1 ? '1 target' : '$n targets';
  static String membersRow(int n) => 'Members ($n)';
}

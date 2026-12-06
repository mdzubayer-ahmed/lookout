import '../../domain/link_rules.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch_card.dart';
import '../../domain/watch_draft_validator.dart';
import '../core/watch_presentation.dart';

/// User-facing text of New watch (SPEC 2.3). Marked "owner decision" where
/// SPEC gives no wording (D16 and the validation lines).
abstract final class NewWatchCopy {
  static const title = 'New watch';
  static const boardTitle = 'New target';
  static const requestLabel = 'What are you waiting for?';
  static const create = 'Create watch with on-device AI';
  static const working = 'Reading your request on this phone...';
  static const cardTitle = 'Watch card (check and edit)';
  static const rowType = 'Type';
  static const rowSource = 'Source';
  static const rowAlert = 'Alert';
  static const rowChecks = 'Checks';
  static const checksValue = 'about once a day';
  static const edit = 'Edit';
  static const done = 'Done';
  static const next = 'Next';
  static const fillThisIn = 'Fill this in';
  static const aiError =
      'Lookout could not understand that. Fill in the card yourself.';
  static const quickRulesOnly =
      'Using quick rules only. Download the model in Settings for better '
      'results.';

  // Owner decision (D16): Edit labels and the alert-kind picker.
  static const link = 'Link';
  static const fieldTitle = 'Title';
  static const fieldAlert = 'Alert';
  static const fieldTarget = 'Target value';

  // Owner decision: validation lines (SPEC 4.7 limits).
  static const notHttps = 'Use an https link.';
  static const linkChanged = 'Use the link you entered.';
  static const linkInvalid = 'This link is not valid.';
  static const titleLength = 'Use 1 to 80 characters.';
  static const titleInvalid = 'Remove unusual characters from the title.';
  static const targetRange = 'Enter a target above 0 and below 100,000.';

  // Owner decision: Lookout watches a page it is given; it does not search
  // the web. A missing link says what to paste instead of "Fill this in".
  static const linkNeeded =
      'Add the link of the page to watch. For events, use the venue, '
      'Ticketmaster or city events page.';

  static String typeName(WatchType type) => switch (type) {
    WatchType.price => 'Price',
    WatchType.tickets => 'Tickets',
    WatchType.stock => 'Stock',
    WatchType.page => 'Page change',
  };

  /// Alert-kind picker labels, from SPEC 4.1 (D16).
  static String kindName(ConditionKind kind) => switch (kind) {
    ConditionKind.belowTarget => 'Below my target',
    ConditionKind.goodDeal => 'Good deal',
    ConditionKind.onSale => 'On sale',
    ConditionKind.backInStock => 'Back in stock',
    ConditionKind.pageChange => 'Page changes',
  };

  /// The Alert row, SPEC 4.1 "Card Alert text"; null while it cannot be
  /// written yet.
  static String? alertText(WatchCard card) {
    final kind = card.conditionKind;
    if (kind == null) return null;
    return switch (kind) {
      ConditionKind.belowTarget =>
        card.threshold == null
            ? null
            : 'at most ${formatShortPrice(card.threshold!)} or good deal',
      ConditionKind.goodDeal => 'good deal',
      ConditionKind.onSale => 'on sale or good deal',
      ConditionKind.backInStock => 'back in stock',
      ConditionKind.pageChange => 'page changes',
    };
  }

  /// The Source row (D16): "`host` product page", "`host` event page" or
  /// "`host` page". Null when there is no usable link.
  static String? sourceText(WatchCard card) {
    // Non-ASCII hosts show as punycode, so a look-alike name is visible.
    final host = LinkRules.displayHost(card.link);
    if (host == null) return null;
    return switch (card.type) {
      WatchType.price || WatchType.stock => '$host product page',
      WatchType.tickets => '$host event page',
      WatchType.page || null => '$host page',
    };
  }

  /// The line under a field, or null when the field is fine. A blank field
  /// is "Fill this in".
  static String? errorText(CardError error, CardField field) => switch (error) {
    CardError.missing when field == CardField.link => linkNeeded,
    CardError.missing ||
    CardError.thresholdNeeded ||
    CardError.kindNotAllowed ||
    CardError.typeNotAllowedOnBoard => fillThisIn,
    CardError.linkChanged => linkChanged,
    CardError.titleLength => titleLength,
    CardError.titleInvalid => titleInvalid,
    CardError.notHttps => notHttps,
    CardError.linkInvalid => linkInvalid,
    // CardError.currency cannot happen from the screen: the currency comes
    // from the parser and is always 3 letters. Mapped for completeness.
    CardError.thresholdRange || CardError.currency => targetRange,
  };
}

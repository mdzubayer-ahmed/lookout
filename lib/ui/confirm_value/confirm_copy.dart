import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../core/common_copy.dart';
import '../core/watch_presentation.dart';

/// User-facing text of Confirm value (SPEC 2.4). The wording of the page
/// error reasons and of the board hint is not in SPEC: owner decisions.
abstract final class ConfirmCopy {
  static const title = 'Confirm value';
  static const loading = 'Opening the page...';
  static const pageError = 'Lookout could not open this page.';
  static const tryAgain = 'Try again';
  static const back = 'Back';
  static const noValues = 'No values found on this page.';
  static const appearsInPage = 'The number appears in the page.';
  static const inProductData = "The number is in the shop's product data.";
  static const saveWatch = 'Yes, save watch';
  static const useValue = 'Yes, use this value';
  static const addTarget = 'Yes, add target';
  static const pickAnother = 'Pick another value';
  static const watchSaved = 'Watch saved';
  static const saving = 'Saving'; // semantics only (D12)
  static const inStock = 'In stock';
  static const outOfStock = 'Out of stock';

  static String wasPrice(double value) => 'Was ${formatPrice(value)}';

  /// Screen reader label of the highlight card: the parts, in reading order.
  static String highlighted(Iterable<String> parts) =>
      'Highlighted value: ${parts.join(', ')}';

  /// Screen reader label of one row of the Pick another value sheet.
  static String option(int number, String value, String? context) =>
      'Option $number: $value${context == null ? '' : ', $context'}';

  static const notHttps = 'It is not an https page.';
  static const blocked = 'That address is blocked.';
  static const tooSlow = 'The page took too long.';
  static const tooLarge = 'The page is too large.';

  /// No draft is waiting (a stale link to Confirm value).
  static const nothingToConfirm = 'There is no watch to confirm.';

  static String question(WatchType type) => switch (type) {
    WatchType.price => 'Is this the price you mean?',
    WatchType.tickets => 'Is this the ticket price you mean?',
    WatchType.stock => 'Is this the stock status you mean?',
    WatchType.page => 'Is this the part of the page you mean?',
  };

  static String foundIn(SourceKind kind) => switch (kind) {
    SourceKind.jsonld => 'Found in: product data (JSON-LD)',
    SourceKind.ticketmaster => 'Found in: Ticketmaster',
    SourceKind.microdata => 'Found in: page microdata',
    SourceKind.locator => 'Found in: page text',
  };

  /// The reason line under the page error, or null when SPEC names none.
  static String? reason(SourceFailure failure) => switch (failure) {
    SourceFailure.notHttps => notHttps,
    SourceFailure.blockedAddress => blocked,
    SourceFailure.timeout => tooSlow,
    SourceFailure.tooLarge => ConfirmCopy.tooLarge,
    SourceFailure.dns || SourceFailure.network => CommonCopy.noConnection,
    _ => null,
  };
}

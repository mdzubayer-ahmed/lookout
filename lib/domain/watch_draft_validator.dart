import 'intent_parser.dart';
import 'link_rules.dart';
import 'title_rules.dart';
import 'models/enums.dart';
import 'models/watch_card.dart';
import 'models/watch_draft.dart';

/// Why a card field is not acceptable (SPEC 4.7, SPEC 5 Validator).
enum CardError {
  missing,
  titleLength,
  titleInvalid,
  notHttps,
  linkInvalid,
  linkChanged,
  kindNotAllowed,
  typeNotAllowedOnBoard,
  thresholdNeeded,
  thresholdRange,
  currency,
}

sealed class CardCheck {
  const CardCheck();
}

/// The card is complete and valid; [draft] goes to Confirm value.
class CardValid extends CardCheck {
  const CardValid(this.draft);

  final WatchDraft draft;
}

/// One error per field that is wrong or blank.
class CardInvalid extends CardCheck {
  const CardInvalid(this.errors);

  final Map<CardField, CardError> errors;
}

/// Checks a [WatchCard] before it becomes a [WatchDraft], and screens what
/// the model returns. Pure Dart.
abstract final class WatchDraftValidator {
  static const maxTitle = 80;
  static const maxLink = 2048;
  static const maxValue = 100000.0;

  /// Types a board target may have (SPEC 3, `?board=`).
  static const boardTypes = [
    WatchType.price,
    WatchType.tickets,
    WatchType.stock,
  ];

  static final _currency = RegExp(r'^[A-Z]{3}$');

  static CardCheck validate(WatchCard card, {bool board = false}) {
    final errors = errorsOf(card, board: board);
    if (errors.isNotEmpty) return CardInvalid(errors);
    // Store the normalised link and title, not the raw text.
    return CardValid(
      card
          .copyWith(
            link: () => LinkRules.normalize(card.link),
            title: () => IntentParser.normalize(card.title!),
          )
          .toDraft(),
    );
  }

  /// Per-field errors of [card]; empty when the card is valid.
  static Map<CardField, CardError> errorsOf(
    WatchCard card, {
    bool board = false,
  }) {
    final errors = <CardField, CardError>{};

    final type = card.type;
    if (type == null) {
      errors[CardField.type] = CardError.missing;
    } else if (board && !boardTypes.contains(type)) {
      errors[CardField.type] = CardError.typeNotAllowedOnBoard;
    }

    final title = card.title?.trim() ?? '';
    if (title.isEmpty) {
      errors[CardField.title] = CardError.missing;
    } else if (TitleRules.problem(title) == TitleProblem.tooLong) {
      errors[CardField.title] = CardError.titleLength;
    } else if (title.runes.any(IntentParser.strippedRune)) {
      errors[CardField.title] = CardError.titleInvalid;
    } else {
      // What is stored must not be empty or only combining marks (the rule
      // `^\p{M}+$`).
      if (TitleRules.problem(title) == TitleProblem.empty) {
        errors[CardField.title] = CardError.titleInvalid;
      }
    }

    final linkError = _linkError(card.link);
    if (linkError != null) errors[CardField.link] = linkError;

    final kind = card.conditionKind;
    if (kind == null) {
      errors[CardField.conditionKind] = CardError.missing;
    } else if (type != null && !type.allowedConditions.contains(kind)) {
      errors[CardField.conditionKind] = CardError.kindNotAllowed;
    }

    if (kind == ConditionKind.belowTarget) {
      final v = card.threshold;
      if (v == null) {
        errors[CardField.threshold] = CardError.thresholdNeeded;
      } else if (!_inRange(v)) {
        errors[CardField.threshold] = CardError.thresholdRange;
      }
    }

    if (!_currency.hasMatch(card.currency)) {
      // The card has no currency row; the threshold field carries the error.
      // Unreachable from the screen (the currency comes from the parser and
      // is always 3 letters); kept as a guard for other callers.
      errors.putIfAbsent(CardField.threshold, () => CardError.currency);
    }
    return errors;
  }

  static CardError? _linkError(String? link) =>
      switch (LinkRules.problem(link)) {
        null => null,
        'blank' => CardError.missing,
        'scheme' => CardError.notHttps,
        _ => CardError.linkInvalid,
      };

  static bool _inRange(double v) => v > 0 && v < maxValue && v.isFinite;

  /// Screens the `fill_watch_card` arguments. Returns the card made of the
  /// fields that passed (on top of [base]) and one error per field that did
  /// not. The model's `notes` are dropped; a `link` that differs from
  /// [userLink] is an error (SPEC 5 Validator); [base] fields are never
  /// replaced here (the model never overwrites Tier 0).
  ///
  /// [tier0Kind] is the kind the request's own words point to (Tier 0 cue,
  /// [IntentParse.kindHint]); it wins over the model's kind, with no error.
  /// When neither [base] nor the model names a type, the type comes from
  /// the kind ([ConditionKindType.impliedType]): FunctionGemma often names
  /// only the kind (issue #67, ADR-0001 addendum 2026-12-07).
  static ({WatchCard kept, Map<CardField, CardError> errors}) screenModelOutput(
    Map<String, Object?> fromModel, {
    String? userLink,
    WatchCard base = const WatchCard(),
    Set<CardField>? ask,
    bool currencyNamed = false,
    ConditionKind? tier0Kind,
  }) {
    final errors = <CardField, CardError>{};
    bool wanted(CardField f) => ask == null || ask.contains(f);

    WatchType? type;
    final rawType = fromModel['type'];
    if (wanted(CardField.type) && rawType != null) {
      type = _byName(WatchType.values, rawType);
      if (type == null) errors[CardField.type] = CardError.missing;
    }

    // The kind: a Tier 0 cue first, else the model's (checked below).
    ConditionKind? kind;
    final rawKind = fromModel['condition_kind'];
    final kindWanted = wanted(CardField.conditionKind);
    if (kindWanted && tier0Kind != null) {
      kind = tier0Kind;
      // The request's words beat a model type that cannot hold that kind.
      if (type != null && !type.allowedConditions.contains(kind)) type = null;
    } else if (kindWanted && rawKind != null) {
      kind = _byName(ConditionKind.values, rawKind);
      if (kind == null) errors[CardField.conditionKind] = CardError.missing;
    }

    // No type from Tier 0 or the model: the kind implies one. An explicit
    // model type is never replaced here, so a wrong one still gives
    // kindNotAllowed below.
    final knownKind = base.conditionKind ?? kind;
    if (base.type == null && type == null && knownKind != null) {
      type = knownKind.impliedType;
    }
    final effectiveType = base.type ?? type;
    if (kind != null &&
        effectiveType != null &&
        !effectiveType.allowedConditions.contains(kind)) {
      errors[CardField.conditionKind] = CardError.kindNotAllowed;
      kind = null;
    }

    String? title;
    final rawTitle = fromModel['title'];
    if (wanted(CardField.title) && rawTitle != null) {
      final t = rawTitle is String ? IntentParser.normalize(rawTitle) : '';
      if (t.isEmpty) {
        errors[CardField.title] = CardError.missing;
      } else if (TitleRules.problem(t) == TitleProblem.tooLong) {
        errors[CardField.title] = CardError.titleLength;
      } else {
        title = t;
      }
    }

    double? threshold;
    final rawThreshold = fromModel['threshold'];
    if (wanted(CardField.threshold) && rawThreshold != null) {
      final v = rawThreshold is num ? rawThreshold.toDouble() : null;
      if (v == null || !_inRange(v)) {
        errors[CardField.threshold] = CardError.thresholdRange;
      } else {
        threshold = v;
      }
    }

    // The model may name a currency only for a target it was asked for and
    // only when the request named none (Tier 0 wins otherwise).
    var currency = base.currency;
    final rawCurrency = fromModel['currency'];
    if (rawCurrency != null && !currencyNamed && wanted(CardField.threshold)) {
      if (rawCurrency is String && _currency.hasMatch(rawCurrency)) {
        currency = rawCurrency;
      } else {
        errors[CardField.threshold] ??= CardError.currency;
      }
    }

    final rawLink = fromModel['link'];
    if (rawLink != null && rawLink != '' && rawLink != userLink) {
      errors[CardField.link] = CardError.linkChanged;
    }

    final kept = WatchCard(
      type: base.type ?? type,
      title: base.isBlank(CardField.title) ? title : base.title,
      link: base.link,
      conditionKind: base.conditionKind ?? kind,
      threshold: base.threshold ?? threshold,
      currency: currency,
    );
    return (kept: kept, errors: errors);
  }

  static T? _byName<T extends Enum>(List<T> values, Object raw) {
    if (raw is! String) return null;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

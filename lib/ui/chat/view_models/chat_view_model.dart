import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/ai_providers.dart';
import '../../../data/repositories/ai_repository.dart';
import '../../../data/repositories/first_value.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../domain/intent_parser.dart';
import '../../../domain/link_rules.dart';
import '../../../domain/models/watch.dart';
import '../../../domain/models/watch_card.dart';
import '../../../domain/models/watch_draft.dart';
import '../../../domain/watch_draft_validator.dart';
import '../../core/pending_draft.dart';
import '../../core/watch_presentation.dart';
import '../chat_copy.dart';

/// One line of the conversation. Everything stays in this view model's
/// memory: request text is never stored or sent anywhere (ADR-0003).
sealed class ChatMessage {
  const ChatMessage();
}

/// What the user typed.
class UserMessage extends ChatMessage {
  const UserMessage(this.text);
  final String text;
}

/// A plain answer from Lookout.
class LookoutMessage extends ChatMessage {
  const LookoutMessage(this.text);
  final String text;
}

/// A watch card Lookout drafted on this phone; Next opens Confirm value.
class CardMessage extends ChatMessage {
  const CardMessage(this.card, this.errors);
  final WatchCard card;
  final Map<CardField, CardError> errors;

  bool get valid => errors.isEmpty;

  /// Only the link is missing or wrong: a link in the next message fills it.
  bool get needsLinkOnly =>
      errors.isNotEmpty && errors.keys.every((f) => f == CardField.link);
}

class ChatState {
  const ChatState({
    this.messages = const [LookoutMessage(ChatCopy.welcome)],
    this.working = false,
    this.toldQuickRules = false,
  });

  final List<ChatMessage> messages;
  final bool working;

  /// The "quick rules only" note was already said in this chat.
  final bool toldQuickRules;

  /// The newest card, if the last thing Lookout said was a card.
  CardMessage? get openCard {
    for (final m in messages.reversed) {
      if (m is CardMessage) return m;
      if (m is UserMessage) return null;
    }
    return null;
  }

  ChatState copyWith({
    List<ChatMessage>? messages,
    bool? working,
    bool? toldQuickRules,
  }) => ChatState(
    messages: messages ?? this.messages,
    working: working ?? this.working,
    toldQuickRules: toldQuickRules ?? this.toldQuickRules,
  );
}

/// Ask Lookout (owner request 2026-12-07; proposal optional feature 2):
/// a chat that drafts watch cards with the on-device cascade, asks for a
/// missing link, and answers questions about the user's own watches from
/// their saved numbers.
class ChatViewModel extends Notifier<ChatState> {
  int _generation = 0;

  static final _aboutMine = RegExp(
    r"\bmy\b|\bmine\b|\bam i\b|\bi'?m watching\b|\bi am watching\b|"
    r'\bany deals\b|\bdeals?\b.*\?|\bwhat.*\bwatching\b|'
    r'^(?:list|show)(?: me)? (?:my|all)\b',
    caseSensitive: false,
  );

  /// Words that ask for a new watch ("tell me when my headphones drop below
  /// $100", "track my Nike shoes price"): such a message is drafted even
  /// when it says "my". Bare "when" or "if" are not here, so "when did my
  /// AirPods last change?" is still answered.
  static final _wantsWatch = RegExp(
    r'\btell me\b|\blet me know\b|\bnotify\b|\balert me\b|\bremind\b|'
    r'^\s*(?:watch|track)\b|\btrack\b|\bwatch\b.{0,40}\bfor\b|'
    r'\bkeep an eye\b|\bin stock\b|\brestock|\bdrops?\b|\bbelow\b|'
    r'\bunder\b|\bcheaper\b|\btickets?\b|\bdeals? (?:on|for) (?!my\b)|'
    r'\$\s*\d|\d\s*(?:\$|dollars?\b|cad\b)',
    caseSensitive: false,
  );

  @override
  ChatState build() {
    ref.watch(currentUidProvider);
    // A new account starts a new chat: late replies for the old one are
    // dropped.
    _generation++;
    return const ChatState();
  }

  Future<void> send(String raw) async {
    var text = raw.trim();
    if (text.isEmpty || state.working) return;
    if (text.runes.length > IntentParser.maxLength) {
      text = String.fromCharCodes(text.runes.take(IntentParser.maxLength));
    }
    final id = ++_generation;
    final open = state.openCard;
    _say(UserMessage(text), working: true);

    try {
      // A link with or without "https://" or "www." (D56).
      final link = LinkRules.findInText(text);
      if (open != null && open.needsLinkOnly) {
        // "here it is: costco.ca" fills the waiting card's link, with or
        // without https:// or www.
        final found = LinkRules.findLink(text);
        if (found != null &&
            text.replaceFirst(found.raw, '').trim().length < 25) {
          final card = open.card.copyWith(link: () => found.link);
          _reply(id, [CardMessage(card, WatchDraftValidator.errorsOf(card))]);
          return;
        }
      }
      // A bare host in a question ("deals on my amazon.ca watches?") is
      // not a page to watch; only an https or www link turns it into one.
      final explicit =
          link != null &&
          (link.contains('://') || link.toLowerCase().startsWith('www.'));
      if (!explicit &&
          _aboutMine.hasMatch(text) &&
          !_wantsWatch.hasMatch(text)) {
        _reply(id, [LookoutMessage(await _answer(text))]);
        return;
      }
      await _draft(id, text, link);
    } on Object {
      _reply(id, const [LookoutMessage(ChatCopy.failed)]);
    }
  }

  Future<void> _draft(int id, String text, String? link) async {
    DraftResult result;
    try {
      result = await ref
          .read(aiRepositoryProvider)
          .draftWatch(text, link: link);
    } on Object {
      result = DraftFailed(WatchCard(link: link));
    }
    final card = result.card;
    final errors = WatchDraftValidator.errorsOf(card);
    final out = <ChatMessage>[];
    final quick = result is DraftFilled && result.quickRulesOnly;
    if (quick && !state.toldQuickRules) {
      out.add(const LookoutMessage(ChatCopy.quickRulesOnly));
    }
    out.add(CardMessage(card, errors));
    if (errors.containsKey(CardField.link) && card.link == null) {
      out.add(const LookoutMessage(ChatCopy.askLink));
    } else if (result is DraftFailed) {
      out.add(const LookoutMessage(ChatCopy.checkCard));
    }
    _reply(id, out, toldQuickRules: quick ? true : null);
  }

  /// Numbers-only answers from the user's own saved watches.
  Future<String> _answer(String question) async {
    final List<Watch> watches;
    try {
      // firstValue never waits on the stream's teardown (a plain .first
      // can hang on cancel).
      watches = await firstValue(
        ref.read(watchRepositoryProvider).watchAll(),
        within: const Duration(seconds: 5),
      );
    } on Object {
      return ChatCopy.cannotRead;
    }
    if (watches.isEmpty) return ChatCopy.noWatches;
    final now = ref.read(clockProvider)();
    String line(Watch w) =>
        '${w.title}: ${WatchPresentation(w, now: now).statusLine}';

    final q = question.toLowerCase();
    if (q.contains('deal')) {
      final deals = [
        for (final w in watches)
          if (WatchPresentation(w, now: now).isDeal) w,
      ];
      return deals.isEmpty
          ? ChatCopy.noDeals
          : '${ChatCopy.dealsNow}\n${deals.map(line).join('\n')}';
    }
    final words = q
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length > 2 && !ChatCopy.questionWords.contains(w))
        .toSet();
    final named = [
      for (final w in watches)
        if (w.title
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .any(words.contains))
          w,
    ];
    final shown = named.isNotEmpty ? named : watches;
    final head = named.isNotEmpty
        ? ''
        : '${ChatCopy.watchingCount(watches.length)}\n';
    return '$head${shown.take(8).map(line).join('\n')}';
  }

  /// Next on a card: hands it to Confirm value, or null while invalid.
  WatchDraft? next(CardMessage message) {
    final check = WatchDraftValidator.validate(message.card);
    if (check is! CardValid) return null;
    ref.read(pendingDraftProvider.notifier).set(check.draft);
    return check.draft;
  }

  void _say(ChatMessage m, {bool? working}) {
    state = state.copyWith(messages: [...state.messages, m], working: working);
  }

  void _reply(int id, List<ChatMessage> out, {bool? toldQuickRules}) {
    if (!ref.mounted || id != _generation) return;
    state = state.copyWith(
      messages: [...state.messages, ...out],
      working: false,
      toldQuickRules: toldQuickRules,
    );
  }
}

final chatViewModelProvider =
    NotifierProvider.autoDispose<ChatViewModel, ChatState>(ChatViewModel.new);

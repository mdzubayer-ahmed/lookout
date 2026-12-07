// BUG B84 (owner, 2026-12-06): with LOOKOUT_BACKEND=firebase, Confirm value
// still used the sample source, so a Galaxy Watch link was saved at the
// wireframe's $129.99 ("Was $179.99") and showed a false "Target met".
// BUG B85: "Are there any events ... on Christmas eve" was not read as an
// events watch, and a missing link only said "Fill this in".
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/data/repositories/ticketmaster_source_repository.dart';
import 'package:lookout/data/services/app_config.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';
import 'package:lookout/ui/new_watch/new_watch_copy.dart';

void main() {
  group('live sources default (B84)', () {
    test('on for the Firebase backend when not given', () {
      expect(AppConfig.parseLiveSources('', Backend.firebase), isTrue);
      expect(AppConfig.parseLiveSources(null, Backend.firebase), isTrue);
    });
    test('off for the fake and emulator backends when not given', () {
      expect(AppConfig.parseLiveSources('', Backend.fake), isFalse);
      expect(AppConfig.parseLiveSources('', Backend.emulator), isFalse);
    });
    test('true turns them on anywhere; false cannot turn off Firebase', () {
      expect(AppConfig.parseLiveSources('true', Backend.fake), isTrue);
      // A real account never falls back to sample prices.
      expect(AppConfig.parseLiveSources('FALSE', Backend.firebase), isTrue);
    });

    test('Confirm value uses the sample source only without live sources', () {
      final fake = ProviderContainer(
        overrides: [appConfigProvider.overrideWithValue(const AppConfig())],
      );
      addTearDown(fake.dispose);
      expect(fake.read(sourceRepositoryProvider), isA<FakeSourceRepository>());

      final live = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(backend: Backend.firebase, liveSources: true),
          ),
        ],
      );
      addTearDown(live.dispose);
      expect(
        live.read(sourceRepositoryProvider),
        isA<TicketmasterSourceRepository>(),
      );
    });
  });

  group('events requests (B85)', () {
    test('"what is going on" events requests watch an events page (B87)', () {
      for (final r in [
        'Are there any events going on in the Christmas eve at '
            "St. John's, NL downtown?",
        "events going on in the Christmas eve at St. John's, NL downtown",
        "what's on downtown this weekend",
        'upcoming events at the Majestic theatre',
        'things to do in St. Johns on New Year',
      ]) {
        final card = IntentParser.parse(r).card;
        expect(card.type, WatchType.page, reason: r);
        expect(card.conditionKind, ConditionKind.pageChange, reason: r);
      }
    });

    test('an events listing gets a title from the request (B87)', () {
      expect(
        IntentParser.parse(
          "events going on in the Christmas eve at St. John's, NL downtown",
        ).card.title,
        "Events: Christmas eve at St John's NL",
      );
      // Six words at most, and no email or number from the request.
      expect(
        IntentParser.parse(
          'upcoming events near me@mail.ca 709 555 0101 Water street '
          'east end downtown area',
        ).card.title,
        'Events: Water street east end downtown area',
      );
      expect(
        IntentParser.parse('upcoming events at the Majestic theatre')
            .card
            .title,
        'Events: Majestic theatre',
      );
      expect(IntentParser.parse("what's on?").card.title, 'Events');
    });

    test('"what\'s on sale" and "what\'s on Netflix" are not listings', () {
      for (final r in [
        "what's on sale at Costco",
        "what's on Netflix tonight",
        'a new phone with events app',
      ]) {
        expect(
          IntentParser.parse(r).card.type,
          isNot(WatchType.page),
          reason: r,
        );
      }
    });

    test('ticket words keep a ticket watch even for listings (B87)', () {
      for (final r in [
        'tickets for events going on this week',
        'tell me when concert tickets for upcoming events go on sale',
        'any festival happening downtown',
      ]) {
        expect(IntentParser.parse(r).card.type, WatchType.tickets, reason: r);
      }
    });

    test('a bare "events" with no listing words is still a ticket watch', () {
      expect(
        IntentParser.parse('tell me about the Mary Browns Centre events')
            .card
            .type,
        WatchType.tickets,
      );
    });

    test('a page-update request about an events page stays a page watch', () {
      for (final r in [
        'tell me when the city events page updates',
        'let me know when the events calendar changes',
      ]) {
        expect(IntentParser.parse(r).card.type, WatchType.page, reason: r);
      }
      // Real ticket words still win over a page cue.
      expect(
        IntentParser.parse('tell me when concert tickets are posted').card.type,
        WatchType.tickets,
      );
    });

    test('a bare "events" with a price or deal word stays a price watch', () {
      for (final r in [
        'tell me when the airpods are cheaper at the boxing day events',
        'watch the events calendar for a price drop',
      ]) {
        expect(IntentParser.parse(r).card.type, WatchType.price, reason: r);
      }
    });

    test('a singular "event" with a price or deal word stays tickets', () {
      for (final r in [
        r'jazz event under $25',
        'tell me when the comedy event is cheaper',
      ]) {
        expect(IntentParser.parse(r).card.type, WatchType.tickets, reason: r);
      }
    });

    test('a missing link asks for the page instead of "Fill this in"', () {
      expect(
        NewWatchCopy.errorText(CardError.missing, CardField.link),
        NewWatchCopy.linkNeeded,
      );
      expect(
        NewWatchCopy.errorText(CardError.missing, CardField.title),
        NewWatchCopy.fillThisIn,
      );
    });
  });
}

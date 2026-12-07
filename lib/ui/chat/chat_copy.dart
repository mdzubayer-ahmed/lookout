/// Text of Ask Lookout, the chat (owner request 2026-12-07).
abstract final class ChatCopy {
  static const title = 'Ask Lookout';
  static const welcome =
      'Hi! Tell me what you are waiting for: a lower price, tickets, '
      'something back in stock, or new posts on a page. Add the link if you '
      'have it. You can also ask about your watches, like "any deals?". '
      'Everything you type stays on this phone.';
  static const hint = 'Message Lookout';
  static const send = 'Send';
  static const working = 'Reading your request on this phone...';
  static const useForm = 'Use the form';
  static const next = 'Next';
  static const cardTitle = 'Watch card';
  static const askLink =
      'Send me the link to the page to watch (costco.ca/product is fine, no '
      'https:// needed). For events, use the venue, '
      'Ticketmaster or city events page.';
  static const checkCard =
      'I could not fill in everything. Use the form to fix the card.';
  static const quickRulesOnly =
      'I am using quick rules only. Download the model in Settings for better '
      'results.';
  static const failed = 'Something went wrong. Try again.';
  static const cannotRead = 'I could not read your watches. Try again.';
  static const noWatches = 'You have no watches yet. Tell me what to watch.';
  static const noDeals = 'No deals or targets met right now.';
  static const dealsNow = 'Deals right now:';

  static String watchingCount(int n) =>
      n == 1 ? 'You are watching 1 thing:' : 'You are watching $n things:';

  /// Words of a question that never name a watch.
  static const questionWords = {
    'what',
    'whats',
    'which',
    'how',
    'much',
    'the',
    'and',
    'any',
    'are',
    'is',
    'my',
    'mine',
    'price',
    'prices',
    'now',
    'watching',
    'watch',
    'watches',
    'show',
    'list',
    'about',
    'tell',
    'for',
    'did',
    'does',
    'cost',
    'today',
    'currently',
    'right',
    'there',
    'you',
    'can',
    'all',
    'with',
  };
}

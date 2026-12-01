/// Mirror of test/ai/eval_requests.json for the device (a test on the
/// phone cannot read host files). test/ai/eval_requests_test.dart fails
/// when the two differ.
const llmEvalRequests = <Map<String, Object?>>[
  {
    'request': 'keep an eye on the Arts and Culture Centre play',
    'link': 'https://www.artsandculturecentre.com/event/winter-play',
    'expect': {'type': 'tickets', 'condition_kind': 'onSale'},
  },
  {
    'request': 'tell me when it is ready',
    'link': 'https://www.bestbuy.ca/en-ca/product/ps5-slim/17740000',
    'expect': {'type': 'stock', 'condition_kind': 'backInStock'},
  },
  {
    'request': 'the winter boots at Sport Chek',
    'link': 'https://www.sportchek.ca/en/pdp/winter-boots-mens',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'my COMP 3301 textbook',
    'link': 'https://www.amazon.ca/dp/0134685997',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'I need a used calculus textbook cheap',
    'link': 'https://www.amazon.ca/dp/1285740629',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'follow the MUN housing page',
    'link': 'https://www.mun.ca/residences/',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'the MUN co-op job board',
    'link': 'https://www.mun.ca/coop/jobs/',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'the Nintendo Switch 2 at EB Games',
    'link': 'https://www.ebgames.ca/Switch/Games/switch-2',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'want the ferry to Bell Island schedule',
    'link': 'https://www.gov.nl.ca/ti/ferryservices/schedules/',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'the Signal Hill tattoo page for new dates',
    'link': 'https://www.signalhilltattoo.org/',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'PAL flights to Halifax for reading week',
    'link': 'https://www.palairlines.ca/flights/yyt-yhz',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'Lululemon jacket my size',
    'link': 'https://shop.lululemon.com/p/jackets/wunder-puff',
    'expect': {'type': 'stock', 'condition_kind': 'backInStock'},
  },
  {
    'request': 'Snow tires for my Corolla before December',
    'link': 'https://www.canadiantire.ca/en/pdp/snow-tires-195-65r15',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'a desk lamp for residence',
    'link': 'https://www.ikea.com/ca/en/p/desk-lamp-123',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'the Stanfield\'s hoodie in medium',
    'link': 'https://www.stanfields.com/products/hoodie-navy',
    'expect': {'type': 'stock', 'condition_kind': 'backInStock'},
  },
  {
    'request': 'Dominion flyer for this week',
    'link': 'https://www.dominion.ca/flyer',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'the MUN bookstore hoodie',
    'link': 'https://www.bookstore.mun.ca/hoodie-red',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'the iPad for taking notes in class',
    'link': 'https://www.apple.com/ca/shop/buy-ipad/ipad-air',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'MacBook Air for next semester',
    'link': 'https://www.apple.com/ca/shop/buy-mac/macbook-air',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'the YMCA swim schedule',
    'link': 'https://www.ymcanl.com/aquatics/schedule',
    'expect': {'type': 'page', 'condition_kind': 'pageChange'},
  },
  {
    'request': 'Nikon camera my friend told me about',
    'link': 'https://www.henrys.com/nikon-z50',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'the Leon\'s mattress for my apartment',
    'link': 'https://www.leons.ca/products/queen-mattress',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'winter coat from Canada Goose outlet',
    'link': 'https://www.canadagoose.com/ca/en/expedition-parka',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
  {
    'request': 'hockey skates for the Feildian Gardens rink',
    'link': 'https://www.sportchek.ca/en/pdp/bauer-skates-senior',
    'expect': {'type': 'price', 'condition_kind': 'goodDeal'},
  },
];

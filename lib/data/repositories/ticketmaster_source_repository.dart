import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';
import '../services/ticketmaster_service.dart';
import 'settings_repository.dart';
import 'source_repository.dart';

/// Reads Ticketmaster event watches from the Discovery API when a key is
/// saved (SPEC 4.2 source order); everything else, and a 404, goes to the
/// [inner] page engine. The API value is used as given: the in-page check
/// applies only to values read from pages.
class TicketmasterSourceRepository implements SourceRepository {
  TicketmasterSourceRepository({
    required this._inner,
    required this._settings,
    required this._service,
  });

  final SourceRepository _inner;
  final SettingsRepository _settings;
  final TicketmasterService _service;

  /// The event id of a ticketmaster.ca/.com `/event/<id>` link, or null.
  static String? eventId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    final ok = [
      'ticketmaster.ca',
      'ticketmaster.com',
    ].any((d) => host == d || host.endsWith('.$d'));
    if (!ok) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final i = segs.indexOf('event');
    if (i < 0 || i + 1 >= segs.length) return null;
    return segs[i + 1];
  }

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      _inner.candidates(url, type);

  @override
  Future<SourceRead> read(Watch watch) async {
    if (watch.type != WatchType.tickets) return _inner.read(watch);
    final id = eventId(watch.sourceUrl);
    if (id == null) return _inner.read(watch);
    final key = await _settings.ticketmasterKey();
    if (key == null) return _inner.read(watch);
    final result = await _service.event(id, key);
    return switch (result) {
      TicketmasterEvent(:final lowestPrice, :final onSale) => ValueRead(
        value: lowestPrice,
        inStock: onSale,
      ),
      TicketmasterNotFound() => _inner.read(watch),
      TicketmasterNoPrice() => const ValueLost(SourceFailure.locatorMissed),
      TicketmasterFailed(:final problem) => ValueLost(
        problem == TicketmasterProblem.network
            ? SourceFailure.network
            : SourceFailure.httpStatus,
      ),
    };
  }
}

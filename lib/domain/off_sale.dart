import 'models/enums.dart';

/// A tickets or stock watch whose latest reading says not on sale / out of
/// stock. Such a watch is never a deal and raises no deal alert, whatever its
/// older value was (B48, B50, D11).
bool isOffSale(WatchType type, bool? latestInStock) =>
    (type == WatchType.tickets || type == WatchType.stock) &&
    latestInStock == false;

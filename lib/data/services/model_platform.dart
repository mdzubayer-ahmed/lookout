import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Where model files live: the app support folder (not backed up, not
/// shared; ADR-0003). [ModelDownloader] adds `models/`.
Future<Directory> modelBaseDirectory() => getApplicationSupportDirectory();

/// Wi-Fi only check (D26): Wi-Fi or Ethernet counts, mobile data does not.
/// Never throws; an unknown state counts as not on Wi-Fi.
Future<bool> isOnUnmeteredNetwork() async {
  try {
    final kinds = await Connectivity().checkConnectivity();
    return kinds.contains(ConnectivityResult.wifi) ||
        kinds.contains(ConnectivityResult.ethernet);
  } on Object {
    return false;
  }
}

/// true while on Wi-Fi or Ethernet, false when the phone leaves them.
Stream<bool> unmeteredNetworkChanges() =>
    Connectivity().onConnectivityChanged.map(
      (kinds) =>
          kinds.contains(ConnectivityResult.wifi) ||
          kinds.contains(ConnectivityResult.ethernet),
    );

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../firebase_options.dart';
import 'app_config.dart';
import 'firestore_wipe.dart';

/// The real project's options on Android and web; null on any other
/// platform. This is the only place the app picks the live project.
FirebaseOptions? liveFirebaseOptions() {
  try {
    return DefaultFirebaseOptions.currentPlatform;
  } on UnsupportedError {
    return null;
  }
}

/// Hard-coded options for the emulator build. The key is a placeholder (it
/// does not look like a Google API key); the emulators accept anything.
const emulatorFirebaseOptions = FirebaseOptions(
  apiKey: 'demo-emulator-key',
  appId: '1:000000000000:android:0000000000000000',
  messagingSenderId: '000000000000',
  projectId: 'demo-lookout',
);

/// Offline cache: persistence on, bounded to 40 MB (watch metadata and
/// numeric checks are small; the default would be 100 MB).
const firestoreSettings = Settings(
  persistenceEnabled: true,
  cacheSizeBytes: 40 * 1024 * 1024,
);

/// Why Firebase could not start. [message] is plain text for the start-up
/// error screen and never carries Firebase internals.
class BootstrapException implements Exception {
  const BootstrapException(this.message);

  final String message;

  @override
  String toString() => 'BootstrapException';
}

/// The Firebase services the repositories use.
class FirebaseHandles {
  const FirebaseHandles({required this.auth, required this.firestore});

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
}

/// Everything [bootstrapFirebase] needs from the platform, so tests can
/// replace it.
class FirebasePlatform {
  const FirebasePlatform();

  bool get isReleaseMode => kReleaseMode;

  Future<FirebaseHandles> start(
    FirebaseOptions options, {
    String? emulatorHost,
  }) async {
    final app = Firebase.apps.isEmpty
        ? await Firebase.initializeApp(options: options)
        : Firebase.app();
    final auth = FirebaseAuth.instanceFor(app: app);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    if (emulatorHost != null) {
      // Must run before the first read or write.
      firestore.useFirestoreEmulator(emulatorHost, 8080);
      await auth.useAuthEmulator(emulatorHost, 9099);
    }
    firestore.settings = firestoreSettings;
    // An owed cache wipe (sign-out whose wipe failed) runs before any read,
    // write or listener. On failure the flag stays for the next start.
    await FirestoreWiper(firestore).retryPending();
    return FirebaseHandles(auth: auth, firestore: firestore);
  }
}

/// Starts Firebase for [config]. Returns null for the fake backend. Throws
/// [BootstrapException] when the backend cannot be used.
Future<FirebaseHandles?> bootstrapFirebase(
  AppConfig config, {
  FirebasePlatform platform = const FirebasePlatform(),
  FirebaseOptions? Function() liveOptions = liveFirebaseOptions,
}) async {
  switch (config.backend) {
    case Backend.fake:
      return null;
    case Backend.emulator:
      if (platform.isReleaseMode) {
        throw const BootstrapException(
          'This build is set to use the test servers, which release builds '
          'never do. Install a normal build of Lookout.',
        );
      }
      return _start(
        platform,
        emulatorFirebaseOptions,
        emulatorHost: config.emulatorHost,
      );
    case Backend.firebase:
      final options = liveOptions();
      if (options == null) {
        throw const BootstrapException(
          'Lookout is not set up for online sync on this device yet.',
        );
      }
      return _start(platform, options);
  }
}

Future<FirebaseHandles> _start(
  FirebasePlatform platform,
  FirebaseOptions options, {
  String? emulatorHost,
}) async {
  try {
    return await platform.start(options, emulatorHost: emulatorHost);
  } on Object {
    throw const BootstrapException(
      'Lookout could not start online sync. Check your connection and open '
      'the app again.',
    );
  }
}

/// The started Firebase services. `main` overrides it after
/// [bootstrapFirebase]; reading it with the fake backend is a bug.
final firebaseHandlesProvider = Provider<FirebaseHandles>(
  (ref) => throw StateError('Firebase was not started'),
);

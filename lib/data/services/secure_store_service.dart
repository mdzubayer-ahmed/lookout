import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted key-value storage for secrets (the Ticketmaster key).
abstract class SecureStoreService {
  Future<String?> read(String name);

  Future<void> write(String name, String value);

  Future<void> delete(String name);
}

/// flutter_secure_storage (Android Keystore).
class FlutterSecureStoreService implements SecureStoreService {
  FlutterSecureStoreService([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String name) => _storage.read(key: name);

  @override
  Future<void> write(String name, String value) =>
      _storage.write(key: name, value: value);

  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}

/// In-memory store for tests and the fake-data build.
class FakeSecureStoreService implements SecureStoreService {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String name) async => _values[name];

  @override
  Future<void> write(String name, String value) async => _values[name] = value;

  @override
  Future<void> delete(String name) async => _values.remove(name);

  @override
  String toString() => 'FakeSecureStoreService(${_values.length} entries)';
}

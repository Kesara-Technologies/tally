import 'storage_native.dart'
    if (dart.library.js_interop) 'storage_web.dart'
    as platform;

abstract interface class LedgerStorage {
  Future<String?> read();
  Future<void> write(String data);
}

class LedgerStorageException implements Exception {
  const LedgerStorageException(this.message);
  final String message;
}

class LocalLedgerStorage implements LedgerStorage {
  String? _lastRead;

  @override
  Future<String?> read() async => _lastRead = await platform.readLedger();

  @override
  Future<void> write(String data) async {
    await platform.writeLedger(data, expected: _lastRead);
    _lastRead = data;
  }
}

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'storage.dart' show LedgerStorageException;

const _storageKey = 'tally.ledger.v1';

Future<String?> readLedger() async =>
    web.window.localStorage.getItem(_storageKey);

Future<void> writeLedger(String data, {required String? expected}) async {
  final navigator = web.window.navigator;
  if (!navigator.hasProperty('locks'.toJS).toDart) {
    throw const LedgerStorageException(
      'Saving requires HTTPS or localhost and a browser that supports Web Locks.',
    );
  }
  final saved = await navigator.locks
      .request(
        _storageKey,
        (() {
          final storage = web.window.localStorage;
          if (storage.getItem(_storageKey) != expected) return false.toJS;
          storage.setItem(_storageKey, data);
          return true.toJS;
        }).toJS,
      )
      .toDart;
  if (!(saved as JSBoolean).toDart) {
    throw const LedgerStorageException(
      'The ledger changed in another tab. Reload this page before saving again.',
    );
  }
}

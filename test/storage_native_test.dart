import 'dart:io';

import 'package:budget_app/data/storage_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _TempPaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _TempPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tally-storage');
    PathProviderPlatform.instance = _TempPaths('${directory.path}/support');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  test('reads nothing before the first save', () async {
    expect(await readLedger(), isNull);
  });

  test('keeps the latest save and leaves no pending file behind', () async {
    await writeLedger('first', expected: null);
    await writeLedger('second', expected: 'first');

    expect(await readLedger(), 'second');
    final files = Directory('${directory.path}/support')
        .listSync()
        .map((file) => file.uri.pathSegments.last);
    expect(files, ['tally-ledger.json']);
  });

  test('ignores a pending file left by an interrupted save', () async {
    await writeLedger('saved', expected: null);
    File('${directory.path}/support/tally-ledger.json.pending')
        .writeAsStringSync('half-written');

    expect(await readLedger(), 'saved');
    await writeLedger('next', expected: 'saved');
    expect(await readLedger(), 'next');
  });
}

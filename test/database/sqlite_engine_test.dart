import 'package:bfclash/database/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Drift uses the bundled SQLite release', () async {
    final database = Database(NativeDatabase.memory());
    addTearDown(database.close);

    final result = await database
        .customSelect('SELECT sqlite_version() AS version')
        .getSingle();

    expect(result.read<String>('version'), '3.55.0');
  });
}

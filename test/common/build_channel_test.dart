import 'package:flutter_test/flutter_test.dart';

import '../../setup.dart' as setup;

void main() {
  test('stable and pre packages require matching version and environment', () {
    setup.checkPackageChannel('1.0.27+4310', 'stable');
    setup.checkPackageChannel('1.0.27-beta.1+4310', 'pre');
    setup.checkPackageChannel('1.0.27-rc.1+4310', 'pre');
    for (final version in ['1.0.27-beta.1+4310', '1.0.27-rc.1+4310', '']) {
      expect(
        () => setup.checkPackageChannel(version, 'stable'),
        throwsStateError,
      );
    }
    expect(
      () => setup.checkPackageChannel('1.0.27+4310', 'pre'),
      throwsStateError,
    );
    expect(
      setup.createBuildEnvironment('stable'),
      containsPair('APP_ENV', 'stable'),
    );
    expect(
      setup.createBuildEnvironment('stable'),
      containsPair('APP_BETA', 'false'),
    );
  });
}

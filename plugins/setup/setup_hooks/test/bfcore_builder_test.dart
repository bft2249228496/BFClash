import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/bfcore_builder.dart';
import 'package:setup_hooks/src/build.dart';
import 'package:setup_hooks/src/error.dart';
import 'package:setup_hooks/src/target.dart';
import 'package:test/test.dart';

void main() {
  late Directory repository;
  late Directory artifacts;

  setUp(() {
    repository = Directory.systemTemp.createTempSync('setup_bfcore_builder_');
    repository = Directory(repository.resolveSymbolicLinksSync());
    Directory(p.join(repository.path, 'core')).createSync();
    artifacts = Directory.systemTemp.createTempSync('setup_bfcore_artifacts_');
    artifacts = Directory(artifacts.resolveSymbolicLinksSync());
  });

  tearDown(() {
    repository.deleteSync(recursive: true);
    artifacts.deleteSync(recursive: true);
  });

  test('defaults to go engine and rejects unknown engine values', () {
    expect(BfCoreSelection.fromEnvironment(const {}).engine, CoreEngine.go);
    expect(
      BfCoreSelection.fromEnvironment(const {
        'BFCLASH_CORE_ENGINE': 'go',
      }).engine,
      CoreEngine.go,
    );
    expect(
      () => BfCoreSelection.fromEnvironment(const {
        'BFCLASH_CORE_ENGINE': 'unknown',
      }),
      throwsA(isA<BuildException>()),
    );
  });

  test(
    'stages macOS BFCore binary, caches hits, and rebuilds on binary change',
    () async {
      final sourceBin = File(p.join(artifacts.path, 'bfcore'))
        ..writeAsBytesSync([0x7f, 0x45, 0x4c, 0x46, 1, 2, 3]);
      final target = Target.resolve(platform: 'macos', goarch: 'arm64');
      final env = {
        'BFCLASH_CORE_ENGINE': 'bfcore',
        'BFCLASH_BFCORE_BIN': sourceBin.path,
      };

      final first = await buildPlatform(
        BuildRequest(
          rootDir: repository.path,
          target: target,
          environment: env,
        ),
      );
      expect(first.rebuilt, isTrue);
      final outputFile = File(
        p.join(repository.path, 'libclash', 'macos', 'BfClashCore'),
      );
      expect(outputFile.existsSync(), isTrue);
      expect(outputFile.readAsBytesSync(), [0x7f, 0x45, 0x4c, 0x46, 1, 2, 3]);

      final second = await buildPlatform(
        BuildRequest(
          rootDir: repository.path,
          target: target,
          environment: env,
        ),
      );
      expect(second.rebuilt, isFalse);

      sourceBin.writeAsBytesSync([0x7f, 0x45, 0x4c, 0x46, 9, 8, 7, 6]);
      final third = await buildPlatform(
        BuildRequest(
          rootDir: repository.path,
          target: target,
          environment: env,
        ),
      );
      expect(third.rebuilt, isTrue);
      expect(outputFile.readAsBytesSync(), [
        0x7f,
        0x45,
        0x4c,
        0x46,
        9,
        8,
        7,
        6,
      ]);
    },
  );

  test(
    'stages Android arm64 BFCore shared library, headers, and libc++_shared',
    () async {
      final soFile = File(p.join(artifacts.path, 'libbfmobile.so'))
        ..writeAsBytesSync([1, 2, 3, 4]);
      final libcxxFile = File(p.join(artifacts.path, 'libc++_shared.so'))
        ..writeAsBytesSync([5, 6, 7, 8]);
      final headersDir = Directory(p.join(artifacts.path, 'headers'))
        ..createSync();
      File(
        p.join(headersDir.path, 'libclash.h'),
      ).writeAsStringSync('// libclash\n');
      File(
        p.join(repository.path, 'core', 'bride.h'),
      ).writeAsStringSync('// bride\n');

      final target = Target.resolve(platform: 'android', goarch: 'arm64');
      final report = await buildPlatform(
        BuildRequest(
          rootDir: repository.path,
          target: target,
          environment: {
            'BFCLASH_CORE_ENGINE': 'bfcore',
            'BFCLASH_BFCORE_ANDROID_SO': soFile.path,
            'BFCLASH_BFCORE_ANDROID_HEADERS_DIR': headersDir.path,
            'BFCLASH_BFCORE_ANDROID_LIBCXX': libcxxFile.path,
          },
        ),
      );

      expect(report.rebuilt, isTrue);
      expect(
        File(
          p.join(
            repository.path,
            'android',
            'core',
            'src',
            'main',
            'jniLibs',
            'arm64-v8a',
            'libclash.so',
          ),
        ).readAsBytesSync(),
        [1, 2, 3, 4],
      );
      expect(
        File(
          p.join(
            repository.path,
            'android',
            'core',
            'src',
            'main',
            'jniLibs',
            'arm64-v8a',
            'libc++_shared.so',
          ),
        ).readAsBytesSync(),
        [5, 6, 7, 8],
      );
      expect(
        File(
          p.join(
            repository.path,
            'android',
            'core',
            'src',
            'main',
            'cpp',
            'includes',
            'arm64-v8a',
            'libclash.h',
          ),
        ).existsSync(),
        isTrue,
      );
      expect(
        File(
          p.join(
            repository.path,
            'android',
            'core',
            'src',
            'main',
            'cpp',
            'includes',
            'arm64-v8a',
            'bride.h',
          ),
        ).existsSync(),
        isTrue,
      );
    },
  );
}

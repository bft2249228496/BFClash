import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build.dart';
import 'build_cache.dart';
import 'error.dart';
import 'fingerprint.dart';
import 'options.dart';
import 'target.dart';
import 'util.dart';
import 'windows_signing.dart';

final _log = Logger('bfcore_builder');

enum CoreEngine { go, bfcore }

class BfCoreSelection {
  const BfCoreSelection({
    required this.engine,
    this.binaryPath,
    this.androidSoPath,
    this.androidHeadersDir,
    this.androidLibcxxPath,
  });

  final CoreEngine engine;
  final String? binaryPath;
  final String? androidSoPath;
  final String? androidHeadersDir;
  final String? androidLibcxxPath;

  static const overrideRelativePath = '.dart_tool/bfcore_override.json';

  static BfCoreSelection fromEnvironment([
    Map<String, String>? environment,
    String? rootDir,
  ]) {
    final env = <String, String>{...(environment ?? Platform.environment)};
    if (environment == null && rootDir != null) {
      final overrideFile = File(p.join(rootDir, overrideRelativePath));
      if (overrideFile.existsSync()) {
        final decoded = jsonDecode(overrideFile.readAsStringSync());
        if (decoded is! Map) {
          throw BuildException(
            'Invalid $overrideRelativePath: expected a JSON object',
          );
        }
        for (final entry in decoded.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is String) {
            env.putIfAbsent(key, () => value);
          }
        }
      }
    }
    final raw = (env['BFCLASH_CORE_ENGINE'] ?? '').trim().toLowerCase();
    final engine = switch (raw) {
      '' || 'go' => CoreEngine.go,
      'bfcore' => CoreEngine.bfcore,
      final other => throw BuildException(
        'Unsupported BFCLASH_CORE_ENGINE="$other" (expected "go" or "bfcore")',
      ),
    };
    return BfCoreSelection(
      engine: engine,
      binaryPath: _nonEmpty(env['BFCLASH_BFCORE_BIN']),
      androidSoPath: _nonEmpty(env['BFCLASH_BFCORE_ANDROID_SO']),
      androidHeadersDir: _nonEmpty(env['BFCLASH_BFCORE_ANDROID_HEADERS_DIR']),
      androidLibcxxPath: _nonEmpty(env['BFCLASH_BFCORE_ANDROID_LIBCXX']),
    );
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

class BfCoreBuilder {
  BfCoreBuilder({
    required this.rootDir,
    required this.config,
    required this.cache,
    required this.notice,
    required this.selection,
    this.harnessInputs = const [],
    this.androidToolchain,
    this.signer,
  });

  final String rootDir;
  final BuildConfig config;
  final BuildCache cache;
  final BuildNotice notice;
  final BfCoreSelection selection;
  final List<String> harnessInputs;
  final AndroidToolchain? androidToolchain;
  final WindowsSigningBackend? signer;

  String get _outputPath => p.join(rootDir, config.outputDir);
  String get _goCorePath => p.join(rootDir, config.coreDir);

  Future<BuildExecution> build(Target target) async {
    final outDir = target.isLib
        ? p.join(_outputPath, target.platformDir, target.abi!)
        : p.join(_outputPath, target.platformDir);
    ensureDir(outDir);

    final fileName = target.isLib
        ? '${config.libName}.so'
        : '${config.coreName}${target.executableExtension}';
    final outFile = p.join(outDir, fileName);

    final sourceFile = _resolveSourceFile(target);
    final androidHeaders = target.isLib ? _resolveAndroidHeaders() : const <String>[];
    final androidLibcxx = target.isLib ? _resolveAndroidLibcxx(target) : null;

    return cache.run(
      key: '${target.platformDir}-${target.goarch}-core',
      fingerprint: () => _calculateFingerprint(
        target: target,
        sourceFile: sourceFile,
        androidHeaders: androidHeaders,
        androidLibcxx: androidLibcxx,
      ),
      primaryOutput: outFile,
      notice: notice,
      build: () async {
        _log.info('Staging BFCore artifact for $target from $sourceFile');
        final stagingDir = Directory(
          p.join(outDir, '.staging-bfcore-${target.goarch}-$pid'),
        );
        final staged = p.join(stagingDir.path, fileName);
        try {
          ensureDir(stagingDir.path);
          copyFile(sourceFile, staged);

          final outputs = <String>[outFile];
          if (target.isLib) {
            outputs.addAll(
              _installAndroidOutput(
                abi: target.abi!,
                platformDir: p.join(_outputPath, target.platformDir),
                stagedSo: staged,
                libName: fileName,
                outFile: outFile,
                headers: androidHeaders,
                libcxxPath: androidLibcxx,
              ),
            );
          } else {
            if (!Platform.isWindows) {
              runCommand('chmod', ['0755', staged]);
            }
            if (signer != null) await signer!.sign(staged);
            replaceFile(staged, outFile);
          }

          _log.info('Staged BFCore: $outFile');
          return outputs;
        } finally {
          if (stagingDir.existsSync()) {
            stagingDir.deleteSync(recursive: true);
          }
        }
      },
    );
  }

  String _resolveSourceFile(Target target) {
    final envName = target.isLib
        ? 'BFCLASH_BFCORE_ANDROID_SO'
        : 'BFCLASH_BFCORE_BIN';
    final path = target.isLib ? selection.androidSoPath : selection.binaryPath;
    if (path == null) {
      throw BuildException(
        'BFCLASH_CORE_ENGINE=bfcore requires $envName for $target',
      );
    }
    final normalized = p.normalize(p.absolute(path));
    final file = File(normalized);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      throw BuildException('BFCore artifact not found or empty: $normalized');
    }
    return normalized;
  }

  List<String> _resolveAndroidHeaders() {
    final dirPath = selection.androidHeadersDir;
    final headers = <String, String>{};
    if (dirPath != null) {
      final dir = Directory(p.normalize(p.absolute(dirPath)));
      if (!dir.existsSync()) {
        throw BuildException(
          'BFCLASH_BFCORE_ANDROID_HEADERS_DIR does not exist: ${dir.path}',
        );
      }
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.endsWith('.h')) {
          headers[p.basename(entity.path)] = p.normalize(
            p.absolute(entity.path),
          );
        }
      }
    }
    final goCoreDir = Directory(_goCorePath);
    if (goCoreDir.existsSync()) {
      for (final entity in goCoreDir.listSync()) {
        if (entity is File && entity.path.endsWith('.h')) {
          headers.putIfAbsent(
            p.basename(entity.path),
            () => p.normalize(p.absolute(entity.path)),
          );
        }
      }
    }
    if (!headers.containsKey('libclash.h') || !headers.containsKey('bride.h')) {
      throw BuildException(
        'BFCore Android build requires both libclash.h and bride.h; '
        'set BFCLASH_BFCORE_ANDROID_HEADERS_DIR',
      );
    }
    final resolved = headers.values.toList()..sort();
    return resolved;
  }

  String? _resolveAndroidLibcxx(Target target) {
    final explicit = selection.androidLibcxxPath;
    if (explicit != null) {
      final normalized = p.normalize(p.absolute(explicit));
      if (!File(normalized).existsSync()) {
        throw BuildException(
          'BFCLASH_BFCORE_ANDROID_LIBCXX does not exist: $normalized',
        );
      }
      return normalized;
    }
    final toolchain = androidToolchain;
    if (toolchain == null) return null;
    final sysrootLib = p.normalize(
      p.join(
        toolchain.clangDirectory,
        '..',
        'sysroot',
        'usr',
        'lib',
        target.ndkTriple,
        'libc++_shared.so',
      ),
    );
    return File(sysrootLib).existsSync() ? sysrootLib : null;
  }

  Future<Fingerprint> _calculateFingerprint({
    required Target target,
    required String sourceFile,
    required List<String> androidHeaders,
    required String? androidLibcxx,
  }) async {
    final builder = FingerprintBuilder(rootDir: rootDir)
      ..addValue('cache_schema', BuildCache.schemaVersion)
      ..addValue('kind', 'bfcore')
      ..addValue('trusted_signing', signer?.identity)
      ..addValue('target', {
        'goos': target.goos,
        'goarch': target.goarch,
        'abi': target.abi,
      })
      ..addValue('config', config.toFingerprintMap())
      ..addFile(sourceFile);

    if (signer != null) builder.addFiles(signer!.inputs);
    if (androidHeaders.isNotEmpty) builder.addFiles(androidHeaders);
    if (androidLibcxx != null) builder.addFile(androidLibcxx);
    if (harnessInputs.isNotEmpty) builder.addFiles(harnessInputs);

    return builder.finishWithInputs();
  }

  List<String> _installAndroidOutput({
    required String abi,
    required String platformDir,
    required String stagedSo,
    required String libName,
    required String outFile,
    required List<String> headers,
    required String? libcxxPath,
  }) {
    final includesPath = p.join(platformDir, 'includes', abi);
    final androidCoreMainPath = p.join(
      rootDir,
      'android',
      'core',
      'src',
      'main',
    );
    final jniLibsPath = p.join(androidCoreMainPath, 'jniLibs', abi);
    final cppIncludesPath = p.join(androidCoreMainPath, 'cpp', 'includes', abi);
    final outputs = <String>[];

    ensureDir(includesPath);
    _clearDirectory(includesPath);
    ensureDir(cppIncludesPath);
    _clearDirectory(cppIncludesPath);

    replaceFile(stagedSo, outFile);
    final jniSoPath = p.join(jniLibsPath, libName);
    copyFile(outFile, jniSoPath);
    outputs.add(jniSoPath);

    if (libcxxPath != null) {
      final jniLibcxxPath = p.join(jniLibsPath, 'libc++_shared.so');
      copyFile(libcxxPath, jniLibcxxPath);
      outputs.add(jniLibcxxPath);
    }

    for (final headerPath in headers) {
      final headerName = p.basename(headerPath);
      final includePath = p.join(includesPath, headerName);
      final cppIncludePath = p.join(cppIncludesPath, headerName);
      copyFile(headerPath, includePath);
      copyFile(headerPath, cppIncludePath);
      outputs
        ..add(includePath)
        ..add(cppIncludePath);
    }
    return outputs;
  }

  void _clearDirectory(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync()) {
      if (entity is File || entity is Link) {
        entity.deleteSync();
      } else if (entity is Directory) {
        entity.deleteSync(recursive: true);
      }
    }
  }
}

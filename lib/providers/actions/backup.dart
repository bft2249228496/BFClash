part of '../action.dart';

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  Future<bool> consumeBackup(Future<bool> Function(String path) send) async {
    final path = await backup();
    if (path.isEmpty) {
      return false;
    }
    try {
      return await send(path);
    } finally {
      await File(path).safeDelete();
    }
  }

  @visibleForTesting
  Future<String> backup() async {
    final res = await Future.wait([
      database.profilesDao.fileNames().get(),
      database.scriptsDao.fileNames().get(),
    ]);
    final profileFileNames = res[0];
    final scriptFileNames = res[1];
    final configMap = ref.read(configProvider).toJson();
    configMap[MonitorSettings.backupKey] = await MonitorSettings().export();
    configMap[AirportMeter.backupKey] = await AirportMeter.shared.export();
    configMap['version'] = await preferences.getVersion();
    return backupTask(configMap, [...profileFileNames, ...scriptFileNames]);
  }

  @visibleForTesting
  Future<MigrationData> loadRestoreData(RestoreOption option) async =>
      restoreTask(
        onlyProfiles: option == RestoreOption.onlyProfiles,
        localProfiles: await database.profilesDao.query().get(),
      );

  Future<void> restore(RestoreOption option) async {
    final restoreDirPath = await appPath.restoreDirPath;
    final restoreDir = Directory(restoreDirPath);
    try {
      final migrationData = await loadRestoreData(option);
      if (!await restoreDir.exists()) {
        throw MessageException(currentAppLocalizations.restoreException);
      }
      await applyRestore(migrationData, option);
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
    } finally {
      await restoreDir.safeDelete(recursive: true);
    }
  }

  @visibleForTesting
  Future<void> applyRestore(MigrationData data, RestoreOption option) async {
    final restoreStrategy = ref.read(
      appSettingProvider.select((state) => state.restoreStrategy),
    );
    final isOverride = restoreStrategy == RestoreStrategy.override;
    final configMap = data.configMap;
    if (configMap?['gateProfilesOnly'] == true) {
      if (isOverride) {
        await database.profilesDao.setAll(data.profiles);
      } else {
        await database.restore(data.profiles, [], [], [], []);
      }
      ref.read(currentProfileIdProvider.notifier).value =
          configMap!['currentProfileId'] as int;
      return;
    }
    final config = option == RestoreOption.onlyProfiles || configMap == null
        ? null
        : Config.fromJson(configMap);
    await database.restore(
      data.profiles,
      data.scripts,
      data.rules,
      data.links,
      data.proxyGroups,
      isOverride: isOverride,
    );
    if (config == null) {
      return;
    }
    if (configMap?[AirportMeter.backupKey] != null) {
      await AirportMeter.shared.restore(configMap![AirportMeter.backupKey]);
    }
    if (configMap?[MonitorSettings.backupKey] != null) {
      await MonitorSettings().restore(
        configMap![MonitorSettings.backupKey],
        replace: isOverride,
      );
    }
    ref
        .read(davSettingProvider.notifier)
        .update((current) => current ?? config.davProps);
    ref.read(patchClashConfigProvider.notifier).value = config.patchClashConfig;
    ref.read(appSettingProvider.notifier).value = config.appSettingProps
        .copyWith(restoreStrategy: restoreStrategy);
    ref.read(currentProfileIdProvider.notifier).value = config.currentProfileId;
    ref.read(themeSettingProvider.notifier).value = config.themeProps;
    ref.read(windowSettingProvider.notifier).value = config.windowProps;
    ref.read(vpnSettingProvider.notifier).value = config.vpnProps;
    ref.read(proxiesStyleSettingProvider.notifier).value =
        config.proxiesStyleProps;
    ref.read(overrideDnsProvider.notifier).value = config.overrideDns;
    ref.read(networkSettingProvider.notifier).value = config.networkProps;
    ref.read(hotKeyActionsProvider.notifier).value = config.hotKeyActions;
  }
}

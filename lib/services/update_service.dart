import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

import '../domain/clock.dart';
import 'app_package_info.dart';
import 'platform_runtime_native.dart'
    if (dart.library.js_interop) 'platform_runtime_web.dart';

class AvailableUpdate {
  const AvailableUpdate({
    required this.version,
    required this.build,
    required this.url,
    this.sha256,
  });

  final String version;
  final int build;
  final Uri url;
  final String? sha256;
}

class UpdateService {
  UpdateService({http.Client? client, Uri? manifest})
    : _client = client ?? http.Client(),
      _manifest = manifest ?? manifestUriFor(distributionChannel);

  static Uri manifestUriFor(String channel) => Uri.parse(
    channel == 'dev'
        ? 'https://github.com/gpmerola/deterministic-todo-releases/'
              'releases/download/todo-test-latest/manifest.json'
        : 'https://github.com/gpmerola/deterministic-todo-releases/'
              'releases/latest/download/manifest.json',
  );

  final http.Client _client;
  final Uri _manifest;

  static const distributionChannel = String.fromEnvironment(
    'DISTRIBUTION_CHANNEL',
    defaultValue: 'direct',
  );

  static Uri cacheBustedManifest(Uri manifest, DateTime now) =>
      manifest.replace(
        queryParameters: {
          ...manifest.queryParameters,
          'check': '${now.toUtc().millisecondsSinceEpoch}',
        },
      );

  Future<AvailableUpdate?> check() async {
    final response = await _client
        .get(
          cacheBustedManifest(_manifest, AppClock.now()),
          headers: const {'Cache-Control': 'no-cache'},
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Update manifest unavailable');
    }
    final root = jsonDecode(response.body);
    if (root is! Map<String, Object?> || root['schema_version'] != 1) {
      throw const FormatException('Invalid update manifest');
    }
    final remoteVersion = root['version'];
    final remoteBuild = root['build'];
    final platforms = root['platforms'];
    if (remoteVersion is! String ||
        remoteBuild is! int ||
        platforms is! Map<String, Object?>) {
      throw const FormatException('Invalid update manifest');
    }
    String? platformKey;
    if (isAndroidPlatform) {
      final abi = await OtaUpdate().getAbi();
      platformKey = platformKeyFor(
        distributionChannel: distributionChannel,
        abi: abi,
        available: platforms.keys,
      );
    }
    if (platformKey == null) {
      throw const FormatException('No compatible update platform');
    }
    final platform = platforms[platformKey];
    if (platform is! Map<String, Object?> || platform['url'] is! String) {
      throw const FormatException('Invalid update manifest');
    }
    final current = await appPackageInfo();
    if (!isNewerRelease(
      candidateVersion: remoteVersion,
      candidateBuild: remoteBuild,
      installedVersion: current.version,
      installedBuild: int.tryParse(current.buildNumber) ?? 0,
      distributionChannel: distributionChannel,
    )) {
      return null;
    }
    return AvailableUpdate(
      version: remoteVersion,
      build: remoteBuild,
      url: Uri.parse(platform['url']! as String),
      sha256: platform['sha256'] as String?,
    );
  }

  /// Web: the deployment served by this origin, from `release-info.json`.
  /// A missing build identity must not be reported as up to date.
  Future<AvailableUpdate?> checkWebRelease(Uri releaseInfo) async {
    final response = await _client
        .get(
          cacheBustedManifest(releaseInfo, AppClock.now()),
          headers: const {'Cache-Control': 'no-cache'},
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Update manifest unavailable');
    }
    final current = await appPackageInfo();
    final root = jsonDecode(response.body);
    if (root is! Map<String, Object?> ||
        root['schema_version'] != 1 ||
        root['version'] is! String ||
        root['build'] is! int ||
        int.tryParse(current.buildNumber) == null) {
      throw const FormatException('Invalid web release identity');
    }
    return newerWebRelease(
      root,
      installedVersion: current.version,
      installedBuild: int.tryParse(current.buildNumber),
      url: releaseInfo,
    );
  }

  static AvailableUpdate? newerWebRelease(
    Object? root, {
    required String installedVersion,
    required int? installedBuild,
    required Uri url,
  }) {
    if (installedBuild == null ||
        root is! Map<String, Object?> ||
        root['schema_version'] != 1) {
      return null;
    }
    final version = root['version'], build = root['build'];
    if (version is! String || build is! int) return null;
    if (!isNewerRelease(
      candidateVersion: version,
      candidateBuild: build,
      installedVersion: installedVersion,
      installedBuild: installedBuild,
      distributionChannel: 'direct',
    )) {
      return null;
    }
    return AvailableUpdate(version: version, build: build, url: url);
  }

  static bool isNewerVersion(String candidate, String installed) =>
      _compareVersions(candidate, installed) > 0;

  static bool isNewerRelease({
    required String candidateVersion,
    required int candidateBuild,
    required String installedVersion,
    required int installedBuild,
    required String distributionChannel,
  }) {
    final versionDifference = _compareVersions(
      candidateVersion,
      installedVersion,
    );
    if (versionDifference != 0) return versionDifference > 0;
    final logicalInstalledBuild =
        distributionChannel == 'dev' && installedBuild >= 2000
        ? installedBuild - 2000
        : installedBuild;
    return candidateBuild > logicalInstalledBuild;
  }

  static Future<bool> stillApplies(AvailableUpdate update) async {
    final installed = await appPackageInfo();
    return isNewerRelease(
      candidateVersion: update.version,
      candidateBuild: update.build,
      installedVersion: installed.version,
      installedBuild: int.tryParse(installed.buildNumber) ?? 0,
      distributionChannel: distributionChannel,
    );
  }

  static String? platformKeyFor({
    required String distributionChannel,
    required String? abi,
    required Iterable<String> available,
  }) {
    final keys = available.toSet();
    final prefix = distributionChannel == 'dev' ? 'android-dev' : 'android';
    final abiKey = abi == null ? null : '$prefix-$abi';
    if (abiKey != null && keys.contains(abiKey)) return abiKey;
    return keys.contains(prefix) ? prefix : null;
  }

  static int _compareVersions(String left, String right) {
    final a = _versionParts(left);
    final b = _versionParts(right);
    for (var index = 0; index < 3; index++) {
      final difference =
          (index < a.length ? a[index] : 0) - (index < b.length ? b[index] : 0);
      if (difference != 0) return difference;
    }
    return 0;
  }

  static List<int> _versionParts(String value) {
    final stableCore = value.split(RegExp(r'[-+]')).first;
    return stableCore
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
  }
}

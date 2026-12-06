import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pub_semver/pub_semver.dart';

import '../../features/core/core_bridge.dart';
import 'update_channel.dart';

enum UpdateTarget {
  windowsX64('desktop-windows-x64.msi'),
  windowsArm64('desktop-windows-arm64.msi'),
  androidArm64('mobile-android-arm64.apk'),
  androidTvArm64('tv-android-arm64.apk');

  const UpdateTarget(this.assetSuffix);

  final String assetSuffix;

  static UpdateTarget? get current => switch (Abi.current()) {
    Abi.windowsX64 => windowsX64,
    Abi.windowsArm64 => windowsArm64,
    Abi.androidArm64 => androidArm64,
    _ => null,
  };
}

class AppUpdate {
  const AppUpdate({required this.version, required this.notes, this.package});

  final Version version;
  final String notes;
  final AppUpdatePackage? package;
}

class AppUpdatePackage {
  const AppUpdatePackage({
    required this.fileName,
    required this.downloadUrl,
    required this.checksumUrl,
    required this.size,
  });

  final String fileName;
  final Uri downloadUrl;
  final Uri checksumUrl;
  final int size;
}

class UpdateCancelled implements Exception {}

/// Owns release requests and at most one cancellable installer download.
class AppUpdateService {
  AppUpdateService({
    http.Client Function()? createClient,
    Future<Directory> Function()? downloadDirectory,
    this.coreBridge,
    this.updateTarget,
  }) : _createClient = createClient ?? http.Client.new,
       _downloadDirectory = downloadDirectory ?? getTemporaryDirectory;

  final http.Client Function() _createClient;
  final Future<Directory> Function() _downloadDirectory;
  final MashinCoreBridgeApi? coreBridge;
  final UpdateTarget? updateTarget;
  http.Client? _downloadClient;
  bool _isCancelled = false;

  // App-wide update channel configuration.
  Future<UpdateChannel> getUpdateChannel() async =>
      _activeCoreBridge.getUpdateChannel(
        defaultChannel: UpdateChannel.fromVersion(await getInstalledVersion()),
      );

  Future<void> saveUpdateChannel(UpdateChannel channel) =>
      _activeCoreBridge.saveUpdateChannel(channel);

  // Release discovery and version selection.
  Future<AppUpdate?> checkForUpdate() async {
    final target = updateTarget ?? UpdateTarget.current;
    final currentVersion = await getInstalledVersion();
    return findUpdate(
      currentVersion: currentVersion,
      target: target,
      channel: await _activeCoreBridge.getUpdateChannel(
        defaultChannel: UpdateChannel.fromVersion(currentVersion),
      ),
    );
  }

  Future<Version> getInstalledVersion() async {
    String version;
    if (Platform.isWindows) {
      final metadata = File.fromUri(
        File(
          Platform.resolvedExecutable,
        ).parent.uri.resolve('data/release.json'),
      );
      if (await metadata.exists()) {
        final data =
            jsonDecode(await metadata.readAsString()) as Map<String, dynamic>;
        version = data['version'] as String;
      } else {
        version = (await PackageInfo.fromPlatform()).version;
      }
    } else {
      version = (await PackageInfo.fromPlatform()).version;
    }
    return Version.parse(version);
  }

  Future<AppUpdate?> findUpdate({
    required Version currentVersion,
    required UpdateTarget? target,
    required UpdateChannel channel,
  }) async {
    final client = _createClient();
    try {
      AppUpdate? newest;
      for (var page = 1; page <= 10; page++) {
        final response = await client
            .get(
              Uri.https('api.github.com', '/repos/joie96/mashin/releases', {
                'per_page': '100',
                'page': '$page',
              }),
              headers: {
                'Accept': 'application/vnd.github+json',
                'X-GitHub-Api-Version': '2022-11-28',
              },
            )
            .timeout(const Duration(seconds: 15));
        _requireSuccess(response.statusCode);
        final releases = jsonDecode(response.body) as List<dynamic>;
        for (final value in releases) {
          try {
            final release = value as Map<String, dynamic>;
            if (release['draft'] == true) continue;
            final tag = release['tag_name'] as String;
            final version = Version.parse(
              tag.startsWith('v') ? tag.substring(1) : tag,
            );
            if (_compareVersions(version, currentVersion) <= 0 ||
                !channel.allows(
                  version,
                  isPrerelease: release['prerelease'] == true,
                ) ||
                (newest != null &&
                    _compareVersions(version, newest.version) <= 0)) {
              continue;
            }
            newest = AppUpdate(
              version: version,
              notes: switch (release['body']) {
                String notes => notes,
                _ => '',
              },
              package: target == null
                  ? null
                  : _findInstallablePackage(
                      release['assets'],
                      tag: tag,
                      fileName: 'Mashin-$version-${target.assetSuffix}',
                    ),
            );
          } on FormatException {
            continue;
          } on TypeError {
            continue;
          }
        }
        if (releases.length < 100) break;
      }
      return newest;
    } finally {
      client.close();
    }
  }

  // Installer download and integrity verification.
  Future<File> download(
    AppUpdate update, {
    required void Function(double progress) onProgress,
  }) async {
    final package = update.package;
    if (package == null) {
      throw StateError('Für dieses Release ist kein Update-Paket verfügbar.');
    }
    if (_downloadClient != null) {
      throw StateError('Ein Update-Download ist bereits aktiv.');
    }
    final client = _createClient();
    _downloadClient = client;
    _isCancelled = false;
    Directory? staging;
    try {
      final cache = await _downloadDirectory();
      final updates = await Directory(
        '${cache.path}/mashin-updates',
      ).create(recursive: true);
      staging = await updates.createTemp('installer-');
      final checksum = await client
          .get(package.checksumUrl)
          .timeout(const Duration(seconds: 20));
      _requireSuccess(checksum.statusCode);
      final checksumMatch = RegExp(
        r'^([a-fA-F0-9]{64})\s+\*?([^\r\n]+)\s*$',
      ).firstMatch(checksum.body.trim());
      if (checksumMatch == null || checksumMatch[2] != package.fileName) {
        throw const FormatException('Ungültige SHA-256-Prüfsumme.');
      }
      final response = await client
          .send(http.Request('GET', package.downloadUrl))
          .timeout(const Duration(seconds: 30));
      _requireSuccess(response.statusCode);
      final partial = File('${staging.path}/${package.fileName}.part');
      final sink = partial.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          if (_isCancelled) throw UpdateCancelled();
          received += chunk.length;
          if (received > package.size) {
            throw const FormatException('Ungültige Downloadgröße.');
          }
          sink.add(chunk);
          onProgress(received / package.size);
        }
      } finally {
        await sink.close();
      }
      if (_isCancelled) throw UpdateCancelled();
      if (received != package.size) {
        throw const FormatException('Der Download ist unvollständig.');
      }
      final digest = await sha256.bind(partial.openRead()).first;
      if (digest.toString() != checksumMatch[1]!.toLowerCase()) {
        throw const FormatException('Die SHA-256-Prüfung ist fehlgeschlagen.');
      }
      if (_isCancelled) throw UpdateCancelled();
      return await partial.rename('${staging.path}/${package.fileName}');
    } catch (error) {
      if (staging != null && await staging.exists()) {
        await staging.delete(recursive: true);
      }
      if (_isCancelled) throw UpdateCancelled();
      rethrow;
    } finally {
      client.close();
      _downloadClient = null;
    }
  }

  void cancelDownload() {
    _isCancelled = true;
    _downloadClient?.close();
  }

  static AppUpdatePackage? _findInstallablePackage(
    Object? value, {
    required String tag,
    required String fileName,
  }) {
    if (value is! List<dynamic>) return null;
    final assets = value.whereType<Map<String, dynamic>>();
    final checksumName = '$fileName.sha256';
    final installers = assets.where((asset) => asset['name'] == fileName);
    final checksums = assets.where((asset) => asset['name'] == checksumName);
    if (installers.length != 1 || checksums.length != 1) return null;
    final installer = installers.single;
    final size = installer['size'];
    final downloadLink = installer['browser_download_url'];
    final checksumLink = checksums.single['browser_download_url'];
    if (size is! int ||
        size <= 0 ||
        downloadLink is! String ||
        checksumLink is! String) {
      return null;
    }
    final downloadUrl = Uri.tryParse(downloadLink);
    final checksumUrl = Uri.tryParse(checksumLink);
    if (downloadUrl == null ||
        checksumUrl == null ||
        !_isReleaseAsset(downloadUrl, tag, fileName) ||
        !_isReleaseAsset(checksumUrl, tag, checksumName)) {
      return null;
    }
    return AppUpdatePackage(
      fileName: fileName,
      downloadUrl: downloadUrl,
      checksumUrl: checksumUrl,
      size: size,
    );
  }

  // Match the installer version ordering in build_release.ps1: dev, beta, stable.
  static int _compareVersions(Version left, Version right) {
    final baseOrder = Version(
      left.major,
      left.minor,
      left.patch,
    ).compareTo(Version(right.major, right.minor, right.patch));
    if (baseOrder != 0) return baseOrder;
    int channelOrder(Version version) =>
        switch (version.preRelease.firstOrNull) {
          'dev' => 0,
          'beta' => 1,
          null => 2,
          _ => -1,
        };
    final channelComparison = channelOrder(left).compareTo(channelOrder(right));
    return channelComparison == 0 ? left.compareTo(right) : channelComparison;
  }

  // The app session owns the bridge and its single native event callback.
  MashinCoreBridgeApi get _activeCoreBridge =>
      coreBridge ?? MashinCoreBridge.instance;

  // GitHub boundary validation.
  static bool _isReleaseAsset(Uri uri, String tag, String name) =>
      uri.scheme == 'https' &&
      uri.host == 'github.com' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      uri.query.isEmpty &&
      uri.fragment.isEmpty &&
      uri.path == '/joie96/mashin/releases/download/$tag/$name';

  static void _requireSuccess(int status) {
    if (status != 200) {
      throw HttpException('GitHub-Anfrage fehlgeschlagen (HTTP $status).');
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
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

typedef InstalledRelease = ({Version version, int build});

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.build,
    required this.notes,
    this.package,
  });

  final Version version;
  final int build;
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
        defaultChannel: UpdateChannel.fromVersion(
          (await getInstalledRelease()).version,
        ),
      );

  Future<void> saveUpdateChannel(UpdateChannel channel) =>
      _activeCoreBridge.saveUpdateChannel(channel);

  // Release discovery and version selection.
  Future<AppUpdate?> checkForUpdate() async {
    final target = updateTarget ?? UpdateTarget.current;
    final installed = await getInstalledRelease();
    return findUpdate(
      currentBuild: installed.build,
      target: target,
      channel: await _activeCoreBridge.getUpdateChannel(
        defaultChannel: UpdateChannel.fromVersion(installed.version),
      ),
    );
  }

  // Release builds compile both fields from the same generated release.json.
  Future<InstalledRelease> getInstalledRelease() async {
    const version = String.fromEnvironment('version');
    const build = int.fromEnvironment('build');
    if (version.isNotEmpty) {
      if (!_isBuildStamp(build)) {
        throw const FormatException('Invalid UTC build');
      }
      return (version: Version.parse(version), build: build);
    }

    // Direct flutter run builds only have the checked-in product version.
    final config =
        jsonDecode(await rootBundle.loadString('release.json'))
            as Map<String, dynamic>;
    return (version: Version.parse(config['version'] as String), build: 0);
  }

  Future<AppUpdate?> findUpdate({
    required int currentBuild,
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
            if (!_releaseTag.hasMatch(tag)) continue;
            final version = Version.parse(tag.substring(1));
            if (!channel.allows(
              version,
              isPrerelease: release['prerelease'] == true,
            )) {
              continue;
            }
            final build = _releaseBuild(release['assets']);
            if (build == null || build <= (newest?.build ?? currentBuild)) {
              continue;
            }
            newest = AppUpdate(
              version: version,
              build: build,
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

  // GitHub lists the release.json label with the packages, avoiding a request per release.
  static final _releaseTag = RegExp(
    r'^v\d+\.\d+\.\d+(?:-(?:dev|beta)\.[1-9]\d*)?$',
  );
  static final _buildLabel = RegExp(r'^Build (\d{14})$');

  static int? _releaseBuild(Object? assets) {
    if (assets is! List) return null;
    final metadata = assets.whereType<Map<String, dynamic>>().where(
      (asset) => asset['name'] == 'release.json',
    );
    if (metadata.length != 1) return null;
    final label = metadata.single['label'];
    if (label is! String) return null;
    final match = _buildLabel.firstMatch(label);
    if (match == null) return null;
    final stamp = int.parse(match[1]!);
    return _isBuildStamp(stamp) ? stamp : null;
  }

  static bool _isBuildStamp(int stamp) {
    final digits = stamp.toString();
    if (digits.length != 14) return false;
    final utc = DateTime.tryParse(
      '${digits.substring(0, 8)}T${digits.substring(8)}Z',
    );
    // DateTime accepts overflowing days and months, so verify a round trip.
    return utc != null &&
        utc.toIso8601String().replaceAll(RegExp('[^0-9]'), '') ==
            '${digits}000';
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

const String kBotReleasesUrl = 'https://github.com/tomoe1-1/tomoe-bot/releases/latest';
const String kBotGithubManifestUrl = '$kBotReleasesUrl/download/manifest.json';
const String kBotHubBaseUrl = 'https://tomoe-ai-hub.tomoe-ai.workers.dev';
const String kBotHubManifestUrl = '$kBotHubBaseUrl/api/v1/bot/releases/latest';

class BotManifestFile {
  const BotManifestFile({
    required this.relativePath,
    required this.bytes,
    required this.sha256,
  });

  final String relativePath;
  final int bytes;
  final String sha256;

  static BotManifestFile? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final rel = '${raw['relative_path'] ?? ''}'.trim();
    final hash = '${raw['sha256'] ?? ''}'.trim().toLowerCase();
    final sz = (raw['bytes'] as num?)?.toInt() ?? 0;
    if (rel.isEmpty || hash.isEmpty) return null;
    return BotManifestFile(relativePath: rel, bytes: sz, sha256: hash);
  }
}

class BotUpdateInfo {
  const BotUpdateInfo({
    required this.installed,
    required this.latest,
    this.versionString = '',
    this.tag = '',
    this.archiveFilename = '',
    this.archiveSha256 = '',
    this.archiveSizeBytes = 0,
    this.downloadUrls = const [],
    this.files = const [],
  });

  final Version installed;
  final Version latest;
  final String versionString;
  final String tag;
  final String archiveFilename;
  final String archiveSha256;
  final int archiveSizeBytes;
  final List<String> downloadUrls;
  final List<BotManifestFile> files;

  bool get hasUpdate => latest > installed;

  String get displayVersion => versionString.isNotEmpty ? versionString : latest.toString();

  double get archiveSizeMb => archiveSizeBytes > 0 ? archiveSizeBytes / (1024 * 1024) : 0;
}

class BotUpdateProgress {
  const BotUpdateProgress({
    required this.stage,
    required this.message,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.percent = 0,
    this.speedMbps = 0,
  });

  final String stage; // downloading | extracting | verifying | staging | restarting | done | error
  final String message;
  final int downloadedBytes;
  final int totalBytes;
  final double percent;
  final double speedMbps;
}

class BotUpdateApplyPlan {
  const BotUpdateApplyPlan({
    required this.scriptFile,
    required this.targetDir,
    required this.sourceDir,
    required this.stagingRoot,
    required this.version,
    required this.verifiedFileCount,
  });

  final File scriptFile;
  final Directory targetDir;
  final Directory sourceDir;
  final Directory stagingRoot;
  final String version;
  final int verifiedFileCount;
}

List<String> buildBotDownloadUrls({
  required String versionString,
  String? tag,
  String? archiveFilename,
  String? explicitDownloadUrl,
  String? hubDownloadUrl,
  List<String> fallbackUrls = const [],
  bool preferHub = false,
}) {
  final cleanVer = versionString.trim().replaceFirst(RegExp(r'^[vV]'), '');
  final resolvedTag = (tag != null && tag.trim().isNotEmpty)
      ? tag.trim()
      : 'v${cleanVer.split('+').first}';
  final resolvedArchive = (archiveFilename != null && archiveFilename.trim().isNotEmpty)
      ? archiveFilename.trim()
      : 'tomoe-bot-$cleanVer-win64.zip';

  final encTag = Uri.encodeComponent(resolvedTag);
  final encFile = Uri.encodeComponent(resolvedArchive);
  final ghUrl = 'https://github.com/tomoe1-1/tomoe-bot/releases/download/$encTag/$encFile';
  final hubUrl = (hubDownloadUrl != null && hubDownloadUrl.trim().isNotEmpty)
      ? hubDownloadUrl.trim()
      : '$kBotHubBaseUrl/api/v1/bot/releases/download/$encTag/$encFile';
  final primary = (explicitDownloadUrl != null && explicitDownloadUrl.trim().isNotEmpty)
      ? explicitDownloadUrl.trim()
      : ghUrl;

  final raw = <String>[
    if (preferHub) hubUrl,
    primary,
    if (!preferHub) hubUrl,
    ...fallbackUrls,
    ghUrl,
  ];
  final out = <String>[];
  for (final u in raw) {
    final s = u.trim();
    if (s.isNotEmpty && !out.contains(s)) out.add(s);
  }
  return out;
}

Future<BotUpdateInfo> checkBotUpdate({
  http.Client? client,
  List<Uri>? manifestUris,
}) async {
  final package = await PackageInfo.fromPlatform();
  final installed = Version.parse(
    [
      package.version,
      if (package.buildNumber.isNotEmpty) package.buildNumber,
    ].join('+'),
  );

  final candidates = manifestUris ??
      <Uri>[
        Uri.parse(kBotGithubManifestUrl),
        Uri.parse(kBotHubManifestUrl),
      ];

  final httpClient = client ?? http.Client();
  Object? lastError;
  try {
    for (final uri in candidates) {
      http.Response response;
      try {
        response = await httpClient
            .get(uri, headers: const {'User-Agent': 'TomoeBot-Updater/1.0'})
            .timeout(const Duration(seconds: 15));
      } catch (e) {
        lastError = e;
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        lastError = HttpException('更新源返回 HTTP ${response.statusCode} (${uri.host})');
        continue;
      }
      final dynamic manifest = jsonDecode(utf8.decode(response.bodyBytes));
      if (manifest is! Map<String, dynamic> || manifest['version'] is! String) {
        throw const FormatException('Bot 发行清单缺少版本号');
      }
      final rawVersion = (manifest['version'] as String).trim();
      final cleanVer = rawVersion.startsWith('v') || rawVersion.startsWith('V')
          ? rawVersion.substring(1)
          : rawVersion;
      final latest = Version.parse(cleanVer);

      final files = (manifest['files'] as List? ?? const [])
          .map(BotManifestFile.fromJson)
          .whereType<BotManifestFile>()
          .toList();
      final fallbackUrls = (manifest['fallback_download_urls'] as List? ?? const [])
          .map((e) => '$e'.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final fromHub = uri.host.toLowerCase().contains('workers.dev');
      final tag = '${manifest['tag'] ?? ''}'.trim().isNotEmpty
          ? '${manifest['tag']}'.trim()
          : 'v${cleanVer.split('+').first}';
      final archiveName = '${manifest['archive_filename'] ?? ''}'.trim().isNotEmpty
          ? '${manifest['archive_filename']}'.trim()
          : 'tomoe-bot-$cleanVer-win64.zip';

      final urls = buildBotDownloadUrls(
        versionString: cleanVer,
        tag: tag,
        archiveFilename: archiveName,
        explicitDownloadUrl: '${manifest['download_url'] ?? ''}',
        hubDownloadUrl: '${manifest['hub_download_url'] ?? ''}',
        fallbackUrls: fallbackUrls,
        preferHub: fromHub,
      );

      return BotUpdateInfo(
        installed: installed,
        latest: latest,
        versionString: cleanVer,
        tag: tag,
        archiveFilename: archiveName,
        archiveSha256: '${manifest['archive_sha256'] ?? ''}'.trim().toLowerCase(),
        archiveSizeBytes: (manifest['archive_size_bytes'] as num?)?.toInt() ?? 0,
        downloadUrls: urls,
        files: files,
      );
    }
    if (lastError is HttpException) throw lastError;
    throw HttpException('检查更新失败：$lastError');
  } finally {
    if (client == null) httpClient.close();
  }
}

Future<String> sha256File(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString().toLowerCase();
}

bool _isSafeRelativePath(String rel) {
  final norm = rel.replaceAll('\\', '/').trim();
  if (norm.isEmpty || norm.startsWith('/') || norm.contains(':')) return false;
  final parts = norm.split('/');
  return !parts.any((seg) => seg == '..' || seg.isEmpty);
}

Future<Directory> locateExtractedPackageRoot(Directory extractDir) async {
  if (await File(p.join(extractDir.path, 'tomoe-bot.exe')).exists()) {
    return extractDir;
  }
  await for (final entity in extractDir.list(followLinks: false)) {
    if (entity is Directory) {
      if (await File(p.join(entity.path, 'tomoe-bot.exe')).exists()) {
        return entity;
      }
    }
  }
  throw const FileSystemException('更新包中未找到 tomoe-bot.exe');
}

Future<int> verifyExtractedBotPackage(
  Directory packageRoot,
  List<BotManifestFile> expectedFiles,
) async {
  var manifestFiles = expectedFiles;
  if (manifestFiles.isEmpty) {
    final localManifest = File(p.join(packageRoot.path, 'manifest.json'));
    if (await localManifest.exists()) {
      final decoded = jsonDecode(await localManifest.readAsString());
      if (decoded is Map && decoded['files'] is List) {
        manifestFiles = (decoded['files'] as List)
            .map(BotManifestFile.fromJson)
            .whereType<BotManifestFile>()
            .toList();
      }
    }
  }
  if (manifestFiles.isEmpty) {
    throw const FormatException('更新包缺少 SHA-256 校验清单（manifest.json），已中止安装');
  }

  final rootCanonical = p.canonicalize(packageRoot.path);
  for (final entry in manifestFiles) {
    if (!_isSafeRelativePath(entry.relativePath)) {
      throw FormatException('更新清单包含非法路径：${entry.relativePath}');
    }
    final target = File(p.joinAll([packageRoot.path, ...entry.relativePath.split('/')]));
    final targetCanonical = p.canonicalize(target.path);
    if (!p.isWithin(rootCanonical, targetCanonical)) {
      throw FormatException('更新目标越界：${entry.relativePath}');
    }
    if (!await target.exists()) {
      throw FileSystemException('更新包缺少文件：${entry.relativePath}', target.path);
    }
    final actualSha = await sha256File(target);
    if (actualSha != entry.sha256.toLowerCase()) {
      throw FormatException(
        '文件 SHA-256 校验失败：${entry.relativePath}（期望 ${entry.sha256.substring(0, 12)}，实际 ${actualSha.substring(0, 12)}）',
      );
    }
  }

  if (!await File(p.join(packageRoot.path, 'tomoe-bot.exe')).exists() ||
      !await File(p.join(packageRoot.path, 'data', 'app.so')).exists()) {
    throw const FileSystemException('更新包缺少核心程序文件（tomoe-bot.exe / data/app.so）');
  }
  return manifestFiles.length;
}

String buildWindowsApplyScriptContent() {
  return r'''param(
    [int]$OldPid = 0,
    [Parameter(Mandatory=$true)][string]$TargetDir,
    [Parameter(Mandatory=$true)][string]$SourceDir,
    [Parameter(Mandatory=$true)][string]$StagingRoot,
    [Parameter(Mandatory=$true)][string]$Version
)

$ErrorActionPreference = "Stop"
$targetFull = [System.IO.Path]::GetFullPath($TargetDir)
$sourceFull = [System.IO.Path]::GetFullPath($SourceDir)
$logPath = Join-Path $targetFull "backups\last-bot-self-update.log"
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $logPath) | Out-Null

function Write-Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
    Add-Content -Path $logPath -Value $line -Encoding UTF8
}

try {
    Write-Log "Start self-update to $Version (OldPid=$OldPid, Target=$targetFull)"
    if ($OldPid -gt 0) {
        for ($i = 0; $i -lt 30; $i++) {
            $p = Get-Process -Id $OldPid -ErrorAction SilentlyContinue
            if (-not $p) { break }
            Start-Sleep -Milliseconds 500
        }
        $still = Get-Process -Id $OldPid -ErrorAction SilentlyContinue
        if ($still) {
            Write-Log "Force stopping OldPid=$OldPid"
            Stop-Process -Id $OldPid -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        }
    }

    # Also close any other running tomoe-bot.exe strictly inside TargetDir
    Get-Process -Name "tomoe-bot" -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path -and ([System.IO.Path]::GetFullPath($_.Path) -like "$targetFull\*") } catch { $false }
    } | ForEach-Object {
        Write-Log "Stopping running target tomoe-bot.exe PID=$($_.Id)"
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 800

    $existingExe = Join-Path $targetFull "tomoe-bot.exe"
    if (Test-Path $existingExe) {
        $ts = Get-Date -Format "yyyyMMdd-HHmmss"
        $backupDir = Join-Path $targetFull "backups\pre-$Version-$ts"
        New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
        Write-Log "Backing up previous binaries to $backupDir"
        Copy-Item -Force $existingExe $backupDir
        Get-ChildItem -Path $targetFull -Filter "*.dll" -File -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item -Force $_.FullName $backupDir
        }
        $existingData = Join-Path $targetFull "data"
        if (Test-Path $existingData) {
            Copy-Item -Recurse -Force $existingData (Join-Path $backupDir "data")
        }
    }

    Write-Log "Copying verified binaries & data into $targetFull"
    function Copy-WithRetry([string]$src, [string]$dst) {
        for ($attempt = 1; $attempt -le 10; $attempt++) {
            try {
                Copy-Item -Force -LiteralPath $src -Destination $dst
                return
            } catch {
                if ($attempt -eq 10) { throw }
                Write-Log "Copy retry $attempt/10 for $src : $_"
                Start-Sleep -Milliseconds 500
            }
        }
    }
    Copy-WithRetry (Join-Path $sourceFull "tomoe-bot.exe") $targetFull
    Get-ChildItem -Path $sourceFull -Filter "*.dll" -File | ForEach-Object {
        Copy-WithRetry $_.FullName $targetFull
    }
    $targetData = Join-Path $targetFull "data"
    if (Test-Path -LiteralPath $targetData) { Remove-Item -LiteralPath $targetData -Recurse -Force }
    Copy-Item -Recurse -Force -LiteralPath (Join-Path $sourceFull "data") -Destination $targetData
    foreach ($extra in @("start_model.py", "启动-tomoe-bot.bat", "deploy.ps1", "manifest.json", "README.md", "DEPLOY.md", "LICENSE")) {
        $ep = Join-Path $sourceFull $extra
        if (Test-Path -LiteralPath $ep) { Copy-WithRetry $ep $targetFull }
    }

    Write-Log "Self-update succeeded; relaunching $targetFull\tomoe-bot.exe"
    Start-Process -FilePath (Join-Path $targetFull "tomoe-bot.exe") -WorkingDirectory $targetFull

    if ($StagingRoot -and (Test-Path $StagingRoot)) {
        Start-Sleep -Milliseconds 500
        Remove-Item -Path $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
} catch {
    Write-Log "FAILED: $_"
    exit 1
}
''';
}

Future<void> _defaultExtractZip(File zipFile, Directory extractDir) async {
  if (await extractDir.exists()) {
    await extractDir.delete(recursive: true);
  }
  final helperScript = File(p.join(zipFile.parent.path, 'extract_bot_update.ps1'));
  const scriptBody = r'''param(
    [Parameter(Mandatory=$true)][string]$ZipPath,
    [Parameter(Mandatory=$true)][string]$DestDir
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $DestDir) {
    Remove-Item -LiteralPath $DestDir -Recurse -Force
}
[System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $DestDir)
''';
  await helperScript.writeAsBytes(
    <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(scriptBody)],
    flush: true,
  );
  final res = await Process.run(
    'powershell.exe',
    [
      '-NoLogo',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      helperScript.path,
      '-ZipPath',
      zipFile.path,
      '-DestDir',
      extractDir.path,
    ],
  );
  if (res.exitCode != 0) {
    throw ProcessException(
      'powershell.exe',
      ['-File', helperScript.path, zipFile.path],
      '解压更新包失败：${res.stderr} ${res.stdout}'.trim(),
      res.exitCode,
    );
  }
}

Future<BotUpdateApplyPlan> downloadAndStageBotUpdate(
  BotUpdateInfo info, {
  Directory? installDir,
  http.Client? client,
  Future<void> Function(File zipFile, Directory extractDir)? extractZip,
  void Function(BotUpdateProgress progress)? onProgress,
}) async {
  final targetDir = installDir ?? File(Platform.resolvedExecutable).parent;
  if (installDir == null) {
    final exeName = p.basename(Platform.resolvedExecutable).toLowerCase();
    if (exeName != 'tomoe-bot.exe') {
      throw UnsupportedError('当前以调试模式运行（$exeName），请使用打包版 tomoe-bot.exe 执行一键自更新，或点击「打开发布页」下载。');
    }
  }

  final urls = info.downloadUrls.isNotEmpty
      ? info.downloadUrls
      : buildBotDownloadUrls(versionString: info.displayVersion, tag: info.tag);
  if (urls.isEmpty) {
    throw const FormatException('未找到可用的 Bot 更新包下载地址');
  }

  final stagingRoot = Directory(p.join(targetDir.path, 'backups', '_pending_bot_update'));
  if (await stagingRoot.exists()) {
    await stagingRoot.delete(recursive: true);
  }
  await stagingRoot.create(recursive: true);

  final zipFile = File(p.join(stagingRoot.path, 'tomoe-bot-${info.displayVersion}.zip'));
  final partFile = File('${zipFile.path}.part');
  final httpClient = client ?? http.Client();
  final errors = <String>[];
  var downloadedOk = false;

  try {
    for (var idx = 0; idx < urls.length; idx++) {
      final urlStr = urls[idx];
      final uri = Uri.parse(urlStr);
      onProgress?.call(
        BotUpdateProgress(
          stage: 'downloading',
          totalBytes: info.archiveSizeBytes,
          message: '正在连接下载源 ${idx + 1}/${urls.length}（${uri.host}）…',
        ),
      );
      if (await partFile.exists()) await partFile.delete();
      IOSink? sink;
      try {
        final req = http.Request('GET', uri)
          ..headers['User-Agent'] = 'TomoeBot-Updater/1.0';
        final streamed = await httpClient.send(req).timeout(const Duration(seconds: 30));
        if (streamed.statusCode != HttpStatus.ok) {
          throw HttpException('HTTP ${streamed.statusCode}', uri: uri);
        }
        final total = (streamed.contentLength != null && streamed.contentLength! > 0)
            ? streamed.contentLength!
            : info.archiveSizeBytes;
        sink = partFile.openWrite();
        var downloaded = 0;
        final sw = Stopwatch()..start();
        var lastReportMs = -1000;

        await for (final chunk in streamed.stream.timeout(const Duration(seconds: 45))) {
          sink.add(chunk);
          downloaded += chunk.length;
          final elapsedMs = sw.elapsedMilliseconds;
          if (elapsedMs - lastReportMs >= 200 || (total > 0 && downloaded >= total)) {
            lastReportMs = elapsedMs;
            final sec = elapsedMs > 50 ? elapsedMs / 1000.0 : 0.05;
            final mbps = (downloaded / (1024 * 1024)) / sec;
            final pct = total > 0 ? (downloaded * 100.0 / total).clamp(0.0, 99.5) : 0.0;
            final dlMb = (downloaded / (1024 * 1024)).toStringAsFixed(1);
            final totText = total > 0 ? ' / ${(total / (1024 * 1024)).toStringAsFixed(1)} MB（${pct.toStringAsFixed(0)}%）' : ' MB';
            onProgress?.call(
              BotUpdateProgress(
                stage: 'downloading',
                downloadedBytes: downloaded,
                totalBytes: total,
                percent: pct,
                speedMbps: mbps,
                message: '正在下载 v${info.displayVersion}：$dlMb$totText · ${mbps.toStringAsFixed(2)} MB/s',
              ),
            );
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;

        if (info.archiveSha256.isNotEmpty) {
          final actualZipSha = await sha256File(partFile);
          if (actualZipSha != info.archiveSha256.toLowerCase()) {
            throw FormatException(
              '压缩包 SHA-256 不一致（期望 ${info.archiveSha256.substring(0, 12)}，实际 ${actualZipSha.substring(0, 12)}）',
            );
          }
        }

        if (await zipFile.exists()) await zipFile.delete();
        await partFile.rename(zipFile.path);
        downloadedOk = true;
        break;
      } catch (e) {
        if (sink != null) {
          try {
            await sink.close();
          } catch (_) {}
        }
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        errors.add('${uri.host}: $e');
      }
    }
  } finally {
    if (client == null) httpClient.close();
  }

  if (!downloadedOk) {
    throw HttpException('下载更新包失败（已尝试 ${urls.length} 个源）：${errors.join(' | ')}');
  }

  onProgress?.call(
    const BotUpdateProgress(
      stage: 'extracting',
      percent: 99.6,
      message: '下载完成，正在解压更新包…',
    ),
  );
  final extractDir = Directory(p.join(stagingRoot.path, 'extracted'));
  await (extractZip ?? _defaultExtractZip)(zipFile, extractDir);

  onProgress?.call(
    const BotUpdateProgress(
      stage: 'verifying',
      percent: 99.8,
      message: '正在逐文件校验 SHA-256 完整性…',
    ),
  );
  final packageRoot = await locateExtractedPackageRoot(extractDir);
  final verifiedCount = await verifyExtractedBotPackage(packageRoot, info.files);

  onProgress?.call(
    BotUpdateProgress(
      stage: 'staging',
      percent: 99.9,
      message: 'SHA-256 校验通过（$verifiedCount 个文件），正在准备安全切换并重启…',
    ),
  );
  final scriptFile = File(p.join(stagingRoot.path, 'apply_bot_update.ps1'));
  // Write UTF-8 with BOM so Windows PowerShell 5.1 reads Chinese paths cleanly
  final scriptBytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(buildWindowsApplyScriptContent())];
  await scriptFile.writeAsBytes(scriptBytes, flush: true);

  return BotUpdateApplyPlan(
    scriptFile: scriptFile,
    targetDir: targetDir,
    sourceDir: packageRoot,
    stagingRoot: stagingRoot,
    version: info.displayVersion,
    verifiedFileCount: verifiedCount,
  );
}

Future<void> launchBotUpdateSwapAndExit(
  BotUpdateApplyPlan plan, {
  int? currentPid,
  bool exitProcess = true,
}) async {
  final oldPid = currentPid ?? pid;
  await Process.start(
    'powershell.exe',
    [
      '-NoLogo',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      plan.scriptFile.path,
      '-OldPid',
      '$oldPid',
      '-TargetDir',
      plan.targetDir.path,
      '-SourceDir',
      plan.sourceDir.path,
      '-StagingRoot',
      plan.stagingRoot.path,
      '-Version',
      plan.version,
    ],
    mode: ProcessStartMode.detached,
  );
  if (exitProcess) {
    exit(0);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:tomoe_bot/bot_update_dialog.dart';
import 'package:tomoe_bot/conversation_scene.dart';

void main() {
  void setInstalledBuild(String buildNumber) {
    PackageInfo.setMockInitialValues(
      appName: 'tomoe-bot',
      packageName: 'tomoe_bot',
      version: '0.7.1',
      buildNumber: buildNumber,
      buildSignature: '',
    );
  }

  test(
    'reads the standalone release manifest and compares build numbers',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          'https://github.com/tomoe1-1/tomoe-bot/releases/latest/download/manifest.json',
        );
        return http.Response('{"name":"tomoe-bot","version":"0.7.1+29"}', 200);
      });
      addTearDown(client.close);

      setInstalledBuild('9');
      final available = await checkBotUpdate(client: client);
      expect(available.installed.toString(), '0.7.1+9');
      expect(available.latest.toString(), '0.7.1+29');
      expect(available.hasUpdate, isTrue);
      expect(
        available.downloadUrls,
        contains('https://github.com/tomoe1-1/tomoe-bot/releases/download/v0.7.1/tomoe-bot-0.7.1%2B29-win64.zip'),
      );
      expect(
        available.downloadUrls,
        contains('https://tomoe-ai-hub.tomoe-ai.workers.dev/api/v1/bot/releases/download/v0.7.1/tomoe-bot-0.7.1%2B29-win64.zip'),
      );

      setInstalledBuild('29');
      expect((await checkBotUpdate(client: client)).hasUpdate, isFalse);

      setInstalledBuild('30');
      expect((await checkBotUpdate(client: client)).hasUpdate, isFalse);
    },
  );

  test(
    'falls back to Cloudflare Hub manifest when GitHub manifest fails',
    () async {
      setInstalledBuild('29');
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.host == 'github.com') {
          return http.Response('blocked', 503);
        }
        return http.Response(
          jsonEncode({
            'name': 'tomoe-bot',
            'version': '0.7.5+33',
            'hub_download_url':
                'https://tomoe-ai-hub.tomoe-ai.workers.dev/api/v1/bot/releases/download/v0.7.5/tomoe-bot-0.7.5%2B33-win64.zip',
          }),
          200,
        );
      });
      addTearDown(client.close);

      final info = await checkBotUpdate(client: client);
      expect(requested.length, 2);
      expect(info.hasUpdate, isTrue);
      expect(info.latest.toString(), '0.7.5+33');
      // When Hub manifest succeeded, Hub download URL is prioritized first.
      expect(info.downloadUrls.first, contains('tomoe-ai-hub.tomoe-ai.workers.dev'));
    },
  );

  test(
    'surfaces network and manifest errors without claiming up-to-date',
    () async {
      setInstalledBuild('29');
      final unavailable = MockClient((_) async => http.Response('', 503));
      final invalidManifest = MockClient((_) async => http.Response('{}', 200));
      addTearDown(unavailable.close);
      addTearDown(invalidManifest.close);

      await expectLater(
        checkBotUpdate(client: unavailable),
        throwsA(isA<HttpException>()),
      );
      await expectLater(
        checkBotUpdate(client: invalidManifest),
        throwsFormatException,
      );
    },
  );

  test(
    'downloadAndStageBotUpdate downloads with fallback, verifies SHA-256, and writes Windows swap script',
    () async {
      final tmp = await Directory.systemTemp.createTemp('tomoe_bot_updater_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final fakeZipBytes = utf8.encode('FAKE_ZIP_BYTES_V075');
      final fakeZipSha = sha256.convert(fakeZipBytes).toString();
      final exeBytes = utf8.encode('NEW_TOMOE_BOT_EXE');
      final appSoBytes = utf8.encode('NEW_APP_SO');
      final exeSha = sha256.convert(exeBytes).toString();
      final appSoSha = sha256.convert(appSoBytes).toString();

      final info = BotUpdateInfo(
        installed: Version.parse('0.7.4+32'),
        latest: Version.parse('0.7.5+33'),
        versionString: '0.7.5+33',
        tag: 'v0.7.5',
        archiveFilename: 'tomoe-bot-0.7.5+33-win64.zip',
        archiveSha256: fakeZipSha,
        archiveSizeBytes: fakeZipBytes.length,
        downloadUrls: const [
          'https://broken-primary.example/tomoe-bot.zip',
          'https://working-fallback.example/tomoe-bot.zip',
        ],
        files: [
          BotManifestFile(relativePath: 'tomoe-bot.exe', bytes: exeBytes.length, sha256: exeSha),
          BotManifestFile(relativePath: 'data/app.so', bytes: appSoBytes.length, sha256: appSoSha),
        ],
      );

      final client = MockClient.streaming((request, _) async {
        if (request.url.host == 'broken-primary.example') {
          return http.StreamedResponse(const Stream.empty(), 502);
        }
        return http.StreamedResponse(
          Stream.value(fakeZipBytes),
          200,
          contentLength: fakeZipBytes.length,
        );
      });
      addTearDown(client.close);

      final stages = <String>[];
      final plan = await downloadAndStageBotUpdate(
        info,
        installDir: tmp,
        client: client,
        extractZip: (zipFile, extractDir) async {
          final root = Directory(p.join(extractDir.path, 'tomoe-bot-0.7.5+33-win64'));
          await Directory(p.join(root.path, 'data')).create(recursive: true);
          await File(p.join(root.path, 'tomoe-bot.exe')).writeAsBytes(exeBytes);
          await File(p.join(root.path, 'data', 'app.so')).writeAsBytes(appSoBytes);
        },
        onProgress: (prog) => stages.add(prog.stage),
      );

      expect(plan.version, '0.7.5+33');
      expect(plan.verifiedFileCount, 2);
      expect(await plan.scriptFile.exists(), isTrue);
      final scriptText = await plan.scriptFile.readAsString();
      expect(scriptText, contains('Start-Process'));
      expect(scriptText, contains('backups\\pre-'));
      expect(stages, containsAll(['downloading', 'extracting', 'verifying', 'staging']));
    },
  );

  test(
    'downloadAndStageBotUpdate aborts on SHA-256 mismatch',
    () async {
      final tmp = await Directory.systemTemp.createTemp('tomoe_bot_updater_badsha_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final info = BotUpdateInfo(
        installed: Version.parse('0.7.4+32'),
        latest: Version.parse('0.7.5+33'),
        versionString: '0.7.5+33',
        downloadUrls: const ['https://ok.example/tomoe-bot.zip'],
        files: const [
          BotManifestFile(
            relativePath: 'tomoe-bot.exe',
            bytes: 10,
            sha256: '0000000000000000000000000000000000000000000000000000000000000000',
          ),
        ],
      );
      final client = MockClient.streaming(
        (_, __) async => http.StreamedResponse(Stream.value(utf8.encode('ZIP')), 200, contentLength: 3),
      );
      addTearDown(client.close);

      await expectLater(
        downloadAndStageBotUpdate(
          info,
          installDir: tmp,
          client: client,
          extractZip: (_, extractDir) async {
            await Directory(p.join(extractDir.path, 'data')).create(recursive: true);
            await File(p.join(extractDir.path, 'tomoe-bot.exe')).writeAsString('TAMPERED');
            await File(p.join(extractDir.path, 'data', 'app.so')).writeAsString('SO');
          },
        ),
        throwsFormatException,
      );
    },
  );

  testWidgets('BotUpdateDialog offers one-click in-app update button and displays progress', (
    tester,
  ) async {
    final info = BotUpdateInfo(
      installed: Version.parse('0.7.4+32'),
      latest: Version.parse('0.7.5+33'),
      versionString: '0.7.5+33',
      archiveSizeBytes: 55 * 1024 * 1024,
      downloadUrls: const ['https://example.com/bot.zip'],
    );
    var appliedVersion = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BotUpdateDialog(
            checkUpdateFn: () async => info,
            applyUpdateFn: (target, onProgress) async {
              appliedVersion = target.displayVersion;
              onProgress(
                const BotUpdateProgress(
                  stage: 'downloading',
                  percent: 50,
                  message: '正在下载 v0.7.5+33：27.5 / 55.0 MB（50%）',
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('一键下载并更新'), findsOneWidget);
    await tester.tap(find.text('一键下载并更新'));
    await tester.pumpAndSettle();

    expect(appliedVersion, '0.7.5+33');
    expect(find.textContaining('0.7.5+33'), findsWidgets);
  });

  testWidgets('BotUpdateDialog shows in-app reinstall option when already up to date', (
    tester,
  ) async {
    final info = BotUpdateInfo(
      installed: Version.parse('0.7.6+34'),
      latest: Version.parse('0.7.6+34'),
      versionString: '0.7.6+34',
      archiveSizeBytes: 53 * 1024 * 1024,
      downloadUrls: const ['https://example.com/bot.zip'],
    );
    var appliedVersion = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BotUpdateDialog(
            checkUpdateFn: () async => info,
            applyUpdateFn: (target, onProgress) async {
              appliedVersion = target.displayVersion;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('一键重装当前版'), findsOneWidget);
    await tester.tap(find.text('一键重装当前版'));
    await tester.pumpAndSettle();
    expect(appliedVersion, '0.7.6+34');
  });

  test(
    'downloadAndStageBotUpdate real Windows zip extraction handles + and Unicode paths',
    () async {
      if (!Platform.isWindows) return;
      final tmp = await Directory.systemTemp.createTemp('tomoe_bot_中文路径_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final srcPkg = Directory(p.join(tmp.path, 'src_pkg', 'tomoe-bot-0.7.6+34-win64'));
      await Directory(p.join(srcPkg.path, 'data')).create(recursive: true);
      final exeBytes = utf8.encode('REAL_ZIP_EXE_076');
      final appSoBytes = utf8.encode('REAL_ZIP_APP_SO_076');
      await File(p.join(srcPkg.path, 'tomoe-bot.exe')).writeAsBytes(exeBytes);
      await File(p.join(srcPkg.path, 'data', 'app.so')).writeAsBytes(appSoBytes);

      final realZip = File(p.join(tmp.path, 'fixture-0.7.6+34.zip'));
      final zipScript = File(p.join(tmp.path, 'make_zip.ps1'));
      await zipScript.writeAsBytes(
        <int>[
          0xEF,
          0xBB,
          0xBF,
          ...utf8.encode(
            r'''param([string]$Src, [string]$OutZip)
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($Src, $OutZip)
''',
          ),
        ],
        flush: true,
      );
      final mkRes = await Process.run('powershell.exe', [
        '-NoLogo',
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        zipScript.path,
        '-Src',
        p.join(tmp.path, 'src_pkg'),
        '-OutZip',
        realZip.path,
      ]);
      expect(mkRes.exitCode, 0, reason: '${mkRes.stderr}');
      final zipBytes = await realZip.readAsBytes();

      final installDir = Directory(p.join(tmp.path, '安装目录 test'));
      await installDir.create(recursive: true);

      final info = BotUpdateInfo(
        installed: Version.parse('0.7.5+33'),
        latest: Version.parse('0.7.6+34'),
        versionString: '0.7.6+34',
        tag: 'v0.7.6',
        archiveFilename: 'tomoe-bot-0.7.6+34-win64.zip',
        archiveSha256: sha256.convert(zipBytes).toString(),
        archiveSizeBytes: zipBytes.length,
        downloadUrls: const ['https://example.com/tomoe-bot-0.7.6%2B34-win64.zip'],
        files: [
          BotManifestFile(
            relativePath: 'tomoe-bot.exe',
            bytes: exeBytes.length,
            sha256: sha256.convert(exeBytes).toString(),
          ),
          BotManifestFile(
            relativePath: 'data/app.so',
            bytes: appSoBytes.length,
            sha256: sha256.convert(appSoBytes).toString(),
          ),
        ],
      );

      final client = MockClient.streaming(
        (_, __) async => http.StreamedResponse(
          Stream.value(zipBytes),
          200,
          contentLength: zipBytes.length,
        ),
      );
      addTearDown(client.close);

      // Uses REAL _defaultExtractZip (no mock!) to verify PowerShell 5.1 extraction!
      final plan = await downloadAndStageBotUpdate(
        info,
        installDir: installDir,
        client: client,
      );
      expect(plan.verifiedFileCount, 2);
      expect(await File(p.join(plan.sourceDir.path, 'tomoe-bot.exe')).exists(), isTrue);
      expect(await plan.scriptFile.exists(), isTrue);
    },
  );

  testWidgets('Bot update entry fits in the minimum-height sidebar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SceneSidebar(
            selected: 0,
            onSelect: (_) {},
            onSettings: () {},
            onApiSettings: () {},
            onCheckBotUpdate: () => opened = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('检查 Bot 更新'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });
}

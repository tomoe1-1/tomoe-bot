import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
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

      setInstalledBuild('29');
      expect((await checkBotUpdate(client: client)).hasUpdate, isFalse);

      setInstalledBuild('30');
      expect((await checkBotUpdate(client: client)).hasUpdate, isFalse);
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

import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/main.dart';
import 'package:tomoe_bot/model_launcher.dart';

class _StubApi extends BotApi {
  _StubApi() : super('http://127.0.0.1:22300');
  final List<String> ensuredTargets = [];
  List<Map<String, dynamic>> emuRows = [
    {
      'vm_index': '0',
      'name': 'tomoe1',
      'profile': 'tomoe1',
      'serial': '127.0.0.1:16384',
      'android_version': '15.0',
      'emulator_running': true,
      'adb_online': true,
      'game_package': 'com.netease.onmyoji.wyzymnqsd_cps',
      'game_state': 'foreground',
    },
    {
      'vm_index': '2',
      'name': 'tomoe2',
      'profile': 'tomoe2',
      'serial': '127.0.0.1:16448',
      'android_version': '15.0',
      'emulator_running': false,
      'adb_online': false,
      'game_state': 'emulator_offline',
    },
  ];

  @override
  Future<Map<String, dynamic>> request(String path, [Map<String, dynamic>? data]) async {
    return {'ok': true, 'tasks': [], 'runs': []};
  }

  @override
  Future<Map<String, dynamic>> emulators({bool includeGame = true}) async => {
        'ok': true,
        'count': emuRows.length,
        'running_count': emuRows.where((r) => r['emulator_running'] == true).length,
        'game_foreground_count': emuRows.where((r) => r['game_state'] == 'foreground').length,
        'instances': emuRows,
      };

  @override
  Future<Map<String, dynamic>> ensureEmulators({
    String? target,
    List<String>? targets,
    bool launchEmulator = true,
    bool launchGame = true,
    int waitEmulatorSeconds = 90,
    int waitGameSeconds = 25,
  }) async {
    ensuredTargets.add(target ?? 'all');
    for (final row in emuRows) {
      if (target == 'all' || row['profile'] == target) {
        row['emulator_running'] = true;
        row['adb_online'] = true;
        row['game_state'] = 'foreground';
      }
    }
    return {
      'ok': true,
      'summary': '共处理 1 个模拟器实例，就绪 1/1，新拉起模拟器 1 个，新启动阴阳师 1 个',
      'instances': emuRows,
    };
  }
}

void main() {
  tearDown(() {
    ModelLauncher.configuredAiHome = null;
    ModelLauncher.restartStackOverride = null;
  });

  testWidgets('settings dialog saves custom Tomoe AI folder into state file cleanly', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-settings-test-'));
    final fakeAi = Directory('${folder!.path}/my-tomoe-ai');
    await tester.runAsync(() async {
      await fakeAi.create(recursive: true);
      await File('${fakeAi.path}/run_server.py').writeAsString('# stub');
      await Directory('${fakeAi.path}/.stackvenv-313/Scripts').create(recursive: true);
      await File('${fakeAi.path}/.stackvenv-313/Scripts/pythonw.exe').writeAsString('');
    });
    final stateFile = File('${folder.path}/state.json');
    await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
          'base': 'http://127.0.0.1:22300',
          'background': 'minimal',
          'character_motion': false,
          'messages': [],
        })));

    final api = _StubApi();
    var restored = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1320, 900), disableAnimations: true),
        child: Workbench(
          stateFile: stateFile,
          apiOverride: api,
          connectOnStart: false,
          onHistoryRestored: () => restored = true,
        ),
      ),
    ));
    for (var i = 0; i < 50 && !restored; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    await tester.tap(find.text('连接设置'));
    await tester.pumpAndSettle();
    expect(find.text('连接设置与 Tomoe AI 目录'), findsOneWidget);
    expect(find.text('选择文件夹'), findsOneWidget);
    expect(find.text('保存并直接拉起 Tomoe AI'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Tomoe AI 文件夹（留空自动检测）'), fakeAi.path);
    await tester.pump();
    expect(find.textContaining('已识别 Tomoe AI 目录'), findsOneWidget);

    await tester.tap(find.text('保存并连接'));
    await tester.pumpAndSettle();

    expect(ModelLauncher.configuredAiHome, ModelLauncher.normalizePath(fakeAi.path));
    Map<String, dynamic>? saved;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
      saved = await tester.runAsync(() async => jsonDecode(await stateFile.readAsString()) as Map<String, dynamic>);
      if (saved?['tomoe_ai_dir'] == ModelLauncher.normalizePath(fakeAi.path)) break;
    }
    expect(saved?['tomoe_ai_dir'], ModelLauncher.normalizePath(fakeAi.path));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    api.close();
    await tester.runAsync(() => folder.delete(recursive: true));
  });

  testWidgets('emulator manager dialog lists multiple instances and launches offline emulator+game', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-emu-ui-test-'));
    final stateFile = File('${folder!.path}/state.json');
    await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
          'base': 'http://127.0.0.1:22300',
          'background': 'minimal',
          'character_motion': false,
          'messages': [],
        })));

    final api = _StubApi();
    var restored = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1320, 900), disableAnimations: true),
        child: Workbench(
          stateFile: stateFile,
          apiOverride: api,
          connectOnStart: false,
          onHistoryRestored: () => restored = true,
        ),
      ),
    ));
    for (var i = 0; i < 50 && !restored; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    await tester.tap(find.textContaining('模拟器/游戏'));
    await tester.pumpAndSettle();

    expect(find.text('多开模拟器与阴阳师游戏管理'), findsOneWidget);
    expect(find.text('tomoe1'), findsOneWidget);
    expect(find.text('tomoe2'), findsOneWidget);
    expect(find.text('拉起模拟器并开游戏'), findsOneWidget);

    await tester.tap(find.text('拉起模拟器并开游戏'));
    await tester.pumpAndSettle();

    expect(api.ensuredTargets, ['tomoe2']);
    expect(find.textContaining('新拉起模拟器 1 个'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    api.close();
    await tester.runAsync(() => folder.delete(recursive: true));
  });

  testWidgets('top bar restart service button confirms and invokes ModelLauncher.restartStack', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-restart-ui-test-'));
    final stateFile = File('${folder!.path}/state.json');
    await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
          'base': 'http://127.0.0.1:22300',
          'background': 'minimal',
          'character_motion': false,
          'messages': [],
        })));

    var restartCalled = false;
    ModelLauncher.restartStackOverride = (
      api, {
      String? aiDir,
      bool restartChat = true,
      Duration timeout = const Duration(seconds: 35),
      void Function(String status)? onProgress,
    }) async {
      restartCalled = true;
      onProgress?.call('正在停止旧 Tomoe AI 服务…');
      return const TomoeAiLaunchReport(
        aiDir: 'F:/tomoe-ai',
        controlOnline: true,
        chatOnline: true,
        controlStarted: true,
        chatStarted: true,
        message: 'Tomoe AI 服务已重启就绪（控制端已在线 · 对话网关已在线，未自动运行游戏任务）',
      );
    };

    final api = _StubApi();
    var restored = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1360, 900), disableAnimations: true),
        child: Workbench(
          stateFile: stateFile,
          apiOverride: api,
          connectOnStart: false,
          onHistoryRestored: () => restored = true,
        ),
      ),
    ));
    for (var i = 0; i < 50 && !restored; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    final restartBtn = find.byKey(const ValueKey('restart_tomoe_ai_button'));
    expect(restartBtn, findsOneWidget);
    await tester.tap(restartBtn);
    await tester.pumpAndSettle();

    expect(find.text('重启 Tomoe AI 服务'), findsOneWidget);
    await tester.tap(find.text('确认重启'));
    await tester.pumpAndSettle();

    expect(restartCalled, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    api.close();
    await tester.runAsync(() => folder.delete(recursive: true));
  });
}

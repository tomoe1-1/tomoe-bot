import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/emulator_manager_dialog.dart';
import 'package:tomoe_bot/multi_window_deck.dart';

class _MultiWindowMockApi extends BotApi {
  _MultiWindowMockApi() : super('http://127.0.0.1:22300');

  final List<String> calls = [];
  final List<Map<String, dynamic>?> bodies = [];

  List<Map<String, dynamic>> mockInstances = [
    {
      'profile': 'tomoe1',
      'name': 'tomoe1',
      'provider': 'mumu',
      'vm_index': '0',
      'serial': '127.0.0.1:16384',
      'emulator_running': true,
      'adb_online': true,
      'game_state': 'foreground',
      'resolution': '1280x720',
      'resolution_ok': true,
      'source': 'mumu',
    },
    {
      'profile': 'ld-0',
      'name': '雷电0号',
      'provider': 'ldplayer',
      'vm_index': '0',
      'serial': 'emulator-5554',
      'emulator_running': true,
      'adb_online': true,
      'game_state': 'foreground',
      'resolution': '960x540',
      'resolution_ok': false,
      'source': 'ldplayer',
    },
  ];

  @override
  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) async {
    calls.add(path);
    bodies.add(body);
    if (path.startsWith('emulators?')) {
      return {'ok': true, 'instances': mockInstances};
    }
    if (path == 'emulators/profiles' && body != null) {
      mockInstances = [
        ...mockInstances,
        {
          'profile': body['profile'],
          'name': body['label'] ?? body['profile'],
          'provider': body['provider'] ?? 'adb',
          'serial': body['serial'],
          'emulator_running': false,
          'adb_online': false,
          'game_state': 'emulator_offline',
          'source': 'profile',
        },
      ];
      return {'ok': true, 'profile': body['profile'], 'instances': mockInstances};
    }
    if (path == 'goals/batch/resume') {
      final profs = (body?['profiles'] as List? ?? []).map((e) => '$e').toList();
      return {
        'ok': true,
        'started_count': profs.length,
        'started': [for (final p in profs) {'profile': p, 'state': 'running'}],
        'errors': <String, dynamic>{},
      };
    }
    if (path == 'goals/batch/pause') {
      return {'ok': true, 'paused_count': 1, 'stopped_run_ids': ['run-1']};
    }
    return {'ok': true};
  }
}

void main() {
  testWidgets('MultiWindowGoalDeck renders multi-provider cards, requires confirmation for batch resume, and supports emergency pause all',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _MultiWindowMockApi();
    var mutated = 0;
    String focused = 'tomoe1';

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MultiWindowGoalDeck(
              api: api,
              activeProfile: focused,
              emulatorInstances: api.mockInstances,
              allGoals: {
                'tomoe1': {
                  'id': 'g-1',
                  'config': 'tomoe1',
                  'name': '日常队列1',
                  'state': 'paused',
                  'steps': ['DailyTrifles', 'AreaBoss'],
                  'index': 0,
                  'reason': '目标已保存；等待确认',
                },
                'ld-0': {
                  'id': 'g-2',
                  'config': 'ld-0',
                  'name': '雷电日常',
                  'state': 'paused',
                  'steps': ['AreaBoss'],
                  'index': 0,
                  'reason': '目标已保存；等待确认',
                },
              },
              devices: const {},
              schedulerProfiles: const ['tomoe1', 'ld-0'],
              maxConcurrentRuns: 4,
              onSelectProfile: (p) => focused = p,
              onOpenEmulatorManager: () {},
              onGoalsMutated: () => mutated++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('多开窗口并行总控台'), findsOneWidget);
    expect(find.text('MuMu'), findsOneWidget);
    expect(find.text('雷电'), findsOneWidget);
    expect(find.textContaining('建议1280×720'), findsOneWidget);

    // Open batch resume dialog, cancel first -> zero resume API calls
    await tester.tap(find.text('批量并行启动 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('批量并行启动多窗口目标'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(api.calls.contains('goals/batch/resume'), false);

    // Open batch resume dialog again and explicitly confirm
    await tester.tap(find.text('批量并行启动 (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认并行启动 (2 窗口)'));
    await tester.pumpAndSettle();

    final resumeIdx = api.calls.indexOf('goals/batch/resume');
    expect(resumeIdx, greaterThanOrEqualTo(0));
    expect(api.bodies[resumeIdx]?['confirm_execution'], true);
    expect((api.bodies[resumeIdx]?['profiles'] as List).length, 2);
    expect(mutated, greaterThanOrEqualTo(1));

    // Emergency pause all
    await tester.tap(find.text('全部紧急暂停'));
    await tester.pumpAndSettle();
    expect(api.calls.contains('goals/batch/pause'), true);

    await tester.pumpWidget(const SizedBox());
    api.close();
  });

  testWidgets('EmulatorManagerDialog supports manual ADB / LDPlayer binding', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _MultiWindowMockApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showEmulatorManagerDialog(
                context,
                api: api,
                activeProfile: 'tomoe1',
                initialInstances: api.mockInstances,
                onSelectProfile: (_) {},
                onSummaryUpdated: (_) {},
              ),
              child: const Text('OPEN'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.textContaining('MuMu / 雷电 / ADB'), findsOneWidget);
    await tester.tap(find.text('手动绑定设备'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '实例名（如 ld-0 / tomoe3）'), 'adb-custom1');
    await tester.enterText(
      find.widgetWithText(TextField, 'ADB 序列号（如 emulator-5554 / 127.0.0.1:5555）'),
      '127.0.0.1:62001',
    );
    await tester.tap(find.text('保存绑定'));
    await tester.pumpAndSettle();

    final saveIdx = api.calls.indexOf('emulators/profiles');
    expect(saveIdx, greaterThanOrEqualTo(0));
    expect(api.bodies[saveIdx]?['profile'], 'adb-custom1');
    expect(api.bodies[saveIdx]?['serial'], '127.0.0.1:62001');
    expect(find.textContaining('已保存设备绑定：adb-custom1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    api.close();
  });
}

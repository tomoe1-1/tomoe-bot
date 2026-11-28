import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/main.dart';
import 'package:tomoe_bot/oasx_scheduler.dart';
import 'package:tomoe_bot/plans.dart';

class _OasxMockApi extends BotApi {
  _OasxMockApi({
    this.remoteFlows = const [],
    this.remoteTimers = const [],
    this.remoteWorkflows = const [],
  }) : super('http://127.0.0.1:22300');
  final calls = <String>[];
  final List<Map<String, dynamic>> remoteFlows;
  final List<Map<String, dynamic>> remoteTimers;
  final List<Map<String, dynamic>> remoteWorkflows;

  @override
  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) async {
    calls.add(path);
    if (path == 'goals/current') return {'goal': null, 'device': {'state': 'free'}};
    if (path == 'goals/prepare') {
      return {
        'goal': {
          'id': 'g-oasx',
          'name': body?['text'] ?? '队列任务',
          'steps': body?['steps'] ?? ['DailyTrifles'],
          'index': 0,
          'state': 'paused',
          'reason': '目标已保存',
        },
      };
    }
    if (path == 'schedules') {
      return {'enabled': false, 'flows': remoteFlows, 'timers': remoteTimers};
    }
    if (path.startsWith('schedules/enabled')) {
      return {'enabled': path.contains('true')};
    }
    if (path == 'automation') {
      return {'workflows': remoteWorkflows, 'schedules': []};
    }
    if (path == 'workflows') {
      return {
        'id': 'new99999',
        'name': body?['instruction'] ?? '',
        'steps': ['AreaBoss'],
        'status': 'executable_tasks',
      };
    }
    return {'ok': true};
  }
}

void main() {
  test('OasxSchedulerController computes running, pending, waiting and next task like OASX', () {
    final now = DateTime(2026, 11, 25, 19, 50, 0);
    final ctrl = OasxSchedulerController();
    // Make AreaBoss due now (pending), DailyTrifles waiting at 20:00.
    for (final cfg in ctrl.currentProfile.tasks.values) {
      cfg.enabled = false;
    }
    ctrl.currentProfile.configFor('AreaBoss', now: now)
      ..enabled = true
      ..nextRun = now.subtract(const Duration(minutes: 5));
    ctrl.currentProfile.configFor('DailyTrifles', now: now)
      ..enabled = true
      ..nextRun = DateTime(2026, 11, 25, 20, 0, 0);

    final idleSnap = ctrl.snapshotFor(now: now);
    expect(idleSnap.currentTaskText, '暂无运行任务');
    expect(idleSnap.nextTaskText, '地域鬼王');
    expect(idleSnap.nextTaskIsPending, isTrue);
    expect(idleSnap.pendingTasks.map((e) => e.taskId), ['AreaBoss']);
    expect(idleSnap.waitingTasks.map((e) => e.taskId), ['DailyTrifles']);

    // When AreaBoss is actively running, Current Task = 地域鬼王 and Next Task advances to 每日琐事 20:00:00!
    final runningSnap = ctrl.snapshotFor(
      now: now,
      status: {
        'runs': [
          {'id': 'r1', 'task': 'AreaBoss', 'name': '地域鬼王', 'config': 'tomoe1', 'status': 'running', 'stats': {'actions': 4}},
        ],
      },
    );
    expect(runningSnap.currentTaskText, '地域鬼王');
    expect(runningSnap.nextTaskText, '每日琐事 20:00:00');
    expect(runningSnap.nextTaskIsPending, isFalse);

    ctrl.dispose();
  });

  testWidgets('Workbench removes clutter buttons in Task Center, shows OASX status strip, and hides strip on Run Logs', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-oasx-ui-')))!;
    final stateFile = File('${folder.path}/state.json');
    await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
          'base': 'http://127.0.0.1:22300',
          'background': 'minimal',
          'character_motion': false,
          'messages': [],
        })));

    final api = _OasxMockApi();
    var restored = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1360, 920), disableAnimations: true),
        child: Workbench(
          stateFile: stateFile,
          apiOverride: api,
          connectOnStart: false,
          onHistoryRestored: () => restored = true,
        ),
      ),
    ));
    for (var i = 0; i < 40 && !restored; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    // Top bar on chat view shows OASX Current Task & Next Task, NOT legacy clutter chips.
    expect(find.text('当前任务：'), findsOneWidget);
    expect(find.text('下个任务：'), findsOneWidget);
    expect(find.text('人工页面说明'), findsNothing);
    expect(find.textContaining('历史目标'), findsNothing);

    // Navigate to 任务中心: verify the 3 removed buttons are gone while core buttons remain.
    await tester.tap(find.text('任务中心'));
    await tester.pump();
    expect(find.text('保存所选目标（不执行）'), findsOneWidget);
    expect(find.text('载入全部已支持任务（不执行）'), findsOneWidget);
    expect(find.text('离线干跑回放'), findsNothing);
    expect(find.text('载入日常步骤（不执行）'), findsNothing);
    expect(find.text('学：教流程'), findsNothing);

    // Navigate to 运行记录: top status bar must be completely hidden above log view.
    await tester.tap(find.text('运行记录'));
    await tester.pump();
    expect(find.text('后端运行与操作记录'), findsOneWidget);
    expect(find.text('当前任务：'), findsNothing);
    expect(find.text('下个任务：'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    api.close();
    await tester.runAsync(() => folder.delete(recursive: true));
  });

  testWidgets('Plans renders OASX-style overview, task catalog parameter editor, and flow chains', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasxMockApi();
    final scheduler = OasxSchedulerController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Plans(
          api: api,
          tasks: const [
            {'task': 'AreaBoss', 'name': '地域鬼王', 'group': '日常任务', 'supported': true},
            {'task': 'KekkaiUtilize', 'name': '结界蹭卡', 'group': '阴阳寮', 'supported': true},
          ],
          scheduler: scheduler,
          active: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // OASX instance list + Overview controls
    expect(find.text('配置实例'), findsOneWidget);
    expect(find.text('tomoe1'), findsWidgets);
    expect(find.text('tomoe2'), findsOneWidget);
    expect(find.text('全部立即执行'), findsOneWidget);
    expect(find.text('全部立即等待'), findsOneWidget);
    expect(find.text('失败任务（0）'), findsOneWidget);
    expect(find.text('暂无失败任务'), findsOneWidget);

    // Switch to Task Catalog & open Scheduler parameter panel
    await tester.tap(find.text('任务管理与定时设置'));
    await tester.pumpAndSettle();
    expect(find.text('日常任务'), findsOneWidget);
    await tester.tap(find.text('地域鬼王'));
    await tester.pumpAndSettle();
    expect(find.text('调度器 (Scheduler)'), findsOneWidget);
    expect(find.text('启用该功能'), findsOneWidget);
    expect(find.text('保存参数'), findsOneWidget);
    await tester.tap(find.text('保存参数'));
    await tester.pumpAndSettle();

    // Switch to Flow chains & Timers tab
    await tester.tap(find.text('流程编排与定时触发'));
    await tester.pumpAndSettle();
    expect(find.text('定时触发计划'), findsOneWidget);
    expect(find.text('预设任务流程链'), findsOneWidget);
    expect(find.text('日常收菜全链'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    scheduler.dispose();
    api.close();
  });

  test('OasxSchedulerController supports full flow/profile CRUD and tombstones prevent resurrection', () async {
    final folder = await Directory.systemTemp.createTemp('tomoe-oasx-crud-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/oasx-scheduler.json');

    final remoteSchedules = {
      'enabled': false,
      'flows': [
        {
          'id': 'native_short_stop',
          'name': '独立开战即停短跑',
          'tasks': ['Exploration', 'Orochi', 'Hunt'],
          'profiles': ['tomoe1', 'tomoe2'],
          'note': 'De-OAS night-3 native prefer/stop path',
        },
        {
          'id': 'deoas_force_proof',
          'name': 'De-OAS force_once 短证',
          'tasks': ['KekkaiUtilize'],
          'profiles': ['tomoe1', 'tomoe2'],
          'note': 'night-18 proof',
        },
      ],
      'timers': [
        {'id': 't_morning', 'cron': '0 8 * * *', 'flow': 'daily_chain', 'enabled': false},
      ],
    };
    final remoteAuto = {
      'workflows': [
        {
          'id': '43f28bc3',
          'name': '以后先做地域鬼王，再做结界蹭卡',
          'steps': ['AreaBoss', 'KekkaiUtilize'],
          'status': 'executable_tasks',
        },
      ],
    };

    final ctrl = OasxSchedulerController(storageFile: file);
    ctrl.mergeRemoteData(nativeSchedules: remoteSchedules, automation: remoteAuto);
    expect(ctrl.flows.any((f) => f.id == 'native_short_stop'), isTrue);
    expect(ctrl.flows.any((f) => f.id == 'deoas_force_proof'), isTrue);
    expect(ctrl.flows.any((f) => f.id == 'wf_43f28bc3'), isTrue);

    // Delete built-in, remote schedule, and remote automation flows, and verify Undo works.
    final deletedDaily = ctrl.deleteFlow('daily_chain');
    expect(deletedDaily.flow?.id, 'daily_chain');
    expect(ctrl.flows.any((f) => f.id == 'daily_chain'), isFalse);
    expect(ctrl.timers.any((t) => t.id == 't_morning'), isFalse);

    ctrl.restoreDeletedFlow(
      deletedDaily.flow!,
      index: deletedDaily.index,
      removedTimers: deletedDaily.removedTimers,
    );
    expect(ctrl.flows.any((f) => f.id == 'daily_chain'), isTrue);
    expect(ctrl.timers.any((t) => t.id == 't_morning'), isTrue);

    // Delete ALL flows and timers, verify sync does not resurrect any of them.
    for (final id in ctrl.flows.map((f) => f.id).toList()) {
      ctrl.deleteFlow(id);
    }
    for (final id in ctrl.timers.map((t) => t.id).toList()) {
      ctrl.deleteTimer(id);
    }
    expect(ctrl.flows, isEmpty);
    expect(ctrl.timers, isEmpty);

    ctrl.mergeRemoteData(nativeSchedules: remoteSchedules, automation: remoteAuto);
    expect(ctrl.flows, isEmpty);
    expect(ctrl.timers, isEmpty);

    // Rebinding newly created custom flow avoids duplicate when remote sync runs.
    final customFlow = FlowPresetModel(
      id: 'flow_local_1',
      name: '我的定制链',
      tasks: ['AreaBoss'],
      note: '自定义备注',
    );
    ctrl.upsertFlow(customFlow);
    ctrl.rebindFlowId('flow_local_1', 'wf_new99999');
    ctrl.mergeRemoteData(automation: {
      'workflows': [
        {'id': 'new99999', 'name': '地域鬼王', 'steps': ['AreaBoss'], 'status': 'executable_tasks'},
      ],
    });
    expect(ctrl.flows.length, 1);
    expect(ctrl.flows.single.id, 'wf_new99999');
    expect(ctrl.flows.single.name, '我的定制链');

    // Profile CRUD: add blank, rename primary, delete all down to 0 cleanly.
    expect(ctrl.addProfile('小号A', copyFrom: null, scheduleRule: 'fifo'), isTrue);
    expect(ctrl.activeProfile, '小号A');
    expect(ctrl.currentProfile.scheduleRule, 'fifo');

    expect(ctrl.renameProfile('tomoe1', '主号', scheduleRule: 'priority'), isTrue);
    expect(ctrl.profiles.keys.first, '主号');
    expect(ctrl.profiles['主号']!.scheduleRule, 'priority');

    for (final p in ctrl.profiles.keys.toList()) {
      expect(ctrl.deleteProfile(p), isTrue);
    }
    expect(ctrl.profiles, isEmpty);
    expect(ctrl.activeProfile, isEmpty);
    final emptySnap = ctrl.snapshotFor();
    expect(emptySnap.profileName, '未配置实例');
    expect(emptySnap.stateLabel, '未配置');

    // Delete custom flow too so persisted flows is empty, then restore into fresh controller.
    ctrl.deleteFlow('wf_new99999');
    await ctrl.persist();
    ctrl.dispose();

    final restored = OasxSchedulerController(storageFile: file);
    await restored.restore();
    expect(restored.profiles, isEmpty);
    expect(restored.flows, isEmpty);
    expect(restored.timers, isEmpty);
    restored.mergeRemoteData(nativeSchedules: remoteSchedules, automation: remoteAuto);
    expect(restored.flows, isEmpty);
    expect(restored.timers, isEmpty);
    restored.dispose();
  });

  testWidgets('Plans allows editing and deleting all flows and all config instances', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasxMockApi(
      remoteFlows: const [
        {
          'id': 'native_short_stop',
          'name': '独立开战即停短跑',
          'tasks': ['Exploration', 'Orochi', 'Hunt'],
          'profiles': ['tomoe1', 'tomoe2'],
          'note': 'De-OAS night-3 native prefer/stop path',
        },
        {
          'id': 'deoas_force_proof',
          'name': 'De-OAS force_once 短证',
          'tasks': ['KekkaiUtilize'],
          'profiles': ['tomoe1', 'tomoe2'],
          'note': 'night-18 proof',
        },
      ],
      remoteTimers: const [
        {'id': 't_deoas', 'cron': '30 23 * * *', 'flow': 'deoas_force_proof', 'enabled': false},
      ],
      remoteWorkflows: const [
        {
          'id': '43f28bc3',
          'name': '以后先做地域鬼王，再做结界蹭卡',
          'steps': ['AreaBoss', 'KekkaiUtilize'],
          'status': 'executable_tasks',
        },
      ],
    );
    final scheduler = OasxSchedulerController();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Plans(
          api: api,
          tasks: const [
            {'task': 'AreaBoss', 'name': '地域鬼王', 'group': '日常任务', 'supported': true},
            {'task': 'KekkaiUtilize', 'name': '结界蹭卡', 'group': '阴阳寮', 'supported': true},
            {'task': 'Exploration', 'name': '探索', 'group': '肝帝专属', 'supported': true},
            {'task': 'Orochi', 'name': '八岐大蛇', 'group': '御魂副本', 'supported': true},
            {'task': 'Hunt', 'name': '狩猎战', 'group': '阴阳寮', 'supported': true},
          ],
          scheduler: scheduler,
          active: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 1. Every config instance shows edit and delete buttons.
    expect(find.byTooltip('编辑/重命名实例'), findsNWidgets(2));
    expect(find.byTooltip('删除实例'), findsNWidgets(2));

    // Rename tomoe1 -> 主号
    await tester.tap(find.byTooltip('编辑/重命名实例').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '主号');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(scheduler.profiles.containsKey('主号'), isTrue);
    expect(scheduler.profiles.containsKey('tomoe1'), isFalse);

    // Delete both instances down to 0 and verify empty state renders cleanly.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('删除实例').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
    }
    expect(scheduler.profiles, isEmpty);
    expect(find.text('暂无配置实例'), findsWidgets);
    expect(find.text('新建配置实例'), findsWidgets);

    // Create a brand new instance from empty state.
    await tester.tap(find.text('新建实例'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '新实例1');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(scheduler.profiles.containsKey('新实例1'), isTrue);

    // 2. Switch to Flows tab: ALL flows (default + De-OAS remote + custom workflow) must have delete buttons.
    await tester.tap(find.text('流程编排与定时触发'));
    await tester.pumpAndSettle();

    expect(scheduler.flows.length, 7);
    final deoasCard = find.text('De-OAS force_once 短证');
    await tester.scrollUntilVisible(deoasCard, 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(deoasCard, findsOneWidget);

    // Every visible flow card has matching edit & delete buttons.
    expect(find.byTooltip('删除流程').evaluate().length, find.byTooltip('编辑流程').evaluate().length);

    // Delete the De-OAS flow via its delete icon, verify it disappears & does not return on refresh.
    final deoasRow = find.ancestor(of: deoasCard, matching: find.byType(Row)).first;
    final deoasDeleteBtn = find.descendant(of: deoasRow, matching: find.byTooltip('删除流程'));
    await tester.tap(deoasDeleteBtn);
    await tester.pumpAndSettle();
    expect(scheduler.flows.any((f) => f.id == 'deoas_force_proof'), isFalse);
    expect(find.text('撤销'), findsOneWidget);

    // Trigger remote sync -> deleted flow and its associated timer must NOT resurrect.
    await tester.tap(find.byTooltip('同步调度状态'));
    await tester.pumpAndSettle();
    expect(scheduler.flows.any((f) => f.id == 'deoas_force_proof'), isFalse);
    expect(scheduler.timers.any((t) => t.id == 't_deoas'), isFalse);

    await tester.pumpWidget(const SizedBox());
    scheduler.dispose();
    api.close();
  });
}

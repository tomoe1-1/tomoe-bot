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
  final runCalls = <Map<String, dynamic>>[];
  final stopCalls = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> remoteFlows;
  final List<Map<String, dynamic>> remoteTimers;
  final List<Map<String, dynamic>> remoteWorkflows;
  int _runSeq = 0;

  @override
  Future<Map<String, dynamic>> request(String path, [Map<String, dynamic>? data]) async {
    if (path == '/game/run' && data != null) {
      _runSeq++;
      runCalls.add(Map<String, dynamic>.from(data));
      return {
        'id': 'run_mock_$_runSeq',
        'task': data['task'],
        'config': data['config'] ?? 'tomoe1',
        'status': 'running',
        'stats': {'actions': 0},
      };
    }
    if (path == '/game/stop' && data != null) {
      stopCalls.add(Map<String, dynamic>.from(data));
      return {'stopped': ['run_mock_$_runSeq'], 'config': data['config']};
    }
    if (path == '/game/status') {
      return {'runs': []};
    }
    return {'ok': true};
  }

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
    expect(ctrl.profiles, isEmpty);
    ctrl.addProfile('mumu-0');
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
          {'id': 'r1', 'task': 'AreaBoss', 'name': '地域鬼王', 'config': 'mumu-0', 'status': 'running', 'stats': {'actions': 4}},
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
    final schedFile = File('${folder.path}/oasx-scheduler.json');
    await tester.runAsync(() => schedFile.writeAsString(jsonEncode({
          'version': 1,
          'active_profile': 'mumu-0',
          'profiles': {
            'mumu-0': ScriptProfileSchedule.seed('mumu-0').toJson(),
          },
          'flows': [],
          'timers': [],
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
    final scheduler = OasxSchedulerController()
      ..addProfile('mumu-0')
      ..addProfile('mumu-1')
      ..selectProfile('mumu-0');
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
    expect(find.text('mumu-0'), findsWidgets);
    expect(find.text('mumu-1'), findsOneWidget);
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
    expect(ctrl.addProfile('mumu-0', copyFrom: null, scheduleRule: 'filter'), isTrue);
    expect(ctrl.addProfile('小号A', copyFrom: null, scheduleRule: 'fifo'), isTrue);
    expect(ctrl.activeProfile, '小号A');
    expect(ctrl.currentProfile.scheduleRule, 'fifo');

    expect(ctrl.renameProfile('mumu-0', '主号', scheduleRule: 'priority'), isTrue);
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
    final scheduler = OasxSchedulerController()
      ..addProfile('mumu-0')
      ..addProfile('mumu-1')
      ..selectProfile('mumu-0');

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

    // Rename mumu-0 -> 主号
    await tester.tap(find.byTooltip('编辑/重命名实例').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '主号');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(scheduler.profiles.containsKey('主号'), isTrue);
    expect(scheduler.profiles.containsKey('mumu-0'), isFalse);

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

  test('KekkaiActivation schedules by card duration and KekkaiUtilize schedules by 6h foster timer', () {
    final now = DateTime(2026, 12, 3, 0, 15, 0);
    final ctrl = OasxSchedulerController()
      ..addProfile('mumu-0')
      ..addProfile('mumu-1')
      ..selectProfile('mumu-0');

    // 1. Defaults: KekkaiActivation no longer hardcodes daily 08:00:00; KekkaiUtilize is 6h interval.
    final kaDef = TaskScheduleConfig.defaultFor('KekkaiActivation', now: now);
    final kuDef = TaskScheduleConfig.defaultFor('KekkaiUtilize', now: now);
    expect(kaDef.serverUpdate, '');
    expect(kuDef.successInterval, '00 06:00:00');
    expect(kuDef.serverUpdate, '');

    // 2. Legacy migration: persisted KekkaiActivation with default 08:00:00 clears serverUpdate automatically.
    final migrated = TaskScheduleConfig.fromJson(
      'KekkaiActivation',
      {'enabled': true, 'next_run': '2026-12-03 08:00:00', 'server_update': '08:00:00'},
      now: now,
    );
    expect(migrated.serverUpdate, '');

    // 3. Sync from finished run receipts sets exact card remaining time (26h15m) & 6h foster timer.
    final finishedAt = DateTime(2026, 12, 3, 1, 0, 0);
    final finishedEpoch = finishedAt.millisecondsSinceEpoch / 1000.0;
    final changed = ctrl.syncFromRunReceipts([
      {
        'id': 'run_ka_1',
        'task': 'KekkaiActivation',
        'config': 'mumu-0',
        'status': 'finished',
        'finished': finishedEpoch,
        'stats': {
          'ka_card_res_time': '26:15:00',
          'ka_card_res_seconds': 26 * 3600 + 15 * 60,
        },
      },
      {
        'id': 'run_ku_1',
        'task': 'KekkaiUtilize',
        'config': 'mumu-0',
        'status': 'finished',
        'finished': finishedEpoch,
        'stats': {
          'ku_res_time': '5:59:59',
          'ku_res_seconds': 5 * 3600 + 59 * 60 + 59,
          'ku_best_card_type': '斗鱼',
          'ku_best_card_value': 151,
        },
      },
    ]);
    expect(changed, isTrue);

    final kaCfg = ctrl.profiles['mumu-0']!.configFor('KekkaiActivation');
    final kuCfg = ctrl.profiles['mumu-0']!.configFor('KekkaiUtilize');
    expect(kaCfg.nextRun, finishedAt.add(const Duration(hours: 26, minutes: 15)));
    expect(kaCfg.scheduleHint, contains('26:15:00'));
    expect(kuCfg.nextRun, finishedAt.add(const Duration(hours: 5, minutes: 59, seconds: 59)));
    expect(kuCfg.scheduleHint, contains('每6小时'));
    expect(kuCfg.scheduleHint, contains('斗鱼 151'));

    // 4. Manual override is NOT overwritten when the same run receipt is polled again.
    final manualNext = DateTime(2026, 12, 4, 12, 0, 0);
    ctrl.setTaskNextRun('KekkaiActivation', manualNext);
    final secondSync = ctrl.syncFromRunReceipts([
      {
        'id': 'run_ka_1',
        'task': 'KekkaiActivation',
        'config': 'mumu-0',
        'status': 'finished',
        'finished': finishedEpoch,
        'stats': {'ka_card_res_seconds': 26 * 3600 + 15 * 60},
      },
    ]);
    expect(secondSync, isFalse);
    expect(ctrl.profiles['mumu-0']!.configFor('KekkaiActivation').nextRun, manualNext);

    // 4b. Idle backoff receipts (Delegation nothing_to_do) push nextRun out 8h for any task;
    //     receipts without a backoff_* source keep the normal fixed interval behaviour.
    final backoffTarget = DateTime.parse('2026-12-03T09:00:00+08:00').toLocal();
    final idleSync = ctrl.syncFromRunReceipts([
      {
        'id': 'run_dg_idle',
        'task': 'Delegation',
        'config': 'mumu-0',
        'status': 'finished',
        'finished': finishedEpoch,
        'stats': {
          'reason': 'nothing_to_do',
          'next_run_source': 'backoff_delegation_idle_8h',
          'recommended_next_run': '2026-12-03T09:00:00+08:00',
        },
      },
      {
        'id': 'run_rr_ok',
        'task': 'RealmRaid',
        'config': 'mumu-0',
        'status': 'finished',
        'finished': finishedEpoch,
        'stats': {'reason': 'battle_settled', 'recommended_next_run': '2026-12-09T09:00:00+08:00'},
      },
    ]);
    expect(idleSync, isTrue);
    final dgCfg = ctrl.profiles['mumu-0']!.configFor('Delegation');
    expect(dgCfg.nextRun.difference(backoffTarget).inMinutes.abs() <= 1, isTrue);
    expect(dgCfg.scheduleHint, contains('委派无事可做'));
    expect(dgCfg.lastSyncedRunId, 'run_dg_idle');
    expect(ctrl.profiles['mumu-0']!.configFor('RealmRaid').lastSyncedRunId, isNot('run_rr_ok'));

    // 5. mergeRemoteData ingests persisted backend dynamic_next_runs across restarts.
    ctrl.mergeRemoteData(nativeSchedules: {
      'enabled': false,
      'dynamic_next_runs': {
        'mumu-1': {
          'KekkaiActivation': {
            'run_id': 'run_ka_remote',
            'next_run': '2026-12-04 03:30:00',
            'remaining_text': '18:00:00',
            'source': 'card_remaining_time',
          },
        },
      },
    });
    final ka2 = ctrl.profiles['mumu-1']!.configFor('KekkaiActivation');
    expect(ka2.nextRun, DateTime(2026, 12, 4, 3, 30, 0));
    expect(ka2.scheduleHint, contains('18:00:00'));

    ctrl.dispose();
  });

  test('bulkQuickRunAll queues all enabled tasks immediately, reconcile advances queue, and restore keeps power off', () async {
    final folder = await Directory.systemTemp.createTemp('tomoe-oasx-live-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/oasx-scheduler.json');
    final now = DateTime(2026, 12, 3, 10, 0, 0);

    final ctrl = OasxSchedulerController(storageFile: file);
    ctrl.addProfile('mumu-1');
    ctrl.selectProfile('mumu-1');
    for (final cfg in ctrl.currentProfile.tasks.values) {
      cfg.enabled = false;
    }
    for (final tid in const ['AreaBoss', 'DailyTrifles', 'WantedQuests', 'Pets', 'Delegation']) {
      ctrl.currentProfile.configFor(tid, now: now)
        ..enabled = true
        ..nextRun = now.add(const Duration(hours: 2));
    }

    // All 5 enabled tasks must enter pending immediately (0 left in waiting).
    final queued = ctrl.bulkQuickRunAll(profileName: 'mumu-1', now: now);
    expect(queued, 5);
    final snapAll = ctrl.snapshotFor(profileName: 'mumu-1', now: now);
    expect(snapAll.pendingTasks.length, 5);
    expect(snapAll.waitingTasks, isEmpty);

    // Turning power on lets pickNextDueTask choose the first task in filter order.
    ctrl.setPower('mumu-1', true);
    final first = ctrl.pickNextDueTask('mumu-1', now: now);
    expect(first?.taskId, 'DailyTrifles');

    // Recording dispatch puts it in running; subsequent pick returns null while active.
    ctrl.recordDispatchedRun('mumu-1', 'DailyTrifles', 'run_1', now: now);
    expect(ctrl.pickNextDueTask('mumu-1', now: now), isNull);
    final runningSnap = ctrl.snapshotFor(profileName: 'mumu-1', now: now);
    expect(runningSnap.runningTask?.taskId, 'DailyTrifles');
    expect(runningSnap.stateLabel, '调度运行中');

    // When run_1 finishes, reconcile advances DailyTrifles to waiting and picks AreaBoss next!
    final settled = ctrl.reconcileWithRuns([
      {'id': 'run_1', 'task': 'DailyTrifles', 'config': 'mumu-1', 'status': 'done'},
    ], now: now.add(const Duration(minutes: 1)));
    expect(settled, ['mumu-1']);
    expect(ctrl.profiles['mumu-1']!.configFor('DailyTrifles').nextRun.isAfter(now.add(const Duration(minutes: 1))), isTrue);
    final second = ctrl.pickNextDueTask('mumu-1', now: now.add(const Duration(minutes: 1)));
    expect(second?.taskId, 'AreaBoss');

    // When a run ends with 'stopped', powerEnabled automatically pauses to prevent immediate replay.
    ctrl.recordDispatchedRun('mumu-1', 'AreaBoss', 'run_2', now: now.add(const Duration(minutes: 1)));
    ctrl.reconcileWithRuns([
      {'id': 'run_2', 'task': 'AreaBoss', 'config': 'mumu-1', 'status': 'stopped'},
    ], now: now.add(const Duration(minutes: 2)));
    expect(ctrl.profiles['mumu-1']!.powerEnabled, isFalse);

    // Persist with powerEnabled=true, then restore into fresh controller -> safety gate resets powerEnabled=false!
    ctrl.setPower('mumu-1', true);
    await ctrl.persist();
    ctrl.dispose();

    final restored = OasxSchedulerController(storageFile: file);
    await restored.restore();
    expect(restored.profiles['mumu-1']!.powerEnabled, isFalse);
    restored.dispose();
  });

  testWidgets('Plans Option A executes directly on active profile without jumping to Task Center', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasxMockApi();
    final scheduler = OasxSchedulerController()
      ..addProfile('mumu-1')
      ..selectProfile('mumu-1');
    final future = DateTime.now().add(const Duration(hours: 2));
    for (final cfg in scheduler.currentProfile.tasks.values) {
      cfg.enabled = false;
    }
    scheduler.currentProfile.configFor('AreaBoss')
      ..enabled = true
      ..nextRun = future;
    scheduler.currentProfile.configFor('DailyTrifles')
      ..enabled = true
      ..nextRun = future;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Plans(
          api: api,
          tasks: const [
            {'task': 'DailyTrifles', 'name': '每日琐事', 'group': '日常任务', 'supported': true},
            {'task': 'AreaBoss', 'name': '地域鬼王', 'group': '日常任务', 'supported': true},
          ],
          scheduler: scheduler,
          active: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Legacy "派发队列至任务中心" button is completely removed.
    expect(find.text('派发队列至任务中心'), findsNothing);
    expect(find.text('全部立即执行'), findsOneWidget);
    expect(find.text('启动调度'), findsOneWidget);

    // Clicking "全部立即执行" queues all enabled tasks AND immediately dispatches on mumu-1 (no goals/prepare!).
    await tester.tap(find.text('全部立即执行'));
    await tester.pumpAndSettle();
    expect(scheduler.profiles['mumu-1']!.powerEnabled, isTrue);
    expect(api.calls.contains('goals/prepare'), isFalse);
    expect(api.runCalls.length, 1);
    expect(api.runCalls.single['task'], 'DailyTrifles');
    expect(api.runCalls.single['config'], 'mumu-1');
    expect(api.runCalls.single['confirm_execution'], isTrue);
    expect(find.text('停止调度'), findsOneWidget);

    // Clicking "停止调度" stops scheduler power AND requests backend stopTask on mumu-1.
    await tester.tap(find.text('停止调度'));
    await tester.pumpAndSettle();
    expect(scheduler.profiles['mumu-1']!.powerEnabled, isFalse);
    expect(api.stopCalls.length, 1);
    expect(api.stopCalls.single['task'], 'DailyTrifles');
    expect(api.stopCalls.single['config'], 'mumu-1');

    // Per-row ⚡ executes directly without preparing a Task Center goal.
    await tester.tap(find.byTooltip('立即执行此任务').first);
    await tester.pumpAndSettle();
    expect(api.calls.contains('goals/prepare'), isFalse);
    expect(api.runCalls.length, 2);
    expect(api.runCalls.last['config'], 'mumu-1');

    await tester.pumpWidget(const SizedBox());
    scheduler.dispose();
    api.close();
  });

  testWidgets('Workbench Plans stays on Plans page when starting scheduler or running all tasks', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-wb-sched-')))!;
    final stateFile = File('${folder.path}/state.json');
    await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
          'base': 'http://127.0.0.1:22300',
          'background': 'minimal',
          'character_motion': false,
          'messages': [],
        })));
    final schedFile = File('${folder.path}/oasx-scheduler.json');
    await tester.runAsync(() => schedFile.writeAsString(jsonEncode({
          'version': 1,
          'active_profile': 'mumu-0',
          'profiles': {
            'mumu-0': ScriptProfileSchedule.seed('mumu-0').toJson(),
          },
          'flows': [],
          'timers': [],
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

    await tester.tap(find.text('流程与定时'));
    await tester.pumpAndSettle();
    expect(find.text('派发队列至任务中心'), findsNothing);
    expect(find.text('全部立即执行'), findsOneWidget);

    await tester.tap(find.text('全部立即执行'));
    await tester.pumpAndSettle();

    // Must remain on 流程与定时 (NOT jump to 任务中心) and have dispatched directly via /game/run!
    expect(find.text('总览（队列与等待）'), findsOneWidget);
    expect(find.text('停止调度'), findsOneWidget);
    expect(api.calls.contains('goals/prepare'), isFalse);
    expect(api.runCalls.length, 1);
    expect(api.runCalls.single['confirm_execution'], isTrue);

    await tester.tap(find.text('停止调度'));
    await tester.pumpAndSettle();
    expect(find.text('启动调度'), findsOneWidget);
    expect(api.stopCalls.length, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    api.close();
    await tester.runAsync(() => folder.delete(recursive: true));
  });

  test('failed task nextRetry stays anchored to finished timestamp and scheduled nextRun across polls', () {
    final ctrl = OasxSchedulerController()
      ..addProfile('mumu-1')
      ..selectProfile('mumu-1');
    ctrl.setPower('mumu-1', true);

    final failedAt = DateTime(2026, 12, 4, 15, 35, 49);
    final failedEpoch = failedAt.millisecondsSinceEpoch / 1000.0;
    final expectedRetry = DateTime(2026, 12, 4, 16, 5, 49);

    final cfg = ctrl.profiles['mumu-1']!.configFor('AreaBoss', now: failedAt)
      ..enabled = true
      ..failureInterval = '00 00:30:00'
      ..nextRun = DateTime(2026, 12, 4, 15, 0, 0);

    final statusPayload = <String, dynamic>{
      'runs': [
        {
          'id': 'run_fail_1',
          'task': 'AreaBoss',
          'name': '地域鬼王',
          'config': 'mumu-1',
          'status': 'error',
          'started': failedEpoch - 60,
          'finished': failedEpoch,
          'stats': {'error': 'timeout waiting battle'},
        },
      ],
    };

    // Repeated polls at later wall-clock times must NOT drift nextRetry forward.
    final snap1 = ctrl.snapshotFor(
      profileName: 'mumu-1',
      status: statusPayload,
      now: DateTime(2026, 12, 4, 15, 36, 10),
    );
    final snap2 = ctrl.snapshotFor(
      profileName: 'mumu-1',
      status: statusPayload,
      now: DateTime(2026, 12, 4, 15, 37, 52),
    );
    final snap3 = ctrl.snapshotFor(
      profileName: 'mumu-1',
      status: statusPayload,
      now: DateTime(2026, 12, 4, 15, 55, 0),
    );
    expect(snap1.failedTasks.length, 1);
    expect(snap1.failedTasks.single.failedAt, failedAt);
    expect(snap1.failedTasks.single.nextRetry, expectedRetry);
    expect(snap1.failedTasks.single.autoRetryScheduled, isTrue);
    expect(snap2.failedTasks.single.nextRetry, expectedRetry);
    expect(snap3.failedTasks.single.nextRetry, expectedRetry);

    // reconcileWithRuns also anchors cfg.nextRun on finished + failureInterval even if observed later.
    ctrl.recordDispatchedRun('mumu-1', 'AreaBoss', 'run_fail_1', now: failedAt.subtract(const Duration(minutes: 1)));
    ctrl.reconcileWithRuns(
      List<Map<String, dynamic>>.from(statusPayload['runs'] as List),
      now: DateTime(2026, 12, 4, 15, 38, 0),
    );
    expect(cfg.nextRun, expectedRetry);

    // Manual edit to task nextRun is reflected cleanly and does not drift.
    final manualRetry = DateTime(2026, 12, 4, 16, 45, 0);
    ctrl.setTaskNextRun('AreaBoss', manualRetry, profileName: 'mumu-1');
    final snapManual = ctrl.snapshotFor(
      profileName: 'mumu-1',
      status: statusPayload,
      now: DateTime(2026, 12, 4, 15, 50, 0),
    );
    expect(snapManual.failedTasks.single.nextRetry, manualRetry);

    // When scheduler power is off, autoRetryScheduled becomes false while failedAt remains fixed.
    ctrl.setPower('mumu-1', false);
    final snapOff = ctrl.snapshotFor(
      profileName: 'mumu-1',
      status: statusPayload,
      now: DateTime(2026, 12, 4, 15, 59, 0),
    );
    expect(snapOff.failedTasks.single.autoRetryScheduled, isFalse);
    expect(snapOff.failedTasks.single.failedAt, failedAt);

    // Missing finished/started timestamps must never fabricate a drifting now + 30m retry time.
    ctrl.profiles['mumu-1']!.configFor('Pets', now: failedAt).enabled = false;
    final noTsPayload = <String, dynamic>{
      'runs': [
        {
          'id': 'run_nots_1',
          'task': 'Pets',
          'name': '宠物',
          'config': 'mumu-1',
          'status': 'blocked',
          'stats': {'blocking_reason': 'abstain'},
        },
      ],
    };
    final snapNoTs1 = ctrl.snapshotFor(profileName: 'mumu-1', status: noTsPayload, now: DateTime(2026, 12, 4, 15, 40, 0));
    final snapNoTs2 = ctrl.snapshotFor(profileName: 'mumu-1', status: noTsPayload, now: DateTime(2026, 12, 4, 15, 50, 0));
    expect(snapNoTs1.failedTasks.single.nextRetry, isNull);
    expect(snapNoTs2.failedTasks.single.nextRetry, isNull);

    ctrl.dispose();
  });

  testWidgets('Plans failed card shows fixed retry time when scheduled and failedAt when scheduler is off', (tester) async {
    tester.view.physicalSize = const Size(1360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasxMockApi();
    final scheduler = OasxSchedulerController()
      ..addProfile('mumu-1')
      ..selectProfile('mumu-1');
    final failedAt = DateTime(2026, 12, 4, 15, 35, 49);
    final failedEpoch = failedAt.millisecondsSinceEpoch / 1000.0;
    scheduler.profiles['mumu-1']!.configFor('AreaBoss', now: failedAt)
      ..enabled = true
      ..failureInterval = '00 00:30:00'
      ..nextRun = DateTime(2026, 12, 4, 16, 5, 49);

    final statusPayload = <String, dynamic>{
      'runs': [
        {
          'id': 'run_ui_fail',
          'task': 'AreaBoss',
          'name': '地域鬼王',
          'config': 'mumu-1',
          'status': 'error',
          'started': failedEpoch - 45,
          'finished': failedEpoch,
          'stats': {'error': 'timeout'},
        },
      ],
    };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Plans(
          api: api,
          status: statusPayload,
          tasks: const [
            {'task': 'AreaBoss', 'name': '地域鬼王', 'group': '日常任务', 'supported': true},
          ],
          scheduler: scheduler,
          active: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Scheduler power is initially OFF -> displays fixed failedAt with 未开调度.
    expect(find.text('地域鬼王  ·  失败于 2026-12-04 15:35:49（未开调度）'), findsOneWidget);

    // Turn scheduler power ON -> displays fixed nextRetry anchored to finished + 30m.
    scheduler.setPower('mumu-1', true);
    await tester.pumpAndSettle();
    expect(find.text('地域鬼王  ·  计划重试 2026-12-04 16:05:49'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    scheduler.dispose();
    api.close();
  });

  test('Fresh scheduler has zero hardcoded tomoe1/tomoe2 and syncDetectedProfiles prunes legacy ghost profiles', () async {
    final folder = await Directory.systemTemp.createTemp('tomoe-ghost-prune-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/oasx-scheduler.json');

    // 1. Fresh install has zero hardcoded profiles.
    final fresh = OasxSchedulerController(storageFile: file);
    expect(fresh.profiles, isEmpty);
    expect(fresh.activeProfile, isEmpty);
    expect(fresh.flows.every((f) => f.profiles.isEmpty), isTrue);
    fresh.dispose();

    // 2. Existing user upgrading from v0.7.2 with legacy tomoe1/tomoe2 on disk.
    await file.writeAsString(jsonEncode({
      'version': 1,
      'active_profile': 'tomoe1',
      'profiles': {
        'tomoe1': ScriptProfileSchedule.seed('tomoe1').toJson(),
        'tomoe2': ScriptProfileSchedule.seed('tomoe2').toJson(),
        'mumu-1': ScriptProfileSchedule.seed('mumu-1').toJson(),
      },
      'flows': [
        {
          'id': 'daily_chain',
          'name': '日常收菜全链',
          'tasks': ['DailyTrifles'],
          'profiles': ['tomoe1', 'tomoe2'],
        },
      ],
      'timers': [],
    }));
    final upgraded = OasxSchedulerController(storageFile: file);
    await upgraded.restore();
    expect(upgraded.profiles.keys, containsAll(['tomoe1', 'tomoe2', 'mumu-1']));

    // Backend detects only mumu-0 & mumu-1 -> legacy tomoe1/tomoe2 are auto-pruned.
    final changed = upgraded.syncDetectedProfiles(
      const ['mumu-0', 'mumu-1'],
      preferredActive: 'mumu-1',
    );
    expect(changed, isTrue);
    expect(upgraded.profiles.keys.toSet(), {'mumu-0', 'mumu-1'});
    expect(upgraded.activeProfile, 'mumu-1');
    expect(upgraded.flows.single.profiles, isEmpty);
    await upgraded.persist();

    // 3. On the author's own PC where tomoe1/tomoe2 ARE detected, they are preserved untouched.
    final author = OasxSchedulerController()
      ..addProfile('tomoe1')
      ..addProfile('tomoe2')
      ..selectProfile('tomoe1');
    author.syncDetectedProfiles(const ['tomoe1', 'tomoe2'], preferredActive: 'tomoe1');
    expect(author.profiles.keys.toSet(), {'tomoe1', 'tomoe2'});
    expect(author.activeProfile, 'tomoe1');

    upgraded.dispose();
    author.dispose();
  });
}

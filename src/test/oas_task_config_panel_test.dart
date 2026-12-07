import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/oas_task_config_panel.dart';
import 'package:tomoe_bot/oasx_scheduler.dart';
import 'package:tomoe_bot/plans.dart';

class _OasConfigMockApi extends BotApi {
  _OasConfigMockApi() : super('http://127.0.0.1:22300');

  final List<Map<String, dynamic>> savedPayloads = [];
  int resetCalls = 0;

  Map<String, dynamic> _orochiPayload({
    String layer = '悲鸣',
    String userStatus = 'alone',
    bool soulEnabled = false,
    String switchGroupTeam = '-1,-1',
  }) =>
      {
        'ok': true,
        'task': 'Orochi',
        'task_key': 'orochi',
        'task_name': '八岐大蛇',
        'profile': 'tomoe1',
        'has_switch_soul': true,
        'has_mode_options': true,
        'groups': [
          {
            'key': 'scheduler',
            'title': '调度器',
            'category': 'scheduler',
            'args': [
              {'name': 'enable', 'label': '启用该功能', 'type': 'boolean', 'value': true, 'default': false},
            ],
          },
          {
            'key': 'orochi_config',
            'title': '副本设置',
            'category': 'mode',
            'args': [
              {
                'name': 'user_status',
                'label': '身份',
                'description': '可选队长、队员、单刷',
                'type': 'enum',
                'value': userStatus,
                'default': 'leader',
                'options': [
                  {'value': 'leader', 'label': '队长'},
                  {'value': 'member', 'label': '队员'},
                  {'value': 'alone', 'label': '单刷'},
                ],
              },
              {
                'name': 'layer',
                'label': '挑战层数',
                'description': '选择要打的层数',
                'type': 'enum',
                'value': layer,
                'default': '悲鸣',
                'options': [
                  {'value': '拾层', 'label': '拾层'},
                  {'value': '悲鸣', 'label': '悲鸣'},
                  {'value': '神罚', 'label': '神罚'},
                  {'value': '虚无', 'label': '虚无'},
                ],
              },
              {
                'name': 'limit_count',
                'label': '限制挑战次数',
                'description': '最多挑战次数',
                'type': 'integer',
                'value': 30,
                'default': 30,
              },
            ],
          },
          {
            'key': 'switch_soul',
            'title': '执行任务前切换御魂',
            'category': 'switch_soul',
            'args': [
              {'name': 'enable', 'label': '启用该功能', 'description': '开战前切换御魂', 'type': 'boolean', 'value': soulEnabled, 'default': false},
              {'name': 'switch_group_team', 'label': '御魂装配分组设置', 'description': '如 1,2', 'type': 'string', 'value': switchGroupTeam, 'default': '-1,-1'},
            ],
          },
        ],
      };

  @override
  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) async {
    if (path.startsWith('oas/task-configs/summary')) {
      return {
        'ok': true,
        'profile': 'tomoe1',
        'tasks': {
          'Orochi': {
            'task': 'Orochi',
            'has_switch_soul': true,
            'switch_soul_enabled': false,
            'switch_soul_label': '',
            'has_mode_options': true,
            'group_count': 4,
            'mode_highlights': ['悲鸣', '单刷'],
          },
          'GlobalGame': {
            'task': 'GlobalGame',
            'has_switch_soul': false,
            'switch_soul_enabled': false,
            'switch_soul_label': '',
            'has_mode_options': true,
            'group_count': 5,
            'mode_highlights': [],
          },
        },
      };
    }
    if (path.startsWith('tasks/Orochi/config/reset')) {
      resetCalls++;
      return _orochiPayload();
    }
    if (path.startsWith('tasks/Orochi/config')) {
      if (body != null) {
        savedPayloads.add(Map<String, dynamic>.from(body));
        final groups = body['groups'] as Map? ?? const {};
        final oc = groups['orochi_config'] as Map? ?? const {};
        final ss = groups['switch_soul'] as Map? ?? const {};
        return {
          ..._orochiPayload(
            layer: '${oc['layer'] ?? '悲鸣'}',
            userStatus: '${oc['user_status'] ?? 'alone'}',
            soulEnabled: ss['enable'] == true,
            switchGroupTeam: '${ss['switch_group_team'] ?? '-1,-1'}',
          ),
          'updated_fields': ['orochi_config.layer', 'switch_soul.enable', 'switch_soul.switch_group_team'],
        };
      }
      return _orochiPayload();
    }
    if (path == 'schedules') return {'enabled': false, 'flows': [], 'timers': []};
    if (path == 'automation') return {'workflows': [], 'schedules': []};
    return {'ok': true};
  }
}

void main() {
  testWidgets('Plans catalog shows OAS soul/mode badges and editor displays & saves switch_soul + mode options',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasConfigMockApi();
    final scheduler = OasxSchedulerController()..addProfile('mumu-0');

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Plans(
          api: api,
          scheduler: scheduler,
          active: true,
          tasks: const [
            {'task': 'Orochi', 'name': '八岐大蛇', 'group': '御魂副本', 'supported': true},
            {'task': 'GlobalGame', 'name': '全局配置', 'group': '脚本', 'supported': false},
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Switch to 任务管理与定时设置 tab
    await tester.tap(find.text('任务管理与定时设置'));
    await tester.pumpAndSettle();

    // Expand 御魂副本 and 脚本 groups
    await tester.tap(find.text('御魂副本'));
    await tester.pumpAndSettle();

    expect(find.text('八岐大蛇'), findsOneWidget);
    expect(find.text('可换御魂'), findsOneWidget);
    expect(find.text('悲鸣 · 单刷'), findsOneWidget);
    // GlobalGame under 脚本 is no longer filtered out
    expect(find.text('脚本'), findsOneWidget);

    // Tap 八岐大蛇 to open parameter editor
    await tester.tap(find.text('八岐大蛇'));
    await tester.pumpAndSettle();

    // Both Scheduler AND OAS switch_soul / mode groups must be rendered
    expect(find.text('调度器 (Scheduler)'), findsOneWidget);
    expect(find.text('副本设置'), findsWidgets);
    expect(find.text('执行任务前切换御魂'), findsWidgets);

    // Scroll down to switch_soul section and toggle enable + enter preset 1,2
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(find.text('御魂装配分组设置'), findsOneWidget);
    final presetField = find.widgetWithText(TextField, '-1,-1');
    expect(presetField, findsOneWidget);
    await tester.enterText(presetField, '1,2');
    await tester.pumpAndSettle();

    // Save via top 保存参数 button
    await tester.tap(find.textContaining('保存参数'));
    await tester.pumpAndSettle();

    expect(api.savedPayloads.length, 1);
    final sentGroups = api.savedPayloads.first['groups'] as Map<String, dynamic>;
    expect((sentGroups['switch_soul'] as Map)['switch_group_team'], '1,2');

    scheduler.dispose();
    api.close();
  });

  testWidgets('showOasTaskConfigDialog renders OAS groups and supports reset', (tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _OasConfigMockApi();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showOasTaskConfigDialog(
                ctx,
                api: api,
                taskId: 'Orochi',
                profile: 'tomoe1',
              ),
              child: const Text('打开配置'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('八岐大蛇（Orochi） · 任务配置'), findsOneWidget);
    expect(find.text('副本设置'), findsWidgets);
    expect(find.text('执行任务前切换御魂'), findsWidgets);
    expect(find.text('挑战层数'), findsOneWidget);

    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(api.resetCalls, 1);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    api.close();
  });
}

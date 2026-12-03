import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/goal_panel.dart';

class MockApi extends BotApi {
  MockApi():super('http://127.0.0.1:22300');
  final calls=<String>[];
  final bodies=<Map<String,dynamic>?>[];
  bool offline=false;
  Map<String,dynamic>? goal;
  @override Future<Map<String,dynamic>> control(String path,[Map<String,dynamic>? body]) async {
    calls.add(path);bodies.add(body);
    if(offline)throw const SocketException('mock offline');
    if(path=='goals/prepare'){
      goal={'id':'mock-goal','state':'paused','name':'mock任务','steps':body!['steps'],'index':0,'budget':20,'reason':'目标已保存；未派发'};
      return {'goal':goal};
    }
    if(path.endsWith('/pause')){
      goal={...goal!,'state':'pausing','reason':'等待在途动作退出'};return {'goal':goal};
    }
    if(path.endsWith('/clear')){
      goal=null;
      return {'ok':true,'goal':null,'goals':<String,dynamic>{},'executed':false,'completed':false};
    }
    if(path.endsWith('/reconcile'))return {'read_only':true,'state_unchanged':true,'executed':false,'verification':{'state':'needs_verification','historical':true,'partial':true,'reason':'历史计数不是当前完成证明'}};
    if(path=='goals/current'||path.startsWith('goals/current?'))return {'goal':goal,'goals':goal==null?<String,dynamic>{}:{'${goal!['config']??'tomoe1'}':goal}};
    throw StateError('Unexpected endpoint $path');
  }
}

void main(){
  testWidgets('reconcile is GET only and historical evidence never resumes',(tester)async{
    final api=MockApi();api.goal={'id':'g','run_id':'historical-run','state':'needs_verification','name':'mock','steps':['DailyTrifles'],'index':0,'reason':'待核验'};
    final key=GlobalKey<GoalPanelState>();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:GoalPanel(key:key,api:api))));await tester.pump();
    await tester.tap(find.text('只读回执对账'));await tester.pump();
    expect(find.textContaining('历史资料'),findsOneWidget);
    expect(find.textContaining('目标状态未改变'),findsOneWidget);
    expect(key.currentState!.goal!['state'],'needs_verification');
    final index=api.calls.indexOf('goals/g/reconcile');
    expect(index,greaterThanOrEqualTo(0));expect(api.bodies[index],isNull);
    expect(api.calls.any((p)=>p.endsWith('/resume')||p.endsWith('/start')),false);
    await tester.pumpWidget(const SizedBox());api.close();
  });

  testWidgets('prepare and cancel confirmation never call resume/start',(tester)async{
    final api=MockApi();final key=GlobalKey<GoalPanelState>();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:GoalPanel(key:key,api:api))));await tester.pump();
    await key.currentState!.prepare(['AreaBoss'],20);await tester.pump();
    expect(find.textContaining('已暂停'),findsOneWidget);
    await tester.tap(find.text('确认执行 / 续接'));await tester.pumpAndSettle();
    await tester.tap(find.text('保持暂停'));await tester.pumpAndSettle();
    expect(api.calls.any((p)=>p.endsWith('/resume')||p.endsWith('/start')),false);
    await tester.pumpWidget(const SizedBox());api.close();
  });
  testWidgets('pausing and offline are distinct from confirmed stopped',(tester)async{
    final api=MockApi();api.goal={'id':'g','state':'pausing','name':'mock','steps':['AreaBoss'],'index':0,'reason':'等待在途动作退出'};
    final key=GlobalKey<GoalPanelState>();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:GoalPanel(key:key,api:api))));await tester.pump();
    expect(find.textContaining('正在暂停'),findsOneWidget);
    api.offline=true;await key.currentState!.load();await tester.pump();
    expect(find.textContaining('连接/回执待核实'),findsOneWidget);
    expect(find.textContaining('缓存不是实时状态'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());api.close();
  });

  testWidgets('clear goal button clears abandoned goal immediately and resets panel',(tester)async{
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api=MockApi();
    api.goal={'id':'g-ab','config':'tomoe2','state':'abandoned','name':'全部已支持阴阳师任务','steps':['AreaBoss'],'index':0,'reason':'未完成搁置，不是完成'};
    Map<String,dynamic>? notifiedGoal={'sentinel':true};
    Map<String,Map<String,dynamic>>? notifiedAll;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:GoalPanel(
      api:api,
      activeProfile:'tomoe2',
      onGoalChanged:(g)=>notifiedGoal=g,
      onAllGoalsChanged:(all)=>notifiedAll=all,
    ))));
    await tester.pump();
    expect(find.text('清空目标'),findsOneWidget);
    expect(find.textContaining('已未完成搁置'),findsOneWidget);

    await tester.tap(find.text('清空目标'));
    await tester.pumpAndSettle();

    expect(api.calls.contains('goals/g-ab/clear'),isTrue);
    expect(api.calls.any((p)=>p.endsWith('/resume')||p.endsWith('/start')),isFalse);
    expect(notifiedGoal,isNull);
    expect(notifiedAll,isEmpty);
    expect(find.textContaining('暂无目标，在下方勾选任务并保存后即可确认执行'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());api.close();
  });

  testWidgets('clear goal confirms non-terminal goal and stays disabled while active',(tester)async{
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api=MockApi();
    api.goal={'id':'g-run','config':'tomoe1','state':'running','name':'运行中目标','steps':['AreaBoss'],'index':0,'reason':'执行中'};
    final key=GlobalKey<GoalPanelState>();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:GoalPanel(key:key,api:api))));
    await tester.pump();

    // Active goal cannot be cleared
    await tester.tap(find.text('清空目标'));
    await tester.pump();
    expect(api.calls.any((p)=>p.endsWith('/clear')),isFalse);

    // Paused goal requires confirmation
    api.goal={'id':'g-pause','config':'tomoe1','state':'paused','name':'待确认目标','steps':['AreaBoss'],'index':0,'reason':'目标已保存'};
    await key.currentState!.load();
    await tester.pump();
    await tester.tap(find.text('清空目标'));
    await tester.pumpAndSettle();
    expect(find.textContaining('清空任务目标'),findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(api.calls.any((p)=>p.endsWith('/clear')),isFalse);
    expect(key.currentState!.goal?['id'],'g-pause');

    await tester.tap(find.text('清空目标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认清空'));
    await tester.pumpAndSettle();
    expect(api.calls.contains('goals/g-pause/clear'),isTrue);
    expect(key.currentState!.goal,isNull);
    await tester.pumpWidget(const SizedBox());api.close();
  });
}

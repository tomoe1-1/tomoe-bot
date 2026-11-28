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
    if(path.endsWith('/reconcile'))return {'read_only':true,'state_unchanged':true,'executed':false,'verification':{'state':'needs_verification','historical':true,'partial':true,'reason':'历史计数不是当前完成证明'}};
    if(path=='goals/current')return {'goal':goal};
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
}

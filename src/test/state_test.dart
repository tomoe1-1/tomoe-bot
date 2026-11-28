import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/main.dart';
import 'package:tomoe_bot/orbital_background.dart';

void main(){
  test('zero-action running request is initialization, not playing',(){
    expect(runSummary({'status':'running','name':'棋局','stats':{}}),contains('尚未开始'));
    expect(runSummary({'status':'blocked','name':'棋局','stats':{'reason':'abstain','page':'page_login','actions':0}}),contains('该次画面为登录页'));
    expect(runSummary({'status':'blocked','stats':{'reason':'abstain','page':null,'actions':3}}),isNot(contains('请先进入游戏')));
    expect(runSummary({'status':'error','stats':{'error':'setup failed'}}),contains('setup failed'));
    expect(runSummary({'status':'budget_exhausted'}),contains('未表示任务完成'));
  });
  testWidgets('projected background paints in reduced motion and disposes', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:MediaQuery(data:MediaQueryData(disableAnimations:true),child:OrbitalBackdrop(child:Text('content')))));
    await tester.pump();
    expect(find.text('content'),findsOneWidget);expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

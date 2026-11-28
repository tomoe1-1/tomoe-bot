import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/boot.dart';

void main(){
  testWidgets('reference style boot can be skipped without invoking a game task',(tester) async {
    tester.view.physicalSize=const Size(1320,880);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home:BootGate(child:Text('WORKSPACE'))));
    expect(find.text('TOMOE-BOT'),findsOneWidget);
    await tester.tap(find.text('SKIP  ▸'));await tester.pump();
    expect(find.text('SKIP  ▸'),findsNothing);
    expect(find.text('WORKSPACE'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('startup session stages remain keyboard and button accessible',(tester) async {
    tester.view.physicalSize=const Size(960,680);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home:BootGate(child:SizedBox())));
    await tester.pump(const Duration(milliseconds:1600));
    await tester.pump(const Duration(milliseconds:800));
    expect(find.text('系统自检'),findsOneWidget);
    await tester.tap(find.text('继续  CONTINUE'));await tester.pump();await tester.pump(const Duration(seconds:1));
    expect(find.text('连接本地工作台'),findsOneWidget);
    await tester.tap(find.text('继续  CONTINUE'));await tester.pump();await tester.pump(const Duration(seconds:1));
    expect(find.text('确认当前会话'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

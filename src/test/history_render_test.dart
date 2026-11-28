import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/chat_content.dart';
import 'package:tomoe_bot/main.dart';

class ReadOnlyMockApi extends BotApi {
  ReadOnlyMockApi():super('http://127.0.0.1:1');
  final calls=<String>[];
  @override Future<Map<String,dynamic>> control(String path,[Map<String,dynamic>? body]) async {
    if(body!=null)throw StateError('No POST in a history-render test: $path');
    calls.add(path);
    return {'goal':null,'device':<String,dynamic>{},'skills':[],'workflows':[],'schedules':[]};
  }
  @override Future<Map<String,dynamic>> request(String path,[Map<String,dynamic>? body]) async =>
    throw StateError('Unexpected network request in offline history-render test: $path');
}

void main(){
  late Map<String,dynamic> fixture;
  late String raw;
  const excerpt='“我是由 NVIDIA 的研究人员训练的语言模型。”\n或\n“我是一个基于大型语言模型的对话助手。”';
  setUpAll((){
    fixture=jsonDecode(File('test/fixtures/legacy_unmarked_fixture.json').readAsStringSync()) as Map<String,dynamic>;
    raw=(fixture['message'] as Map)['text'] as String;
  });

  Future<void> mountStoredHistory(WidgetTester tester,List<Map<String,dynamic>> messages,
      Future<void> Function(File state, String before,ReadOnlyMockApi api) check) async {
    tester.view.physicalSize=const Size(1320,980);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final folder=(await tester.runAsync(()=>Directory.systemTemp.createTemp('tomoe-history-render-')))!;
    final state=File('${folder.path}/state.json');
    final before=jsonEncode({'base':'http://127.0.0.1:1','messages':messages,
      'character_motion':false,'background':'minimal','untouched':{'value':[1,'keep']}});
    await tester.runAsync(()=>state.writeAsString(before));
    var restored=false;final api=ReadOnlyMockApi();
    await tester.pumpWidget(MaterialApp(home:MediaQuery(data:const MediaQueryData(size:Size(1320,980),disableAnimations:true),
      child:Workbench(stateFile:state,apiOverride:api,connectOnStart:false,onHistoryRestored:()=>restored=true))));
    // Native file completions enqueue continuations in FakeAsync. Alternate a
    // bounded real-I/O yield with pump rather than blocking its fake zone.
    for(var i=0;i<50&&!restored;i++){
      await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));
      await tester.pump();
    }
    expect(restored,true,reason:'Real Workbench.restore must finish loading the persisted file');
    await tester.pump(const Duration(milliseconds:50));
    await check(state,before,api);
    await tester.pumpWidget(const SizedBox());await tester.pump();
    expect(await tester.runAsync(()=>state.readAsString()),before,reason:'Display must not rewrite old records or unrelated state');
    expect(api.calls.every((p)=>['goals/current','automation','skills'].contains(p)),true);
    await tester.runAsync(()=>folder.delete(recursive:true));
  }

  testWidgets('REAL stored user-identified sample: Chinese alternatives visible, full process collapsed',(tester)async{
    final record=Map<String,dynamic>.from(fixture['message'] as Map);
    expect(record['has_final'],'true');expect(record['final'],raw);expect(raw.contains('<think>'),false);
    await mountStoredHistory(tester,[{'role':'user','text':'当地对话模型是什么'},record],(state,before,api)async{
      expect(find.text(excerpt),findsOneWidget);
      expect(find.text(ChatContent.approvedExcerptLabel),findsOneWidget);
      expect(find.text(legacyUnconfirmedAnswer),findsNothing);
      expect(find.text(raw),findsNothing,reason:'No unmarked English process in default bubble');
      expect(excerpt,contains('或'));
      expect(find.text('当地对话模型是什么'),findsOneWidget,reason:'Only the actual user bubble contains the question');
      expect(find.text('查看原文'),findsOneWidget);
      await tester.ensureVisible(find.text('查看原文'));await tester.tap(find.text('查看原文'));
      await tester.pump(const Duration(milliseconds:350));
      expect(find.text(raw),findsOneWidget,reason:'Entire original remains available on explicit expansion');
    });
  });

  testWidgets('new unmarked SSE sample goes through stored renderer without leaking',(tester)async{
    final chunks=[raw.substring(0,31),raw.substring(31,333),raw.substring(333)];
    final sse=chunks.map((p)=>'data: ${jsonEncode({'choices':[{'delta':{'content':p}}]})}\n\n').join()+'data: [DONE]\n\n';
    final content=ChatContent.fromResponse(decodeChatTransport(sse),previousUser:'当地对话模型是什么');
    expect(content.hasFinal,false);expect(content.original,raw);
    await mountStoredHistory(tester,[{'role':'user','text':'当地对话模型是什么'},
      {'role':'assistant','source':'model','text':content.display,...content.toResponse()}],(state,before,api)async{
      expect(find.text(excerpt),findsOneWidget);expect(find.text(raw),findsNothing);
      await tester.tap(find.text('查看原文'));await tester.pump(const Duration(milliseconds:350));expect(find.text(raw),findsOneWidget);
    });
  });

  testWidgets('Chinese, mixed identifiers, code and normal quotation survive real history load',(tester)async{
    const answers=['已经整理好，请查看结果。','使用 RTX 4090，命令是 `git status`。','正常引用：“Hello world.”，含义是你好。'];
    await mountStoredHistory(tester,[for(final answer in answers){'role':'assistant','source':'model','text':answer}],(state,before,api)async{
      for(final answer in answers){expect(find.text(answer),findsOneWidget);}
      expect(find.text('查看原文'),findsNothing);expect(find.text('查看过程'),findsNothing);
    });
  });

  testWidgets('explicit think tag survives persisted load with process folded',(tester)async{
    const process='This is returned tagged process, not a final answer.';
    await mountStoredHistory(tester,[{'role':'assistant','source':'model','text':'<think>$process</think>中文最终结果。'}],(state,before,api)async{
      expect(find.text('中文最终结果。'),findsOneWidget);expect(find.text(process),findsNothing);
      await tester.tap(find.text('查看过程'));await tester.pump(const Duration(milliseconds:350));expect(find.text(process),findsOneWidget);
    });
  });

  testWidgets('structured process-only uses Chinese notice and stays collapsed after load',(tester)async{
    await mountStoredHistory(tester,[{'role':'assistant','source':'model','final':'','process':'returned process only','has_final':false}],(state,before,api)async{
      expect(find.text(noFinalAnswer),findsOneWidget);expect(find.text('returned process only'),findsNothing);
      await tester.tap(find.text('查看过程'));await tester.pump(const Duration(milliseconds:350));expect(find.text('returned process only'),findsOneWidget);
    });
  });

  testWidgets('quoted user question alone is not mined into a visible answer',(tester)async{
    const original='The user is asking "本地对话模型是什么". I should consider the question carefully.';
    await mountStoredHistory(tester,[{'role':'user','text':'本地对话模型是什么'},{'role':'assistant','source':'model','text':original}],(state,before,api)async{
      expect(find.text('本地对话模型是什么'),findsOneWidget);
      expect(find.text(original),findsNothing);expect(find.text('原文回答摘录'),findsNothing);
      await tester.tap(find.text('查看原文'));await tester.pump(const Duration(milliseconds:350));expect(find.text(original),findsOneWidget);
    });
  });

  testWidgets('explicit answer paragraph from SSE is visible while original remains collapsed',(tester)async{
    const original='I need to consider context first.\n\n最终回答：\n我是本地对话助手，型号为 Qwen3.5-32B。';
    final wire='data: ${jsonEncode({'choices':[{'delta':{'content':original}}]})}\n\ndata: [DONE]\n\n';
    final content=ChatContent.fromResponse(decodeChatTransport(wire));
    expect(content.hasFinal,false);
    await mountStoredHistory(tester,[{'role':'assistant','source':'model','text':content.display,...content.toResponse()}],(state,before,api)async{
      expect(find.text('我是本地对话助手，型号为 Qwen3.5-32B。'),findsOneWidget);
      expect(find.text('原文回答摘录'),findsOneWidget);expect(find.text(original),findsNothing);
      await tester.tap(find.text('查看原文'));await tester.pump(const Duration(milliseconds:350));expect(find.text(original),findsOneWidget);
    });
  });

  testWidgets('reliable Chinese final takes precedence over process candidates',(tester)async{
    await mountStoredHistory(tester,[{'role':'assistant','source':'model','final':'这是实际返回的中文结果。','process':raw,'has_final':true,'content_version':2}],(state,before,api)async{
      expect(find.text('这是实际返回的中文结果。'),findsOneWidget);
      expect(find.text(excerpt),findsNothing);expect(find.text(raw),findsNothing);
      expect(find.text(ChatContent.approvedExcerptLabel),findsNothing);
    });
  });

  test('all raw bytes retained and unsafe legacy reply not forwarded as assistant history',(){
    final record=Map<String,dynamic>.from(fixture['message'] as Map);
    final original=jsonEncode(record);
    final content=ChatContent.fromHistory(record,previousUser:'当地对话模型是什么');
    expect(content.answer,isEmpty);expect(content.original,raw);expect(content.display,excerpt);expect(content.excerptLabel,ChatContent.approvedExcerptLabel);
    final falseCandidate=ChatContent.fromHistory({...record,'final':'我是一个基于大型语言模型的对话助手。'});
    expect(falseCandidate.answer,isEmpty);expect(falseCandidate.original,raw);expect(falseCandidate.excerpt,excerpt);
    expect(jsonEncode(record),original);
    final turns=ChatContent.historyTurns([{'role':'user','text':'当地对话模型是什么'},record]);
    expect(turns.length,1);expect(turns.single['role'],'user');
  });

  test('conservative section boundaries and approved fingerprint do not mine questions',(){
    for(final body in ['The user asks "本地对话模型是什么".','最终回答：\n“本地对话模型是什么？”','最终回答：\n“本地对话模型是什么”','```text\n最终回答：\n这里是示例。\n```','> 最终回答：\n> 这里是引用。']){
      expect(ChatContent.fromResponse({'reply':body},previousUser:'本地对话模型是什么').excerpt,isEmpty);
    }
    expect(ChatContent.fromHistory({'text':raw.replaceFirst('Now the user','Yet the user')}).excerpt,isEmpty);
    for(final id in ['Qwen3.5-32B','GeForce RTX 4090','Windows SDK']){expect(ChatContent.fromResponse({'reply':id}).answer,id);}
    final structured=ChatContent.fromResponse({'final':'最终回答：使用 Flutter 3.47.5。','analysis':raw});
    expect(structured.answer,'最终回答：使用 Flutter 3.47.5。');expect(structured.excerpt,isEmpty);
  });

  test('normal quote/code counterexamples are not called process',(){
    for(final answer in ['引用原文：\n$raw','> ${raw.replaceAll('\n','\n> ')}','```text\n$raw\n```','"Hello world."']){
      final content=ChatContent.fromResponse({'reply':answer});
      expect(content.answer,answer);expect(content.process,isEmpty);expect(content.original,isEmpty);
    }
    final plain=ChatContent.fromResponse({'reply':'This is a normal English response without planning.'});
    expect(plain.process,isEmpty);expect(plain.status,'non_chinese_original');expect(plain.original,isNotEmpty);
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/chat_content.dart';
import 'package:tomoe_bot/chat_reply.dart';

void main(){
  test('structured final and process are not mixed',(){
    final p=ChatContent.fromResponse({'answer':'最终回答：使用 Flutter 3.47.5','reasoning':'English process','reply':'unused legacy'});
    expect(p.answer,'最终回答：使用 Flutter 3.47.5');expect(p.process,'English process');
  });
  test('empty final and status metadata never drop real answer',(){
    expect(ChatContent.fromResponse({'final':null,'answer':'真实回答 GPT-4'}).answer,'真实回答 GPT-4');
    expect(ChatContent.fromResponse({'reply':'真实旧接口回答','message':'status metadata'}).answer,'真实旧接口回答');
  });
  test('choices and explicit analysis channel are separated',(){
    final p=ChatContent.fromResponse({'choices':[{'message':{'content':'答案','reasoning_content':'returned process'}}]});
    expect(p.answer,'答案');expect(p.process,'returned process');
    final channel=ChatContent.fromResponse({'output':[{'channel':'analysis','content':'process'},{'channel':'final','content':'结果'}]});
    expect(channel.answer,'结果');expect(channel.process,'process');
  });
  test('think tags and unclosed process never flood final',(){
    final p=ChatContent.fromResponse({'reply':'<think>English process</think>中文回答，运行 pytest。'});
    expect(p.answer,'中文回答，运行 pytest。');expect(p.process,'English process');
    final only=ChatContent.fromResponse({'reply':'<think>unfinished returned process'});
    expect(only.hasFinal,false);expect(only.display,contains('未获得最终回答'));
  });
  test('plain English mixed code and model identifiers are preserved',(){
    for(final text in ['Hello world.','We need this literal command: git status','模型 RTX 4090，执行 python -m unittest。']){
      final p=ChatContent.fromResponse({'reply':text});expect(p.answer.isNotEmpty?p.answer:p.original,text);expect(p.process,isEmpty);
    }
  });
  test('literal think tags in inline code and fences are not markup',(){
    for(final text in ['使用 `<think>` 标签。','```xml\n<think>literal</think>\n```']){
      final p=ChatContent.fromResponse({'reply':text});expect(p.answer.isNotEmpty?p.answer:p.original,text);expect(p.process,isEmpty);
    }
  });
  test('only structured process has no invented final',(){
    final p=ChatContent.fromResponse({'analysis':'returned process'});
    expect(p.hasFinal,false);expect(p.answer,isEmpty);expect(p.display,contains('未获得最终回答'));
    expect(p.process,'returned process');
  });
  test('history supports old tagged text and new empty-final envelopes',(){
    final old=ChatContent.fromHistory({'role':'assistant','text':'<think>legacy process</think>旧回答'});
    expect(old.answer,'旧回答');expect(old.process,'legacy process');
    final saved=ChatContent.fromHistory({'role':'assistant','text':noFinalAnswer,'process':'returned only','has_final':'false'});
    expect(saved.hasFinal,false);expect(saved.process,'returned only');
    final current=ChatContent.fromHistory({'final':'新回答 GPT-4','process':'stored process','text':'compat text'});
    expect(current.answer,'新回答 GPT-4');expect(current.process,'stored process');
  });
  test('SSE deltas and split think tags are joined before display',(){
    final events=[{'choices':[{'delta':{'reasoning_content':'English process'}}]},
      {'choices':[{'delta':{'content':'<thi'}}]},
      {'choices':[{'delta':{'content':'nk>tagged process</think>最终'}}]},
      {'choices':[{'delta':{'content':'回答 GPT-4'}}]}];
    final body=events.map((e)=>'data: ${jsonEncode(e)}\n\n').join()+'data: [DONE]\n\n';
    final decoded=decodeChatTransport(body),p=ChatContent.fromResponse(decodeChatTransport(body));
    expect(p.answer,'最终回答 GPT-4');expect(p.process,contains('English process'));expect(p.process,contains('tagged process'));
    expect(decoded['stream_complete'],true);
  });
  test('SSE process-only and final snapshots do not promote or duplicate',(){
    final only=ChatContent.fromResponse(decodeChatTransport('event: delta\ndata: {"type":"response.reasoning_text.delta","delta":"returned process"}\n\ndata: [DONE]\n\n'));
    expect(only.hasFinal,false);expect(only.process,'returned process');
    final events=[{'choices':[{'delta':{'content':'答'}}]},{'choices':[{'message':{'content':'答案'}}]}];
    final p=ChatContent.fromResponse(decodeChatTransport(events.map((e)=>'data: ${jsonEncode(e)}\n\n').join()));
    expect(p.answer,'答案');
  });
  testWidgets('returned process defaults collapsed and can be manually expanded',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:ChatReplyBody(answer:'最终回答：使用 Python 3.13',process:'English returned process marker'))));
    expect(find.text('最终回答：使用 Python 3.13'),findsOneWidget);
    expect(find.text('English returned process marker'),findsNothing);
    await tester.tap(find.text('查看过程'));await tester.pumpAndSettle();
    expect(find.text('English returned process marker'),findsOneWidget);
    expect(find.text('最终回答：使用 Python 3.13'),findsOneWidget);
  });
  testWidgets('only process shows Chinese missing-final notice while collapsed',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:ChatReplyBody(answer:'',process:'returned only'))));
    expect(find.text(noFinalAnswer),findsOneWidget);expect(find.text('returned only'),findsNothing);
  });
  testWidgets('pure answer has no process expander',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:ChatReplyBody(answer:'保留 git status 和 RTX 4090'))));
    expect(find.text('查看过程'),findsNothing);expect(find.text('保留 git status 和 RTX 4090'),findsOneWidget);
  });
}

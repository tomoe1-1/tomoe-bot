import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';

void main() {
  test('task request remains model-only, bounded and tied to tomoe1', () async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final received=server.first.then((req) async {
      expect(req.uri.path,'/tomoe-ai/tasks/AreaBoss/run');
      final body=jsonDecode(await utf8.decoder.bind(req).join());
      expect(body,{'task':'AreaBoss','mode':'model','config':'tomoe1','allow_experimental':true,'max_actions':20});
      req.response.headers.contentType=ContentType.json;
      req.response.write('{"id":"run-1","status":"running"}');
      await req.response.close();
    });
    expect((await api.run('AreaBoss',20))['status'],'running');
    await received;api.close();await server.close(force:true);
  });

  test('chat sends current text to grounded control, not executable history to 22300',() async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final received=server.first.then((req) async {
      final body=jsonDecode(await utf8.decoder.bind(req).join());
      expect(req.uri.path,'/tomoe-ai/chat');
      expect(body['model'],'vision-model');
      expect(body['text'],'你好');
      expect(body['history'][0]['text'],'开始任务');
      expect(body.containsKey('messages'),false);
      req.response.headers.contentType=ContentType.json;
      req.response.write('{"reply":"你好"}');
      await req.response.close();
    });
    expect((await api.chat('你好',null,history:[{'role':'user','text':'开始任务'}],model:'vision-model'))['reply'],'你好');
    await received;api.close();await server.close(force:true);
  });

  test('listModels prefers vision ids and hits /models',() async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}');
    final received=server.first.then((req) async {
      expect(req.uri.path,'/models');
      req.response.headers.contentType=ContentType.json;
      req.response.write('{"object":"list","data":[{"id":"kilo-auto/free"},{"id":"nvidia/nemotron-3.5-super-vl:free"},{"id":"foo/bar:free"}]}');
      await req.response.close();
    });
    final rows=await api.listModels();
    expect(rows.first['id'],'nvidia/nemotron-3.5-super-vl:free');
    await received;api.close();await server.close(force:true);
  });

  test('HTTP success with backend refusal is still an error, never retried',() async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    var count=0;
    final subscription=server.listen((req) async {
      count++;await req.drain<void>();
      req.response.headers.contentType=ContentType.json;req.response.write('{"ok":false,"error":"busy"}');
      await req.response.close();
    });
    await expectLater(api.run('AreaBoss',20),throwsA(isA<HttpException>()));
    expect(count,1);api.close();await subscription.cancel();await server.close(force:true);
  });

  test('loop status hits /tomoe-ai/loop on the control base', () async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final received=server.first.then((req) async {
      expect(req.method,'GET');
      expect(req.uri.path,'/tomoe-ai/loop');
      req.response.headers.contentType=ContentType.json;
      req.response.write('{"ok":true,"state":"paused","activity":"已暂停","page":"exploration"}');
      await req.response.close();
    });
    final data=await api.loopStatus();
    expect(data['state'],'paused');
    expect(data['page'],'exploration');
    await received;api.close();await server.close(force:true);
  });

  test('pause and resume post to the existing loop control endpoints', () async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final seen=<String>[];
    final subscription=server.listen((req) async {
      seen.add('${req.method} ${req.uri.path}');
      final body=jsonDecode(await utf8.decoder.bind(req).join());
      expect(body,isA<Map>());
      req.response.headers.contentType=ContentType.json;
      final state=req.uri.path.endsWith('/pause')?'paused':'running';
      req.response.write('{"ok":true,"state":"$state"}');
      await req.response.close();
    });
    expect((await api.pauseLoop())['state'],'paused');
    expect((await api.resumeLoop())['state'],'running');
    expect(seen,['POST /tomoe-ai/loop/pause','POST /tomoe-ai/loop/resume']);
    api.close();await subscription.cancel();await server.close(force:true);
  });
  test('current chat uses grounded endpoint and sends history as data only',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final got=server.first.then((r)async{
      expect(r.uri.path,'/tomoe-ai/chat');
      final b=jsonDecode(await utf8.decoder.bind(r).join());
      expect(b['text'],'你好');expect(b['history'][0]['text'],'开始任务');
      expect(b.containsKey('messages'),false);
      r.response.headers.contentType=ContentType.json;r.response.write('{"reply":"你好"}');await r.response.close();
    });
    await api.chat('你好',null,history:[{'role':'user','text':'开始任务'}]);
    await got;api.close();await server.close(force:true);
  });
  test('control prepare hits the inert endpoint',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final api=BotApi('http://127.0.0.1:${server.port}',controlBase:'http://127.0.0.1:${server.port}');
    final got=server.first.then((r)async{
      expect(r.method,'POST');expect(r.uri.path,'/tomoe-ai/goals/prepare');
      final body=jsonDecode(await utf8.decoder.bind(r).join());expect(body['steps'],['AreaBoss']);
      r.response.headers.contentType=ContentType.json;r.response.write('{"executed":false,"goal":{"state":"paused"}}');await r.response.close();
    });
    expect((await api.control('goals/prepare',{'steps':['AreaBoss']}))['executed'],false);
    await got;api.close();await server.close(force:true);
  });
}

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/model_launcher.dart';

void main() {
  test('local launch rejects remote servers and alternate ports', () {
    expect(ModelLauncher.supports('http://127.0.0.1:22300'), isTrue);
    expect(ModelLauncher.supports('http://localhost:22300'), isTrue);
    for(final url in ['http://192.168.1.2:22300','http://127.0.0.1:22271','https://localhost:22300']) {
      expect(ModelLauncher.supports(url), isFalse);
    }
  });
  test('readiness requires the actual model and does not use control fallback', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var response = {'status':'ok','service':'tomoe-ai'};
    final subscription = server.listen((req) async {
      expect(req.uri.path, '/health');
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(response));
      await req.response.close();
    });
    final api = BotApi('http://127.0.0.1:${server.port}');
    expect(await ModelLauncher.probe(api), isNull);
    response = {'status':'ok','model':'Qwen3-VL-2B-Instruct'};
    expect((await ModelLauncher.probe(api))?['model'], 'Qwen3-VL-2B-Instruct');
    api.close();await subscription.cancel();await server.close(force:true);
  });
}

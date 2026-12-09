import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/model_launcher.dart';

void main() {
  tearDown(() {
    ModelLauncher.configuredAiHome = null;
    ModelLauncher.restartStackOverride = null;
  });

  test('local launch rejects remote servers and alternate ports', () {
    expect(ModelLauncher.supports('http://127.0.0.1:22300'), isTrue);
    expect(ModelLauncher.supports('http://localhost:22300'), isTrue);
    for (final url in ['http://192.168.1.2:22300', 'http://127.0.0.1:22271', 'https://localhost:22300']) {
      expect(ModelLauncher.supports(url), isFalse);
    }
    expect(ModelLauncher.supportsControl('http://127.0.0.1:22271'), isTrue);
    expect(ModelLauncher.supportsControl('http://localhost:22280'), isTrue);
    expect(ModelLauncher.supportsControl('http://192.168.1.2:22271'), isFalse);
    expect(ModelLauncher.controlPortFor('http://127.0.0.1:22280'), 22280);
    expect(ModelLauncher.controlPortFor('http://127.0.0.1'), 22271);
  });

  test('readiness requires the actual model and does not use control fallback', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var response = {'status': 'ok', 'service': 'tomoe-ai'};
    final subscription = server.listen((req) async {
      expect(req.uri.path, '/health');
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(response));
      await req.response.close();
    });
    final api = BotApi('http://127.0.0.1:${server.port}');
    expect(await ModelLauncher.probe(api), isNull);
    response = {'status': 'ok', 'model': 'Qwen3-VL-2B-Instruct'};
    expect((await ModelLauncher.probe(api))?['model'], 'Qwen3-VL-2B-Instruct');
    api.close();
    await subscription.cancel();
    await server.close(force: true);
  });

  test('probeControl validates /tomoe-ai/health on configured control port', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((req) async {
      expect(req.uri.path, '/tomoe-ai/health');
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'status': 'ok', 'service': 'tomoe-ai'}));
      await req.response.close();
    });
    final api = BotApi('http://127.0.0.1:22300', controlBase: 'http://127.0.0.1:${server.port}');
    final payload = await ModelLauncher.probeControl(api);
    expect(payload?['service'], 'tomoe-ai');
    api.close();
    await subscription.cancel();
    await server.close(force: true);
  });

  test('configuredAiHome overrides detection and inspectAiHome validates directory structure', () async {
    final temp = await Directory.systemTemp.createTemp('tomoe-ai-dir-test-');
    try {
      final emptyInspect = ModelLauncher.inspectAiHome(temp.path);
      expect(emptyInspect.exists, isTrue);
      expect(emptyInspect.isValid, isFalse);

      await File('${temp.path}/run_server.py').writeAsString('print("ok")');
      await Directory('${temp.path}/webui').create(recursive: true);
      await File('${temp.path}/webui/chat_server.py').writeAsString('print("ok")');
      await Directory('${temp.path}/.stackvenv-313/Scripts').create(recursive: true);
      await File('${temp.path}/.stackvenv-313/Scripts/pythonw.exe').writeAsString('');

      ModelLauncher.configuredAiHome = '"${temp.path}\\"';
      expect(ModelLauncher.aiHome, ModelLauncher.normalizePath(temp.path));
      final validInspect = ModelLauncher.inspectAiHome();
      expect(validInspect.isValid, isTrue);
      expect(validInspect.hasControlServer, isTrue);
      expect(validInspect.hasChatServer, isTrue);
      expect(validInspect.pythonPath, isNotNull);
      expect(validInspect.summary, contains('控制端'));
      expect(validInspect.summary, contains('对话网关'));

      final missingInspect = ModelLauncher.inspectAiHome('${temp.path}/does-not-exist');
      expect(missingInspect.exists, isFalse);
      expect(missingInspect.isValid, isFalse);
      expect(ModelLauncher.autoDetectedAiHome().contains('//'), isFalse);
    } finally {
      await temp.delete(recursive: true);
    }
  });

  test('buildStopServicesPowerShell scopes strictly to Tomoe AI control/chat ports and processes', () {
    final script = ModelLauncher.buildStopServicesPowerShell(controlPort: 22271, stopChat: true);
    expect(script, contains('@(22271,22300)'));
    expect(script, contains('run_server'));
    expect(script, contains('start_model'));
    expect(script, contains('chat_server'));
    expect(script, isNot(contains('chess_pro')));
    expect(script, isNot(contains('flywheel')));
    expect(script, isNot(contains('tomoe-bot')));

    final controlOnly = ModelLauncher.buildStopServicesPowerShell(controlPort: 22280, stopChat: false);
    expect(controlOnly, contains('@(22280)'));
    expect(controlOnly, isNot(contains('22300')));
  });
}

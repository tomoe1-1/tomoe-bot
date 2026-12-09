import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/error_log_exporter.dart';
import 'package:tomoe_bot/main.dart';
import 'package:tomoe_bot/model_launcher.dart';
import 'package:tomoe_bot/oasx_scheduler.dart';

class _MockLogApi extends BotApi {
  final Map<String, Map<String, dynamic>> runDetails;
  final bool offline;

  _MockLogApi({
    this.runDetails = const {},
    this.offline = false,
  }) : super('http://127.0.0.1:22300');

  @override
  Future<Map<String, dynamic>> request(String path, [Map<String, dynamic>? data]) async {
    if (offline) {
      throw const SocketException('Connection refused');
    }
    for (final entry in runDetails.entries) {
      if (path.endsWith('/tomoe-ai/runs/${entry.key}')) {
        return entry.value;
      }
    }
    return {'ok': true, 'tasks': [], 'runs': []};
  }
}

void main() {
  tearDown(() {
    ErrorLogExporter.clearClientErrors();
    ErrorLogExporter.exportOverride = null;
    ErrorLogExporter.revealOverride = null;
    ModelLauncher.configuredAiHome = null;
  });

  group('ErrorLogExporter extraction & redaction', () {
    test('ignores 200 OK polling with 422/500 port numbers and benign error:null fields', () {
      const sample = '''
INFO:     127.0.0.1:51422 - "GET /tomoe-ai/loop HTTP/1.1" 200 OK
INFO:     127.0.0.1:55500 - "GET /tomoe-ai/runs HTTP/1.1" 200 OK
INFO:     task state snapshot: last_error: null, actions: 12
INFO:     127.0.0.1:60001 - "GET /tomoe-ai/tasks HTTP/1.1" 200 OK
INFO:     127.0.0.1:60002 - "GET /tomoe-ai/health HTTP/1.1" 200 OK
INFO:     127.0.0.1:60003 - "GET /tomoe-ai/goals HTTP/1.1" 200 OK
INFO:     127.0.0.1:61897 - "POST /tomoe-ai/tasks/MysteryShop/run HTTP/1.1" 409 Conflict
INFO:     127.0.0.1:51422 - "GET /tomoe-ai/health HTTP/1.1" 200 OK
''';
      final extracted = ErrorLogExporter.extractErrorExcerpts(sample);
      expect(extracted.blockCount, 1);
      expect(extracted.excerpt, contains('409 Conflict'));
      expect(extracted.excerpt, isNot(contains('55500')));
      expect(extracted.excerpt, isNot(contains('last_error: null')));
    });

    test('preserves full Python traceback blocks and collapses repetitive warnings', () {
      const sample = '''
INFO     2026-12-09 10:10:00.001 │ starting task
WARNING  2026-12-09 10:10:01.001 │ Image frame expired; retry matching once with the same local screenshot
WARNING  2026-12-09 10:10:01.050 │ Image frame expired; retry matching once with the same local screenshot
WARNING  2026-12-09 10:10:01.100 │ Image frame expired; retry matching once with the same local screenshot
WARNING  2026-12-09 10:10:01.150 │ Image frame expired; retry matching once with the same local screenshot
INFO     2026-12-09 10:10:02.000 │ before crash
Traceback (most recent call last):
  File "F:/tomoe-ai/server/worker.py", line 88, in run
    step()
  File "F:/tomoe-ai/server/device.py", line 42, in step
    raise RuntimeError("ADB connection reset by peer")
RuntimeError: ADB connection reset by peer
INFO     2026-12-09 10:10:02.500 │ cleanup done
''';
      final extracted = ErrorLogExporter.extractErrorExcerpts(sample, includeWarnings: true);
      expect(extracted.excerpt, contains('Traceback (most recent call last):'));
      expect(extracted.excerpt, contains('File "F:/tomoe-ai/server/device.py"'));
      expect(extracted.excerpt, contains('RuntimeError: ADB connection reset by peer'));
      expect(extracted.excerpt, contains('同类日志重复 3 次已折叠'));
    });

    test('redacts bearer tokens, sk- keys, and json/query secrets', () {
      const raw = 'Authorization: Bearer secretToken1234567890\n'
          'Failed with key sk-proj-abcdefghijklmnop1234\n'
          '{"api_key": "my-top-secret-key", "upload_key": "up-secret-99"}\n'
          'request url: ?token=abc123456789&ok=1';
      final redacted = ErrorLogExporter.redactSecrets(raw);
      expect(redacted, isNot(contains('secretToken1234567890')));
      expect(redacted, isNot(contains('sk-proj-abcdefghijklmnop1234')));
      expect(redacted, isNot(contains('my-top-secret-key')));
      expect(redacted, isNot(contains('up-secret-99')));
      expect(redacted, isNot(contains('abc123456789')));
      expect(redacted, contains('***REDACTED***'));
    });

    test('readFileTail reads only bounded trailing bytes cleanly', () async {
      final dir = await Directory.systemTemp.createTemp('tomoe-tail-test-');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/big.log');
      final buf = StringBuffer();
      for (var i = 0; i < 400; i++) {
        buf.writeln('INFO 2026-12-09 line-$i 正常轮询日志内容');
      }
      buf.writeln('ERROR 2026-12-09 final-crash-marker');
      await f.writeAsString(buf.toString());

      final tail = await ErrorLogExporter.readFileTail(f, maxBytes: 512);
      expect(tail.truncated, isTrue);
      expect(tail.text, contains('final-crash-marker'));
      expect(tail.text, isNot(contains('line-0')));
    });
  });

  group('ErrorLogExporter end-to-end export', () {
    test('exports deduplicated failed runs, worker errors, server errors, and client errors', () async {
      final root = await Directory.systemTemp.createTemp('tomoe-export-e2e-');
      addTearDown(() => root.delete(recursive: true));
      final botHome = Directory('${root.path}/bot')..createSync(recursive: true);
      final aiDir = Directory('${root.path}/ai')..createSync(recursive: true);
      final outDir = Directory('${root.path}/out');

      // Service logs: server.log with mixed 200 OK + 500 error + API key secret
      final serverLog = File('${aiDir.path}/models/server.log')..createSync(recursive: true);
      await serverLog.writeAsString('''
INFO:     127.0.0.1:51422 - "GET /tomoe-ai/runs HTTP/1.1" 200 OK
ERROR:    Unhandled exception in route /tomoe-ai/chat (Bearer secret_abc123456789)
Traceback (most recent call last):
  File "app.py", line 120, in chat
    raise ValueError("upstream gateway timeout")
ValueError: upstream gateway timeout
INFO:     127.0.0.1:51422 - "POST /tomoe-ai/chat HTTP/1.1" 500 Internal Server Error
''');

      // Clean launcher log (should appear in no-error scanned list)
      final modelStartLog = File('${botHome.path}/model-start.log');
      await modelStartLog.writeAsString('INFO:     127.0.0.1:50001 - "GET /health HTTP/1.1" 200 OK\n');

      // Failed worker run directory
      final failedRunDir = Directory('${aiDir.path}/data/model-runs/runerr01')..createSync(recursive: true);
      await File('${failedRunDir.path}/worker.log').writeAsString('''
INFO     2026-12-09 10:20:00.000 │ [UI] page_main
WARNING  2026-12-09 10:20:03.000 │ ESC recovery 2/3: Cannot goto page[page_main]
ERROR    2026-12-09 10:20:05.000 │ GameStuckError: stuck on unknown modal
''');
      await File('${failedRunDir.path}/events.jsonl').writeAsString(
        '{"type":"start","task":"AreaBoss","config":"tomoe1"}\n'
        '{"type":"error","task":"AreaBoss","config":"tomoe1","error":"GameStuckError"}\n',
      );

      // Healthy worker run directory (should NOT be exported as error worker)
      final okRunDir = Directory('${aiDir.path}/data/model-runs/runok02')..createSync(recursive: true);
      await File('${okRunDir.path}/worker.log').writeAsString(
        'INFO     2026-12-09 10:21:00.000 │ [UI] page_main\n'
        'WARNING  2026-12-09 10:21:01.000 │ Device 127.0.0.1:16448 is offline, disconnect it before connecting\n'
        'INFO     2026-12-09 10:21:05.000 │ task completed cleanly\n',
      );
      await File('${okRunDir.path}/events.jsonl').writeAsString(
        '{"type":"done","task":"DailyTrifles","config":"tomoe1","stats":{"task_completed":true}}\n',
      );

      ErrorLogExporter.recordClientError('connection', 'SocketException: connection refused');
      final api = _MockLogApi(
        runDetails: {
          'runerr01': {
            'id': 'runerr01',
            'events': [
              {'type': 'action', 'page': 'page_main'},
              {'type': 'error', 'error': 'GameStuckError'},
            ],
          },
        },
      );
      addTearDown(api.close);

      final result = await ErrorLogExporter.export(
        api: api,
        aiDir: aiDir.path,
        botHome: botHome.path,
        outputDir: outDir.path,
        connection: '服务已连接',
        activeProfile: 'tomoe1',
        status: {
          'runs': [
            {
              'id': 'runerr01',
              'task': 'AreaBoss',
              'name': '地域鬼王',
              'config': 'tomoe1',
              'status': 'error',
              'stats': {'error': 'GameStuckError', 'actions': 4},
            },
            {
              'id': 'runok02',
              'task': 'DailyTrifles',
              'name': '每日琐事',
              'config': 'tomoe1',
              'status': 'done',
              'stats': {'task_completed': true, 'actions': 6},
            },
          ],
        },
        schedulerFailedTasks: [
          OasxFailedRowData(
            runId: 'runerr01',
            taskId: 'AreaBoss',
            chineseName: '地域鬼王',
            reason: 'GameStuckError',
            failedAt: DateTime(2026, 12, 9, 10, 20, 5),
            autoRetryScheduled: false,
          ),
        ],
        messages: [
          {'role': 'user', 'text': '私密正常聊天内容不应出现在报错日志里'},
          {'role': 'error', 'text': '请求未得到确认：TimeoutException'},
        ],
        now: DateTime(2026, 12, 9, 10, 30, 0),
      );

      expect(File(result.filePath).existsSync(), isTrue);
      expect(result.filePath, endsWith('tomoe-error-log-20261209-103000.log'));
      // Deduplicated across status['runs'] and schedulerFailedTasks
      expect(result.failedRunCount, 1);
      expect(result.workerErrorFileCount, 1);
      expect(result.serverErrorBlockCount, greaterThanOrEqualTo(1));
      expect(result.clientErrorCount, greaterThanOrEqualTo(2));

      expect(result.content, contains('GameStuckError'));
      expect(result.content, contains('ValueError: upstream gateway timeout'));
      expect(result.content, contains('SocketException: connection refused'));
      expect(result.content, contains('请求未得到确认：TimeoutException'));
      expect(result.content, isNot(contains('私密正常聊天内容不应出现在报错日志里')));
      expect(result.content, isNot(contains('secret_abc123456789')));
      expect(result.content, contains('Worker runok02（无报错）'));
    });

    test('exports cleanly even when backend API is offline', () async {
      final root = await Directory.systemTemp.createTemp('tomoe-export-offline-');
      addTearDown(() => root.delete(recursive: true));
      final api = _MockLogApi(offline: true);
      addTearDown(api.close);

      final result = await ErrorLogExporter.export(
        api: api,
        aiDir: '${root.path}/missing-ai',
        botHome: '${root.path}/missing-bot',
        outputDir: '${root.path}/out',
        connection: '连接异常',
        currentError: 'SocketException: Connection refused',
        now: DateTime(2026, 12, 9, 10, 45, 0),
      );

      expect(File(result.filePath).existsSync(), isTrue);
      expect(result.clientErrorCount, 1);
      expect(result.content, contains('SocketException: Connection refused'));
    });
  });

  group('Workbench one-click error log export UI', () {
    testWidgets('top bar, log view, and Plans export buttons trigger export and open summary dialog', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-export-ui-'));
      addTearDown(() => tester.runAsync(() => folder!.delete(recursive: true)));
      final stateFile = File('${folder!.path}/state.json');
      await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
            'base': 'http://127.0.0.1:22300',
            'background': 'minimal',
            'character_motion': false,
            'messages': [],
          })));
      await tester.runAsync(() => File('${folder.path}/oasx-scheduler.json').writeAsString(jsonEncode({
            'version': 1,
            'active_profile': 'mumu-0',
            'profiles': {
              'mumu-0': ScriptProfileSchedule.seed('mumu-0').toJson(),
            },
            'flows': [],
            'timers': [],
          })));

      var exportCalls = 0;
      String? revealedPath;
      ErrorLogExporter.exportOverride = ({
        api,
        aiDir,
        botHome,
        outputDir,
        connection = '',
        currentError = '',
        modelNotice = '',
        notice = '',
        modelReady = false,
        activeProfile = '',
        status = const {},
        health = const {},
        updateStatus = const {},
        messages = const [],
        schedulerFailedTasks = const [],
        schedulerDispatchNotices = const {},
        now,
      }) async {
        exportCalls++;
        final path = '${outputDir ?? folder.path}/tomoe-error-log-test-$exportCalls.log';
        return ErrorLogExportResult(
          filePath: path,
          content: 'ERROR: mock runtime failure #$exportCalls',
          exportedAt: DateTime(2026, 12, 9, 11, 0, 0),
          failedRunCount: 1,
          workerErrorFileCount: 1,
          serverErrorBlockCount: 2,
          clientErrorCount: 1,
          scannedFilesCount: 4,
          byteLength: 1024,
        );
      };
      ErrorLogExporter.revealOverride = (path) async {
        revealedPath = path;
        return true;
      };

      final api = _MockLogApi();
      addTearDown(api.close);
      var restored = false;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(1320, 900), disableAnimations: true),
          child: Workbench(
            stateFile: stateFile,
            apiOverride: api,
            connectOnStart: false,
            onHistoryRestored: () => restored = true,
          ),
        ),
      ));
      for (var i = 0; i < 50 && !restored; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      // 1. Click top bar button
      final topBtn = find.byKey(const ValueKey('export_error_logs_button'));
      expect(topBtn, findsOneWidget);
      await tester.tap(topBtn);
      await tester.pumpAndSettle();

      expect(exportCalls, 1);
      expect(find.text('报错日志已一键导出'), findsOneWidget);
      expect(find.textContaining('ERROR: mock runtime failure #1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('error_log_dialog_reveal_button')));
      await tester.pumpAndSettle();
      expect(revealedPath, endsWith('tomoe-error-log-test-1.log'));

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      // 2. Navigate to 运行记录 and click its prominent export button
      await tester.tap(find.text('运行记录'));
      await tester.pumpAndSettle();
      final logViewBtn = find.byKey(const ValueKey('log_view_export_error_logs_button'));
      expect(logViewBtn, findsOneWidget);
      await tester.tap(logViewBtn);
      await tester.pumpAndSettle();
      expect(exportCalls, 2);
      expect(find.text('报错日志已一键导出'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      // 3. Navigate to 流程与定时 and verify the failed-tasks bar export button
      await tester.tap(find.text('流程与定时'));
      await tester.pumpAndSettle();
      final plansBtn = find.byKey(const ValueKey('plans_export_error_logs_button'));
      expect(plansBtn, findsOneWidget);
      await tester.tap(plansBtn);
      await tester.pumpAndSettle();
      expect(exportCalls, 3);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Workbench top bar has no overflow at minimum window size 960x680', (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-minsize-ui-'));
      addTearDown(() => tester.runAsync(() => folder!.delete(recursive: true)));
      final stateFile = File('${folder!.path}/state.json');
      await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
            'base': 'http://127.0.0.1:22300',
            'background': 'minimal',
            'character_motion': false,
            'messages': [],
          })));

      final api = _MockLogApi();
      addTearDown(api.close);
      var restored = false;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(960, 680), disableAnimations: true),
          child: Workbench(
            stateFile: stateFile,
            apiOverride: api,
            connectOnStart: false,
            onHistoryRestored: () => restored = true,
          ),
        ),
      ));
      for (var i = 0; i < 50 && !restored; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      expect(find.byKey(const ValueKey('export_error_logs_button')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}

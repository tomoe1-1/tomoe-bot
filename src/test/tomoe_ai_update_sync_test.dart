import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/learning_panel.dart';

class _FakeUpdateApi extends BotApi {
  _FakeUpdateApi({this.supportAsync = true}) : super('http://127.0.0.1:22300');

  final bool supportAsync;
  final List<String> calls = [];
  Map<String, dynamic> savedConfig = {
    'client_id': 'u_test123456',
    'enabled': true,
    'hub_url': '',
    'update_manifest_url': '',
    'upload_key': '',
  };
  int _progressPoll = 0;

  @override
  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) async {
    calls.add(path);
    if (path.startsWith('contribution/config')) {
      if (body != null) {
        if (body['hub_url'] != null) savedConfig['hub_url'] = body['hub_url'];
        if (body['update_manifest_url'] != null) {
          savedConfig['update_manifest_url'] = body['update_manifest_url'];
        }
        return {'ok': true, 'config': Map<String, dynamic>.from(savedConfig), 'message': 'ok'};
      }
      return {
        'ok': true,
        'config': Map<String, dynamic>.from(savedConfig),
        'installed_version': {'version': '1.0.10', 'models_version': '1.0.10'},
        'pending': {'scanned': false},
      };
    }
    if (path == 'update/status') {
      return {
        'ok': true,
        'installed': {'version': '1.0.10', 'models_version': '1.0.10'},
        'backups': <String>[],
      };
    }
    if (path == 'update/check') {
      return {
        'ok': true,
        'configured': true,
        'has_update': true,
        'installed': {'version': '1.0.10', 'models_version': '1.0.10'},
        'latest': {
          'version': '1.0.11',
          'kind': 'full',
          'size_mb': 3.5,
          'notes': 'v1.0.11 test release',
          'sha256': '0123456789abcdef0123456789abcdef',
        },
      };
    }
    if (path == 'update/apply-async') {
      if (!supportAsync) {
        throw Exception('HTTP 404: Not Found');
      }
      return {'ok': true, 'started': true};
    }
    if (path == 'update/progress') {
      _progressPoll++;
      if (_progressPoll == 1) {
        return {
          'ok': true,
          'running': true,
          'stage': 'downloading',
          'percent': 50.0,
          'message': '正在下载 v1.0.11：1.8 / 3.5 MB（50%）· 2.00 MB/s',
        };
      }
      return {
        'ok': true,
        'running': false,
        'stage': 'done',
        'percent': 100.0,
        'message': '已更新至 v1.0.11',
        'result': {
          'ok': true,
          'updated_to': '1.0.11',
          'updated_live_count': 28,
          'staged_restart_count': 0,
          'restart_required': false,
        },
      };
    }
    if (path == 'update/apply') {
      return {
        'ok': true,
        'updated_to': '1.0.11',
        'updated_live_count': 28,
        'staged_restart_count': 0,
        'restart_required': false,
      };
    }
    return {'ok': true};
  }
}

void main() {
  testWidgets('LearningPanel prefills default Hub/Manifest URLs and applies async update with progress', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _FakeUpdateApi(supportAsync: true);
    final key = GlobalKey<LearningPanelState>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LearningPanel(key: key, api: api, active: true))));
    await tester.pumpAndSettle();

    key.currentState!.openSection(6);
    await tester.pumpAndSettle();

    // Even when backend returns empty hub_url / update_manifest_url, UI pre-fills official defaults.
    expect(key.currentState!.hubUrlCtrl.text, kDefaultTomoeHubUrl);
    expect(key.currentState!.manifestUrlCtrl.text, kDefaultTomoeManifestUrl);

    // Trigger check update -> auto-saves missing default endpoints on backend and discovers v1.0.11
    await tester.ensureVisible(find.text('检查最新更新'));
    await tester.tap(find.text('检查最新更新'));
    await tester.pumpAndSettle();
    expect(api.savedConfig['hub_url'], kDefaultTomoeHubUrl);
    expect(api.savedConfig['update_manifest_url'], kDefaultTomoeManifestUrl);
    expect(find.textContaining('拉取并应用 v1.0.11'), findsOneWidget);

    // Apply update -> uses apply-async + progress polling
    await tester.ensureVisible(find.textContaining('拉取并应用 v1.0.11'));
    await tester.tap(find.textContaining('拉取并应用 v1.0.11'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认拉取更新'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(api.calls.contains('update/apply-async'), isTrue);
    expect(api.calls.contains('update/progress'), isTrue);
    expect(key.currentState!.notice, contains('已更新至 v1.0.11'));
  });

  testWidgets('LearningPanel falls back to sync applyUpdate when backend lacks apply-async', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _FakeUpdateApi(supportAsync: false);
    final key = GlobalKey<LearningPanelState>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LearningPanel(key: key, api: api, active: true))));
    await tester.pumpAndSettle();

    key.currentState!.openSection(6);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('检查最新更新'));
    await tester.tap(find.text('检查最新更新'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('拉取并应用 v1.0.11'));
    await tester.tap(find.textContaining('拉取并应用 v1.0.11'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认拉取更新'));
    await tester.pumpAndSettle();

    expect(api.calls.contains('update/apply'), isTrue);
    expect(key.currentState!.notice, contains('已更新至 v1.0.11'));
  });
}

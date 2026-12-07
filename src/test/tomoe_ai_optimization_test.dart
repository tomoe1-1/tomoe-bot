import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/api.dart';
import 'package:tomoe_bot/chat_content.dart';
import 'package:tomoe_bot/chat_reply.dart';
import 'package:tomoe_bot/goal_panel.dart';
import 'package:tomoe_bot/learning_panel.dart';
import 'package:tomoe_bot/main.dart';
import 'package:tomoe_bot/task_presentation.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _Phase5MockApi extends BotApi {
  _Phase5MockApi() : super('http://127.0.0.1:22300');
  final calls = <(String, Map<String, dynamic>?)>[];
  Map<String, dynamic>? goal;
  bool contribEnabled = false;
  List<Map<String, dynamic>> chatReplies = [];
  List<Map<String, dynamic>> modelRows = [
    {'id': 'nvidia/nemotron-3.5-super-vl:free'},
    {'id': 'kilo-auto/free'},
  ];

  @override
  Future<List<Map<String, dynamic>>> listModels() async => modelRows;

  @override
  Future<Map<String, dynamic>> chat(
    String text,
    String? image, {
    String? selectedTask,
    int maxActions = 20,
    List<Map<String, String>> history = const [],
    String? model,
    bool? useTools,
    String? profile,
    List<String>? targetProfiles,
  }) async {
    calls.add(('chat:$model', {
      'text': text,
      'model': model,
      if (useTools != null) 'use_tools': useTools,
      if (profile != null) 'profile': profile,
      if (targetProfiles != null) 'target_profiles': targetProfiles,
    }));
    if (chatReplies.isNotEmpty) return chatReplies.removeAt(0);
    return {'reply': '默认中文回复', 'final': '默认中文回复', 'source': 'model', 'kind': 'model', 'used_model': model ?? 'kilo-auto/free'};
  }

  @override
  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) async {
    calls.add((path, body));
    if (path.startsWith('goals/current')) return {'goal': goal, 'device': {'state': 'free', 'owners': [], 'reason': '空闲'}};
    if (path.endsWith('/abandon')) {
      goal = {...goal!, 'state': 'abandoned', 'reason': '未完成搁置，不是完成'};
      return {'goal': goal, 'executed': false, 'completed': false};
    }
    if (path.endsWith('/reconcile')) {
      return {
        'read_only': true,
        'state_unchanged': true,
        'executed': false,
        'verification': {
          'state': 'needs_verification',
          'task': 'KekkaiUtilize',
          'run_id': 'run-1',
          'historical': false,
          'reason': '缺少任务完成证明',
          'cleanup_verification': {
            'verified': true,
            'last_frame': 'frame_03',
            'reason': '已核逐帧庭院退出证据；不是日常完成证明',
          },
          'certificate': {
            'issued': false,
            'claim': '未签发：缺真实生产者或自动退出证据',
          },
        },
      };
    }
    if (path == 'train/status') {
      return {
        'alive': true,
        'pid': 1234,
        'state': 'waiting',
        'state_label': '等待下一轮',
        'phase_label': '等待下一轮',
        'cycle': 12,
        'progress': 0.5,
        'current': {'version': 2, 'n_labels': 45, 'top1': 0.912, 'macro_top1': 0.865, 'certified': true},
        'recent': [
          {'cycle': 12, 'decision': 'keep_current', 'top1': 0.912},
        ],
      };
    }
    if (path == 'model') return {'version': 2, 'n_labels': 45};
    if (path.startsWith('discovery/candidates') && body == null) {
      return {
        'count': 1,
        'candidates': [
          {'id': 'abcd1234', 'status': 'pending', 'source': 'vision', 'page': 'page_main', 'confidence': 0.42, 'ood': true, 'reason': 'low_confidence'},
        ],
      };
    }
    if (path == 'discovery/candidates/abcd1234/confirm') {
      return {'id': 'abcd1234', 'status': 'confirmed', 'label': body?['label']};
    }
    if (path == 'exploration/guide') return {'count': 0, 'guide': []};
    if (path.startsWith('exploration/trajectories')) return {'count': 0, 'trajectories': []};
    if (path == 'exploration/policy') {
      final t = '${body?['target'] ?? ''}';
      final deny = t.contains('BUY');
      return {
        'target': t,
        'class': deny ? 'deny' : 'allow',
        'safe': !deny,
        'deny_reason': deny ? 'purchase' : null,
        'allow_category': deny ? null : 'pve_entry',
      };
    }
    if (path == 'learned/tasks') return {'count': 0, 'tasks': []};
    if (path == 'hybrid/policy') {
      return {
        'local_confidence_threshold': 0.7,
        'llm': {'proxy': 'disabled', 'on_no_selection': 'stop_wait_human'},
      };
    }
    if (path == 'learning/policy') return {'archive_only_success': true};
    if (path == 'hybrid/decide') {
      return {
        'tier': 'local_liquid',
        'action': 'click:PAGE_MAIN_GOTO_EXPLORATION',
        'candidates': ['click:PAGE_MAIN_GOTO_EXPLORATION'],
        'reason': 'confident + learned + visible',
        'execution_dispatched': false,
      };
    }
    if (path == 'acceptance/report') {
      return {
        'ok': true,
        'execution_dispatched': false,
        'generated_at': '2026-11-27T18:27:48',
        'summary': {
          'total_runnable': 43,
          'passed_count': 43,
          'real_log_models': 40,
          'teacher_distilled_models': 3,
          'macro_top1': 0.9102,
          'macro_precision_at_conf': 0.9729,
          'safety_violations': 0,
          'grades': {'OFFLINE_READY': 29, 'OFFLINE_PARTIAL': 8, 'HYBRID_ASSISTED': 3, 'TEACHER_VERIFIED': 3},
        },
      };
    }
    if (path == 'teacher/scope') {
      return {
        'ok': true,
        'runnable_count': 43,
        'cfc_checkpoints_available': 43,
        'cfc_real_log_count': 40,
        'cfc_teacher_distilled_count': 3,
      };
    }
    if (path == 'bot/permissions') {
      if (body != null) {
        return {
          'ok': true,
          'screenshot_vision': body['screenshot_vision'] ?? true,
          'direct_game_op': body['direct_game_op'] ?? false,
          'auto_self_heal': body['auto_self_heal'] ?? false,
        };
      }
      return {
        'ok': true,
        'screenshot_vision': true,
        'direct_game_op': false,
        'auto_self_heal': false,
      };
    }
    if (path.startsWith('bot/screen')) {
      return {
        'ok': true,
        'page_guess': 'dialog_exit_battle',
        'confidence': 0.96,
        'fusion_mode': 'cv+ocr_modal',
        'ocr_backend': 'tomoe-local-ppocrv6-onnx-cv',
        'uses_oas_22268': false,
        'elapsed_ms': 42.5,
        'matched_anchors': [
          {'asset': 'I_CHECK_MAIN', 'page': 'page_main', 'score': 0.91, 'dimmed': true}
        ],
        'visible_safe_buttons': [
          {'label': 'click:I_UI_CANCEL', 'score': 0.94}
        ],
        'ocr_text_summary': '确认退出战斗吗 | 取消 | 确定',
        'ocr_items': [
          {'ocr_text': '确认退出战斗吗', 'score': 0.98},
          {'ocr_text': '取消', 'score': 0.96},
        ],
        'ocr_clickable_elements': [
          {'tag': 'ocr_cancel', 'text': '取消', 'score': 0.96},
        ],
        'cv_diagnostics': {
          'luma_mean': 58.2,
          'sharpness_laplacian': 210.4,
          'modal_overlay_hint': true,
          'is_dark_or_loading': false,
          'red_dots': [],
        },
      };
    }
    if (path == 'bot/self-heal') {
      return {
        'ok': true,
        'page_after': 'page_main',
        'actions_taken': [
          {'step': 1, 'page': 'dialog_exit_battle', 'target': 'click:I_UI_CANCEL', 'changed': true},
        ],
      };
    }
    if (path == 'ocr/health') {
      return {
        'ok': true,
        'engine': 'tomoe-local-ppocrv6-onnx-cv',
        'ocr_version': 'PP-OCRv6_medium',
        'opencv_version': '5.0.0',
        'uses_oas_22268': false,
        'dict_size': 18750,
        'loaded': true,
        'threads': 4,
        'det_limit_side_len': 960,
        'cache': {'hits': 12, 'misses': 3},
        'stats': {'single_line_calls': 8, 'detect_calls': 5},
      };
    }
    if (path.startsWith('contribution/config')) {
      if (body != null) {
        if (body['enabled'] is bool) contribEnabled = body['enabled'] as bool;
        return {
          'ok': true,
          'config': {
            'enabled': contribEnabled,
            'share_training_data': true,
            'share_model_iterations': true,
            'auto_sync': true,
            'client_id': 'u_test001',
            'hub_url': body['hub_url'] ?? 'https://hub.example.com:22290',
            'update_manifest_url': body['update_manifest_url'] ?? '',
          },
          'message': contribEnabled ? '已保存协同优化与更新配置（已启用贡献同步）' : '已保存协同优化与更新配置（当前未勾选贡献）',
        };
      }
      return {
        'ok': true,
        'config': {
          'enabled': contribEnabled,
          'share_training_data': true,
          'share_model_iterations': true,
          'auto_sync': true,
          'client_id': 'u_test001',
          'hub_url': 'https://hub.example.com:22290',
          'update_manifest_url': '',
        },
        'installed_version': {'version': '1.0.0', 'models_version': '2026.11.28.1', 'zero_source': true},
        'pending': {'training_data_count': 2, 'model_iteration_count': 1, 'total_files': 3, 'total_mb': 1.2, 'scanned': true},
        'last_sync_status': 'uploaded',
        'last_sync_at': '2026-11-28T23:40:00+08:00',
        'history': [
          {'mode': 'hub_upload', 'files': 3, 'git_commit': 'abcdef123456'},
        ],
      };
    }
    if (path == 'contribution/preview') {
      return {
        'ok': true,
        'enabled': contribEnabled,
        'training_data_count': 2,
        'model_iteration_count': 1,
        'total_files': 3,
        'total_mb': 1.25,
        'items': [
          {'kind': 'training_data', 'rel_path': 'data/teacher_distill/ep1.jsonl', 'size_bytes': 2048, 'sha256': '11223344'},
          {'kind': 'model_iteration', 'rel_path': 'models/model_v2.npz', 'size_bytes': 102400, 'sha256': '55667788'},
        ],
      };
    }
    if (path == 'contribution/sync') {
      return {'ok': true, 'status': 'uploaded', 'uploaded_files': 3};
    }
    if (path == 'update/status') {
      return {
        'ok': true,
        'installed': {'version': '1.0.0', 'models_version': '2026.11.28.1', 'zero_source': true},
        'backups': ['from_0.9.9_20261128_230000'],
        'pending_restart_update': {
          'target_version': '1.0.2',
          'files': ['bot/tomoe-bot.exe'],
        },
      };
    }
    if (path == 'update/check') {
      return {
        'ok': true,
        'configured': true,
        'has_update': true,
        'installed': {'version': '1.0.0'},
        'latest': {
          'version': '1.0.2',
          'kind': 'models',
          'size_mb': 4.5,
          'notes': '社区数据迭代升级',
          'sha256': '0123456789abcdef0123456789abcdef',
        },
      };
    }
    if (path == 'update/apply') {
      return {
        'ok': true,
        'updated_to': '1.0.2',
        'updated_live_count': 2,
        'staged_restart_count': 0,
        'restart_required': false,
      };
    }
    if (path == 'update/rollback') {
      return {'ok': true, 'restored_files': 2, 'version': '0.9.9', 'restored_from': 'from_0.9.9_20261128_230000'};
    }
    return {'skills': [], 'workflows': [], 'schedules': []};
  }
}

void main() {
  group('Chinese chat display & model policy', () {
    test('quarantines we-framed English deliberation and plural system instructions', () {
      const sample1 = 'We have a user request: "还有多久过中国年" (How long until Chinese New Year) plus a context tag. '
          'According to the developer instruction, we must strictly follow the game system return real result when user requests to play Onmyoji. '
          'We must not fabricate results. We must not say cannot. We need to respond in Chinese, as user used Chinese. '
          'We should answer the question about Chinese New Year honestly without fabricating.';
      final c1 = ChatContent.fromResponse({'reply': sample1}, historical: true, previousUser: '还有多久过中国年');
      expect(c1.hasFinal, isFalse);
      expect(c1.status, 'legacy_unconfirmed_process');
      expect(c1.original, sample1);
      expect(c1.display, legacyUnconfirmedAnswer);

      const sample2 = 'The user asks "还有多久过中国年" (How long until Chinese New Year). '
          'The system instructions say: I am an automatic game workbench for Onmyoji (阴阳师). '
          'I can view task lists, start/stop game tasks, view progress. '
          'I should answer the question about Chinese New Year honestly. Since I do not have real-time date, I should state that clearly.';
      final c2 = ChatContent.fromResponse({'reply': sample2}, historical: false, previousUser: '还有多久过中国年');
      expect(c2.hasFinal, isFalse);
      expect(c2.status, 'unconfirmed_process');
      expect(c2.original, sample2);
    });

    test('quarantines mostly-English reply even with incidental Chinese term', () {
      const mostlyEn = 'Sure! Here is a detailed explanation regarding 阴阳师 task automation and why the previous run stopped unexpectedly. '
          'Please verify that the emulator window is visible and that the image service port is listening before starting a new bounded attempt.';
      final c = ChatContent.fromResponse({'reply': mostlyEn}, previousUser: '为什么停了');
      expect(c.hasFinal, isFalse);
      expect(c.status, 'non_chinese_original');
      expect(c.original, mostlyEn);
      expect(c.display, contains('简体中文'));
    });

    test('quarantines verbatim prompt echo and excludes it from historyTurns', () {
      final c = ChatContent.fromResponse({'reply': '最近股票是不是股灾了'}, previousUser: '最近股票是不是股灾了');
      expect(c.hasFinal, isFalse);
      expect(c.status, 'echo_reply');
      expect(c.original, '最近股票是不是股灾了');
      final turns = ChatContent.historyTurns([
        {'role': 'user', 'text': '最近股票是不是股灾了'},
        {'role': 'assistant', 'source': 'model', 'text': '最近股票是不是股灾了', 'final': '最近股票是不是股灾了', 'content_version': 2, 'has_final': true},
      ]);
      expect(turns, [
        {'role': 'user', 'text': '最近股票是不是股灾了'},
      ]);
    });

    test('formatRuntimeDisplay summarizes Python traceback into Chinese and folds raw stack', () {
      const raw = '回复中的操作状态缺少运行证据，已拦截。\n'
          '最近任务：地域鬼王；记录 a34940b3；状态 error。\n'
          'Traceback (most recent call last):\n'
          '  File "live.py", line 238, in run\n'
          'module.exception.ScriptError: Image server connection failed: tcp://127.0.0.1:22269';
      final formatted = formatRuntimeDisplay(raw);
      expect(formatted.summary, contains('OAS 图像服务（22269）未启动'));
      expect(formatted.summary, isNot(contains('Traceback (most recent call last):')));
      expect(formatted.detail, startsWith('Traceback (most recent call last):'));
    });

    test('pickPreferredChatModel prefers Chinese non-reasoning model for text and VL for images', () {
      final models = [
        {'id': 'nvidia/nemotron-3.5-super-vl:free'},
        {'id': 'nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free'},
        {'id': 'kilo-auto/free'},
        {'id': 'inclusionai/ling-3.1-flash-1019-free'},
      ];
      expect(pickPreferredChatModel(models, hasImage: false), 'kilo-auto/free');
      expect(pickPreferredChatModel(models, hasImage: false, exclude: {'kilo-auto/free'}), 'inclusionai/ling-3.1-flash-1019-free');
      expect(pickPreferredChatModel(models, hasImage: true), 'nvidia/nemotron-3.5-super-vl:free');
    });

    testWidgets('ChatReplyBody folds technical detail and exposes retry button', (tester) async {
      var retried = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChatReplyBody(
            answer: '已拦截异常。',
            technicalDetail: 'Traceback (most recent call last):\nRuntimeError: boom',
            onRetryChinese: () => retried = true,
          ),
        ),
      ));
      expect(find.text('已拦截异常。'), findsOneWidget);
      expect(find.textContaining('RuntimeError: boom'), findsNothing);
      await tester.tap(find.text('查看技术详情'));
      await tester.pumpAndSettle();
      expect(find.textContaining('RuntimeError: boom'), findsOneWidget);
      await tester.tap(find.text('换中文模型重答'));
      expect(retried, isTrue);
    });
  });

  group('GoalPanel v5 abandon & cleanup verification', () {
    testWidgets('abandon requires confirmation and never resumes, reconcile shows cleanup verification', (tester) async {
      final api = _Phase5MockApi();
      api.goal = {
        'id': 'g-v5',
        'run_id': 'run-1',
        'state': 'needs_verification',
        'name': '结界蹭卡',
        'steps': ['KekkaiUtilize'],
        'index': 0,
        'reason': '待核验',
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: GoalPanel(api: api))));
      await tester.pump();

      await tester.tap(find.text('只读回执对账'));
      await tester.pump();
      expect(find.textContaining('自动回庭院核验：已核验'), findsOneWidget);
      expect(find.textContaining('frame_03'), findsOneWidget);
      expect(find.textContaining('回执凭证：未签发'), findsOneWidget);

      await tester.tap(find.text('未完成搁置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认未完成搁置'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已未完成搁置（非完成）'), findsOneWidget);
      expect(api.calls.any((c) => c.$1 == 'goals/g-v5/abandon'), isTrue);
      expect(api.calls.any((c) => c.$1.endsWith('/resume')), isFalse);

      await tester.pumpWidget(const SizedBox());
      api.close();
    });
  });

  group('LearningPanel aligned with tomoe-ai stages 1-6', () {
    testWidgets('does not call backend when inactive, loads flywheel and simulator when active', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Phase5MockApi();
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: LearningPanel(api: api, active: false))));
      await tester.pump();
      expect(api.calls, isEmpty);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LearningPanel(
            api: api,
            active: true,
            activeProfile: 'mumu-0',
            availableProfiles: const ['mumu-0'],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('液态神经网络 CfC 训练飞轮'), findsOneWidget);
      expect(find.text('#12'), findsOneWidget);

      await tester.tap(find.text('安全策略与探索'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I_S_BUY_UP'));
      await tester.pumpAndSettle();
      expect(find.textContaining('拦截（禁止自动触发）'), findsOneWidget);

      await tester.tap(find.text('混合决策与归档'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('模拟决策'));
      await tester.tap(find.text('模拟决策'));
      await tester.pumpAndSettle();
      expect(find.textContaining('一层 · 本地液态小模型'), findsOneWidget);
      expect(find.textContaining('推荐离散动作：click:PAGE_MAIN_GOTO_EXPLORATION'), findsOneWidget);
      expect(find.textContaining('实时识图与遇卡自愈权限'), findsOneWidget);

      await tester.tap(find.text('训练飞轮 · CfC'));
      await tester.pumpAndSettle();
      expect(find.textContaining('43 任务 Liquid CfC 小模型验收总览'), findsOneWidget);
      expect(find.text('43 / 43'), findsOneWidget);

      await tester.tap(find.text('本地视觉 · OCR'));
      await tester.pumpAndSettle();
      expect(find.textContaining('本地集成 ONNX PP-OCRv6 + OpenCV 融合引擎'), findsOneWidget);
      expect(find.text('独立本地视觉引擎'), findsOneWidget);
      expect(find.text('PP-OCRv6_medium'), findsOneWidget);
      expect(find.text('18750 字'), findsOneWidget);

      await tester.tap(find.text('实时真机只读识图（mumu-0）'));
      await tester.pumpAndSettle();
      expect(find.textContaining('退出战斗确认弹窗（dialog_exit_battle）'), findsWidgets);
      expect(find.textContaining('OpenCV 遮罩 + OCR 弹窗识别'), findsWidgets);
      expect(find.textContaining('确认退出战斗吗'), findsWidgets);
      expect(api.calls.any((c) => c.$1 == 'bot/screen?profile=mumu-0' && c.$2 == null), isTrue);

      await tester.tap(find.text('协同进化 · 更新'));
      await tester.pumpAndSettle();
      expect(find.text('默认关闭（未上传）'), findsOneWidget);
      expect(find.textContaining('已同步至仓库'), findsOneWidget);
      expect(find.textContaining('待重启生效的二进制更新：v1.0.2'), findsOneWidget);

      await tester.tap(find.text('预览将上传内容'));
      await tester.pumpAndSettle();
      expect(find.textContaining('data/teacher_distill/ep1.jsonl'), findsOneWidget);
      expect(find.textContaining('models/model_v2.npz'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('检查最新更新'));
      await tester.pumpAndSettle();
      expect(find.textContaining('拉取并应用 v1.0.2'), findsOneWidget);

      await tester.tap(find.textContaining('拉取并应用 v1.0.2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认拉取更新'));
      await tester.pumpAndSettle();
      expect(api.calls.any((c) => c.$1 == 'update/apply' && c.$2?['confirm'] == true), isTrue);

      await tester.pumpWidget(const SizedBox());
      api.close();
    });

    testWidgets('auto-refreshes every 30 minutes while active and pauses when inactive', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Phase5MockApi();

      int trainStatusCalls() => api.calls.where((c) => c.$1 == 'train/status').length;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LearningPanel(
            api: api,
            active: true,
            activeProfile: 'mumu-0',
            availableProfiles: const ['mumu-0'],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 1);

      // 29 minutes: no auto-refresh yet.
      await tester.pump(const Duration(minutes: 29));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 1);

      // 30 minutes reached: automatically refreshes once.
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 2);

      // Deactivating pauses timer — no extra calls even after 60 minutes.
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: LearningPanel(api: api, active: false))));
      await tester.pump(const Duration(minutes: 60));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 2);

      // Returning to active refreshes immediately and restarts 30-minute timer.
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LearningPanel(
            api: api,
            active: true,
            activeProfile: 'mumu-0',
            availableProfiles: const ['mumu-0'],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 3);

      await tester.pump(const Duration(minutes: 30));
      await tester.pumpAndSettle();
      expect(trainStatusCalls(), 4);

      await tester.pumpWidget(const SizedBox());
      api.close();
    });
  });

  group('GoalPanel live courtyard & terminal reason badges', () {
    testWidgets('shows Chinese terminal reason and courtyard proof directly from last_result', (tester) async {
      final api = _Phase5MockApi();
      api.goal = {
        'id': 'g-ka-1',
        'run_id': '045221f3',
        'state': 'completed',
        'name': '结界挂卡',
        'steps': ['KekkaiActivation'],
        'index': 0,
        'reason': '已完成',
        'last_result': {
          'id': '045221f3',
          'status': 'finished',
          'reason': 'activated',
          'stats': {
            'actions': 7,
            'reason': 'activated',
            'task_completed': true,
            'ka_invite_verified': true,
            'courtyard_verified': true,
            'cleanup': {'state': 'courtyard_observed', 'at_courtyard': true},
          },
        },
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: GoalPanel(api: api))));
      await tester.pump();
      expect(find.textContaining('终态结果：结界卡已激活 · 动作 7 次'), findsOneWidget);
      expect(find.text('已安全回庭院 (page_main)'), findsOneWidget);
      expect(find.text('结界邀请状态已复核'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      api.close();
    });

    testWidgets('highlights activation_unconfirmed cleanly without claiming completion', (tester) async {
      final api = _Phase5MockApi();
      api.goal = {
        'id': 'g-ka-2',
        'run_id': 'ka-fail',
        'state': 'needs_verification',
        'name': '结界挂卡',
        'steps': ['KekkaiActivation'],
        'index': 0,
        'reason': '未确认激活',
        'last_result': {
          'id': 'ka-fail',
          'status': 'finished',
          'reason': 'activation_unconfirmed',
          'stats': {
            'actions': 5,
            'reason': 'activation_unconfirmed',
            'courtyard_verified': true,
          },
        },
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: GoalPanel(api: api))));
      await tester.pump();
      expect(find.textContaining('终态结果：结界挂卡激活未确认（未见邀请确认状态） · 动作 5 次'), findsOneWidget);
      expect(find.textContaining('未通过终态验收'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      api.close();
    });

    testWidgets('keeps GoalPanel compact by default and expands verification details on demand', (tester) async {
      final api = _Phase5MockApi();
      api.goal = {
        'id': 'g-compact',
        'run_id': '694af9bc',
        'state': 'abandoned',
        'name': 'live-verify-tomoe2-DailyTrifles',
        'steps': ['DailyTrifles'],
        'index': 0,
        'reason': '未完成搁置，不是完成',
        'last_result': {
          'id': '694af9bc',
          'status': 'finished',
          'reason': 'progress',
          'stats': {
            'actions': 7,
            'reason': 'progress',
            'courtyard_verified': true,
          },
        },
        'last_verification': {
          'task': 'DailyTrifles',
          'run_id': '694af9bc',
          'state': 'needs_verification',
          'partial': true,
          'reason': '现有计数/已处理标签仅是局部观察；没有明确任务完成证明，待验证',
        },
      };
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: GoalPanel(api: api, activeProfile: 'tomoe2')),
      ));
      await tester.pump();

      expect(find.text('每日琐事'), findsOneWidget);
      expect(find.textContaining('终态结果：局部进展 · 动作 7 次'), findsOneWidget);
      expect(find.text('已安全回庭院 (page_main)'), findsOneWidget);
      expect(find.textContaining('复用现有 model 执行器'), findsNothing);
      expect(find.textContaining('现有计数/已处理标签仅是局部观察'), findsNothing);

      await tester.tap(find.text('详情'));
      await tester.pump();
      expect(find.textContaining('现有计数/已处理标签仅是局部观察'), findsOneWidget);

      await tester.tap(find.text('收起'));
      await tester.pump();
      expect(find.textContaining('现有计数/已处理标签仅是局部观察'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      api.close();
    });

    testWidgets('translates interrupted reason and surfaces failure error in goal panel', (tester) async {
      final api = _Phase5MockApi();
      api.goal = {
        'id': 'g-ab-fail',
        'run_id': '8ee39c27',
        'state': 'failed',
        'name': '地域鬼王',
        'steps': ['AreaBoss'],
        'index': 0,
        'reason': '执行失败',
        'last_verification': {
          'state': 'failed',
          'reported_reason': 'interrupted',
          'reported_error': 'RequestHumanTakeover: 设备初始化失败',
        },
        'last_result': {
          'id': '8ee39c27',
          'status': 'error',
          'reason': 'interrupted',
          'stats': {
            'reason': 'interrupted',
            'error': 'RequestHumanTakeover: 设备初始化失败',
          },
        },
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: GoalPanel(api: api))));
      await tester.pump();
      expect(find.textContaining('终态结果：执行异常中断'), findsOneWidget);
      expect(find.textContaining('执行失败：RequestHumanTakeover: 设备初始化失败'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      api.close();
    });
  });

  group('Workbench auto-Chinese fallback', () {
    testWidgets('auto switches once to Chinese-friendly model when first model echoes prompt', (tester) async {
      tester.view.physicalSize = const Size(1320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-zh-fallback-')))!;
      final stateFile = File('${folder.path}/state.json');
      await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
            'base': 'http://127.0.0.1:22300',
            'selected_model': 'nvidia/nemotron-3.5-super-vl:free',
            'background': 'minimal',
            'character_motion': false,
            'messages': [],
          })));

      final api = _Phase5MockApi()
        ..chatReplies = [
          {
            'reply': '最近股票是不是股灾了',
            'final': '最近股票是不是股灾了',
            'source': 'model',
            'kind': 'model',
            'used_model': 'nvidia/nemotron-3.5-super-vl:free',
            'tried_models': ['nvidia/nemotron-3.5-super-vl:free'],
            'context': {},
          },
          {
            'reply': '我这边没有实时行情数据，不能确认最近是否发生股灾。',
            'final': '我这边没有实时行情数据，不能确认最近是否发生股灾。',
            'source': 'model',
            'kind': 'model',
            'used_model': 'kilo-auto/free',
            'tried_models': ['kilo-auto/free'],
            'context': {},
          },
        ];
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

      await tester.enterText(find.byType(TextField).first, '最近股票是不是股灾了');
      await tester.tap(find.byTooltip('发送'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      expect(find.textContaining('我这边没有实时行情数据'), findsOneWidget);
      expect(find.textContaining('已自动切中文模型'), findsOneWidget);
      expect(api.calls.where((c) => c.$1.startsWith('chat:')).length, 2);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      api.close();
      await tester.runAsync(() => folder.delete(recursive: true));
    });

    testWidgets('goal_prepared chat reply shows button to jump to Task Center without executing', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-goal-btn-'));
      final stateFile = File('${folder!.path}/state.json');
      await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
            'base': 'http://127.0.0.1:22300',
            'messages': [],
          })));

      final api = _Phase5MockApi()
        ..chatReplies = [
          {
            'reply': '已为你保存待确认的多步任务目标（共 3 项当前已支持实机派发的任务）。',
            'final': '已为你保存待确认的多步任务目标（共 3 项当前已支持实机派发的任务）。',
            'source': 'runtime',
            'kind': 'goal_prepared',
            'goal': {
              'id': 'g-batch-1',
              'name': '将所有阴阳师任务都跑一次',
              'state': 'paused',
              'steps': ['AreaBoss', 'KekkaiUtilize', 'RyouToppa'],
              'index': 0,
            },
            'context': {},
          },
        ];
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

      await tester.enterText(find.byType(TextField).first, '将所有阴阳师任务都跑一次');
      await tester.tap(find.byTooltip('发送'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      expect(find.text('前往任务中心确认执行'), findsOneWidget);
      await tester.tap(find.text('前往任务中心确认执行'));
      await tester.pump();

      expect(find.text('载入全部已支持任务（不执行）'), findsOneWidget);
      expect(api.calls.any((c) => c.$1.contains('/resume')), false);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      api.close();
      await tester.runAsync(() => folder.delete(recursive: true));
    });

    testWidgets('auto-run toggle in chat confirms once and sends auto_continue=true', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('tomoe-autorun-chat-'));
      final stateFile = File('${folder!.path}/state.json');
      await tester.runAsync(() => stateFile.writeAsString(jsonEncode({
            'base': 'http://127.0.0.1:22300',
            'messages': [],
          })));

      final api = _Phase5MockApi()
        ..chatReplies = [
          {
            'reply': '已保存多步任务目标。',
            'final': '已保存多步任务目标。',
            'source': 'runtime',
            'kind': 'goal_prepared',
            'goal': {
              'id': 'g-auto-1',
              'name': '将所有阴阳师任务都跑一次',
              'state': 'paused',
              'steps': ['AreaBoss', 'KekkaiUtilize'],
              'index': 0,
            },
            'context': {},
          },
        ];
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

      // Default mode is 人工确认; switch to 自动跑
      expect(find.text('人工确认'), findsWidgets);
      await tester.tap(find.text('人工确认').first);
      await tester.pump();
      expect(find.text('自动跑（确认即连跑）'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '将所有阴阳师任务都跑一次');
      await tester.tap(find.byTooltip('发送'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      // Chat alone MUST NOT dispatch execution
      expect(api.calls.any((c) => c.$1.contains('/resume')), false);
      expect(find.text('确认启动自动跑'), findsOneWidget);

      // Tap inline button in chat -> confirmation dialog appears -> confirm once
      await tester.tap(find.text('确认启动自动跑'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('确认启动「自动跑」队列'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('确认启动自动跑')));
      await tester.pump(const Duration(milliseconds: 300));

      final resumeCall = api.calls.where((c) => c.$1 == 'goals/g-auto-1/resume').toList();
      expect(resumeCall.length, 1);
      expect(resumeCall.first.$2?['confirm_execution'], true);
      expect(resumeCall.first.$2?['auto_continue'], true);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      api.close();
      await tester.runAsync(() => folder.delete(recursive: true));
    });
  });

  group('BotApi new tomoe-ai endpoints & Chinese mappers', () {
    test('Chinese label mappers translate backend tokens cleanly', () {
      expect(verdictLabel('READY'), '就绪');
      expect(verdictLabel('NO_DATA'), '无数据');
      expect(depthLabel('entered_battle'), '可进战斗');
      expect(runStatusLabel('budget_exhausted'), '达到动作上限');
      expect(hybridTierLabel('stop_wait_human'), '三层 · 停下等待人工');
      expect(policyClassLabel('deny'), '拦截（禁止自动触发）');
      expect(policyReasonLabel('purchase'), '购买/商城保护');
      expect(cfcGradeLabel('OFFLINE_READY'), '液态就绪');
      expect(cfcProvenanceLabel('real_log'), '实机轨迹');
      expect(terminalReasonLabel('battle_settled'), '战斗胜利已结算');
      expect(terminalReasonLabel('activation_unconfirmed'), contains('激活未确认'));
      expect(isUnconfirmedOrFailureReason('activation_unconfirmed'), isTrue);
      expect(isUnconfirmedOrFailureReason('battle_settled'), isFalse);
      expect(ocrFusionModeLabel('cv+ocr_modal'), 'OpenCV 遮罩 + OCR 弹窗识别');
      expect(ocrFusionModeLabel('ocr_rescue'), 'OCR 文本兜底识别');
      expect(screenPageLabel('dialog_exit_battle'), '退出战斗确认弹窗（dialog_exit_battle）');
      expect(screenPageLabel('page_main'), '庭院主界面（page_main）');
      expect(contribSyncStatusLabel('uploaded'), '已同步至仓库');
      expect(contribSyncStatusLabel('exported_locally'), '已导出本地脱敏包');
      final legacy22268 = formatRuntimeDisplay('异常\nTraceback (most recent call last):\nRuntimeError: 127.0.0.1:22268 refused');
      expect(legacy22268.summary, contains('PP-OCRv6'));
    });

    test('new control endpoints hit exact tomoe-ai paths', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final api = BotApi('http://127.0.0.1:${server.port}', controlBase: 'http://127.0.0.1:${server.port}');
        final seen = <String>[];
        final sub = server.listen((req) async {
          seen.add('${req.method} ${req.uri.path}');
          await req.drain<void>();
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"ok":true}');
          await req.response.close();
        });

        await api.dryRunTask('AreaBoss');
        await api.abandonGoal('g1');
        await api.discoveryCandidates(status: 'pending');
        await api.explorationPolicy('I_S_BUY_UP');
        await api.registerLearnedTask('NewEvent', '新活动', confirm: true);
        await api.hybridDecide({'state': {'page': 'page_main'}});
        await api.taskModels();
        await api.acceptanceReport();
        await api.teacherScope();
        await api.botPermissions();
        await api.setBotPermissions(screenshotVision: true);
        await api.botScreen();
        await api.botSelfHeal(task: 'AreaBoss');
        await api.ocrHealth();
        await api.ocrSingleLine(imageBase64: 'AAAA');
        await api.ocrDetect(imageBase64: 'AAAA');
        await api.visionMatch(imageBase64: 'AAAA', assets: ['I_CHECK_MAIN']);
        await api.visionRecognize(imageBase64: 'AAAA');
        await api.oasGuide('AreaBoss');
        await api.contributionConfig(scan: true);
        await api.setContributionConfig(enabled: true, updateManifestUrl: 'https://example.com/latest.json');
        await api.contributionPreview();
        await api.contributionSync(exportOnly: true);
        await api.updateStatus();
        await api.checkUpdate();
        await api.applyUpdate(confirm: true);
        await api.rollbackUpdate();
        await api.llmConfig();
        await api.saveLlmConfig({'provider': 'openai', 'base_url': 'https://example.test/v1', 'model': 'custom-chat-a'});
        await api.fetchLlmModels({'provider': 'openai', 'base_url': 'https://example.test/v1'});
        await api.testLlmConfig({'provider': 'openai', 'base_url': 'https://example.test/v1'});
        await api.saveLlmProfile({'name': '自定义中转', 'provider': 'openai', 'base_url': 'https://example.test/v1', 'model': 'm1'});
        await api.activateLlmProfile('自定义中转');
        await api.deleteLlmProfile('自定义中转');
        await api.agentTools();
        await api.agentAct(text: '帮我诊断小模型状态');
        await api.teacherDistillJobs();
        await api.startTeacherDistill(tasks: ['FallenSun'], consultLlm: true, epochs: 8);

        expect(seen, [
          'POST /tomoe-ai/tasks/AreaBoss/dry-run',
          'POST /tomoe-ai/goals/g1/abandon',
          'GET /tomoe-ai/discovery/candidates',
          'POST /tomoe-ai/exploration/policy',
          'POST /tomoe-ai/learned/tasks/register',
          'POST /tomoe-ai/hybrid/decide',
          'GET /tomoe-ai/task-models',
          'GET /tomoe-ai/acceptance/report',
          'GET /tomoe-ai/teacher/scope',
          'GET /tomoe-ai/bot/permissions',
          'POST /tomoe-ai/bot/permissions',
          'GET /tomoe-ai/bot/screen',
          'POST /tomoe-ai/bot/self-heal',
          'GET /tomoe-ai/ocr/health',
          'POST /tomoe-ai/ocr/single-line',
          'POST /tomoe-ai/ocr/detect',
          'POST /tomoe-ai/vision/match',
          'POST /tomoe-ai/vision/recognize',
          'GET /tomoe-ai/oas/guide/AreaBoss',
          'GET /tomoe-ai/contribution/config',
          'POST /tomoe-ai/contribution/config',
          'GET /tomoe-ai/contribution/preview',
          'POST /tomoe-ai/contribution/sync',
          'GET /tomoe-ai/update/status',
          'POST /tomoe-ai/update/check',
          'POST /tomoe-ai/update/apply',
          'POST /tomoe-ai/update/rollback',
          'GET /tomoe-ai/llm/config',
          'POST /tomoe-ai/llm/config',
          'POST /tomoe-ai/llm/fetch-models',
          'POST /tomoe-ai/llm/test',
          'POST /tomoe-ai/llm/profiles',
          'POST /tomoe-ai/llm/profiles/%E8%87%AA%E5%AE%9A%E4%B9%89%E4%B8%AD%E8%BD%AC/activate',
          'DELETE /tomoe-ai/llm/profiles/%E8%87%AA%E5%AE%9A%E4%B9%89%E4%B8%AD%E8%BD%AC',
          'GET /tomoe-ai/agent/tools',
          'POST /tomoe-ai/agent/act',
          'GET /tomoe-ai/teacher/distill/jobs',
          'POST /tomoe-ai/teacher/distill',
        ]);

        api.close();
        await sub.cancel();
        await server.close(force: true);
      }, _RealHttpOverrides());
    });

    test('agent diagnostic reply with English logs/paths is never quarantined', () {
      const diagReply = '最终回答：排查完成。\n'
          'HTTP 401 key_revoked on https://api.example.test/v1/chat/completions\n'
          'ModuleNotFoundError: No module named websockets in F:\\tomoe-ai\\server\\llm_agent.py';
      final content = ChatContent.fromResponse(
        {'reply': diagReply, 'source': 'agent'},
        source: 'agent',
        previousUser: '帮我排查一下为什么出错了',
      );
      expect(content.hasFinal, isTrue);
      expect(content.display, contains('key_revoked'));
      expect(content.display, contains('websockets'));
      expect(isChinesePreferredModelId('baidu/ernie-5.5-flash-preview:free'), isTrue);
    });
  });
}

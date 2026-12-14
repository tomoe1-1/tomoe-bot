import 'dart:convert';
import 'dart:io';
import 'chat_content.dart';

class BotApi {
  final String base;
  final String controlBase;

  static String defaultControlBaseFor(String base) {
    final explicit = Platform.environment['TOMOE_CONTROL_URL']?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      final parsed = Uri.tryParse(explicit);
      if (parsed != null && ['http', 'https'].contains(parsed.scheme) && parsed.host.isNotEmpty) {
        return explicit;
      }
    }
    final envPort = int.tryParse(Platform.environment['TOMOE_PORT']?.trim() ?? '');
    final port = (envPort != null && envPort >= 1 && envPort <= 65535) ? envPort : 22271;
    return Uri.parse(base).replace(port: port).toString();
  }

  BotApi(this.base, {String? controlBase})
      : controlBase = (controlBase != null && controlBase.trim().isNotEmpty)
            ? controlBase.trim()
            : defaultControlBaseFor(base);
  final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 5);

  Future<Map<String, dynamic>> request(String path, [Map<String, dynamic>? data]) =>
      requestWithTimeout(path, data, const Duration(minutes: 3));

  Future<Map<String, dynamic>> requestWithTimeout(
    String path,
    Map<String, dynamic>? data,
    Duration timeout,
  ) async {
    if (path == '/game/tasks') path = Uri.parse(controlBase).resolve('/tomoe-ai/tasks').toString();
    if (path == '/game/status') path = Uri.parse(controlBase).resolve('/tomoe-ai/runs').toString();
    if (path == '/game/run' && data != null) {
      path = Uri.parse(controlBase).resolve('/tomoe-ai/tasks/${Uri.encodeComponent(data['task'])}/run').toString();
    }
    if (path == '/game/stop' && data != null) {
      final cfg = '${data['config'] ?? ''}'.trim();
      final q = cfg.isNotEmpty ? '?config=${Uri.encodeQueryComponent(cfg)}' : '';
      path = Uri.parse(controlBase).resolve('/tomoe-ai/tasks/${Uri.encodeComponent(data['task'])}/stop$q').toString();
      data = null;
    }
    final uri = Uri.parse(base).resolve(path);
    if (!['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) {
      throw const FormatException('服务地址无效');
    }
    final req = await client.openUrl(data == null ? 'GET' : 'POST', uri).timeout(const Duration(seconds: 8));
    if (data != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(data));
    }
    final response = await req.close().timeout(timeout);
    final text = await utf8.decoder.bind(response).join().timeout(timeout);
    final decoded = decodeChatTransport(text);
    if (response.statusCode >= 400 || decoded['ok'] == false) {
      throw HttpException('HTTP ${response.statusCode}: $text');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> run(
    String task,
    int maxActions, {
    String config = 'tomoe1',
    bool confirmExecution = false,
    String? chessLineup,
  }) =>
      request('/game/run', {
        'task': task,
        'mode': 'model',
        'config': config.trim().isEmpty ? 'tomoe1' : config.trim(),
        'allow_experimental': true,
        'max_actions': maxActions,
        if (confirmExecution) 'confirm_execution': true,
        if (chessLineup != null && chessLineup.trim().isNotEmpty) 'chess_lineup': chessLineup.trim(),
      });

  Future<Map<String, dynamic>> stopTask(String task, {String? config}) => request('/game/stop', {
        'task': task,
        if (config != null && config.trim().isNotEmpty) 'config': config.trim(),
      });

  /// 离线回放验证（不触碰设备 / 模拟器）。
  Future<Map<String, dynamic>> dryRunTask(String task) => control(
        'tasks/${Uri.encodeComponent(task)}/dry-run',
        <String, dynamic>{},
      );

  Future<Map<String, dynamic>> status() async {
    final data = await request('/game/status');
    final runs = (data['runs'] as List? ?? []).map((r) => Map<String, dynamic>.from(r as Map)).toList();
    runs.sort((a, b) => (b['started'] as num? ?? 0).compareTo(a['started'] as num? ?? 0));
    if (runs.isNotEmpty && (data['latest'] as Map?)?['id'] != runs.first['id']) {
      data['latest'] = runs.first;
      data.remove('events');
    }
    data['runs'] = runs;
    return data;
  }

  /// 查询单次运行记录及事件缓冲（只读，用于报错日志排障导出）。
  Future<Map<String, dynamic>> runDetail(String runId) async {
    final rid = runId.trim();
    if (rid.isEmpty) return <String, dynamic>{};
    try {
      return await control('runs/${Uri.encodeComponent(rid)}')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> health() async {
    try {
      return await request('/health');
    } catch (_) {
      await request(Uri.parse(controlBase).resolve('/tomoe-ai/health').toString());
      try {
        final cfg = await llmConfig();
        if (cfg['ok'] == true && '${cfg['model'] ?? ''}'.isNotEmpty) {
          return {
            'status': 'ok',
            'provider': cfg['provider'] ?? 'openai',
            'model': cfg['agent_model'] ?? cfg['model'],
            'base_url': cfg['base_url'],
            'agent_tools_enabled': cfg['agent_tools_enabled'] == true,
            'via': 'control_direct',
          };
        }
      } catch (_) {}
      return {'status': 'control_only', 'model': '对话模型离线，任务控制仍可用'};
    }
  }

  /// 拉取对话服务可选模型（优先 :22300，离线时自动回退控制端 /tomoe-ai/llm/config 已配模型列表）。
  /// 视觉优先：id 含 -vl / omni / vision 的排前面。
  Future<List<Map<String, dynamic>>> listModels() async {
    List<Map<String, dynamic>> rows = [];
    try {
      final data = await request('/models');
      rows = (data['data'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      final cfg = await llmConfig();
      final cfgModels = (cfg['models'] as List? ?? []).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
      rows = cfgModels.map((id) => <String, dynamic>{'id': id, 'provider': cfg['provider'] ?? 'openai'}).toList();
    }
    int rank(Map<String, dynamic> m) {
      final id = '${m['id'] ?? ''}'.toLowerCase();
      if (id.contains('-vl') || id.contains('vl:') || id.contains('omni') || id.contains('vision')) {
        return 0;
      }
      if (id.contains('auto')) return 1;
      return 2;
    }
    rows.sort((a, b) => rank(a).compareTo(rank(b)));
    return rows;
  }

  /// 控制端 grounded 上下文；若控制进程无此路由则返回空 Map，不拖垮刷新。
  Future<Map<String, dynamic>> context() async {
    try {
      return await request(Uri.parse(controlBase).resolve('/tomoe-ai/chat/context').toString())
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 目标支持目录（含 supported / support_note / completion_evidence）；老控制端无此路由时返回空 Map。
  Future<Map<String, dynamic>> goalsCatalog() async {
    try {
      return await control('goals/catalog').timeout(const Duration(seconds: 12));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 后端运行能力标识（run_modes / native / schedules）。
  Future<Map<String, dynamic>> capabilities() async {
    try {
      return await control('capabilities').timeout(const Duration(seconds: 12));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 对话经控制端 /tomoe-ai/chat 执行（支持多窗口目标与 API 工具调用干活，历史仅作为资料传递，不自动重放游戏动作）。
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
  }) {
    return request(Uri.parse(controlBase).resolve('/tomoe-ai/chat').toString(), {
      'text': text,
      'image': image,
      'selected_task': selectedTask,
      'max_actions': maxActions,
      'history': history,
      if (model != null && model.isNotEmpty) 'model': model,
      if (useTools != null) 'use_tools': useTools,
      if (profile != null && profile.trim().isNotEmpty) 'profile': profile.trim(),
      if (targetProfiles != null && targetProfiles.isNotEmpty) 'target_profiles': targetProfiles,
    });
  }

  // --- 外部大模型 API 配置、体检、工具调用代理与大模型带教蒸馏接口 ---

  Future<Map<String, dynamic>> llmConfig() async {
    try {
      return await control('llm/config').timeout(const Duration(seconds: 12));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> saveLlmConfig(Map<String, dynamic> body) =>
      control('llm/config', body);

  Future<Map<String, dynamic>> fetchLlmModels([Map<String, dynamic>? body]) =>
      control('llm/fetch-models', body ?? <String, dynamic>{});

  Future<Map<String, dynamic>> testLlmConfig([Map<String, dynamic>? body]) =>
      control('llm/test', body ?? <String, dynamic>{});

  Future<Map<String, dynamic>> saveLlmProfile(Map<String, dynamic> body) =>
      control('llm/profiles', body);

  Future<Map<String, dynamic>> activateLlmProfile(String name) =>
      control('llm/profiles/${Uri.encodeComponent(name)}/activate', <String, dynamic>{});

  Future<Map<String, dynamic>> deleteLlmProfile(String name) async {
    final uri = Uri.parse(controlBase).resolve('/tomoe-ai/llm/profiles/${Uri.encodeComponent(name)}');
    final req = await client.openUrl('DELETE', uri).timeout(const Duration(seconds: 8));
    final response = await req.close().timeout(const Duration(seconds: 30));
    final text = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 30));
    final decoded = decodeChatTransport(text);
    if (response.statusCode >= 400 || decoded['ok'] == false) {
      throw HttpException('HTTP ${response.statusCode}: $text');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> agentTools() async {
    try {
      return await control('agent/tools');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> agentAct({
    required String text,
    String? selectedTask,
    int maxActions = 30,
    List<Map<String, String>> history = const [],
    String? model,
    bool allowDirectDispatch = true,
  }) =>
      control('agent/act', <String, dynamic>{
        'text': text,
        if (selectedTask != null && selectedTask.isNotEmpty) 'selected_task': selectedTask,
        'max_actions': maxActions,
        'history': history,
        if (model != null && model.isNotEmpty) 'model': model,
        'allow_direct_dispatch': allowDirectDispatch,
      });

  Future<Map<String, dynamic>> teacherDistillJobs() async {
    try {
      return await control('teacher/distill/jobs');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> teacherDistillJob(String jobId) =>
      control('teacher/distill/jobs/${Uri.encodeComponent(jobId)}');

  Future<Map<String, dynamic>> startTeacherDistill({
    List<String>? tasks,
    bool consultLlm = true,
    bool datasetOnly = false,
    int epochs = 12,
    int autoLimit = 3,
  }) =>
      control('teacher/distill', <String, dynamic>{
        if (tasks != null && tasks.isNotEmpty) 'tasks': tasks,
        'consult_llm': consultLlm,
        'dataset_only': datasetOnly,
        'epochs': epochs,
        'auto_limit': autoLimit,
      });

  Future<Map<String, dynamic>> loopStatus() =>
      request(Uri.parse(controlBase).resolve('/tomoe-ai/loop').toString());

  Future<Map<String, dynamic>> pauseLoop([String reason = 'frontend_pause']) =>
      request(
        Uri.parse(controlBase).resolve('/tomoe-ai/loop/pause').toString(),
        <String, dynamic>{'reason': reason, 'confirm_execution': true},
      );

  Future<Map<String, dynamic>> resumeLoop([String reason = 'frontend_resume']) =>
      request(
        Uri.parse(controlBase).resolve('/tomoe-ai/loop/resume').toString(),
        <String, dynamic>{'reason': reason, 'confirm_execution': true},
      );

  Future<Map<String, dynamic>> startLoop([String reason = 'frontend_start']) =>
      request(
        Uri.parse(controlBase).resolve('/tomoe-ai/loop/start').toString(),
        <String, dynamic>{'reason': reason, 'confirm_execution': true},
      );

  Future<Map<String, dynamic>> abandonGoal(String goalId) =>
      control('goals/${Uri.encodeComponent(goalId)}/abandon', <String, dynamic>{});

  Future<Map<String, dynamic>> clearGoal(String goalId) =>
      control('goals/${Uri.encodeComponent(goalId)}/clear', <String, dynamic>{});

  // --- tomoe-ai 训练飞轮 & 自动学习闭环（阶段一至阶段六，全部只读或显式确认门控）---

  Future<Map<String, dynamic>> trainStatus() => control('train/status');

  Future<Map<String, dynamic>> modelInfo() => control('model');

  Future<Map<String, dynamic>> nativeSchedules() => control('schedules');

  Future<Map<String, dynamic>> setNativeSchedulesEnabled(bool enabled) =>
      control('schedules/enabled?enabled=${enabled ? 'true' : 'false'}', <String, dynamic>{});

  Future<Map<String, dynamic>> dispatchNativeSchedule(Map<String, dynamic> body) =>
      control('schedules/dispatch', body);

  Future<Map<String, dynamic>> discoveryCandidates({String? status}) {
    final query = (status != null && status.isNotEmpty) ? '?status=${Uri.encodeQueryComponent(status)}' : '';
    return control('discovery/candidates$query');
  }

  Future<Map<String, dynamic>> discoveryObserve({
    String? pngBase64,
    String? pngPath,
    String? detail,
  }) =>
      control('discovery/observe', <String, dynamic>{
        if (pngBase64 != null && pngBase64.isNotEmpty) 'png_base64': pngBase64,
        if (pngPath != null && pngPath.isNotEmpty) 'png_path': pngPath,
        if (detail != null && detail.isNotEmpty) 'detail': detail,
      });

  Future<Map<String, dynamic>> discoveryConfirm(String sha8, String label) =>
      control('discovery/candidates/${Uri.encodeComponent(sha8)}/confirm', <String, dynamic>{'label': label});

  Future<Map<String, dynamic>> discoveryReject(String sha8) =>
      control('discovery/candidates/${Uri.encodeComponent(sha8)}/reject', <String, dynamic>{});

  Future<Map<String, dynamic>> explorationGuide() => control('exploration/guide');

  Future<Map<String, dynamic>> explorationTrajectories({String? task}) {
    final query = (task != null && task.isNotEmpty) ? '?task=${Uri.encodeQueryComponent(task)}' : '';
    return control('exploration/trajectories$query');
  }

  Future<Map<String, dynamic>> explorationPolicy(String target) =>
      control('exploration/policy', <String, dynamic>{'target': target});

  Future<Map<String, dynamic>> learnedTasks() => control('learned/tasks');

  Future<Map<String, dynamic>> registerLearnedTask(
    String id,
    String name, {
    required bool confirm,
  }) =>
      control('learned/tasks/register', <String, dynamic>{
        'id': id,
        'name': name,
        'confirm': confirm,
      });

  Future<Map<String, dynamic>> bootstrapLearnedTask(String task, {String? trajectoryId}) =>
      control('learned/bootstrap', <String, dynamic>{
        'task': task,
        if (trajectoryId != null && trajectoryId.isNotEmpty) 'trajectory_id': trajectoryId,
      });

  Future<Map<String, dynamic>> hybridPolicy() => control('hybrid/policy');

  Future<Map<String, dynamic>> hybridDecide(Map<String, dynamic> body) =>
      control('hybrid/decide', body);

  Future<Map<String, dynamic>> learningPolicy() => control('learning/policy');

  // --- tomoe-ai 最新液态 CfC 验收、任务小模型映射与遇卡自愈权限接口 ---

  /// 各任务实际加载的模型映射（任务小模型 CfC / 专项或通用模型回退）。
  Future<Map<String, dynamic>> taskModels() async {
    try {
      return await control('task-models');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 43 项常规任务 Liquid CfC 离线/带教验收总报告（只读）。
  Future<Map<String, dynamic>> acceptanceReport() async {
    try {
      return await control('acceptance/report');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 任务准入范围与 CfC 检查点覆盖统计（只读）。
  Future<Map<String, dynamic>> teacherScope() async {
    try {
      return await control('teacher/scope');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 查询当前已授权的实时截图识图、直接安全操作与遇卡自愈权限（只读）。
  Future<Map<String, dynamic>> botPermissions() async {
    try {
      return await control('bot/permissions');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 显式更新实时识图/直接操作/自愈权限（仍受 action_policy fail-closed 护栏约束）。
  Future<Map<String, dynamic>> setBotPermissions({
    bool? screenshotVision,
    bool? directGameOp,
    bool? autoSelfHeal,
    String grantedBy = 'frontend_ui',
  }) =>
      control('bot/permissions', <String, dynamic>{
        if (screenshotVision != null) 'screenshot_vision': screenshotVision,
        if (directGameOp != null) 'direct_game_op': directGameOp,
        if (autoSelfHeal != null) 'auto_self_heal': autoSelfHeal,
        'granted_by': grantedBy,
      });

  /// 只读截取当前真机画面并识别页面与安全按钮（需已授予 screenshot_vision）。
  Future<Map<String, dynamic>> botScreen({String profile = 'tomoe1'}) =>
      control('bot/screen?profile=${Uri.encodeQueryComponent(profile)}');

  /// 获取窗口缩略图预览（默认读最新缓存；fresh=true 时按需只读截一帧）。
  Future<Map<String, dynamic>> botPreview({
    String profile = 'tomoe1',
    bool fresh = false,
    int maxWidth = 480,
  }) async {
    try {
      return await control(
        'bot/preview?profile=${Uri.encodeQueryComponent(profile)}&fresh=${fresh ? 'true' : 'false'}&max_width=$maxWidth',
      );
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 对当前卡点界面执行最多 maxClicks 次安全恢复点击（需已授予 screenshot_vision + direct_game_op）。
  Future<Map<String, dynamic>> botSelfHeal({
    String profile = 'tomoe1',
    String? task,
    int maxClicks = 2,
  }) =>
      control('bot/self-heal', <String, dynamic>{
        'profile': profile,
        if (task != null && task.isNotEmpty) 'task': task,
        'max_clicks': maxClicks,
      });

  /// 查询本地集成 ONNX PP-OCRv6 + OpenCV 视觉引擎健康与指标（只读，已彻底脱离 OAS 22268）。
  Future<Map<String, dynamic>> ocrHealth() async {
    try {
      return await control('ocr/health');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// 本地单行 OCR 识别（支持 imageBase64 或 imagePath，只读不碰设备）。
  Future<Map<String, dynamic>> ocrSingleLine({
    String? imageBase64,
    String? imagePath,
    List<int>? roi,
    bool enhance = true,
  }) =>
      control('ocr/single-line', <String, dynamic>{
        if (imageBase64 != null && imageBase64.isNotEmpty) 'image_base64': imageBase64,
        if (imagePath != null && imagePath.isNotEmpty) 'image_path': imagePath,
        if (roi != null && roi.length == 4) 'roi': roi,
        'enhance': enhance,
      });

  /// 本地全图 OCR 文本检测与识别（返回 boxes + text + score，只读不碰设备）。
  Future<Map<String, dynamic>> ocrDetect({
    String? imageBase64,
    String? imagePath,
    double dropScore = 0.5,
    bool vertical = false,
    bool enhance = true,
  }) =>
      control('ocr/detect', <String, dynamic>{
        if (imageBase64 != null && imageBase64.isNotEmpty) 'image_base64': imageBase64,
        if (imagePath != null && imagePath.isNotEmpty) 'image_path': imagePath,
        'drop_score': dropScore,
        'vertical': vertical,
        'enhance': enhance,
      });

  /// 本地 OpenCV 模板匹配（支持亮度/饱和度校验，只读不碰设备）。
  Future<Map<String, dynamic>> visionMatch({
    String? imageBase64,
    String? imagePath,
    required List<String> assets,
    double? threshold,
    bool verifyEdges = false,
    bool allowFullFallback = true,
  }) =>
      control('vision/match', <String, dynamic>{
        if (imageBase64 != null && imageBase64.isNotEmpty) 'image_base64': imageBase64,
        if (imagePath != null && imagePath.isNotEmpty) 'image_path': imagePath,
        'assets': assets,
        if (threshold != null) 'threshold': threshold,
        'verify_edges': verifyEdges,
        'allow_full_fallback': allowFullFallback,
      });

  /// OpenCV + 本地 OCR 联合画面识别（支持 profile 实时截屏或 imageBase64/imagePath 离线识别）。
  Future<Map<String, dynamic>> visionRecognize({
    String? profile,
    String? imageBase64,
    String? imagePath,
    bool runOcr = true,
    double dropScore = 0.5,
  }) =>
      control('vision/recognize', <String, dynamic>{
        if (profile != null && profile.isNotEmpty) 'profile': profile,
        if (imageBase64 != null && imageBase64.isNotEmpty) 'image_base64': imageBase64,
        if (imagePath != null && imagePath.isNotEmpty) 'image_path': imagePath,
        'run_ocr': runOcr,
        'drop_score': dropScore,
      });

  /// 查询指定任务的 OAS 页面导航指南（只读）。
  Future<Map<String, dynamic>> oasGuide(String task, {String? page}) {
    final query = (page != null && page.isNotEmpty) ? '?page=${Uri.encodeQueryComponent(page)}' : '';
    return control('oas/guide/${Uri.encodeComponent(task)}$query');
  }

  // --- 协同优化（用户勾选贡献数据与本地模型迭代）与官方新版拉取更新 ---

  Future<Map<String, dynamic>> contributionConfig({bool scan = false}) async {
    try {
      return await control('contribution/config${scan ? '?scan=true' : ''}');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> setContributionConfig({
    bool? enabled,
    bool? shareTrainingData,
    bool? shareModelIterations,
    bool? autoSync,
    int? syncIntervalMinutes,
    String? hubUrl,
    String? updateManifestUrl,
    String? uploadKey,
    String consentSource = 'tomoe_bot_ui',
  }) =>
      control('contribution/config', <String, dynamic>{
        if (enabled != null) 'enabled': enabled,
        if (shareTrainingData != null) 'share_training_data': shareTrainingData,
        if (shareModelIterations != null) 'share_model_iterations': shareModelIterations,
        if (autoSync != null) 'auto_sync': autoSync,
        if (syncIntervalMinutes != null) 'sync_interval_minutes': syncIntervalMinutes,
        if (hubUrl != null) 'hub_url': hubUrl,
        if (updateManifestUrl != null) 'update_manifest_url': updateManifestUrl,
        if (uploadKey != null) 'upload_key': uploadKey,
        'consent_source': consentSource,
      });

  Future<Map<String, dynamic>> contributionPreview() => control('contribution/preview');

  Future<Map<String, dynamic>> contributionSync({
    bool exportOnly = false,
    bool forceAll = false,
  }) =>
      control('contribution/sync', <String, dynamic>{
        'export_only': exportOnly,
        if (forceAll) 'force_all': true,
      });

  Future<Map<String, dynamic>> updateStatus() async {
    try {
      return await control('update/status');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> checkUpdate({String? manifestUrl}) =>
      control('update/check', <String, dynamic>{
        if (manifestUrl != null && manifestUrl.trim().isNotEmpty) 'manifest_url': manifestUrl.trim(),
      });

  Future<Map<String, dynamic>> applyUpdate({required bool confirm, String? manifestUrl}) =>
      control('update/apply', <String, dynamic>{
        'confirm': confirm,
        if (manifestUrl != null && manifestUrl.trim().isNotEmpty) 'manifest_url': manifestUrl.trim(),
      });

  Future<Map<String, dynamic>> applyUpdateAsync({required bool confirm, String? manifestUrl}) =>
      control('update/apply-async', <String, dynamic>{
        'confirm': confirm,
        if (manifestUrl != null && manifestUrl.trim().isNotEmpty) 'manifest_url': manifestUrl.trim(),
      });

  Future<Map<String, dynamic>> updateProgress() => control('update/progress');

  Future<Map<String, dynamic>> rollbackUpdate() => control('update/rollback', <String, dynamic>{});

  // --- 多开模拟器探测与自动拉起（MuMu / 雷电 / 通用 ADB + 阴阳师游戏）---

  Future<Map<String, dynamic>> emulators({bool includeGame = true}) async {
    try {
      return await control('emulators?include_game=${includeGame ? 'true' : 'false'}');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> saveEmulatorProfile({
    required String profile,
    required String serial,
    String? label,
    String provider = 'adb',
    String? vmIndex,
    String? mumuRoot,
    String? ldConsole,
  }) =>
      control('emulators/profiles', <String, dynamic>{
        'profile': profile,
        'serial': serial,
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
        'provider': provider,
        if (vmIndex != null && vmIndex.trim().isNotEmpty) 'vm_index': vmIndex.trim(),
        if (mumuRoot != null && mumuRoot.trim().isNotEmpty) 'mumu_root': mumuRoot.trim(),
        if (ldConsole != null && ldConsole.trim().isNotEmpty) 'ld_console': ldConsole.trim(),
      });

  Future<Map<String, dynamic>> deleteEmulatorProfile(String profile) async {
    final uri = Uri.parse(controlBase).resolve('/tomoe-ai/emulators/profiles/${Uri.encodeComponent(profile)}');
    final req = await client.openUrl('DELETE', uri).timeout(const Duration(seconds: 8));
    final response = await req.close().timeout(const Duration(seconds: 30));
    final text = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 30));
    final decoded = decodeChatTransport(text);
    if (response.statusCode >= 400 || decoded['ok'] == false) {
      throw HttpException('HTTP ${response.statusCode}: $text');
    }
    return decoded;
  }

  // --- 多窗口并行目标接口 ---

  Future<Map<String, dynamic>> allGoals() async {
    try {
      return await control('goals');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> batchPrepareGoals({
    required List<String> profiles,
    required List<String> steps,
    int maxActions = 20,
    String text = '',
    bool autoContinue = false,
  }) =>
      control('goals/batch/prepare', <String, dynamic>{
        'profiles': profiles,
        'steps': steps,
        'max_actions': maxActions,
        'text': text,
        'auto_continue': autoContinue,
      });

  Future<Map<String, dynamic>> batchResumeGoals({
    required bool confirmExecution,
    required String requestId,
    List<String>? profiles,
    List<String>? goalIds,
    bool? autoContinue,
  }) =>
      control('goals/batch/resume', <String, dynamic>{
        'confirm_execution': confirmExecution,
        'request_id': requestId,
        if (profiles != null && profiles.isNotEmpty) 'profiles': profiles,
        if (goalIds != null && goalIds.isNotEmpty) 'goal_ids': goalIds,
        if (autoContinue != null) 'auto_continue': autoContinue,
      });

  Future<Map<String, dynamic>> batchPauseGoals({
    List<String>? profiles,
    List<String>? goalIds,
  }) =>
      control('goals/batch/pause', <String, dynamic>{
        if (profiles != null && profiles.isNotEmpty) 'profiles': profiles,
        if (goalIds != null && goalIds.isNotEmpty) 'goal_ids': goalIds,
      });

  Future<Map<String, dynamic>> ensureEmulators({
    String? target,
    List<String>? targets,
    bool launchEmulator = true,
    bool launchGame = true,
    int waitEmulatorSeconds = 90,
    int waitGameSeconds = 25,
  }) =>
      request(
        Uri.parse(controlBase).resolve('/tomoe-ai/emulators/ensure').toString(),
        <String, dynamic>{
          if (targets != null && targets.isNotEmpty)
            'targets': targets
          else
            'target': (target != null && target.trim().isNotEmpty) ? target.trim() : 'all',
          'launch_emulator': launchEmulator,
          'launch_game': launchGame,
          'wait_emulator_s': waitEmulatorSeconds,
          'wait_game_s': waitGameSeconds,
        },
      ).timeout(const Duration(seconds: 150));

  // --- OAS 完整任务参数（换御魂 / 模式选择 / 战斗 / 邀请 / 商店勾选等）---

  Future<Map<String, dynamic>> taskConfig(String task, {String profile = 'tomoe1'}) async {
    final prof = profile.trim().isEmpty ? 'tomoe1' : profile.trim();
    return control('tasks/${Uri.encodeComponent(task)}/config?profile=${Uri.encodeQueryComponent(prof)}');
  }

  Future<Map<String, dynamic>> saveTaskConfig(
    String task,
    Map<String, Map<String, dynamic>> groups, {
    String profile = 'tomoe1',
  }) {
    final prof = profile.trim().isEmpty ? 'tomoe1' : profile.trim();
    return control('tasks/${Uri.encodeComponent(task)}/config', <String, dynamic>{
      'profile': prof,
      'groups': groups,
    });
  }

  Future<Map<String, dynamic>> resetTaskConfig(
    String task, {
    String profile = 'tomoe1',
    String? group,
  }) {
    final prof = profile.trim().isEmpty ? 'tomoe1' : profile.trim();
    return control('tasks/${Uri.encodeComponent(task)}/config/reset', <String, dynamic>{
      'profile': prof,
      if (group != null && group.trim().isNotEmpty) 'group': group.trim(),
    });
  }

  Future<Map<String, dynamic>> taskConfigsSummary({String profile = 'tomoe1'}) async {
    final prof = profile.trim().isEmpty ? 'tomoe1' : profile.trim();
    try {
      return await control('oas/task-configs/summary?profile=${Uri.encodeQueryComponent(prof)}');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> control(String path, [Map<String, dynamic>? body]) {
    if (path == 'update/apply') {
      const longTimeout = Duration(minutes: 15);
      return requestWithTimeout(
        Uri.parse(controlBase).resolve('/tomoe-ai/$path').toString(),
        body,
        longTimeout,
      ).timeout(longTimeout);
    }
    return request(Uri.parse(controlBase).resolve('/tomoe-ai/$path').toString(), body)
        .timeout(const Duration(seconds: 120));
  }

  void close() => client.close(force: true);
}

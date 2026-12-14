import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'api.dart';
import 'bot_update_dialog.dart';
import 'chat_content.dart';
import 'error_log_exporter.dart';
import 'goal_panel.dart';
import 'emulator_manager_dialog.dart';
import 'learning_panel.dart';
import 'llm_settings_dialog.dart';
import 'multi_window_deck.dart';
import 'theme.dart';
import 'boot.dart';
import 'plans.dart';
import 'oas_task_config_panel.dart';
import 'oasx_scheduler.dart';
import 'model_launcher.dart';
import 'tech_chat_backdrop.dart';
import 'conversation_scene.dart';
import 'task_presentation.dart';

String agentStatus(String? state) => const {
      'attempting': '正在执行',
      'recovering': '正在应用教学',
      'dispatching': '正在准备',
      'needs_teaching': '等待你的操作指导',
      'needs_environment': '等待运行条件恢复',
      'needs_verification': '等待结果核实',
      'completed': '已确认完成',
      'stopping': '正在停止',
      'stopped': '已暂停',
    }[state] ?? state ?? '';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorLogExporter.installGlobalErrorHooks();
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(1320, 880),
      minimumSize: Size(960, 680),
      title: 'tomoe-bot',
      center: true,
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );
  runApp(const TomoeApp());
}

class TomoeApp extends StatefulWidget {
  const TomoeApp({super.key});
  @override
  State<TomoeApp> createState() => _TomoeAppState();
}

class _TomoeAppState extends State<TomoeApp> {
  final GlobalKey<_WorkbenchState> workbenchKey = GlobalKey<_WorkbenchState>();

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'tomoe-bot',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: ThemeMode.dark,
        home: BootGate(
          onEnter: () => workbenchKey.currentState?.playMascotForm(),
          child: Workbench(key: workbenchKey),
        ),
      );
}

class Workbench extends StatefulWidget {
  final File? stateFile;
  final BotApi? apiOverride;
  final bool connectOnStart;
  final VoidCallback? onHistoryRestored;
  const Workbench({
    super.key,
    this.stateFile,
    this.apiOverride,
    this.connectOnStart = true,
    this.onHistoryRestored,
  });
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  static const _pageTitles = ['对话空间', '任务中心', '运行记录', '流程与定时', '自动学习'];

  int mascotReplay = 0;
  String background = 'tomoe';
  bool characterMotion = true;
  bool preferChineseReply = true;
  bool autoRunMode = false;
  bool agentToolsMode = true;

  void playMascotForm() {
    if (!mounted) return;
    setState(() => mascotReplay++);
  }

  late BotApi api = widget.apiOverride ?? BotApi('http://127.0.0.1:22300');
  final input = TextEditingController();
  final search = TextEditingController();
  final scroll = ScrollController();
  final messages = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> projectFolders = [];
  Map<String, dynamic> savedStateExtras = {};
  Map<String, dynamic> health = {}, status = {}, capabilities = {};
  Map<String, dynamic> sharedContext = {};
  Map<String, dynamic> teacherScope = {};
  Map<String, dynamic> botPermissions = {};
  Map<String, dynamic> ocrHealth = {};
  Map<String, dynamic> updateStatus = {};
  Map<String, dynamic> llmConfig = {};
  Map<String, dynamic> emulatorSummary = {};
  List<Map<String, dynamic>> emulatorInstances = [];
  Map<String, Map<String, dynamic>> windowGoals = {};
  Map<String, Map<String, dynamic>> windowDevices = {};
  Map<String, Map<String, dynamic>> oasTaskConfigSummary = {};
  int maxConcurrentRuns = 4;
  final Set<String> selectedTargetProfiles = <String>{};
  String logFilterProfile = '';
  String? customControlBase;
  String? customTomoeAiDir;
  List<Map<String, dynamic>> tasks = [];
  int page = 0, limit = 45;
  String taskFilter = 'all'; // all | supported | data | learned
  String? selected, image, busyTask;
  String connection = '正在连接', error = '', notice = '', query = '';
  bool sending = false, refreshing = false;
  bool modelStarting = false, modelReady = false, aiStackStarting = false, aiStackRestarting = false;
  bool exportingErrorLogs = false;
  String modelNotice = '';
  List<Map<String, dynamic>> availableModels = [];
  String selectedModel = '';
  String modelMeta = '';
  Map<String, dynamic> playProgress = {};
  Map<String, dynamic> loop = {};
  Map<String, dynamic>? currentGoal;
  bool controlLaunchAttempted = false;
  final goalKey = GlobalKey<GoalPanelState>();
  final learningKey = GlobalKey<LearningPanelState>();
  late final OasxSchedulerController oasxScheduler = OasxSchedulerController(
    storageFile: widget.stateFile != null
        ? File('${widget.stateFile!.parent.path}/oasx-scheduler.json')
        : File('${File(Platform.resolvedExecutable).parent.path}/oasx-scheduler.json'),
  );
  Timer? loopTimer;
  bool loopRefreshing = false;
  Timer? timer;
  Timer? schedulerTimer;
  bool _schedulerTicking = false;
  DateTime? _lastEmulatorProbeAt;
  final Set<String> _dispatchingProfiles = <String>{};
  Future<void> writes = Future.value();
  File get history => widget.stateFile ?? File('${File(Platform.resolvedExecutable).parent.path}/tomoe-bot-state.json');

  void _onSchedulerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    oasxScheduler.addListener(_onSchedulerChanged);
    unawaited(oasxScheduler.restore());
    // Form plays when BootGate.onEnter fires (after overlay dismissed).
    unawaited(restore());
    if (widget.connectOnStart) {
      unawaited(refreshLoop());
      loopTimer = Timer.periodic(const Duration(seconds: 2), (_) => refreshLoop());
      timer = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
      schedulerTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (oasxScheduler.hasAnyPowerEnabled && !_schedulerTicking) {
          unawaited(_tickOasxScheduler());
        }
      });
    }
  }

  Future<void> restore() async {
    try {
      if (await history.exists()) {
        final saved = jsonDecode(await history.readAsString()) as Map;
        savedStateExtras = Map<String, dynamic>.from(saved);
        final savedControl = (saved['control_base'] as String?)?.trim();
        customControlBase = (savedControl != null && savedControl.isNotEmpty) ? savedControl : null;
        final savedAiDir = ModelLauncher.normalizePath('${saved['tomoe_ai_dir'] ?? ''}');
        customTomoeAiDir = savedAiDir.isNotEmpty ? savedAiDir : null;
        ModelLauncher.configuredAiHome = customTomoeAiDir;
        if (widget.apiOverride == null) {
          api.close();
          api = BotApi(saved['base'] as String? ?? api.base, controlBase: customControlBase);
        }
        selected = saved['selected_task'] as String?;
        characterMotion = saved['character_motion'] is bool ? saved['character_motion'] as bool : true;
        preferChineseReply = saved['prefer_chinese_reply'] is bool ? saved['prefer_chinese_reply'] as bool : true;
        autoRunMode = saved['auto_run_mode'] is bool ? saved['auto_run_mode'] as bool : false;
        agentToolsMode = saved['agent_tools_mode'] is bool ? saved['agent_tools_mode'] as bool : true;
        selectedModel = saved['selected_model'] as String? ?? '';
        background = const ['tomoe', 'blue', 'portrait', 'hologram', 'minimal'].contains(saved['background'])
            ? saved['background'] as String
            : 'tomoe';
        limit = (saved['max_actions'] as num?)?.toInt() ?? 45;
        if (![10, 20, 45, 50, 100].contains(limit)) limit = 45;
        // Keep original history and unknown fields unchanged; normalize only at display/send boundaries.
        messages.addAll((saved['messages'] as List? ?? []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)));
        projectFolders = (saved['project_folders'] as List? ?? [])
            .whereType<Map>()
            .map((f) => Map<String, dynamic>.from(f))
            .toList();
      }
    } catch (e, st) {
      ErrorLogExporter.recordClientError('state_restore', e, st);
      notice = '本地记录读取失败：$e';
    }
    if (mounted) setState(() {});
    _scrollToLatestChat();
    widget.onHistoryRestored?.call();
    if (widget.connectOnStart) await refresh();
  }

  void _scrollToLatestChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && page == 0 && scroll.hasClients) {
        scroll.jumpTo(0);
      }
    });
  }

  Future<void> persist() {
    final text = jsonEncode({
      ...savedStateExtras,
      'base': api.base,
      if (customControlBase != null && customControlBase!.isNotEmpty)
        'control_base': customControlBase
      else
        'control_base': null,
      if (customTomoeAiDir != null && customTomoeAiDir!.isNotEmpty)
        'tomoe_ai_dir': customTomoeAiDir
      else
        'tomoe_ai_dir': null,
      'messages': messages,
      if (projectFolders.isNotEmpty || savedStateExtras.containsKey('project_folders'))
        'project_folders': projectFolders,
      'selected_task': selected,
      'selected_model': selectedModel,
      'max_actions': limit,
      'background': background,
      'character_motion': characterMotion,
      'prefer_chinese_reply': preferChineseReply,
      'auto_run_mode': autoRunMode,
      'agent_tools_mode': agentToolsMode,
    });
    writes = writes.catchError((Object _) {}).then((_) async {
      final temp = File('${history.path}.tmp');
      await temp.writeAsString(text, flush: true);
      await temp.rename(history.path);
    });
    return writes;
  }

  bool _isTransientModelNotice(String text) =>
      text.startsWith('对话服务尚未就绪') ||
      text.startsWith('对话服务启动失败') ||
      text.startsWith('正在检查对话服务') ||
      text.startsWith('正在启动对话服务');

  Future<void> refresh({bool forceEmulators = false}) async {
    if (refreshing) return;
    refreshing = true;
    try {
      final model = await ModelLauncher.probe(api);
      if (!mounted) return;
      setState(() {
        modelReady = model != null;
        if (model != null) {
          health = model;
          if (_isTransientModelNotice(modelNotice)) modelNotice = '';
        }
      });
      List<Map<String, dynamic>> models = [];
      try {
        models = await api.listModels();
      } catch (_) {
        models = [];
      }
      Map<String, dynamic> prog = {};
      try {
        final local = File('${File(Platform.resolvedExecutable).parent.path}/play_progress.json');
        if (await local.exists()) {
          prog = Map<String, dynamic>.from(jsonDecode(await local.readAsString()) as Map);
        }
      } catch (_) {}
      try {
        final remote = await api.request(Uri.parse(api.controlBase).resolve('/tomoe-ai/play-progress').toString());
        if (remote['ok'] == true || remote['depths'] is Map) prog = remote;
      } catch (_) {}
      final activeProfForRefresh = _activeProfileName;
      final nowProbe = DateTime.now();
      final shouldProbeEmulators = forceEmulators ||
          _lastEmulatorProbeAt == null ||
          emulatorSummary.isEmpty ||
          nowProbe.difference(_lastEmulatorProbeAt!) >= const Duration(seconds: 60);
      if (shouldProbeEmulators) {
        _lastEmulatorProbeAt = nowProbe;
      }
      final responses = await Future.wait([
        api.health(),
        api.request('/game/tasks'),
        api.status(),
        api.context(),
        api.goalsCatalog(),
        api.capabilities(),
        api.taskModels(),
        api.teacherScope(),
        api.botPermissions(),
        api.ocrHealth(),
        api.updateStatus(),
        api.llmConfig(),
        shouldProbeEmulators
            ? api.emulators()
            : Future<Map<String, dynamic>>.value(emulatorSummary),
        api.allGoals(),
        activeProfForRefresh.isEmpty
            ? Future<Map<String, dynamic>>.value(const <String, dynamic>{})
            : api.taskConfigsSummary(profile: activeProfForRefresh),
      ]);
      if (!mounted) return;
      final catalogById = <String, Map<String, dynamic>>{};
      for (final raw in responses[4]['tasks'] as List? ?? []) {
        if (raw is Map && raw['task'] != null) {
          catalogById['${raw['task']}'] = Map<String, dynamic>.from(raw);
        }
      }
      final rawModelsMap = responses[6]['models'] is Map ? responses[6]['models'] as Map : const {};
      final modelsById = <String, Map<String, dynamic>>{};
      rawModelsMap.forEach((k, v) {
        if (v is Map) modelsById['$k'] = Map<String, dynamic>.from(v);
      });
      final allGoalsResp = responses[13];
      final parsedGoals = <String, Map<String, dynamic>>{};
      if (allGoalsResp['goals'] is Map) {
        (allGoalsResp['goals'] as Map).forEach((k, v) {
          if (v is Map) parsedGoals['$k'] = Map<String, dynamic>.from(v);
        });
      }
      final parsedDevices = <String, Map<String, dynamic>>{};
      if (allGoalsResp['devices'] is Map) {
        (allGoalsResp['devices'] as Map).forEach((k, v) {
          if (v is Map) parsedDevices['$k'] = Map<String, dynamic>.from(v);
        });
      }
      final oasSummaryResp = responses[14];
      final parsedOasSummary = <String, Map<String, dynamic>>{};
      if (oasSummaryResp['tasks'] is Map) {
        (oasSummaryResp['tasks'] as Map).forEach((k, v) {
          if (v is Map) parsedOasSummary['$k'] = Map<String, dynamic>.from(v);
        });
      }
      bool newAgentMessage = false;
      bool modelAutoReconciled = false;
      setState(() {
        playProgress = prog;
        health = responses[0];
        status = responses[2];
        capabilities = responses[5];
        teacherScope = responses[7];
        botPermissions = responses[8];
        ocrHealth = responses[9];
        updateStatus = responses[10];
        llmConfig = responses[11];
        emulatorSummary = responses[12];
        emulatorInstances = (emulatorSummary['instances'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _syncSchedulerWithEmulators(emulatorInstances, goalsMap: parsedGoals);
        if (parsedOasSummary.isNotEmpty) {
          oasTaskConfigSummary = parsedOasSummary;
        }
        if (allGoalsResp.isNotEmpty) {
          windowGoals = parsedGoals;
          windowDevices = parsedDevices;
          final maxCap = (allGoalsResp['max_concurrent_runs'] as num?)?.toInt();
          if (maxCap != null && maxCap > 0) maxConcurrentRuns = maxCap;
          final activeProf = _activeProfileName;
          if (allGoalsResp['goals'] is Map) {
            currentGoal = activeProf.isEmpty ? null : parsedGoals[activeProf];
          }
        }
        final cfgModel = '${llmConfig['agent_model'] ?? llmConfig['model'] ?? ''}'.trim();
        final needsModelPick = selectedModel.isEmpty ||
            (models.isNotEmpty && !models.any((m) => '${m['id'] ?? ''}' == selectedModel));
        if (needsModelPick) {
          final nextModel = (cfgModel.isNotEmpty &&
                  (models.isEmpty || models.any((m) => '${m['id'] ?? ''}' == cfgModel)))
              ? cfgModel
              : (models.isNotEmpty
                  ? (pickPreferredChatModel(models, hasImage: false) ?? '${models.first['id']}')
                  : cfgModel);
          if (nextModel.isNotEmpty && nextModel != selectedModel) {
            selectedModel = nextModel;
            modelAutoReconciled = true;
          }
        }
        if (loop.isNotEmpty) status['agent_loop'] = loop;
        sharedContext = responses[3];
        status['conversation_context'] = sharedContext;
        final agent = sharedContext['agent_session'] as Map?;
        for (final event in agent?['messages'] as List? ?? []) {
          final id = '${event['id']}';
          if (!messages.any((m) => m['event_id'] == id)) {
            messages.add({'role': 'assistant', 'source': 'runtime', 'text': '${event['text']}', 'event_id': id});
            newAgentMessage = true;
          }
        }
        selected ??= sharedContext['selected_task'] as String?;
        if ((status['runs'] as List? ?? []).isEmpty && sharedContext['latest_run'] != null) {
          status['latest'] = sharedContext['latest_run'];
          status['latest_is_archived'] = true;
        }
        tasks = (responses[1]['tasks'] as List? ?? []).map((t) {
          final row = Map<String, dynamic>.from(t as Map);
          final id = '${row['task'] ?? ''}';
          final extra = catalogById[id];
          final modelMetaRow = modelsById[id];
          return normalizeTask({
            ...row,
            if (extra != null) ...extra,
            if (modelMetaRow != null) 'task_model': modelMetaRow,
          });
        }).toList();
        availableModels = models;
        final hs = '${responses[0]['status'] ?? ''}'.toLowerCase();
        if (hs == 'ok' || hs == 'degraded' || models.isNotEmpty) {
          modelReady = true;
          if (_isTransientModelNotice(modelNotice)) modelNotice = '';
        }
        connection = '服务已连接';
        error = '';
      });
      if (model == null && ModelLauncher.supports(api.base) && !controlLaunchAttempted) {
        unawaited(ensureControlService());
      }
      oasxScheduler.ensureCatalogTasks(tasks);
      final liveRuns = (status['runs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (liveRuns.isNotEmpty || oasxScheduler.activeDispatches.isNotEmpty) {
        oasxScheduler.reconcileWithRuns(liveRuns);
      }
      if (oasxScheduler.hasAnyActiveSchedulePower && !_schedulerTicking) {
        unawaited(_tickOasxScheduler(skipStatusFetch: true));
      }
      if (newAgentMessage) {
        _scrollToLatestChat();
      }
      if (sharedContext['agent_session'] != null || modelAutoReconciled) {
        unawaited(persist().catchError((Object e) {
          if (mounted) setState(() => notice = '代理进度保存失败：$e');
        }));
      }
    } catch (e, st) {
      ErrorLogExporter.recordClientError('connection', e, st);
      if (mounted) {
        setState(() {
          connection = '连接异常';
          error = '$e';
        });
      }
      unawaited(ensureControlService());
    } finally {
      refreshing = false;
    }
  }

  void _showToast(String text, {bool isError = false}) {
    if (!mounted || text.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
        backgroundColor: isError ? const Color(0xCC9A2E2E) : const Color(0xEE132433),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: isError ? 5 : 4),
      ),
    );
  }

  Future<void> startModel() async {
    await launchTomoeAiServices(force: true, showFeedback: true);
  }

  Future<void> attach() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (result == null || !mounted) return;
    final f = result.files.single;
    if (f.size > 8 * 1024 * 1024) {
      setState(() => notice = '请选择小于 8 MB 的图片');
      return;
    }
    final ext = f.extension?.toLowerCase();
    final mime = ext == 'jpg' || ext == 'jpeg' ? 'jpeg' : ext;
    if (!['jpeg', 'png', 'webp', 'gif'].contains(mime)) {
      setState(() => notice = '支持 PNG、JPEG、WebP、GIF');
      return;
    }
    final bytes = f.bytes ?? await File(f.path!).readAsBytes();
    if (mounted) setState(() => image = 'data:image/$mime;base64,${base64Encode(bytes)}');
  }

  String? _resolveTurnModel({required bool hasImage, String? explicitOverride}) {
    if (explicitOverride != null && explicitOverride.isNotEmpty) return explicitOverride;
    if (hasImage) {
      if (selectedModel.isNotEmpty && isVisionModelId(selectedModel)) return selectedModel;
      return pickPreferredChatModel(availableModels, hasImage: true) ??
          (selectedModel.isNotEmpty ? selectedModel : null);
    }
    if (selectedModel.isNotEmpty) return selectedModel;
    return pickPreferredChatModel(availableModels, hasImage: false);
  }

  Future<void> retryInChinese(String userPrompt, {String? failedModel}) async {
    if (sending || userPrompt.trim().isEmpty) return;
    final exclude = <String>{if (failedModel != null && failedModel.isNotEmpty) failedModel};
    final allowKiloFallback = availableModels.isEmpty || availableModels.any((m) => '${m['id'] ?? ''}' == 'kilo-auto/free');
    final preferred = pickPreferredChatModel(availableModels, hasImage: false, exclude: exclude) ??
        ((allowKiloFallback && !exclude.contains('kilo-auto/free')) ? 'kilo-auto/free' : null);
    if (preferred != null && preferred.isNotEmpty) {
      setState(() => selectedModel = preferred);
    }
    await send(overrideText: userPrompt, overrideModel: preferred);
  }

  Future<void> openLlmApiSettings() async {
    final saved = await showLlmApiSettingsDialog(context, api);
    if (!mounted || !saved) return;
    setState(() {
      selectedModel = '';
      notice = '大模型 API 配置已保存并热重载，正在刷新可用模型列表…';
    });
    await refresh();
  }

  String get _activeProfileName {
    final active = oasxScheduler.activeProfile.trim();
    if (active.isNotEmpty) return active;
    for (final inst in emulatorInstances) {
      final p = '${inst['profile'] ?? ''}'.trim();
      if (p.isNotEmpty) return p;
    }
    if (windowGoals.isNotEmpty) return windowGoals.keys.first;
    if (oasxScheduler.profiles.isNotEmpty) return oasxScheduler.profiles.keys.first;
    return '';
  }

  void _syncSchedulerWithEmulators(
    List<Map<String, dynamic>> instances, {
    Map<String, Map<String, dynamic>>? goalsMap,
  }) {
    final detected = <String>[];
    String? preferred;
    String? firstOnline;
    for (final inst in instances) {
      final p = '${inst['profile'] ?? ''}'.trim();
      if (p.isEmpty) continue;
      if (!detected.contains(p)) detected.add(p);
      final online = inst['emulator_running'] == true || inst['adb_online'] == true;
      if (preferred == null && online && '${inst['game_state'] ?? ''}' == 'foreground') {
        preferred = p;
      }
      if (firstOnline == null && online) {
        firstOnline = p;
      }
    }
    if (detected.isEmpty) return;
    final keep = <String>{
      ...(goalsMap ?? windowGoals).keys,
    };
    final prevActive = oasxScheduler.activeProfile.trim();
    oasxScheduler.syncDetectedProfiles(
      detected,
      keepProfiles: keep,
      preferredActive: preferred ?? firstOnline ?? detected.first,
    );
    final validSet = {...detected, ...keep};
    selectedTargetProfiles.removeWhere((p) => !validSet.contains(p));
    final nextActive = oasxScheduler.activeProfile.trim();
    if (nextActive.isNotEmpty && nextActive != prevActive) {
      unawaited(_refreshOasTaskConfigSummary(nextActive));
    }
  }

  Future<void> openEmulatorManager() async {
    final activeProf = _activeProfileName;
    await showEmulatorManagerDialog(
      context,
      api: api,
      activeProfile: activeProf,
      initialInstances: emulatorInstances,
      onSelectProfile: (prof) {
        if (!oasxScheduler.profiles.containsKey(prof)) {
          oasxScheduler.addProfile(prof);
        } else {
          oasxScheduler.selectProfile(prof);
        }
        _showToast('当前工作台实例已切换为 $prof');
      },
      onSummaryUpdated: (summary) {
        if (!mounted) return;
        setState(() {
          emulatorSummary = summary;
          emulatorInstances = (summary['instances'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _syncSchedulerWithEmulators(emulatorInstances);
        });
      },
    );
  }

  List<String> _allKnownProfiles() {
    final out = <String>[];
    void add(String p) {
      final c = p.trim();
      if (c.isNotEmpty && !out.contains(c)) out.add(c);
    }

    for (final inst in emulatorInstances) {
      add('${inst['profile'] ?? ''}');
    }
    for (final p in windowGoals.keys) {
      add(p);
    }
    // Only fall back to local scheduler profiles when no live emulators or goals exist.
    if (out.isEmpty) {
      for (final p in oasxScheduler.profiles.keys) {
        add(p);
      }
    }
    if (out.isEmpty && oasxScheduler.activeProfile.trim().isNotEmpty) {
      add(oasxScheduler.activeProfile);
    }
    return out;
  }

  List<String> _effectiveTargetProfiles() {
    final known = _allKnownProfiles();
    final picked = selectedTargetProfiles.where(known.contains).toList();
    if (picked.isNotEmpty) return picked;
    final activeProf = _activeProfileName;
    if (activeProf.isNotEmpty) return [activeProf];
    return known.isNotEmpty ? [known.first] : const <String>[];
  }

  void _selectFocusedProfile(String prof) {
    final clean = prof.trim();
    if (clean.isEmpty) return;
    if (!oasxScheduler.profiles.containsKey(clean)) {
      oasxScheduler.addProfile(clean);
    } else {
      oasxScheduler.selectProfile(clean);
    }
    setState(() {
      currentGoal = windowGoals[clean];
    });
    unawaited(_refreshOasTaskConfigSummary(clean));
  }

  Future<void> _refreshOasTaskConfigSummary(String profile) async {
    try {
      final resp = await api.taskConfigsSummary(profile: profile);
      if (!mounted) return;
      final raw = resp['tasks'];
      if (raw is Map) {
        final parsed = <String, Map<String, dynamic>>{};
        raw.forEach((k, v) {
          if (v is Map) parsed['$k'] = Map<String, dynamic>.from(v);
        });
        setState(() => oasTaskConfigSummary = parsed);
      }
    } catch (_) {}
  }

  Future<void> _batchPauseAllWindows() async {
    try {
      final res = await api.batchPauseGoals();
      if (!mounted) return;
      final pausedN = (res['paused_count'] as num? ?? 0).toInt();
      final stoppedN = (res['stopped_run_ids'] as List? ?? []).length;
      setState(() => notice = '已向全部窗口发送暂停指令（暂停目标 $pausedN 个，停止运行 $stoppedN 个）');
      if (res['goals'] is Map) {
        final nextGoals = <String, Map<String, dynamic>>{};
        (res['goals'] as Map).forEach((k, v) {
          if (v is Map) nextGoals['$k'] = Map<String, dynamic>.from(v);
        });
        setState(() => windowGoals = nextGoals);
      }
      unawaited(goalKey.currentState?.load());
      unawaited(refresh());
    } catch (e) {
      if (mounted) setState(() => notice = '全部暂停未确认：$e');
    }
  }

  Future<void> send({String? overrideText, String? overrideModel}) async {
    final text = (overrideText ?? input.text).trim();
    final attachment = overrideText == null ? image : null;
    if (sending || (text.isEmpty && attachment == null)) return;
    final safeHistory = ChatContent.historyTurns(messages);
    final recentHistory = safeHistory.skip(safeHistory.length > 12 ? safeHistory.length - 12 : 0).toList();
    final requestModel = _resolveTurnModel(hasImage: attachment != null, explicitOverride: overrideModel);
    final targets = _effectiveTargetProfiles();
    final primaryProf = targets.isNotEmpty ? targets.first : null;
    setState(() {
      sending = true;
      if (overrideText == null) {
        input.clear();
        image = null;
      }
      messages.add({'role': 'user', 'text': text.isEmpty ? '[图片]' : text});
    });
    try {
      var reply = await api.chat(
        text,
        attachment,
        selectedTask: selected,
        maxActions: limit,
        history: recentHistory,
        model: requestModel,
        useTools: agentToolsMode,
        profile: primaryProf,
        targetProfiles: targets.length > 1 ? targets : null,
      );
      var content = ChatContent.fromResponse(reply, previousUser: text, source: '${reply['source'] ?? 'model'}');
      var autoSwitchedChinese = false;

      // Pure dialogue only (source=='model' && kind=='model'): never retry game commands.
      // If the model returned English reasoning, non-Chinese prose, echo, or empty final,
      // perform at most one bounded fallback to a Chinese-friendly model.
      if (preferChineseReply &&
          !content.hasFinal &&
          '${reply['source'] ?? ''}' == 'model' &&
          '${reply['kind'] ?? ''}' == 'model') {
        final exclude = <String>{
          if (requestModel != null) requestModel,
          '${reply['used_model'] ?? ''}',
          '${reply['model'] ?? ''}',
          for (final t in reply['tried_models'] as List? ?? []) '$t',
        }..removeWhere((s) => s.isEmpty);
        final allowKiloFallback = availableModels.isEmpty || availableModels.any((m) => '${m['id'] ?? ''}' == 'kilo-auto/free');
        final fallback = pickPreferredChatModel(availableModels, hasImage: attachment != null, exclude: exclude) ??
            (attachment == null && allowKiloFallback && !exclude.contains('kilo-auto/free') ? 'kilo-auto/free' : null);
        if (fallback != null && fallback.isNotEmpty) {
          try {
            final retryReply = await api.chat(
              text,
              attachment,
              selectedTask: selected,
              maxActions: limit,
              history: recentHistory,
              model: fallback,
              useTools: agentToolsMode,
            );
            final retryContent = ChatContent.fromResponse(
              retryReply,
              previousUser: text,
              source: '${retryReply['source'] ?? 'model'}',
            );
            if (retryContent.hasFinal) {
              reply = retryReply;
              content = retryContent;
              autoSwitchedChinese = true;
            }
          } catch (_) {
            // Keep first response cleanly quarantined if fallback fails.
          }
        }
      }

      if (mounted) {
        setState(() {
          sharedContext = Map<String, dynamic>.from(reply['context'] as Map? ?? {});
          if (sharedContext['selected_task'] != null) selected = '${sharedContext['selected_task']}';
          status['conversation_context'] = sharedContext;
          final agent = reply['agent_session'] as Map?;
          final events = agent?['messages'] as List? ?? [];
          final used = '${reply['used_model'] ?? reply['model'] ?? ''}';
          final tried = (reply['tried_models'] as List? ?? []).map((e) => '$e').toList();
          final toolTraces = (reply['tool_traces'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          var meta = used;
          if (toolTraces.isNotEmpty) {
            meta = used.isNotEmpty
                ? 'API 干活 · $used · 执行 ${toolTraces.length} 项工具'
                : 'API 干活 · 执行 ${toolTraces.length} 项工具';
          } else if (autoSwitchedChinese) {
            meta = used.isNotEmpty ? '$used · 已自动切中文模型' : '已自动切中文模型';
          } else if (tried.length > 1) {
            meta = '$used · 换模: ${tried.join(' → ')}';
          }
          modelMeta = meta;
          final replyKind = '${reply['kind'] ?? ''}';
          final goalMap = reply['goal'] is Map ? reply['goal'] as Map : null;
          final distillMap = reply['distill_job'] is Map ? reply['distill_job'] as Map : null;
          messages.add({
            'role': 'assistant',
            'source': '${reply['source'] ?? 'model'}',
            if (replyKind.isNotEmpty) 'kind': replyKind,
            if (toolTraces.isNotEmpty) 'tool_traces': toolTraces,
            if (distillMap != null && distillMap['id'] != null) 'distill_job_id': '${distillMap['id']}',
            if (goalMap != null && goalMap['id'] != null) 'goal_id': '${goalMap['id']}',
            if (goalMap != null && goalMap['name'] != null) 'goal_name': '${goalMap['name']}',
            if (goalMap != null && goalMap['steps'] is List) 'goal_steps': List<String>.from((goalMap['steps'] as List).map((e) => '$e')),
            if (goalMap != null && goalMap['state'] != null) 'goal_state': '${goalMap['state']}',
            'text': content.display,
            'final': content.answer,
            'process': content.process,
            'original': content.original,
            'display_notice': content.notice,
            'final_status': content.status,
            'content_version': 2,
            'has_final': content.hasFinal,
            'answer_excerpt': content.excerpt,
            'excerpt_label': content.excerptLabel,
            'excerpt_kind': content.excerptKind,
            'meta': meta,
            if (events.isNotEmpty) 'event_id': '${events.last['id']}',
          });
        });
        if (widget.connectOnStart &&
            (const ['goal_prepared', 'goal_error'].contains('${reply['kind'] ?? ''}') || reply['goal'] is Map)) {
          unawaited(goalKey.currentState?.load());
        }
      }
    } catch (e, st) {
      ErrorLogExporter.recordClientError('chat', e, st);
      if (mounted) {
        setState(() => messages.add({'role': 'error', 'text': '请求未得到确认：$e\n未自动重发，请先查看运行状态。'}));
      }
    } finally {
      if (mounted) {
        setState(() => sending = false);
        try {
          await persist();
        } catch (e) {
          if (mounted) setState(() => notice = '记录保存失败：$e');
        }
        if (widget.connectOnStart) unawaited(refresh());
        _scrollToLatestChat();
      }
    }
  }

  Future<void> confirmAutoRunFromChat(Map<String, dynamic> msg) async {
    final goalId = '${msg['goal_id'] ?? ''}'.trim();
    if (goalId.isEmpty) {
      setState(() => page = 1);
      if (widget.connectOnStart) unawaited(goalKey.currentState?.load());
      return;
    }
    final steps = (msg['goal_steps'] as List? ?? []).map((e) => '$e').toList();
    final name = '${msg['goal_name'] ?? '任务队列'}';
    final firstName = steps.isNotEmpty ? (taskLabels[steps.first]?['name'] ?? steps.first) : '—';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('确认启动「自动跑」队列'),
        content: Text(
          '目标：$name\n'
          '队列长度：${steps.length} 步（第 1 步：$firstName）\n\n'
          '你亲手点一次确认后，将按顺序连续执行队列；遇到报错、超时、登录页/受阻或点击「暂停目标 / 停止运行」会立刻停下。\n'
          '重启或聊天消息绝不会自动触发。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('保持暂停')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认启动自动跑')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await api.control('goals/$goalId/resume', {
        'confirm_execution': true,
        'request_id': 'chat-auto-${DateTime.now().microsecondsSinceEpoch}',
        'auto_continue': true,
      });
      if (!mounted) return;
      setState(() {
        notice = '已启动「自动跑」队列（共 ${steps.length} 步）；遇错/超时/点暂停会立刻停下。';
        page = 1;
      });
      if (widget.connectOnStart) unawaited(goalKey.currentState?.load());
    } catch (e) {
      if (mounted) {
        setState(() => notice = '自动跑启动未确认（未重发）：$e');
      }
    }
  }

  Future<void> _prepareForTargets(List<String> steps, {String text = ''}) async {
    final targets = _effectiveTargetProfiles();
    if (targets.isEmpty) {
      if (mounted) {
        setState(() => notice = '暂未检测到本机模拟器窗口，请先启动模拟器或点击「管理多开/雷电/ADB」添加设备。');
      }
      return;
    }
    if (targets.length <= 1) {
      await goalKey.currentState?.prepare(steps, limit, text: text, profile: targets.first);
      if (mounted) {
        setState(() => notice = '已为窗口 ${targets.first} 保存目标（不会自动执行）；请核对支持情况与回执。');
      }
      return;
    }
    try {
      final res = await api.batchPrepareGoals(
        profiles: targets,
        steps: steps,
        maxActions: limit,
        text: text,
        autoContinue: autoRunMode,
      );
      if (!mounted) return;
      final okN = (res['prepared_count'] as num? ?? 0).toInt();
      if (res['goals'] is Map) {
        final nextGoals = <String, Map<String, dynamic>>{};
        (res['goals'] as Map).forEach((k, v) {
          if (v is Map) nextGoals['$k'] = Map<String, dynamic>.from(v);
        });
        setState(() => windowGoals = nextGoals);
      }
      setState(() => notice = '已并行保存至 $okN/${targets.length} 个窗口（${targets.join('、')}），均处于待确认状态，不会自动执行。');
      unawaited(goalKey.currentState?.load());
    } catch (e) {
      if (mounted) setState(() => notice = '多窗口批量保存目标失败：$e');
    }
  }

  Future<void> runSelected() async {
    if (selected == null) return;
    await _prepareForTargets([selected!]);
  }

  Future<void> runAllSupportedTasks() async {
    final supported = [
      for (final t in tasks)
        if (t['supported'] == true && '${t['task'] ?? ''}'.isNotEmpty) '${t['task']}',
    ];
    if (supported.isEmpty) {
      if (mounted) setState(() => notice = '当前任务目录中暂无已支持实机派发的任务，请先刷新或核对门禁状态。');
      return;
    }
    await _prepareForTargets(
      supported,
      text: '全部已支持阴阳师任务（${supported.length}项）',
    );
  }

  Future<void> refreshLoop() async {
    if (loopRefreshing) return;
    loopRefreshing = true;
    try {
      final data = await api.loopStatus().timeout(const Duration(seconds: 8));
      if (mounted) setState(() => loop = data);
    } catch (e) {
      if (mounted) {
        setState(() => loop = {'state': 'offline', 'actual': 'unknown', 'activity': '控制端离线，实际执行状态未知', 'page': null});
      }
    } finally {
      loopRefreshing = false;
    }
  }

  Future<void> stop() async {
    final hadScheduler = oasxScheduler.hasAnyPowerEnabled;
    if (hadScheduler) {
      oasxScheduler.stopAllPower();
      unawaited(api.setNativeSchedulesEnabled(false).catchError((Object _) => <String, dynamic>{}));
    }
    final runs = (status['runs'] as List? ?? [])
        .whereType<Map>()
        .where((r) => r['status'] == 'running' || r['status'] == 'stopping')
        .toList();
    final hasRunningGoal = windowGoals.values
        .any((g) => ['running', 'dispatching', 'pausing'].contains('${g['state'] ?? ''}'));
    if (runs.isEmpty && !hasRunningGoal) {
      setState(() => notice = hadScheduler ? '已停止所有实例自动调度' : '当前状态中没有运行任务');
      return;
    }
    try {
      await _batchPauseAllWindows();
    } catch (_) {
      try {
        for (final run in runs) {
          final result = await api.request('/game/stop', {'task': run['task'], 'config': run['config']});
          if (mounted) setState(() => notice = '停止服务返回：${jsonEncode(result)}');
        }
      } catch (e) {
        if (mounted) setState(() => notice = '停止请求未确认：$e');
      }
      await refresh();
    }
  }

  bool _isCatalogTaskSupported(String taskId) {
    if (taskId == 'Script' || taskId == 'GlobalGame') return false;
    if (tasks.isEmpty) return true;
    final match = tasks.where((t) => '${t['task']}' == taskId).firstOrNull;
    return match == null ? true : match['supported'] == true;
  }

  String _friendlyRunError(Object e) {
    final raw = '$e';
    final jsonStart = raw.indexOf('{');
    if (jsonStart >= 0) {
      try {
        final decoded = jsonDecode(raw.substring(jsonStart));
        if (decoded is Map) {
          final detail = '${decoded['detail'] ?? decoded['error'] ?? decoded['message'] ?? ''}'.trim();
          if (detail.isNotEmpty) return detail;
        }
      } catch (_) {}
    }
    return raw.replaceFirst('HttpException: ', '');
  }

  void _mergeRunRecordIntoStatus(Map<String, dynamic> rec) {
    if (!mounted) return;
    final rid = '${rec['id'] ?? ''}'.trim();
    final currentRuns = (status['runs'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    if (rid.isNotEmpty) {
      currentRuns.removeWhere((r) => '${r['id'] ?? ''}' == rid);
    }
    currentRuns.insert(0, Map<String, dynamic>.from(rec));
    setState(() {
      status = {
        ...status,
        'runs': currentRuns,
        'latest': Map<String, dynamic>.from(rec),
      };
    });
  }

  Future<({bool started, String message})> _dispatchScheduledTask(
    String profileName,
    String taskId, {
    bool oneShot = false,
  }) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) {
      return (started: false, message: '暂未检测到可用模拟器窗口，请先在「管理多开/雷电/ADB」确认设备');
    }
    final taskTitle = chineseTaskName(taskId);
    if (!_isCatalogTaskSupported(taskId)) {
      return (started: false, message: '「$taskTitle」暂不支持实机执行');
    }
    if (_dispatchingProfiles.contains(cleanProf)) {
      return (started: false, message: '$cleanProf 正在派发任务中，请稍候');
    }
    _dispatchingProfiles.add(cleanProf);
    try {
      final cfg = oasxScheduler.profiles[cleanProf]?.configFor(taskId);
      final maxCap = taskId == 'Chess' ? 1000 : 100;
      final budget = (cfg?.maxActions ?? limit).clamp(1, maxCap);
      final rec = await api.run(
        taskId,
        budget,
        config: cleanProf,
        confirmExecution: true,
        chessLineup: taskId == 'Chess' ? 'auto' : null,
      );
      final runId = '${rec['id'] ?? ''}'.trim();
      oasxScheduler.recordDispatchedRun(cleanProf, taskId, runId, oneShot: oneShot);
      _mergeRunRecordIntoStatus(rec);
      return (started: true, message: '已在 $cleanProf 开始执行「$taskTitle」');
    } catch (e, st) {
      ErrorLogExporter.recordClientError('scheduler_dispatch', '$cleanProf/$taskId: $e', st);
      final raw = '$e';
      final detail = _friendlyRunError(e);
      if (raw.contains('HTTP 409')) {
        oasxScheduler.setDispatchCooldown(
          cleanProf,
          const Duration(seconds: 12),
          notice: '设备忙碌，稍后重试：$detail',
        );
        return (started: false, message: '$cleanProf 设备忙碌，稍后自动重试：$detail');
      }
      if (raw.contains('HTTP 400') || raw.contains('HTTP 403')) {
        if (!oneShot) {
          oasxScheduler.setPower(cleanProf, false);
        }
        oasxScheduler.setDispatchCooldown(
          cleanProf,
          const Duration(seconds: 20),
          notice: '启动失败：$detail',
        );
        return (started: false, message: '$cleanProf 启动失败：$detail');
      }
      oasxScheduler.setDispatchCooldown(
        cleanProf,
        const Duration(seconds: 15),
        notice: '控制端异常，稍后重试：$detail',
      );
      return (started: false, message: '$cleanProf 启动失败：$detail');
    } finally {
      _dispatchingProfiles.remove(cleanProf);
    }
  }

  Future<void> _tickOasxScheduler({bool skipStatusFetch = false, String? onlyProfile}) async {
    if (_schedulerTicking || !mounted) return;
    _schedulerTicking = true;
    try {
      if (!skipStatusFetch) {
        try {
          final latestStatus = await api.status();
          if (!mounted) return;
          setState(() => status = latestStatus);
        } catch (_) {}
      }
      final liveRuns = (status['runs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      oasxScheduler.reconcileWithRuns(liveRuns);
      oasxScheduler.evaluateDueTimers();

      final targets = onlyProfile != null
          ? <String>[onlyProfile]
          : oasxScheduler.profiles.keys.toList();
      for (final prof in targets) {
        if (!mounted) break;
        final nextCfg = oasxScheduler.pickNextDueTask(
          prof,
          status: status,
          currentGoal: currentGoal,
          windowGoals: windowGoals,
          loop: loop,
          isSupported: _isCatalogTaskSupported,
        );
        if (nextCfg != null) {
          await _dispatchScheduledTask(prof, nextCfg.taskId);
        }
      }
    } finally {
      _schedulerTicking = false;
    }
  }

  Future<String> _startProfileScheduler(String profileName) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) return '请先检测或新建一个配置实例后再启动调度';
    oasxScheduler.setPower(cleanProf, true);
    unawaited(api.setNativeSchedulesEnabled(true).catchError((Object _) => <String, dynamic>{}));

    try {
      final latestStatus = await api.status();
      if (mounted) setState(() => status = latestStatus);
    } catch (_) {}
    final liveRuns = (status['runs'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    oasxScheduler.reconcileWithRuns(liveRuns);

    final snap = oasxScheduler.snapshotFor(
      profileName: cleanProf,
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
    );
    if (snap.runningTask != null) {
      return '$cleanProf 调度已启动（当前正在执行「${snap.runningTask!.chineseName}」，结束后将自动依次续跑队列）';
    }
    final nextCfg = oasxScheduler.pickNextDueTask(
      cleanProf,
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
      isSupported: _isCatalogTaskSupported,
    );
    if (nextCfg != null) {
      final res = await _dispatchScheduledTask(cleanProf, nextCfg.taskId);
      return res.started
          ? '$cleanProf 调度已启动，开始执行「${chineseTaskName(nextCfg.taskId)}」'
          : res.message;
    }
    if (snap.pendingTasks.isNotEmpty) {
      return '$cleanProf 调度已启动，但当前队列中的任务暂不支持实机执行';
    }
    if (snap.waitingTasks.isNotEmpty) {
      final firstWait = snap.waitingTasks.first;
      return '$cleanProf 调度已启动，将在 ${formatOasxShortNextTime(firstWait.nextRun!)} 自动执行「${firstWait.chineseName}」';
    }
    return '$cleanProf 调度已启动，当前暂无已启用任务（可在「任务管理」勾选）';
  }

  Future<String> _stopProfileScheduler(String profileName) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) return '当前没有可停止的调度实例';
    oasxScheduler.setPower(cleanProf, false);
    if (!oasxScheduler.hasAnyActiveSchedulePower) {
      unawaited(api.setNativeSchedulesEnabled(false).catchError((Object _) => <String, dynamic>{}));
    }

    final snap = oasxScheduler.snapshotFor(
      profileName: cleanProf,
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
    );
    final running = snap.runningTask;
    oasxScheduler.clearActiveDispatch(cleanProf, notice: '调度已停止');

    var stoppedAny = false;
    if (running != null && running.taskId.isNotEmpty) {
      try {
        await api.stopTask(running.taskId, config: cleanProf);
        stoppedAny = true;
      } catch (_) {}
    }
    final profGoal = windowGoals[cleanProf];
    if (profGoal != null &&
        const ['running', 'dispatching', 'pausing'].contains('${profGoal['state'] ?? ''}')) {
      try {
        await api.batchPauseGoals(profiles: [cleanProf]);
        stoppedAny = true;
      } catch (_) {}
    }
    if (stoppedAny && widget.connectOnStart) {
      unawaited(refresh());
    }
    if (running != null && stoppedAny) {
      return '$cleanProf 调度已停止，已请求中止「${running.chineseName}」';
    }
    return '$cleanProf 调度已停止';
  }

  Future<String> _runAllEnabledNow(String profileName) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) return '请先检测或新建一个配置实例后再执行';
    final n = oasxScheduler.bulkQuickRunAll(profileName: cleanProf);
    if (n == 0) {
      return '$cleanProf 当前暂无已启用任务，请先在「任务管理」勾选任务';
    }
    final res = await _startProfileScheduler(cleanProf);
    return '已将 $n 项已启用任务全部加入队列 · $res';
  }

  Future<String> _runSingleTaskNow(String profileName, String taskId) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) return '请先检测或新建一个配置实例后再执行';
    final taskTitle = chineseTaskName(taskId);
    if (!_isCatalogTaskSupported(taskId)) {
      return '「$taskTitle」暂不支持实机执行';
    }
    oasxScheduler.quickRunTask(taskId, profileName: cleanProf);

    try {
      final latestStatus = await api.status();
      if (mounted) setState(() => status = latestStatus);
    } catch (_) {}
    final liveRuns = (status['runs'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    oasxScheduler.reconcileWithRuns(liveRuns);

    final snap = oasxScheduler.snapshotFor(
      profileName: cleanProf,
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
    );
    if (snap.runningTask != null) {
      if (snap.runningTask!.taskId == taskId) {
        return '「$taskTitle」正在 $cleanProf 执行中';
      }
      oasxScheduler.queuePriorityJump(cleanProf, taskId);
      oasxScheduler.setPower(cleanProf, true);
      unawaited(api.setNativeSchedulesEnabled(true).catchError((Object _) => <String, dynamic>{}));
      return '当前正在执行「${snap.runningTask!.chineseName}」，已将「$taskTitle」设为下一项优先执行';
    }
    final isPowerOn = oasxScheduler.profiles[cleanProf]?.powerEnabled == true;
    final res = await _dispatchScheduledTask(cleanProf, taskId, oneShot: !isPowerOn);
    return res.message;
  }

  Future<String> _runFlowNow(String profileName, FlowPresetModel flow) async {
    final cleanProf = profileName.trim().isEmpty ? _activeProfileName : profileName.trim();
    if (cleanProf.isEmpty) return '请先检测或新建一个配置实例后再执行流程';
    if (!oasxScheduler.applyFlowToProfile(flow, profileName: cleanProf, runNow: true)) {
      return '请先在左侧新建配置实例后再执行流程';
    }
    final res = await _startProfileScheduler(cleanProf);
    return '已将流程「${flow.name}」（${flow.tasks.length} 项）加入队列 · $res';
  }

  String loopStateLabel() {
    switch ('${loop['state'] ?? ''}') {
      case 'running':
        return '运行中';
      case 'paused':
        return loop['actual'] == 'stopped' ? '进程已停止（保持暂停）' : '已确认暂停';
      case 'pausing':
        return '正在暂停 / 待回执';
      case 'unknown':
        return '进程状态待核实';
      case 'offline':
        return '离线 / 未知';
      case 'idle':
        return '空闲';
      default:
        return loop.isEmpty ? '未连接' : '未知';
    }
  }

  String loopDetail() {
    final activity = '${loop['activity'] ?? '尚未获取实机循环状态'}';
    final page = '${loop['page'] ?? '未知'}';
    final pid = loop['pid'];
    final tickets = loop['tickets'];
    final parts = <String>[
      '${_activeProfileName.isEmpty ? '当前实例' : _activeProfileName} 结界突破专用循环 · ${loopStateLabel()}',
      activity,
      '期望：${loop['desired'] ?? '未知'} / 实际：${loop['actual'] ?? '未知'}',
      '当前页面：$page',
      if (loop['page_stale'] == true) '历史页面 ${loop['last_observed_page'] ?? '未知'}（陈旧，不代表实时）',
      if (loop['process_error'] != null) '${loop['process_error']}',
    ];
    if (pid != null) parts.add('pid $pid');
    if (tickets != null) parts.add('券 $tickets');
    return parts.join('  ·  ');
  }

  void _openLearningSection(int index) {
    setState(() => page = 4);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      learningKey.currentState?.openSection(index);
    });
  }

  Future<void> ensureControlService() async {
    if (!widget.connectOnStart || controlLaunchAttempted || !Platform.isWindows) return;
    await launchTomoeAiServices(force: false, showFeedback: false);
  }

  Future<void> launchTomoeAiServices({bool force = false, bool showFeedback = false}) async {
    if (aiStackStarting || modelStarting) return;
    if (!force && (!widget.connectOnStart || controlLaunchAttempted || !Platform.isWindows)) return;
    if (!ModelLauncher.supportsControl(api.controlBase) && !ModelLauncher.supports(api.base)) {
      const msg = '拉起入口仅支持本机服务地址（127.0.0.1 / localhost），当前为远端地址。';
      if (mounted) {
        setState(() {
          notice = msg;
          modelNotice = msg;
        });
        if (showFeedback) _showToast(msg, isError: true);
      }
      return;
    }
    controlLaunchAttempted = true;
    final aiDir = ModelLauncher.resolveAiHome(customTomoeAiDir);
    final inspection = ModelLauncher.inspectAiHome(aiDir);
    if (!inspection.isValid) {
      final msg = 'Tomoe AI 目录无效（$aiDir）：${inspection.summary}';
      if (mounted) {
        setState(() {
          notice = msg;
          modelNotice = msg;
        });
        if (showFeedback) _showToast(msg, isError: true);
      }
      return;
    }

    final localApi = BotApi(api.base, controlBase: customControlBase);
    setState(() {
      aiStackStarting = true;
      modelStarting = true;
      modelNotice = '正在从 $aiDir 拉起 Tomoe AI（不会自动执行游戏任务）…';
      notice = modelNotice;
    });
    try {
      final report = await ModelLauncher.launchStack(
        localApi,
        aiDir: aiDir,
        timeout: const Duration(seconds: 35),
        onProgress: (statusText) {
          if (mounted) {
            setState(() {
              modelNotice = statusText;
              notice = statusText;
            });
          }
        },
      );
      if (!mounted) return;
      var msg = report.message;
      if (!report.controlOnline && ModelLauncher.supportsControl(api.controlBase)) {
        final diag = await ModelLauncher.diagnostics(aiDir);
        msg = '${report.message}\n$diag';
      }
      setState(() {
        modelReady = report.chatOnline || report.controlOnline;
        modelNotice = msg;
        notice = msg;
      });
      if (showFeedback) {
        _showToast(report.message, isError: !report.controlOnline && ModelLauncher.supportsControl(api.controlBase));
      }
      if (widget.connectOnStart) {
        unawaited(refresh());
        unawaited(refreshLoop());
        unawaited(goalKey.currentState?.load());
      }
    } catch (e, st) {
      ErrorLogExporter.recordClientError('service_launch', e, st);
      final msg = 'Tomoe AI 拉起失败：$e';
      if (mounted) {
        setState(() {
          modelNotice = msg;
          notice = msg;
        });
        if (showFeedback) _showToast(msg, isError: true);
      }
    } finally {
      localApi.close();
      if (mounted) {
        setState(() {
          aiStackStarting = false;
          modelStarting = false;
        });
      }
    }
  }

  Future<void> restartTomoeAiServices({bool skipConfirm = false}) async {
    if (aiStackStarting || modelStarting || aiStackRestarting) return;
    if (!ModelLauncher.supportsControl(api.controlBase) && !ModelLauncher.supports(api.base)) {
      const msg = '重启服务仅支持本机服务地址（127.0.0.1 / localhost），当前为远端地址。';
      if (mounted) {
        setState(() {
          notice = msg;
          modelNotice = msg;
        });
        _showToast(msg, isError: true);
      }
      return;
    }
    final aiDir = ModelLauncher.resolveAiHome(customTomoeAiDir);
    final inspection = ModelLauncher.inspectAiHome(aiDir);
    if (!inspection.isValid && ModelLauncher.restartStackOverride == null) {
      final msg = 'Tomoe AI 目录无效（$aiDir）：${inspection.summary}';
      if (mounted) {
        setState(() {
          notice = msg;
          modelNotice = msg;
        });
        _showToast(msg, isError: true);
      }
      return;
    }

    if (!skipConfirm) {
      final activeLabels = <String>[];
      try {
        final runsResp = await api.request('/game/status').timeout(const Duration(seconds: 2));
        final list = (runsResp['runs'] as List? ?? const []);
        for (final item in list) {
          if (item is Map && '${item['status'] ?? ''}' == 'running') {
            final t = '${item['name'] ?? item['task'] ?? '任务'}';
            final cfg = '${item['config'] ?? ''}'.trim();
            activeLabels.add(cfg.isNotEmpty ? '$t($cfg)' : t);
          }
        }
      } catch (_) {
        for (final entry in oasxScheduler.activeDispatches.entries) {
          activeLabels.add('${entry.value}(${entry.key})');
        }
      }
      if (!mounted) return;
      final port = ModelLauncher.controlPortFor(api.controlBase);
      final body = activeLabels.isNotEmpty
          ? '检测到正在运行的任务：${activeLabels.join('、')}。\n重启 Tomoe AI 控制服务（:$port）与对话网关会中止当前任务并重新加载最新代码与配置，确认继续重启吗？'
          : '将重启本机 Tomoe AI 控制服务（:$port）与对话网关（:22300），使最新代码与超时配置立即生效（不会自动运行游戏任务）。确认重启吗？';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.restart_alt_rounded, size: 20, color: kTomoeCyan),
              SizedBox(width: 8),
              Text('重启 Tomoe AI 服务'),
            ],
          ),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(c, true),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('确认重启'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    final localApi = BotApi(api.base, controlBase: customControlBase);
    setState(() {
      aiStackStarting = true;
      aiStackRestarting = true;
      modelStarting = true;
      modelNotice = '正在重启 Tomoe AI 服务（不会自动运行游戏任务）…';
      notice = modelNotice;
    });
    try {
      final report = await ModelLauncher.restartStack(
        localApi,
        aiDir: aiDir,
        restartChat: true,
        timeout: const Duration(seconds: 35),
        onProgress: (statusText) {
          if (mounted) {
            setState(() {
              modelNotice = statusText;
              notice = statusText;
            });
          }
        },
      );
      if (!mounted) return;
      var msg = report.message;
      if (!report.controlOnline && ModelLauncher.supportsControl(api.controlBase)) {
        final diag = await ModelLauncher.diagnostics(aiDir);
        msg = '${report.message}\n$diag';
      }
      setState(() {
        modelReady = report.chatOnline || report.controlOnline;
        if (report.controlOnline) {
          connection = '服务已连接';
        }
        modelNotice = msg;
        notice = msg;
      });
      _showToast(
        report.message,
        isError: !report.controlOnline && ModelLauncher.supportsControl(api.controlBase),
      );
      if (widget.connectOnStart) {
        unawaited(refresh());
        unawaited(refreshLoop());
        unawaited(goalKey.currentState?.load());
      }
    } catch (e, st) {
      ErrorLogExporter.recordClientError('service_restart', e, st);
      final msg = 'Tomoe AI 服务重启失败：$e';
      if (mounted) {
        setState(() {
          modelNotice = msg;
          notice = msg;
        });
        _showToast(msg, isError: true);
      }
    } finally {
      localApi.close();
      if (mounted) {
        setState(() {
          aiStackStarting = false;
          aiStackRestarting = false;
          modelStarting = false;
        });
      }
    }
  }

  bool get _hasActiveErrorSignals {
    if (error.trim().isNotEmpty) return true;
    if (ErrorLogExporter.clientErrorCount > 0) return true;
    final runs = (status['runs'] as List? ?? const []).whereType<Map>();
    for (final r in runs) {
      if (const ['error', 'blocked', 'failed'].contains('${r['status'] ?? ''}')) {
        return true;
      }
    }
    return false;
  }

  Future<void> exportErrorLogs() async {
    if (exportingErrorLogs) return;
    setState(() => exportingErrorLogs = true);
    try {
      final snap = oasxScheduler.snapshotFor(
        status: status,
        currentGoal: currentGoal,
        windowGoals: windowGoals,
        loop: loop,
      );
      final allFailed = <OasxFailedRowData>[...snap.failedTasks];
      final seenFailed = allFailed.map((f) => f.runId).toSet();
      for (final prof in oasxScheduler.profiles.keys) {
        if (prof == snap.profileName) continue;
        final other = oasxScheduler.snapshotFor(
          profileName: prof,
          status: status,
          currentGoal: currentGoal,
          windowGoals: windowGoals,
          loop: loop,
        );
        for (final f in other.failedTasks) {
          if (seenFailed.add(f.runId)) {
            allFailed.add(f);
          }
        }
      }

      final outputDir = widget.stateFile != null
          ? '${widget.stateFile!.parent.path}/exported-logs'
          : null;
      final result = await ErrorLogExporter.export(
        api: api,
        aiDir: customTomoeAiDir,
        outputDir: outputDir,
        connection: connection,
        currentError: error,
        modelNotice: modelNotice,
        notice: notice,
        modelReady: modelReady,
        activeProfile: _activeProfileName,
        status: status,
        health: health,
        updateStatus: updateStatus,
        messages: messages,
        schedulerFailedTasks: allFailed,
        schedulerDispatchNotices: oasxScheduler.lastDispatchNotice,
      );
      if (!mounted) return;
      setState(() {
        exportingErrorLogs = false;
        notice = '${result.summary}（${result.filePath}）';
      });
      _showToast(result.summary);
      await _showErrorLogExportDialog(result);
    } catch (e, st) {
      ErrorLogExporter.recordClientError('log_export', e, st);
      final msg = '报错日志导出失败：$e';
      if (mounted) {
        setState(() {
          exportingErrorLogs = false;
          notice = msg;
        });
        _showToast(msg, isError: true);
      }
    } finally {
      if (mounted && exportingErrorLogs) setState(() => exportingErrorLogs = false);
    }
  }

  Future<void> _showErrorLogExportDialog(ErrorLogExportResult result) async {
    final sizeText = result.byteLength < 1024
        ? '${result.byteLength} B'
        : '${(result.byteLength / 1024).toStringAsFixed(1)} KB';
    Widget statChip(String label, int count, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: (count > 0 ? color : Colors.white24).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (count > 0 ? color : Colors.white24).withValues(alpha: 0.45),
            ),
          ),
          child: Text(
            '$label：$count',
            style: TextStyle(
              fontSize: 11,
              color: count > 0 ? color : Colors.white60,
              fontWeight: count > 0 ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        );

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              result.totalErrorSignals > 0 ? Icons.bug_report_rounded : Icons.check_circle_outline_rounded,
              size: 20,
              color: result.totalErrorSignals > 0 ? Colors.orangeAccent : const Color(0xFF3DDC97),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('报错日志已一键导出')),
          ],
        ),
        content: SizedBox(
          width: 680,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(result.summary, style: const TextStyle(fontSize: 12.5, color: Colors.white)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  statChip('异常任务', result.failedRunCount, Colors.redAccent),
                  statChip('Worker 报错', result.workerErrorFileCount, Colors.orangeAccent),
                  statChip('服务端报错', result.serverErrorBlockCount, Colors.amberAccent),
                  statChip('客户端异常', result.clientErrorCount, kTomoeCyanSoft),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0x225EC8E8),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0x445EC8E8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '导出文件路径（$sizeText · 已自动脱敏密钥）：',
                      style: const TextStyle(fontSize: 11, color: Colors.white60),
                    ),
                    const SizedBox(height: 3),
                    SelectableText(
                      result.filePath,
                      style: const TextStyle(fontFamily: 'Consolas', fontSize: 12, color: kTomoeCyanSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A111A),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0x28FFFFFF)),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      result.content,
                      style: const TextStyle(fontFamily: 'Consolas', fontSize: 11.5, height: 1.4, color: Colors.white70),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('关闭'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('error_log_dialog_save_as_button'),
            onPressed: () async {
              final defaultName = result.filePath.split(RegExp(r'[/\\]')).last;
              final dest = await FilePicker.platform.saveFile(
                dialogTitle: '另存为报错日志',
                fileName: defaultName,
                type: FileType.custom,
                allowedExtensions: const ['log', 'txt'],
              );
              if (dest == null || dest.trim().isEmpty) return;
              try {
                await File(dest).writeAsString(result.content, flush: true);
                if (mounted) _showToast('已另存报错日志至：$dest');
              } catch (e) {
                if (mounted) _showToast('另存失败：$e', isError: true);
              }
            },
            icon: const Icon(Icons.save_as_outlined, size: 15),
            label: const Text('另存为…'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('error_log_dialog_copy_button'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: result.content));
              if (mounted) _showToast('已复制报错日志到剪贴板');
            },
            icon: const Icon(Icons.copy_outlined, size: 15),
            label: const Text('复制日志'),
          ),
          FilledButton.icon(
            key: const ValueKey('error_log_dialog_reveal_button'),
            onPressed: () async {
              final ok = await ErrorLogExporter.revealInFileExplorer(result.filePath);
              if (!ok && mounted) {
                _showToast('无法打开文件管理器，请直接复制上方路径', isError: true);
              }
            },
            icon: const Icon(Icons.folder_open_rounded, size: 15),
            label: const Text('打开所在目录'),
          ),
        ],
      ),
    );
  }

  Future<void> pauseAgentLoop() async {
    try {
      final result = await api.pauseLoop();
      if (mounted) {
        setState(() {
          loop = result;
          notice = '暂停状态：${result['activity'] ?? '等待回执'}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '暂停请求未确认：$e');
    }
    await refresh();
  }

  Future<void> resumeAgentLoop() async {
    final start = '${loop['state'] ?? ''}' != 'paused';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(start ? '启动实机循环' : '续跑实机循环'),
        content: Text('将启动或继续 ${_activeProfileName.isEmpty ? '当前实例' : _activeProfileName} 的结界突破循环，可能会对模拟器发点击。默认不会自动开打；只有确认后才会继续。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(start ? '启动' : '续跑')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final result = start ? await api.startLoop() : await api.resumeLoop();
      if (mounted) {
        setState(() {
          loop = result;
          notice = '实机循环已提交：${result['activity'] ?? result['state'] ?? ''}';
          page = 1;
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '续跑请求未确认：$e');
    }
    await refresh();
  }

  Future<void> settings() async {
    final autoDetectedAi = ModelLauncher.autoDetectedAiHome();
    final result = await showDialog<({String base, String control, String aiDir, bool launchNow, bool restartNow, bool openApi})>(
      context: context,
      builder: (c) => _ConnectionSettingsDialog(
        initialBase: api.base,
        initialControl: customControlBase ?? '',
        initialAiDir: customTomoeAiDir ?? '',
        autoDetectedAi: autoDetectedAi,
        defaultControlHint: BotApi.defaultControlBaseFor(api.base),
        llmSummary: '${llmConfig['provider'] ?? '未读取'}'
            '${'${llmConfig['agent_model'] ?? llmConfig['model'] ?? ''}'.isNotEmpty ? ' · ${llmConfig['agent_model'] ?? llmConfig['model']}' : ''}',
      ),
    );
    if (result == null || !mounted) return;
    if (result.openApi) {
      unawaited(openLlmApiSettings());
      return;
    }
    final value = result.base;
    final ctrlValue = result.control;
    final aiDirValue = result.aiDir;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty || !['http', 'https'].contains(uri.scheme)) {
      setState(() => notice = '请输入完整的 http 或 https 对话服务地址');
      _showToast(notice, isError: true);
      return;
    }
    if (ctrlValue.isNotEmpty) {
      final ctrlUri = Uri.tryParse(ctrlValue);
      if (ctrlUri == null || ctrlUri.host.isEmpty || !['http', 'https'].contains(ctrlUri.scheme)) {
        setState(() => notice = '控制端地址无效，请输入完整的 http 或 https 地址或留空');
        _showToast(notice, isError: true);
        return;
      }
    }
    if (aiDirValue.isNotEmpty && !Directory(aiDirValue).existsSync()) {
      setState(() => notice = 'Tomoe AI 文件夹不存在：$aiDirValue');
      _showToast(notice, isError: true);
      return;
    }
    customControlBase = ctrlValue.isNotEmpty ? ctrlValue : null;
    customTomoeAiDir = aiDirValue.isNotEmpty ? aiDirValue : null;
    ModelLauncher.configuredAiHome = customTomoeAiDir;
    controlLaunchAttempted = false;
    if (widget.apiOverride == null) {
      api.close();
      api = BotApi(value, controlBase: customControlBase);
    }
    try {
      await persist();
    } catch (e) {
      if (mounted) setState(() => notice = '设置保存失败：$e');
    }
    if (result.restartNow) {
      await restartTomoeAiServices(skipConfirm: false);
    } else if (result.launchNow) {
      await launchTomoeAiServices(force: true, showFeedback: true);
    } else {
      if (widget.connectOnStart) await refresh();
      _showToast('连接与 Tomoe AI 目录设置已保存');
    }
  }

  @override
  void dispose() {
    loopTimer?.cancel();
    timer?.cancel();
    schedulerTimer?.cancel();
    oasxScheduler.removeListener(_onSchedulerChanged);
    oasxScheduler.dispose();
    api.close();
    input.dispose();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Widget _buildOasxTopBar() {
    final snap = oasxScheduler.snapshotFor(
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
    );
    final stateColor = switch (snap.stateTone) {
      'running' => const Color(0xFF3DDC97),
      'pending' => const Color(0xFFF2C14E),
      'active' => kTomoeCyan,
      _ => Colors.white54,
    };
    Widget pill({
      required Widget leading,
      required String label,
      required String value,
      required Color borderColor,
      Color valueColor = Colors.white,
      VoidCallback? onTap,
    }) {
      return Material(
        color: const Color(0xB8101822),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                leading,
                const SizedBox(width: 6),
                Text('$label：', style: const TextStyle(fontSize: 11.5, color: Colors.white54)),
                Text(value, style: TextStyle(fontSize: 11.5, color: valueColor, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 24, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Material(
              color: const Color(0xB8101822),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => page = 3),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: stateColor.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: stateColor,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: stateColor.withValues(alpha: 0.5), blurRadius: 6)],
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        '${snap.profileName} · ${snap.stateLabel}',
                        style: TextStyle(fontSize: 11.5, color: stateColor, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            pill(
              leading: Icon(
                Icons.bolt_rounded,
                size: 14,
                color: snap.runningTask != null ? const Color(0xFF3DDC97) : Colors.white54,
              ),
              label: '当前任务',
              value: snap.currentTaskText,
              valueColor: snap.runningTask != null ? const Color(0xFF3DDC97) : Colors.white70,
              borderColor: snap.runningTask != null ? const Color(0x553DDC97) : kTomoeLine,
              onTap: () => setState(() {
                final isScheduledRun = snap.powerEnabled || oasxScheduler.activeDispatches.containsKey(snap.profileName);
                page = (snap.runningTask != null && !isScheduledRun) ? 1 : 3;
              }),
            ),
            const SizedBox(width: 8),
            pill(
              leading: Icon(
                snap.nextTaskIsPending ? Icons.layers_rounded : Icons.schedule_rounded,
                size: 14,
                color: snap.nextTaskIsPending ? const Color(0xFFF2C14E) : kTomoeCyanSoft,
              ),
              label: '下个任务',
              value: snap.nextTaskText,
              valueColor: snap.nextTaskText == '暂无任务' ? Colors.white54 : Colors.white,
              borderColor: snap.nextTaskIsPending ? const Color(0x55F2C14E) : kTomoeLine,
              onTap: () => setState(() => page = 3),
            ),
            const SizedBox(width: 8),
            Builder(
              builder: (_) {
                final totalEmu = emulatorInstances.length;
                final runningEmu = emulatorInstances
                    .where((r) => r['emulator_running'] == true || r['adb_online'] == true)
                    .length;
                final fgGames = emulatorInstances.where((r) => r['game_state'] == 'foreground').length;
                final activeProf = _activeProfileName;
                final activeRow = activeProf.isEmpty
                    ? null
                    : emulatorInstances.cast<Map<String, dynamic>?>().firstWhere(
                        (r) => '${r?['profile'] ?? ''}' == activeProf,
                        orElse: () => null,
                      );
                final activeReady = activeRow != null &&
                    (activeRow['emulator_running'] == true || activeRow['adb_online'] == true) &&
                    '${activeRow['game_state'] ?? ''}' == 'foreground';
                final String emuValue;
                final Color emuColor;
                if (totalEmu == 0) {
                  emuValue = '多开管理';
                  emuColor = Colors.white70;
                } else if (activeReady) {
                  emuValue = '$runningEmu/$totalEmu 在线 · 游戏前台 $fgGames';
                  emuColor = const Color(0xFF3DDC97);
                } else {
                  emuValue = '$runningEmu/$totalEmu 在线 · 点此拉起游戏';
                  emuColor = Colors.orangeAccent;
                }
                return pill(
                  leading: Icon(Icons.devices_other_rounded, size: 14, color: emuColor),
                  label: '模拟器/游戏',
                  value: emuValue,
                  valueColor: emuColor,
                  borderColor: emuColor.withValues(alpha: 0.45),
                  onTap: openEmulatorManager,
                );
              },
            ),
            Builder(
              builder: (_) {
                final knownProfs = _allKnownProfiles();
                final activeProf = _activeProfileName;
                final runningGoalsN = windowGoals.values
                    .where((g) => ['running', 'dispatching', 'pausing'].contains('${g['state'] ?? ''}'))
                    .length;
                if (knownProfs.length <= 1 && runningGoalsN == 0) {
                  return const SizedBox.shrink();
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (knownProfs.length > 1) ...[
                      const SizedBox(width: 8),
                      for (final prof in knownProfs.take(5)) ...[
                        Builder(
                          builder: (_) {
                            final g = windowGoals[prof];
                            final gs = '${g?['state'] ?? ''}';
                            final selectedNow = prof == activeProf;
                            final dotColor = switch (gs) {
                              'running' || 'dispatching' => const Color(0xFF3DDC97),
                              'pausing' || 'needs_verification' => Colors.orangeAccent,
                              'failed' || 'blocked' => Colors.redAccent,
                              'completed' => const Color(0xFF4BE3AC),
                              'paused' => kTomoeCyanSoft,
                              _ => Colors.white38,
                            };
                            return Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _selectFocusedProfile(prof),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: selectedNow ? const Color(0x2E5EC8E8) : const Color(0x160C1622),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selectedNow ? const Color(0x995EC8E8) : kTomoeLine,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        gs == 'running' || gs == 'dispatching'
                                            ? '$prof · 运行中'
                                            : (gs == 'needs_verification'
                                                ? '$prof · 待核实'
                                                : (gs == 'paused' ? '$prof · 待确认' : '$prof · 窗口')),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: selectedNow ? Colors.white : Colors.white70,
                                          fontWeight: selectedNow ? FontWeight.w600 : FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                    if (runningGoalsN > 0) ...[
                      const SizedBox(width: 4),
                      pill(
                        leading: const Icon(Icons.pause_circle_outline, size: 14, color: Colors.orangeAccent),
                        label: '并行 $runningGoalsN 窗',
                        value: '全部暂停',
                        valueColor: Colors.orangeAccent,
                        borderColor: Colors.orangeAccent.withValues(alpha: 0.6),
                        onTap: _batchPauseAllWindows,
                      ),
                    ],
                  ],
                );
              },
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: '点击一键导出报错日志',
                child: Material(
                  color: const Color(0x22FF5252),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: exportingErrorLogs ? null : exportErrorLogs,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline, size: 13, color: Colors.redAccent),
                          SizedBox(width: 5),
                          Text('后端离线 · 导出报错', style: TextStyle(fontSize: 11, color: Colors.redAccent)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (modelNotice.isNotEmpty && modelStarting) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0x1F5EC8E8),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: kTomoeCyan.withValues(alpha: 0.4)),
                ),
                child: Text(modelNotice, style: const TextStyle(fontSize: 11, color: kTomoeCyanSoft)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF080F18),
        body: TechChatBackdrop(
          motion: characterMotion,
          background: background,
          formToken: mascotReplay,
          child: Row(
            children: [
              SceneSidebar(
                selected: page,
                onSelect: (i) {
                  setState(() {
                    if (i == 0 && page != 0) mascotReplay++;
                    page = i;
                  });
                  if (i == 0) _scrollToLatestChat();
                },
                onSettings: settings,
                onApiSettings: openLlmApiSettings,
                onCheckBotUpdate: () => showDialog<void>(
                  context: context,
                  builder: (_) => const BotUpdateDialog(),
                ),
                projectFolders: projectFolders,
                onProjectFoldersChanged: (next) {
                  setState(() => projectFolders = next);
                  unawaited(persist().catchError((Object e) {
                    if (mounted) setState(() => notice = '项目收纳夹保存失败：$e');
                  }));
                },
                onInsertFileToChat: (snippet) {
                  final current = input.text.trim();
                  input.text = current.isEmpty ? snippet : '$current\n$snippet';
                  input.selection = TextSelection.collapsed(offset: input.text.length);
                  setState(() => page = 0);
                  _scrollToLatestChat();
                },
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(30, 22, 24, 16),
                      child: Row(
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 110, maxWidth: 200),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _pageTitles[page],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, letterSpacing: 2),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '$connection · ${oasxScheduler.activeProfile.isEmpty ? '未配置实例' : oasxScheduler.activeProfile}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 10, color: Colors.white38),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: openLlmApiSettings,
                                      icon: const Icon(Icons.api, size: 14),
                                      label: Text(
                                        '${llmConfig['agent_model'] ?? llmConfig['model'] ?? ''}'.isNotEmpty
                                            ? '自定义 API · ${llmConfig['agent_model'] ?? llmConfig['model']}'
                                            : '自定义 API 接口',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      onPressed: (modelStarting || aiStackStarting || aiStackRestarting) ? null : startModel,
                                      icon: Icon(
                                        modelReady && connection == '服务已连接'
                                            ? Icons.check_circle_outline
                                            : Icons.power_settings_new,
                                        size: 14,
                                      ),
                                      label: Text(
                                        aiStackRestarting
                                            ? '重启中'
                                            : (modelStarting || aiStackStarting)
                                                ? '拉起中'
                                                : (modelReady && connection == '服务已连接')
                                                    ? 'Tomoe AI 已连接'
                                                    : '拉起 Tomoe AI',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      key: const ValueKey('restart_tomoe_ai_button'),
                                      onPressed: (modelStarting || aiStackStarting || aiStackRestarting)
                                          ? null
                                          : () => restartTomoeAiServices(),
                                      icon: const Icon(Icons.restart_alt_rounded, size: 14),
                                      label: Text(
                                        aiStackRestarting ? '重启中' : '重启服务',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Tooltip(
                                      message: '一键导出报错日志（包含异常任务、Worker 与服务报错，自动脱敏）',
                                      child: OutlinedButton.icon(
                                        key: const ValueKey('export_error_logs_button'),
                                        style: _hasActiveErrorSignals
                                            ? OutlinedButton.styleFrom(
                                                side: BorderSide(color: Colors.orangeAccent.withValues(alpha: 0.7)),
                                                foregroundColor: Colors.orangeAccent,
                                              )
                                            : null,
                                        onPressed: exportingErrorLogs ? null : exportErrorLogs,
                                        icon: exportingErrorLogs
                                            ? const SizedBox(
                                                width: 13,
                                                height: 13,
                                                child: CircularProgressIndicator(strokeWidth: 1.8),
                                              )
                                            : const Icon(Icons.bug_report_outlined, size: 14),
                                        label: Text(
                                          exportingErrorLogs ? '导出中…' : '导出报错日志',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: characterMotion ? '关闭人物动态' : '开启人物动态',
                                      onPressed: () {
                                        setState(() => characterMotion = !characterMotion);
                                        unawaited(persist().catchError((Object e) {
                                          if (mounted) setState(() => notice = '人物动态设置保存失败：$e');
                                        }));
                                      },
                                      icon: Icon(characterMotion ? Icons.motion_photos_on_outlined : Icons.motion_photos_off_outlined, size: 18),
                                    ),
                                    PopupMenuButton<String>(
                                      tooltip: '选择背景',
                                      initialValue: background,
                                      icon: const Icon(Icons.wallpaper_outlined, size: 18),
                                      onSelected: (value) {
                                        setState(() => background = value);
                                        unawaited(persist().catchError((Object e) {
                                          if (mounted) setState(() => notice = '背景选择保存失败：$e');
                                        }));
                                      },
                                      itemBuilder: (_) => [
                                        for (final choice in const {
                                          'tomoe': 'Tomoe · 墨玉全息（原创）',
                                          'blue': '蓝紫 · 参考试作',
                                          'portrait': '银发 · 月夜（你选的原图）',
                                          'hologram': '银发 · 科技',
                                          'minimal': '纯色 · 深空',
                                        }.entries)
                                          CheckedPopupMenuItem(value: choice.key, checked: background == choice.key, child: Text(choice.value)),
                                      ],
                                    ),
                                    if (page == 0)
                                      IconButton(tooltip: '重播人物线条生成', onPressed: playMascotForm, icon: const Icon(Icons.draw_outlined, size: 18)),
                                    IconButton(tooltip: '刷新状态', onPressed: refresh, icon: const Icon(Icons.refresh, size: 18)),
                                    IconButton(tooltip: '停止运行', onPressed: stop, icon: const Icon(Icons.stop_circle_outlined, size: 18)),
                                    IconButton(
                                      tooltip: '暂停实机循环',
                                      onPressed: ['running', 'pausing', 'unknown'].contains(loop['state']) ? pauseAgentLoop : null,
                                      icon: const Icon(Icons.pause_circle_outline, size: 18),
                                    ),
                                    IconButton(
                                      tooltip: loop['state'] == 'idle' ? '启动实机循环' : '续跑实机循环',
                                      onPressed: ['paused', 'idle'].contains(loop['state']) ? resumeAgentLoop : null,
                                      icon: const Icon(Icons.play_circle_outline, size: 18),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (page != 2 && page != 3) _buildOasxTopBar(),
                    Expanded(
                      child: IndexedStack(
                        index: page,
                        children: [
                          chatView(),
                          taskView(),
                          logView(),
                          Plans(
                            api: api,
                            tasks: tasks,
                            scheduler: oasxScheduler,
                            status: status,
                            currentGoal: currentGoal,
                            windowGoals: windowGoals,
                            loop: loop,
                            active: page == 3,
                            onStartScheduler: _startProfileScheduler,
                            onStopScheduler: _stopProfileScheduler,
                            onRunAllNow: _runAllEnabledNow,
                            onRunTaskNow: _runSingleTaskNow,
                            onRunFlowNow: _runFlowNow,
                            onExportErrorLogs: exportErrorLogs,
                          ),
                          LearningPanel(
                            key: learningKey,
                            api: api,
                            active: page == 4,
                            activeProfile: _activeProfileName,
                            availableProfiles: _allKnownProfiles(),
                            onTasksChanged: refresh,
                          ),
                        ],
                      ),
                    ),
                    if (page == 0 && messages.isNotEmpty)
                      Padding(padding: const EdgeInsets.only(left: 26, right: 172, bottom: 18), child: conversationComposer()),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(30, 0, 24, 12),
                      child: Text('T O M O E   /   对话 · 行动 · 学习 · 陪伴', style: TextStyle(fontSize: 9, color: Colors.white24, letterSpacing: 1.4)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: page != 0
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 14, right: 8),
                child: SceneMascot(
                  selectedModel: selectedModel,
                  models: availableModels,
                  enabled: !sending,
                  onSelect: (id) {
                    setState(() => selectedModel = id);
                    unawaited(persist().catchError((Object e) {
                      if (mounted) setState(() => notice = '模型选择保存失败：$e');
                    }));
                  },
                ),
              ),
      );

  Widget conversationComposer() {
    final reasoningWarn = selectedModel.isNotEmpty && isReasoningProneModelId(selectedModel) && image == null;
    return SceneGlass(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.enter &&
                    !HardwareKeyboard.instance.isShiftPressed &&
                    !HardwareKeyboard.instance.isControlPressed &&
                    !HardwareKeyboard.instance.isAltPressed) {
                  // Do not intercept Enter while Windows Chinese IME is composing candidates.
                  final composing = input.value.composing;
                  if (composing.isValid && !composing.isCollapsed) return KeyEventResult.ignored;
                  if (!sending) send();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: input,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.6),
                decoration: const InputDecoration(
                  hintText: '今天，想一起做些什么？（Enter 发送，Shift+Enter 换行）',
                  hintStyle: TextStyle(color: Colors.white54),
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton(
                  tooltip: '添加图片',
                  onPressed: sending ? null : attach,
                  icon: const Icon(Icons.add, color: Colors.white70, size: 20),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    setState(() => preferChineseReply = !preferChineseReply);
                    unawaited(persist().catchError((Object _) {}));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: preferChineseReply ? const Color(0x283DDC97) : Colors.white10,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: preferChineseReply ? const Color(0x663DDC97) : Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.translate, size: 12, color: preferChineseReply ? const Color(0xFF3DDC97) : Colors.white54),
                        const SizedBox(width: 4),
                        Text(
                          preferChineseReply ? '中文回复优先' : '默认原样回复',
                          style: TextStyle(fontSize: 11, color: preferChineseReply ? const Color(0xFFD8F4F1) : Colors.white54),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: agentToolsMode
                      ? '当前：API 干活模式已开启（允许大模型主动调用工具：识图、查攻略、诊断/蒸馏小模型、编排或安全执行任务）'
                      : '当前：纯对话模式（仅文字问答，不调用工具干活；点击开启 API 干活模式）',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() => agentToolsMode = !agentToolsMode);
                      unawaited(persist().catchError((Object _) {}));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: agentToolsMode ? const Color(0x335EC8E8) : Colors.white10,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: agentToolsMode ? const Color(0x885EC8E8) : Colors.white24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            agentToolsMode ? Icons.handyman_outlined : Icons.chat_bubble_outline,
                            size: 13,
                            color: agentToolsMode ? const Color(0xFF5EC8E8) : Colors.white60,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            agentToolsMode ? 'API 干活' : '仅对话',
                            style: TextStyle(
                              fontSize: 11,
                              color: agentToolsMode ? const Color(0xFFD8F4F1) : Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: autoRunMode
                      ? '当前：自动跑模式（对话准备好目标后，在气泡里亲手点一次「确认启动自动跑」即可按顺序连续跑完；遇错/超时/点暂停即停，重启或聊天绝不自动触发）'
                      : '当前：人工确认模式（每一步均需手动确认执行；点此可切换为「自动跑」模式）',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() => autoRunMode = !autoRunMode);
                      unawaited(persist().catchError((Object _) {}));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: autoRunMode ? const Color(0x333DDC97) : Colors.white10,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: autoRunMode ? const Color(0x883DDC97) : Colors.white24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            autoRunMode ? Icons.playlist_play : Icons.verified_user_outlined,
                            size: 13,
                            color: autoRunMode ? const Color(0xFF3DDC97) : Colors.white60,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            autoRunMode ? '自动跑（确认即连跑）' : '人工确认',
                            style: TextStyle(
                              fontSize: 11,
                              color: autoRunMode ? const Color(0xFFD8F4F1) : Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Builder(
                  builder: (_) {
                    final targets = _effectiveTargetProfiles();
                    final known = _allKnownProfiles();
                    final activeProf = _activeProfileName;
                    final label = targets.isEmpty
                        ? '未选窗口'
                        : (targets.length > 1 ? '目标 ${targets.length} 窗' : '窗口 ${targets.first}');
                    return PopupMenuButton<String>(
                      tooltip: '选择对话指令对应的目标游戏窗口（可多选并行）',
                      onSelected: (val) {
                        setState(() {
                          if (val == '__all__') {
                            selectedTargetProfiles
                              ..clear()
                              ..addAll(known);
                          } else if (val == '__single__') {
                            selectedTargetProfiles.clear();
                          } else {
                            if (selectedTargetProfiles.contains(val)) {
                              selectedTargetProfiles.remove(val);
                            } else {
                              if (selectedTargetProfiles.isEmpty && activeProf.isNotEmpty && activeProf != val) {
                                selectedTargetProfiles.add(activeProf);
                              }
                              selectedTargetProfiles.add(val);
                            }
                          }
                        });
                      },
                      itemBuilder: (_) => [
                        if (activeProf.isNotEmpty)
                          PopupMenuItem(
                            value: '__single__',
                            child: Text('仅当前聚焦窗口（$activeProf）'),
                          ),
                        if (known.isNotEmpty)
                          PopupMenuItem(
                            value: '__all__',
                            child: Text('全选全部窗口（${known.length} 窗并行）'),
                          ),
                        if (known.isNotEmpty) const PopupMenuDivider(),
                        if (known.isEmpty)
                          const PopupMenuItem(
                            enabled: false,
                            value: '__none__',
                            child: Text('暂未检测到本机模拟器窗口'),
                          ),
                        for (final p in known)
                          CheckedPopupMenuItem(
                            value: p,
                            checked: targets.contains(p),
                            child: Text(p),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: targets.length > 1 ? const Color(0x285EC8E8) : Colors.white10,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: targets.length > 1 ? const Color(0x775EC8E8) : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.window_rounded,
                              size: 12,
                              color: targets.length > 1 ? kTomoeCyan : Colors.white60,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 11,
                                color: targets.length > 1 ? kTomoeCyanSoft : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (reasoningWarn) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: '当前模型较易输出英文思考或复读；点击切到中文优先模型',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        final best = pickPreferredChatModel(availableModels, hasImage: false) ?? 'kilo-auto/free';
                        setState(() => selectedModel = best);
                        unawaited(persist().catchError((Object _) {}));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.orangeAccent.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.orangeAccent.withValues(alpha: .45)),
                        ),
                        child: const Text('一键切中文模型', style: TextStyle(fontSize: 10, color: Colors.orangeAccent)),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                Flexible(
                  child: Text(
                    selectedModel.isEmpty ? '点击角色气泡选择模型' : selectedModel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: Colors.white54),
                  ),
                ),
                const SizedBox(width: 12),
                IconButton.filled(
                  tooltip: '发送',
                  onPressed: sending ? null : () => send(),
                  style: IconButton.styleFrom(
                    backgroundColor: sceneAccent,
                    foregroundColor: const Color(0xFF10252D),
                    shape: const CircleBorder(),
                  ),
                  icon: sending
                      ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_upward, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget banner(String text, Color? color) => Container(
        margin: const EdgeInsets.fromLTRB(28, 0, 28, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: (color ?? Theme.of(context).colorScheme.primary).withValues(alpha: .1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: SelectableText(text, maxLines: 3),
      );

  Widget chatView() {
    return Column(
      children: [
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(40, 0, 160, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '每个想法，都有回响。',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w300,
                                letterSpacing: 3,
                                fontSize: 32,
                                color: Colors.white,
                              ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0x335EC8E8)),
                            color: const Color(0x145EC8E8),
                          ),
                          child: const Text('TOMOE  ·  阴阳师智能工作台', style: TextStyle(fontSize: 11, color: Color(0x99FFFFFF), letterSpacing: 1)),
                        ),
                        const SizedBox(height: 18),
                        Text('从一句中文对话开始，查看任务状态或准备目标。', style: TextStyle(color: Colors.white.withValues(alpha: .45), fontSize: 13)),
                        const SizedBox(height: 22),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final s in const [
                              '用新API诊断小模型状态并推荐带教任务',
                              '用大模型带教蒸馏薄弱小模型',
                              '将所有阴阳师任务都跑一次',
                              '开始地域鬼王',
                            ])
                              ActionChip(
                                label: Text(s, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70, fontSize: 12)),
                                backgroundColor: const Color(0x14FFFFFF),
                                side: const BorderSide(color: Color(0x28FFFFFF)),
                                onPressed: () {
                                  input.text = s;
                                  send();
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 740), child: conversationComposer()),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: scroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(32, 16, 180, 24),
                  itemCount: messages.length + (sending ? 1 : 0),
                  itemBuilder: (c, i) {
                    if (sending && i == 0) {
                      return const Padding(padding: EdgeInsets.all(16), child: Text('模型正在生成中文回复…', style: TextStyle(color: Colors.white54)));
                    }
                    final msgIndex = sending ? messages.length - i : messages.length - 1 - i;
                    final m = messages[msgIndex];
                    final user = m['role'] == 'user', assistant = m['role'] == 'assistant';
                    final isRuntime = m['source'] == 'runtime';
                    var previousUser = '';
                    for (var j = msgIndex - 1; j >= 0; j--) {
                      if (messages[j]['role'] == 'user') {
                        previousUser = '${messages[j]['text'] ?? ''}';
                        break;
                      }
                    }
                    final content = assistant ? ChatContent.fromHistory(m, previousUser: previousUser) : ChatContent('${m['text'] ?? ''}', '');
                    final runtimeView = isRuntime ? formatRuntimeDisplay(content.display) : null;
                    final displayText = runtimeView?.summary ?? content.display;
                    final rawTraces = (m['tool_traces'] as List? ?? []).whereType<Map>().toList();
                    final traceText = rawTraces.isEmpty
                        ? ''
                        : rawTraces
                            .asMap()
                            .entries
                            .map((e) {
                              final tr = e.value;
                              final mark = tr['ok'] == true ? '✓' : '✗';
                              return '${e.key + 1}. [$mark] ${tr['label'] ?? tr['tool']}：${tr['summary'] ?? ''}';
                            })
                            .join('\n');
                    final technicalDetail = [
                      if (traceText.isNotEmpty) 'API 工具执行回执：\n$traceText',
                      if ((runtimeView?.detail ?? '').isNotEmpty) runtimeView!.detail,
                    ].join('\n\n');
                    final canRetryChinese = assistant && !isRuntime && rawTraces.isEmpty && !content.hasFinal && previousUser.isNotEmpty && !sending;
                    final msgKind = '${m['kind'] ?? ''}';
                    final goalState = '${m['goal_state'] ?? ''}';
                    final hasPreparedGoal = '${m['goal_id'] ?? ''}'.isNotEmpty && goalState != 'blocked';
                    final hasDistillJob = '${m['distill_job_id'] ?? ''}'.isNotEmpty;
                    String actionLabel = '';
                    String secondaryActionLabel = '';
                    VoidCallback? onAction;
                    VoidCallback? onSecondaryAction;
                    if (assistant && (msgKind == 'goal_prepared' || hasPreparedGoal) && goalState != 'blocked') {
                      if (autoRunMode && '${m['goal_id'] ?? ''}'.isNotEmpty) {
                        actionLabel = '确认启动自动跑';
                        onAction = () => confirmAutoRunFromChat(m);
                        secondaryActionLabel = '前往任务中心';
                        onSecondaryAction = () {
                          setState(() => page = 1);
                          if (widget.connectOnStart) unawaited(goalKey.currentState?.load());
                        };
                      } else {
                        actionLabel = '前往任务中心确认执行';
                        onAction = () {
                          setState(() => page = 1);
                          if (widget.connectOnStart) unawaited(goalKey.currentState?.load());
                        };
                      }
                    } else if (assistant && hasDistillJob) {
                      actionLabel = '查看带教蒸馏进度';
                      onAction = () => _openLearningSection(5);
                    } else if (assistant && const ['goal_prepared', 'goal_error', 'tasks'].contains(msgKind)) {
                      actionLabel = '打开任务中心查看';
                      onAction = () {
                        setState(() => page = 1);
                        if (widget.connectOnStart) unawaited(goalKey.currentState?.load());
                      };
                    } else if (assistant &&
                        const ['permissions_updated', 'permission_required', 'screen_inspect', 'self_healed', 'self_heal_failed']
                            .contains(msgKind)) {
                      actionLabel = msgKind == 'permission_required' ? '前往开启识图权限' : '打开本地视觉与权限面板';
                      onAction = () => _openLearningSection(msgKind == 'screen_inspect' ? 1 : 5);
                    } else if (assistant && msgKind == 'model_error') {
                      actionLabel = '打开自定义 API 接口';
                      onAction = openLlmApiSettings;
                    } else if (assistant && const ['emulator_launch', 'emulators'].contains(msgKind)) {
                      actionLabel = '打开多开模拟器管理';
                      onAction = openEmulatorManager;
                    } else if (assistant && msgKind == 'agent_action') {
                      final hasApiOrDiagTool = rawTraces.any((tr) =>
                          const ['diagnose_system', 'test_and_switch_llm_api', 'repair_environment_or_service']
                              .contains('${tr['tool'] ?? ''}'));
                      actionLabel = hasApiOrDiagTool ? '打开自定义 API 接口' : '打开带教与混合决策面板';
                      onAction = hasApiOrDiagTool ? openLlmApiSettings : () => _openLearningSection(5);
                      if (hasApiOrDiagTool) {
                        secondaryActionLabel = '打开带教面板';
                        onSecondaryAction = () => _openLearningSection(5);
                      }
                    }
                    return SceneMessage(
                      key: ValueKey('message-$msgIndex'),
                      user: user,
                      runtime: isRuntime,
                      failure: m['role'] == 'error',
                      label: user
                          ? '你'
                          : m['role'] == 'error'
                              ? '请求状态'
                              : isRuntime
                                  ? '运行系统'
                                  : ('${m['meta'] ?? ''}'.isNotEmpty ? '模型 · ${m['meta']}' : 'TOMOE'),
                      text: displayText,
                      process: content.process,
                      original: content.original,
                      excerptLabel: content.hasFinal ? '' : content.excerptLabel,
                      technicalDetail: technicalDetail,
                      actionLabel: actionLabel,
                      secondaryActionLabel: secondaryActionLabel,
                      onRetryChinese: canRetryChinese ? () => retryInChinese(previousUser, failedModel: '${m['meta'] ?? ''}') : null,
                      onAction: onAction,
                      onSecondaryAction: onSecondaryAction,
                    );
                  },
                ),
        ),
        if (image != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Row(
              children: [
                Image.memory(base64Decode(image!.split(',').last), height: 70),
                const SizedBox(width: 8),
                const Text('已附加图片（发送时将优先使用视觉模型）', style: TextStyle(fontSize: 12, color: Colors.white60)),
                IconButton(onPressed: () => setState(() => image = null), icon: const Icon(Icons.close)),
              ],
            ),
          ),
      ],
    );
  }

  String _depthLabel(Map<String, dynamic> task) {
    final id = task['task'];
    final depths = playProgress['depths'];
    if (depths is Map) {
      final row = depths['$id'];
      if (row is Map && row['depth'] != null) return depthLabel('${row['depth']}');
    }
    return depthLabel(task['depth'] is String ? task['depth'] as String : null);
  }

  Color _verdictColor(String? verdict) => switch (verdict) {
        'READY' => const Color(0x443DDC97),
        'PARTIAL' => const Color(0x44E6B84C),
        'NEEDS_WORK' => const Color(0x44E67E4C),
        _ => Colors.white10,
      };

  Color _cfcGradeColor(String? grade) => switch (grade) {
        'OFFLINE_READY' => const Color(0x443DDC97),
        'OFFLINE_PARTIAL' => const Color(0x445EC8E8),
        'HYBRID_ASSISTED' => const Color(0x448EA8FF),
        'TEACHER_VERIFIED' => const Color(0x44E6B84C),
        'FAILED' => const Color(0x44F26D6D),
        _ => Colors.white10,
      };

  Widget taskView() {
    final visible = tasks.where((t) {
      final tmLabel = (t['task_model'] is Map) ? '${(t['task_model'] as Map)['label'] ?? ''}' : '';
      final matchesQuery = '${t['name']} ${t['task']} ${t['group']} ${t['verdict']} ${t['cfc_grade'] ?? ''} $tmLabel'
          .toLowerCase()
          .contains(query.toLowerCase());
      if (!matchesQuery) return false;
      return switch (taskFilter) {
        'supported' => t['supported'] == true,
        'data' => ((t['n'] as num?) ?? 0) > 0 || '${t['cfc_grade'] ?? ''}'.isNotEmpty,
        'learned' => t['depth'] == 'learned_candidate' || t['learned'] == true,
        _ => true,
      };
    }).toList();
    final groups = visible.map((t) => '${t['group'] ?? '其他'}').toSet();
    final accSummary = teacherScope['acceptance_summary'] is Map
        ? Map<String, dynamic>.from(teacherScope['acceptance_summary'] as Map)
        : const <String, dynamic>{};
    final cfcAvail = (teacherScope['cfc_checkpoints_available'] as num?)?.toInt();
    final runnableCount = (teacherScope['runnable_count'] as num?)?.toInt();
    final realLogCount = (teacherScope['cfc_real_log_count'] as num?)?.toInt();
    final distilledCount = (teacherScope['cfc_teacher_distilled_count'] as num?)?.toInt();
    final autoHealEnabled = botPermissions['auto_self_heal'] == true && botPermissions['direct_game_op'] == true;
    final ocrCap = capabilities['ocr_vision'] is Map ? capabilities['ocr_vision'] as Map : const {};
    final ocrReady = ocrHealth['ok'] == true || ocrCap['integrated'] == true || health['ocr_integrated'] == true;
    final ocrVer = '${ocrHealth['ocr_version'] ?? ocrCap['ocr_version'] ?? health['ocr_version'] ?? 'PP-OCRv6'}';
    final cvVer = '${ocrHealth['opencv_version'] ?? ocrCap['opencv_version'] ?? health['opencv_version'] ?? ''}';
    final rawPendingRestart = updateStatus['pending_restart_update'];
    final pendingRestart = rawPendingRestart is Map &&
            ('${rawPendingRestart['target_version'] ?? ''}'.trim().isNotEmpty ||
                (rawPendingRestart['files'] is List && (rawPendingRestart['files'] as List).isNotEmpty))
        ? rawPendingRestart
        : null;
    final lastUpdCheck = updateStatus['last_check'] is Map ? updateStatus['last_check'] as Map : null;
    final hasRemoteUpdate = lastUpdCheck?['has_update'] == true && lastUpdCheck?['latest'] is Map;
    final remoteVer = hasRemoteUpdate ? '${(lastUpdCheck!['latest'] as Map)['version'] ?? ''}' : '';
    const filters = [
      ('all', '全部'),
      ('supported', '可确认派发'),
      ('data', '已有样本'),
      ('learned', '新学任务'),
    ];
    final knownProfiles = _allKnownProfiles();
    final effTargets = _effectiveTargetProfiles();
    final activeProf = _activeProfileName;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      children: [
        MultiWindowGoalDeck(
          api: api,
          activeProfile: activeProf,
          emulatorInstances: emulatorInstances,
          allGoals: windowGoals,
          devices: windowDevices,
          schedulerProfiles: oasxScheduler.profiles.keys.toList(),
          maxConcurrentRuns: maxConcurrentRuns,
          defaultAutoRun: autoRunMode,
          onSelectProfile: _selectFocusedProfile,
          onOpenEmulatorManager: openEmulatorManager,
          onGoalsMutated: () {
            unawaited(goalKey.currentState?.load());
            unawaited(refresh());
          },
        ),
        const SizedBox(height: 10),
        GoalPanel(
          key: goalKey,
          api: api,
          activeProfile: activeProf,
          autoRunMode: autoRunMode,
          onAutoRunModeChanged: (v) {
            setState(() => autoRunMode = v);
            unawaited(persist().catchError((Object _) {}));
          },
          onGoalChanged: (g) {
            if (mounted) setState(() => currentGoal = g);
          },
          onAllGoalsChanged: (all) {
            if (mounted) setState(() => windowGoals = all);
          },
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kTomoeGlassStrong,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kTomoeLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('目标投放窗口：', style: TextStyle(fontSize: 12, color: Colors.white70)),
                  if (knownProfiles.isEmpty)
                    const Text('暂未检测到本机模拟器窗口', style: TextStyle(fontSize: 11.5, color: Colors.white38)),
                  for (final prof in knownProfiles)
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      selected: effTargets.contains(prof),
                      label: Text(prof, style: const TextStyle(fontSize: 11.5)),
                      onSelected: (checked) {
                        setState(() {
                          if (selectedTargetProfiles.isEmpty) {
                            selectedTargetProfiles.addAll(effTargets);
                          }
                          if (checked) {
                            selectedTargetProfiles.add(prof);
                          } else {
                            selectedTargetProfiles.remove(prof);
                            if (selectedTargetProfiles.isEmpty) {
                              selectedTargetProfiles.add(activeProf);
                            }
                          }
                        });
                      },
                    ),
                  if (knownProfiles.length > 1)
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () {
                        setState(() {
                          if (effTargets.length == knownProfiles.length) {
                            selectedTargetProfiles
                              ..clear()
                              ..add(activeProf);
                          } else {
                            selectedTargetProfiles
                              ..clear()
                              ..addAll(knownProfiles);
                          }
                        });
                      },
                      child: Text(
                        effTargets.length == knownProfiles.length ? '仅当前窗' : '全选 (${knownProfiles.length})',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: selected == null || busyTask != null ? null : runSelected,
                    style: FilledButton.styleFrom(
                      backgroundColor: kTomoeCyan.withValues(alpha: 0.92),
                      foregroundColor: const Color(0xFF071015),
                      disabledBackgroundColor: Colors.white12,
                      disabledForegroundColor: Colors.white38,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      busyTask != null
                          ? '提交中'
                          : (effTargets.length > 1
                              ? '保存到 ${effTargets.length} 个窗口（不执行）'
                              : '保存所选目标（不执行）'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: busyTask != null ? null : runAllSupportedTasks,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0x1E5EC8E8),
                      foregroundColor: kTomoeCyanSoft,
                      side: const BorderSide(color: Color(0x4D5EC8E8)),
                      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                    label: Text(
                      effTargets.length > 1
                          ? '批量载入全部已支持任务（${effTargets.length} 窗）'
                          : '载入全部已支持任务（不执行）',
                    ),
                  ),
                        Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0x660B0E14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kTomoeLine),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: limit,
                              dropdownColor: const Color(0xF212161E),
                              borderRadius: BorderRadius.circular(12),
                              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: kTomoeMuted),
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13, color: kTomoeText),
                              items: [10, 20, 45, 50, 100]
                                  .map((i) => DropdownMenuItem(
                                        value: i,
                                        child: Text(i == 45 ? '最多 45 次动作（推荐全流程）' : '最多 $i 次动作'),
                                      ))
                                  .toList(),
                              onChanged: (i) {
                                if (i == null) return;
                                setState(() => limit = i);
                                unawaited(persist().catchError((Object _) {}));
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0x660B0E14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: kTomoeLine),
                            ),
                            child: TextField(
                              controller: search,
                              onChanged: (s) => setState(() => query = s),
                              style: const TextStyle(fontSize: 13.5, color: kTomoeText),
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                prefixIcon: Icon(Icons.search_rounded, size: 18, color: kTomoeMuted),
                                hintText: '搜索任务、分类或英文名称',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final (key, label) in filters)
                              ChoiceChip(
                                label: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: taskFilter == key ? kTomoeCyanSoft : kTomoeMuted,
                                    fontWeight: taskFilter == key ? FontWeight.w500 : FontWeight.w400,
                                  ),
                                ),
                                selected: taskFilter == key,
                                selectedColor: const Color(0x2E5EC8E8),
                                backgroundColor: const Color(0x550B0E14),
                                side: BorderSide(
                                  color: taskFilter == key ? const Color(0x775EC8E8) : kTomoeLine,
                                ),
                                showCheckmark: false,
                                onSelected: (_) => setState(() => taskFilter = key),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 13.5, color: kTomoeMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            limit < 35
                                ? '任务入口仅保存目标；确认实机执行需在目标面板完成。当前上限 $limit 步，建议切到 45 步以上以解锁 440s/540s 完整流程预算。'
                                : '任务入口仅保存目标；确认实机执行需在目标面板完成（当前 $limit 步已启用扩展流程预算）。',
                            style: const TextStyle(fontSize: 11.5, color: kTomoeMuted),
                          ),
                        ),
                      ],
                    ),
                    if (cfcAvail != null || botPermissions.isNotEmpty || ocrReady || pendingRestart != null || hasRemoteUpdate) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (cfcAvail != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0x223DDC97),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0x553DDC97)),
                              ),
                              child: Text(
                                '最新 tomoe-ai · Liquid CfC $cfcAvail/${runnableCount ?? cfcAvail} 任务小模型就绪'
                                '${realLogCount != null ? '（实机 $realLogCount + 蒸馏 ${distilledCount ?? 0}）' : ''}'
                                '${accSummary['macro_top1'] is num ? ' · Top1 ${formatPercent(accSummary['macro_top1'])}' : ''}'
                                '${accSummary['macro_precision_at_conf'] is num ? ' · 精度 ${formatPercent(accSummary['macro_precision_at_conf'])}' : ''}',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF9DF0C7)),
                              ),
                            ),
                          if (ocrReady)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _openLearningSection(1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0x225EC8E8),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0x555EC8E8)),
                                ),
                                child: Text(
                                  '本地视觉：$ocrVer${cvVer.isNotEmpty ? ' + OpenCV $cvVer' : ''}（本地独立引擎）',
                                  style: const TextStyle(fontSize: 11, color: kTomoeCyanSoft),
                                ),
                              ),
                            ),
                          if (botPermissions.isNotEmpty)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _openLearningSection(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: autoHealEnabled ? const Color(0x225EC8E8) : Colors.white10,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: autoHealEnabled ? const Color(0x555EC8E8) : Colors.white24,
                                  ),
                                ),
                                child: Text(
                                  '遇卡自愈：${autoHealEnabled ? '已授权开启' : '未开启'}（点此管理）',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: autoHealEnabled ? kTomoeCyanSoft : Colors.white60,
                                  ),
                                ),
                              ),
                            ),
                          if (pendingRestart != null || hasRemoteUpdate)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _openLearningSection(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0x26FFA726),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0x66FFA726)),
                                ),
                                child: Text(
                                  pendingRestart != null
                                      ? '有待重启切换的更新 v${pendingRestart['target_version'] ?? ''}（点此查看）'
                                      : '发现官方新版本 v$remoteVer（点此更新）',
                                  style: const TextStyle(fontSize: 11, color: Colors.orangeAccent),
                                ),
                              ),
                            ),
                        ],
                      ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (tasks.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: Text('暂无任务数据。请检查服务连接。')),
          )
        else ...[
          for (final group in groups) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 12),
                        child: Text(group, style: Theme.of(context).textTheme.titleMedium),
                      ),
                      for (final t in visible.where((t) => (t['group'] ?? '其他') == group))
                        Builder(
                          builder: (_) {
                            final depth = _depthLabel(t);
                            final cfcGrade = '${t['cfc_grade'] ?? ''}'.trim();
                            final hasCfc = cfcGrade.isNotEmpty;
                            final cfcProv = cfcProvenanceLabel('${t['cfc_provenance'] ?? ''}');
                            final tm = t['task_model'] is Map ? t['task_model'] as Map : null;
                            final modelLabel = '${tm?['label'] ?? ''}'.trim();
                            final metrics = hasCfc
                                ? <String>[
                                    '${t['task']}',
                                    'CfC ${cfcGradeLabel(cfcGrade)}',
                                    if (t['cfc_top1'] is num) 'Top1 ${formatPercent(t['cfc_top1'])}',
                                    if (t['cfc_precision'] is num) '精度 ${formatPercent(t['cfc_precision'])}',
                                    if (t['cfc_coverage'] is num) '覆盖 ${formatPercent(t['cfc_coverage'])}',
                                    if (cfcProv.isNotEmpty) cfcProv,
                                    if (modelLabel.isNotEmpty) modelLabel,
                                  ]
                                : <String>[
                                    '${t['task']}',
                                    '样本 ${t['n'] ?? 0}',
                                    if (t['top1'] is num) 'Top1 ${formatPercent(t['top1'])}',
                                    if (t['precision'] is num) '精度 ${formatPercent(t['precision'])}',
                                    if (t['coverage'] is num) '覆盖 ${formatPercent(t['coverage'])}',
                                    if (depth.isNotEmpty) depth,
                                  ];
                            final rawSupportNote = '${t['support_note'] ?? ''}';
                            final supportNote = (hasCfc &&
                                    (rawSupportNote.contains('NO_DATA') ||
                                        rawSupportNote.contains('THIN') ||
                                        rawSupportNote.contains('NEEDS_WORK')))
                                ? '液态小模型已就绪（${cfcGradeLabel(cfcGrade)}${cfcProv.isNotEmpty ? ' · $cfcProv' : ''}），优先本地 CfC 小模型执行，未知界面由规则与大模型兜底'
                                : rawSupportNote;
                            final taskId = '${t['task'] ?? ''}';
                            final oasMeta = oasTaskConfigSummary[taskId];
                            final hasSoul = oasMeta?['has_switch_soul'] == true;
                            final soulOn = oasMeta?['switch_soul_enabled'] == true;
                            final soulLabel = '${oasMeta?['switch_soul_label'] ?? ''}'.trim();
                            final modeHighlights = (oasMeta?['mode_highlights'] as List? ?? const [])
                                .map((e) => '$e'.trim())
                                .where((s) => s.isNotEmpty)
                                .toList();
                            final grpCount = (oasMeta?['group_count'] as num?)?.toInt() ?? 0;
                            return Card(
                              child: ListTile(
                                selected: selected == t['task'],
                                onTap: () => setState(() => selected = taskId),
                                leading: Icon(selected == t['task'] ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                                title: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text('${t['name']}'),
                                    if (t['supported'] == true)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0x283DDC97),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0x663DDC97)),
                                        ),
                                        child: const Text('可确认派发', style: TextStyle(fontSize: 10, color: Color(0xFF3DDC97))),
                                      ),
                                    if (hasCfc && modelLabel.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0x225EC8E8),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0x555EC8E8)),
                                        ),
                                        child: Text(modelLabel, style: const TextStyle(fontSize: 10, color: kTomoeCyanSoft)),
                                      ),
                                    if (hasSoul)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: soulOn ? const Color(0x283DDC97) : const Color(0x22F2C14E),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: soulOn ? const Color(0x553DDC97) : const Color(0x44F2C14E),
                                          ),
                                        ),
                                        child: Text(
                                          soulOn && soulLabel.isNotEmpty ? '换御魂 · $soulLabel' : '可换御魂',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: soulOn ? const Color(0xFF3DDC97) : const Color(0xFFF2C14E),
                                          ),
                                        ),
                                      ),
                                    if (modeHighlights.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0x18FFFFFF),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0x2EFFFFFF)),
                                        ),
                                        child: Text(
                                          modeHighlights.join(' · '),
                                          style: const TextStyle(fontSize: 10, color: Colors.white70),
                                        ),
                                      ),
                                  ],
                                ),
                                subtitle: Text(
                                  supportNote.isNotEmpty ? '${metrics.join(' · ')}\n$supportNote' : metrics.join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                        side: BorderSide(
                                          color: (hasSoul || grpCount > 0)
                                              ? const Color(0x555EC8E8)
                                              : kTomoeLine,
                                        ),
                                      ),
                                      onPressed: () => showOasTaskConfigDialog(
                                        context,
                                        api: api,
                                        taskId: taskId,
                                        profile: activeProf,
                                        onSaved: () => unawaited(_refreshOasTaskConfigSummary(activeProf)),
                                      ),
                                      icon: const Icon(Icons.tune_rounded, size: 14, color: kTomoeCyanSoft),
                                      label: Text(
                                        hasSoul ? '御魂/模式' : (grpCount > 0 ? '参数($grpCount)' : '参数'),
                                        style: const TextStyle(fontSize: 11, color: kTomoeCyanSoft),
                                      ),
                                    ),
                                    if (hasCfc)
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        backgroundColor: _cfcGradeColor(cfcGrade),
                                        label: Text(cfcGradeLabel(cfcGrade)),
                                      )
                                    else ...[
                                      if (depth.isNotEmpty)
                                        Chip(
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: const Color(0x333DDC97),
                                          label: Text(depth),
                                        ),
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        backgroundColor: _verdictColor('${t['verdict'] ?? ''}'),
                                        label: Text(verdictLabel('${t['verdict'] ?? 'NO_DATA'}')),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ],
                ],
    );
  }

  String playProgressSummary(Map progress) {
    final title = '${progress['title'] ?? '会玩清单'}';
    final parts = <String>['$title（已更新 ${progress['updated'] ?? ''}）'];
    String st(String k) {
      final v = progress[k];
      if (v is Map) return '${v['status'] ?? v['depth'] ?? ''}';
      return '';
    }
    final play = <String>[];
    for (final k in ['DailyTrifles', 'WeeklyTrifles', 'CollectiveMissions', 'WeeklyPurchase']) {
      final s = st(k);
      if (s.isNotEmpty) play.add('$k:$s');
    }
    if (play.isNotEmpty) parts.add('玩 ${play.join(' · ')}');
    final depths = progress['depths'];
    if (depths is Map && depths.isNotEmpty) {
      final battle = <String>[];
      depths.forEach((k, v) {
        final depth = v is Map ? '${v['depth']}' : '$v';
        if (depth.contains('开战') || depth.contains('整理') || depth.contains('兑换') || depth.contains('领取')) {
          battle.add('$k');
        }
      });
      if (battle.isNotEmpty) parts.add('已闭环 ${battle.length}：${battle.take(6).join('、')}');
    }
    final gandi = progress['GandiExclusive'];
    if (gandi is Map) {
      final pending = gandi['pending'];
      if (pending is List && pending.isNotEmpty) {
        parts.add('学/肝帝待补 ${pending.take(4).join('、')}');
      }
    }
    return parts.join('  ·  ');
  }

  Widget logView() {
    final latest = status['latest'] is Map ? Map<String, dynamic>.from(status['latest']) : null;
    final runs = (status['runs'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final modes = (capabilities['run_modes'] as List? ?? []).join(' / ');
    final nativeOk = (capabilities['native'] as Map?)?['available'] == true;
    final schedEnabled = (capabilities['schedules'] as Map?)?['enabled'] == true;
    final ocrCap = capabilities['ocr_vision'] is Map ? capabilities['ocr_vision'] as Map : const {};
    final ocrIntegrated = ocrHealth['ok'] == true || ocrCap['integrated'] == true || health['ocr_integrated'] == true;
    final ocrVer = '${ocrHealth['ocr_version'] ?? ocrCap['ocr_version'] ?? health['ocr_version'] ?? ''}';
    final cvVer = '${ocrHealth['opencv_version'] ?? ocrCap['opencv_version'] ?? health['opencv_version'] ?? ''}';
    final rawJson = const JsonEncoder.withIndent('  ').convert(status);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('后端运行与操作记录', style: Theme.of(context).textTheme.titleLarge)),
              FilledButton.tonalIcon(
                key: const ValueKey('log_view_export_error_logs_button'),
                onPressed: exportingErrorLogs ? null : exportErrorLogs,
                icon: exportingErrorLogs
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.bug_report_outlined, size: 16),
                label: Text(exportingErrorLogs ? '正在导出…' : '一键导出报错日志'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: rawJson));
                  setState(() => notice = '已复制运行状态 JSON');
                },
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: const Text('复制原始 JSON'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('启动请求、动作执行和任务完成是不同状态；以下先展示中文摘要，底部可展开完整原始 JSON。'),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  Text('Tomoe AI 目录：${ModelLauncher.resolveAiHome(customTomoeAiDir)}', style: const TextStyle(fontSize: 12)),
                  Text('控制端：${api.controlBase}（$connection）', style: const TextStyle(fontSize: 12)),
                  Text('对话网关：${api.base}（${modelReady ? '在线' : '离线'}）', style: const TextStyle(fontSize: 12)),
                  if (modes.isNotEmpty) Text('运行模式：$modes', style: const TextStyle(fontSize: 12)),
                  Text('原生本地模式：${nativeOk ? '可用' : '未知'}', style: const TextStyle(fontSize: 12)),
                  Text('原生定时总开关：${schedEnabled ? '开启' : '关闭（默认安全）'}', style: const TextStyle(fontSize: 12)),
                  Text(
                    ocrIntegrated
                        ? '本地视觉 OCR+OpenCV：${ocrVer.isNotEmpty ? ocrVer : 'PP-OCRv6'}${cvVer.isNotEmpty ? ' + OpenCV $cvVer' : ''}（内置引擎）'
                        : '本地视觉 OCR+OpenCV：未检测到集成接口',
                    style: TextStyle(
                      fontSize: 12,
                      color: ocrIntegrated ? const Color(0xFF9DF0C7) : Colors.white60,
                    ),
                  ),
                  if (updateStatus['installed'] is Map)
                    Text(
                      '引擎版本：v${(updateStatus['installed'] as Map)['version'] ?? '1.0.0'}'
                      ' · 模型 ${(updateStatus['installed'] as Map)['models_version'] ?? '—'}',
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                ],
              ),
            ),
          ),
          if (latest != null) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '最近运行：${latest['name'] ?? latest['task'] ?? '未知任务'}（${latest['id'] ?? '—'}）',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 8),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(runStatusLabel('${latest['status'] ?? ''}')),
                        ),
                        if (status['latest_is_archived'] == true) ...[
                          const SizedBox(width: 6),
                          const Chip(visualDensity: VisualDensity.compact, label: Text('历史归档')),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(runSummary(latest), style: const TextStyle(fontSize: 13, height: 1.5)),
                  ],
                ),
              ),
            ),
          ],
          if (runs.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (_) {
                final runProfiles = runs
                    .map((r) => '${r['config'] ?? ''}'.trim())
                    .where((s) => s.isNotEmpty)
                    .toSet()
                    .toList()
                  ..sort();
                final filteredRuns = logFilterProfile.isEmpty
                    ? runs
                    : runs.where((r) => '${r['config'] ?? ''}'.trim() == logFilterProfile).toList();
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '运行记录列表（${filteredRuns.length}/${runs.length} 条）',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            if (runProfiles.length > 1) ...[
                              ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: const Text('全部窗口', style: TextStyle(fontSize: 11)),
                                selected: logFilterProfile.isEmpty,
                                onSelected: (_) => setState(() => logFilterProfile = ''),
                              ),
                              for (final p in runProfiles)
                                ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(p, style: const TextStyle(fontSize: 11)),
                                  selected: logFilterProfile == p,
                                  onSelected: (_) => setState(() => logFilterProfile = p),
                                ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final r in filteredRuns.take(20))
                          Builder(
                            builder: (_) {
                              final st = r['stats'] is Map ? r['stats'] as Map : const {};
                              final cl = st['cleanup'] is Map ? st['cleanup'] as Map : const {};
                              final yardOk = st['courtyard_verified'] == true ||
                                  (cl['state'] == 'courtyard_observed' && cl['at_courtyard'] == true);
                              final rawReason = '${st['reason'] ?? r['reason'] ?? ''}'.trim();
                              final completed = isRunTaskCompleted(r);
                              final incomplete = !completed &&
                                  const ['finished', 'done'].contains('${r['status'] ?? ''}'.trim().toLowerCase()) &&
                                  (st['task_completed'] == false ||
                                      isUnconfirmedOrFailureReason(rawReason) ||
                                      ('${r['task'] ?? ''}' == 'Exploration' &&
                                          isExplorationTargetShort(st, rawReason)));
                              final rsn = terminalReasonLabel(rawReason);
                              final expProg = '${r['task'] ?? ''}' == 'Exploration'
                                  ? formatExplorationProgress(st)
                                  : '';
                              final cfgName = '${r['config'] ?? ''}'.trim().isEmpty ? '默认' : '${r['config']}'.trim();
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0x225EC8E8),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0x555EC8E8)),
                                      ),
                                      child: Text(cfgName, style: const TextStyle(fontSize: 10, color: kTomoeCyanSoft)),
                                    ),
                                    Flexible(child: Text('${r['name'] ?? r['task'] ?? '任务'} · ${r['id'] ?? ''}')),
                                if (completed) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0x283DDC97),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0x663DDC97)),
                                    ),
                                    child: const Text('已确认完成', style: TextStyle(fontSize: 10, color: Color(0xFF3DDC97))),
                                  ),
                                ] else ...[
                                  if (incomplete) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0x28F2C14E),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0x66F2C14E)),
                                      ),
                                      child: const Text('未完成', style: TextStyle(fontSize: 10, color: Color(0xFFF2C14E))),
                                    ),
                                  ],
                                  if (yardOk) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0x225EC8E8),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0x555EC8E8)),
                                      ),
                                      child: const Text('已回庭院', style: TextStyle(fontSize: 10, color: kTomoeCyanSoft)),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                            subtitle: Text(
                              '状态：${runStatusLabel('${r['status'] ?? ''}')}'
                              '${expProg.isNotEmpty ? ' · $expProg' : ''}'
                              '${rsn.isNotEmpty ? ' · 结果：$rsn' : ''}'
                              ' · 配置：${r['config'] ?? '—'} · 动作：${st['actions'] ?? 0} 次',
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
          const SizedBox(height: 10),
          Card(
            child: ExpansionTile(
              initiallyExpanded: false,
              title: const Text('查看原始后端 JSON', style: TextStyle(fontSize: 13)),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(rawJson, style: const TextStyle(fontFamily: 'Consolas', fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String runSummary(Map run) {
  final stats = (run['stats'] as Map?) ?? {};
  final name = run['name'] ?? run['task'] ?? '任务';
  final phase = run['status'];
  if (stats['blocking_reason'] != null) return '$name：${stats['blocking_reason']}';
  if (stats['reason'] == 'abstain') {
    return '$name：模型因置信度不足停止，上次识别 ${stats['page'] ?? '未知页面'}。'
        '${stats['page'] == 'page_login' ? '该次画面为登录页，请核对当前画面。' : '页面识别不确定，不能据此判断未登录。'}'
        '本次动作 ${stats['actions'] ?? 0} 次。';
  }
  if (phase == 'error' || stats['error'] != null) return '$name：执行失败。${stats['error'] ?? '请查看运行记录'}';
  if (phase == 'running' && (stats['actions'] ?? 0) == 0) return '$name：正在初始化设备与模型，尚未开始游戏操作。';
  if (phase == 'running') return '$name：执行中，已操作 ${stats['actions'] ?? 0} 次。';
  if (phase == 'stopping') return '$name：正在停止，等待当前操作退出。';
  if (phase == 'budget_exhausted') return '$name：已达到本次动作上限，未表示任务完成。';
  final cl = stats['cleanup'] is Map ? stats['cleanup'] as Map : const {};
  final yardOk = stats['courtyard_verified'] == true ||
      (cl['state'] == 'courtyard_observed' && cl['at_courtyard'] == true);
  final rawReason = '${stats['reason'] ?? run['reason'] ?? ''}'.trim();
  final rsn = terminalReasonLabel(rawReason);
  final expProg = '${run['task'] ?? ''}' == 'Exploration' ? formatExplorationProgress(stats) : '';
  final completed = isRunTaskCompleted(run);
  final tail = <String>[
    if (expProg.isNotEmpty) expProg,
    if (rsn.isNotEmpty) '结果：$rsn',
    if (completed) '已签发完成证明',
    if (!completed && (stats['task_completed'] == false || isUnconfirmedOrFailureReason(rawReason))) '未完成',
    if (yardOk) '已确认返回庭院',
  ];
  return '$name：本次运行已结束（${runStatusLabel('$phase')}），动作 ${stats['actions'] ?? 0} 次'
      '${tail.isNotEmpty ? ' · ${tail.join(' · ')}' : ''}。';
}

class _ConnectionSettingsDialog extends StatefulWidget {
  final String initialBase;
  final String initialControl;
  final String initialAiDir;
  final String autoDetectedAi;
  final String defaultControlHint;
  final String llmSummary;

  const _ConnectionSettingsDialog({
    required this.initialBase,
    required this.initialControl,
    required this.initialAiDir,
    required this.autoDetectedAi,
    required this.defaultControlHint,
    required this.llmSummary,
  });

  @override
  State<_ConnectionSettingsDialog> createState() => _ConnectionSettingsDialogState();
}

class _ConnectionSettingsDialogState extends State<_ConnectionSettingsDialog> {
  late final TextEditingController field = TextEditingController(text: widget.initialBase);
  late final TextEditingController controlField = TextEditingController(text: widget.initialControl);
  late final TextEditingController aiDirField = TextEditingController(text: widget.initialAiDir);

  @override
  void dispose() {
    field.dispose();
    controlField.dispose();
    aiDirField.dispose();
    super.dispose();
  }

  void _submit({required bool launchNow, bool restartNow = false, bool openApi = false}) {
    Navigator.pop(context, (
      base: field.text.trim(),
      control: controlField.text.trim(),
      aiDir: ModelLauncher.normalizePath(aiDirField.text),
      launchNow: launchNow,
      restartNow: restartNow,
      openApi: openApi,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rawAi = ModelLauncher.normalizePath(aiDirField.text);
    final effectiveAi = rawAi.isNotEmpty ? rawAi : widget.autoDetectedAi;
    final inspection = ModelLauncher.inspectAiHome(effectiveAi);
    final statusColor = inspection.isValid && (inspection.pythonPath != null || inspection.hasLauncherScript)
        ? const Color(0xFF3DDC97)
        : Colors.orangeAccent;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.tune, size: 19, color: kTomoeCyan),
          SizedBox(width: 8),
          Text('连接设置与 Tomoe AI 目录'),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: aiDirField,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Tomoe AI 文件夹（留空自动检测）',
                        hintText: widget.autoDetectedAi,
                        suffixIcon: aiDirField.text.trim().isNotEmpty
                            ? IconButton(
                                tooltip: '恢复自动检测',
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  aiDirField.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final initial = Directory(effectiveAi).existsSync() ? effectiveAi : null;
                        final picked = await FilePicker.platform.getDirectoryPath(
                          dialogTitle: '选择 Tomoe AI 文件夹',
                          initialDirectory: initial,
                        );
                        if (picked != null && picked.trim().isNotEmpty && mounted) {
                          aiDirField.text = ModelLauncher.normalizePath(picked);
                          setState(() {});
                        }
                      },
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: const Text('选择文件夹'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${inspection.isValid ? '✓' : '!'} ${inspection.summary}',
                      style: TextStyle(fontSize: 12, color: statusColor, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '当前生效目录：$effectiveAi${rawAi.isEmpty ? '（自动检测）' : '（已自定义）'}',
                      style: const TextStyle(fontSize: 11, color: Colors.white60),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '配置 Tomoe AI 文件夹后，tomoe-bot 启动或点击下方「保存并直接拉起」会直接启动 Tomoe AI 控制端与对话服务（绝不自动运行游戏任务）。',
                style: TextStyle(fontSize: 11.5, color: Colors.white54, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: field,
                decoration: const InputDecoration(
                  labelText: '对话网关地址（默认 http://127.0.0.1:22300）',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controlField,
                decoration: InputDecoration(
                  labelText: '控制端地址（留空自动跟随 TOMOE_PORT / 22271）',
                  hintText: widget.defaultControlHint,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '当前外部 API：${widget.llmSummary}',
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _submit(launchNow: false, openApi: true),
                    icon: const Icon(Icons.api, size: 15),
                    label: const Text('配置大模型 API'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        OutlinedButton(
          onPressed: () => _submit(launchNow: false),
          child: const Text('保存并连接'),
        ),
        OutlinedButton.icon(
          key: const ValueKey('settings_restart_tomoe_ai_button'),
          onPressed: () => _submit(launchNow: false, restartNow: true),
          icon: const Icon(Icons.restart_alt_rounded, size: 16),
          label: const Text('重启服务'),
        ),
        FilledButton.icon(
          onPressed: () => _submit(launchNow: true),
          icon: const Icon(Icons.rocket_launch_outlined, size: 16),
          label: const Text('保存并直接拉起 Tomoe AI'),
        ),
      ],
    );
  }
}

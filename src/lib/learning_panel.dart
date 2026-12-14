import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'api.dart';
import 'conversation_scene.dart';
import 'llm_settings_dialog.dart';
import 'task_presentation.dart';

const String kDefaultTomoeHubUrl = 'https://tomoe-ai-hub.tomoe-ai.workers.dev';
const String kDefaultTomoeManifestUrl =
    'https://github.com/tomoe1-1/tomoe-ai/releases/latest/download/latest.json';

/// Auto-learning & Hybrid Execution workbench aligned with tomoe-ai stages 1-6.
/// Lazy-loaded only when [active] becomes true so offline startup tests make no extra calls.
class LearningPanel extends StatefulWidget {
  final BotApi api;
  final bool active;
  final VoidCallback? onTasksChanged;
  final String activeProfile;
  final List<String> availableProfiles;
  const LearningPanel({
    super.key,
    required this.api,
    this.active = false,
    this.onTasksChanged,
    this.activeProfile = '',
    this.availableProfiles = const [],
  });

  @override
  State<LearningPanel> createState() => LearningPanelState();
}

class LearningPanelState extends State<LearningPanel> {
  static const Duration autoRefreshInterval = Duration(minutes: 30);

  int section = 0; // 0:飞轮 1:本地视觉·OCR 2:新界面发现 3:安全探索 4:新任务注册 5:混合决策 6:协同进化与更新
  bool initialized = false;
  bool loading = false;
  Timer? _autoRefreshTimer;
  String notice = '';
  String? selectedInspectProfile;

  String get _effectiveInspectProfile {
    final chosen = (selectedInspectProfile ?? widget.activeProfile).trim();
    if (chosen.isNotEmpty) return chosen;
    for (final p in widget.availableProfiles) {
      final c = p.trim();
      if (c.isNotEmpty) return c;
    }
    return '';
  }

  List<String> get _inspectProfileOptions {
    final opts = <String>[];
    for (final p in [widget.activeProfile, ...widget.availableProfiles, _effectiveInspectProfile]) {
      final c = p.trim();
      if (c.isNotEmpty && !opts.contains(c)) opts.add(c);
    }
    return opts;
  }

  // Stage data
  Map<String, dynamic> trainStatus = {};
  Map<String, dynamic> modelInfo = {};
  Map<String, dynamic> acceptanceReport = {};
  Map<String, dynamic> teacherScope = {};
  Map<String, dynamic> botPerms = {};
  Map<String, dynamic> ocrHealth = {};
  Map<String, dynamic> contribData = {};
  Map<String, dynamic>? contribPreview;
  Map<String, dynamic> updateStatusData = {};
  Map<String, dynamic>? updateCheckResult;
  Map<String, dynamic>? updateProgressData;
  bool contribBusy = false;
  bool updateBusy = false;
  final hubUrlCtrl = TextEditingController(text: kDefaultTomoeHubUrl);
  final manifestUrlCtrl = TextEditingController(text: kDefaultTomoeManifestUrl);
  final uploadKeyCtrl = TextEditingController();

  void openSection(int index) {
    if (!mounted) return;
    setState(() => section = index.clamp(0, 6));
    if (!initialized) {
      initialized = true;
      refreshAll();
    }
  }
  Map<String, dynamic>? screenResult;
  Map<String, dynamic>? localVisionResult;
  Map<String, dynamic>? ocrDetectResult;
  Map<String, dynamic>? selfHealResult;
  bool permBusy = false;
  bool visionBusy = false;
  List<Map<String, dynamic>> candidates = [];
  String candidateFilter = 'all';
  List<Map<String, dynamic>> guideRows = [];
  List<Map<String, dynamic>> trajectories = [];
  List<Map<String, dynamic>> learnedList = [];
  Map<String, dynamic> hybridPolicy = {};
  Map<String, dynamic> learningPolicy = {};

  // Policy tester
  final policyTarget = TextEditingController(text: 'I_AREA_BOSS');
  Map<String, dynamic>? policyResult;

  // Hybrid simulator & API teacher distillation
  final simPage = TextEditingController(text: 'page_main');
  final simTask = TextEditingController(text: 'FallenSun');
  final simPred = TextEditingController(text: '');
  double simConf = 0.25;
  bool simLearned = false;
  bool simUseLlm = false;
  bool simBusy = false;
  Map<String, dynamic>? simResult;

  Map<String, dynamic> llmConfigData = {};
  Map<String, dynamic>? llmQuickTestResult;
  bool llmTestBusy = false;
  Map<String, dynamic> distillData = {};
  final distillTasksCtrl = TextEditingController();
  bool distillConsultLlm = true;
  bool distillBusy = false;
  int distillEpochs = 12;

  void _syncAutoRefreshTimer() {
    if (widget.active) {
      _autoRefreshTimer ??= Timer.periodic(autoRefreshInterval, (_) {
        if (mounted && widget.active && !loading) {
          unawaited(refreshAll());
        }
      });
    } else {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      initialized = true;
      refreshAll();
    }
    _syncAutoRefreshTimer();
  }

  @override
  void didUpdateWidget(covariant LearningPanel old) {
    super.didUpdateWidget(old);
    if (widget.active && (!initialized || !old.active || old.api != widget.api)) {
      initialized = true;
      refreshAll();
    }
    _syncAutoRefreshTimer();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    policyTarget.dispose();
    simPage.dispose();
    simTask.dispose();
    simPred.dispose();
    distillTasksCtrl.dispose();
    hubUrlCtrl.dispose();
    manifestUrlCtrl.dispose();
    uploadKeyCtrl.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _safe(Future<Map<String, dynamic>> Function() fn) async {
    try {
      return await fn();
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> refreshAll({bool preserveNotice = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      if (!preserveNotice) notice = '';
    });
    try {
      final results = await Future.wait([
        _safe(() => widget.api.trainStatus()),
        _safe(() => widget.api.modelInfo()),
        _safe(() => widget.api.discoveryCandidates(status: candidateFilter == 'all' ? null : candidateFilter)),
        _safe(() => widget.api.explorationGuide()),
        _safe(() => widget.api.explorationTrajectories()),
        _safe(() => widget.api.learnedTasks()),
        _safe(() => widget.api.hybridPolicy()),
        _safe(() => widget.api.learningPolicy()),
        _safe(() => widget.api.acceptanceReport()),
        _safe(() => widget.api.teacherScope()),
        _safe(() => widget.api.botPermissions()),
        _safe(() => widget.api.ocrHealth()),
        _safe(() => widget.api.contributionConfig()),
        _safe(() => widget.api.updateStatus()),
        _safe(() => widget.api.llmConfig()),
        _safe(() => widget.api.teacherDistillJobs()),
      ]);
      if (!mounted) return;
      final anyOk = results.any((r) => r.isNotEmpty);
      setState(() {
        trainStatus = results[0];
        modelInfo = results[1];
        candidates = (results[2]['candidates'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        guideRows = (results[3]['guide'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        trajectories = (results[4]['trajectories'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        learnedList = (results[5]['tasks'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        hybridPolicy = results[6];
        learningPolicy = results[7];
        acceptanceReport = results[8];
        teacherScope = results[9];
        botPerms = results[10];
        ocrHealth = results[11];
        contribData = results[12];
        updateStatusData = results[13];
        llmConfigData = results[14];
        distillData = results[15];
        if (distillTasksCtrl.text.isEmpty) {
          final recWeak = (distillData['recommended_weak_tasks'] as List? ?? []).map((e) => '$e').toList();
          if (recWeak.isNotEmpty) distillTasksCtrl.text = recWeak.join(', ');
        }
        final cCfg = contribData['config'] is Map ? Map<String, dynamic>.from(contribData['config']) : const <String, dynamic>{};
        final srvHub = '${cCfg['hub_url'] ?? ''}'.trim();
        final srvManifest = '${cCfg['update_manifest_url'] ?? ''}'.trim();
        if (srvHub.isNotEmpty && (hubUrlCtrl.text.trim().isEmpty || hubUrlCtrl.text.trim() == kDefaultTomoeHubUrl)) {
          hubUrlCtrl.text = srvHub;
        } else if (hubUrlCtrl.text.trim().isEmpty) {
          hubUrlCtrl.text = kDefaultTomoeHubUrl;
        }
        if (srvManifest.isNotEmpty &&
            (manifestUrlCtrl.text.trim().isEmpty || manifestUrlCtrl.text.trim() == kDefaultTomoeManifestUrl)) {
          manifestUrlCtrl.text = srvManifest;
        } else if (manifestUrlCtrl.text.trim().isEmpty) {
          manifestUrlCtrl.text = kDefaultTomoeManifestUrl;
        }
        if (uploadKeyCtrl.text.isEmpty && '${cCfg['upload_key'] ?? ''}'.isNotEmpty) {
          uploadKeyCtrl.text = '${cCfg['upload_key']}';
        }
        if (updateCheckResult == null && updateStatusData['last_check'] is Map) {
          updateCheckResult = Map<String, dynamic>.from(updateStatusData['last_check'] as Map);
        }
        if (!anyOk) notice = '未能读取控制端自动学习接口，请确认 Tomoe AI 控制服务已启动。';
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> observeScreenshot() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (picked == null || !mounted) return;
    final f = picked.files.single;
    if (f.size > 8 * 1024 * 1024) {
      setState(() => notice = '请选择小于 8 MB 的截图文件');
      return;
    }
    try {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final res = await widget.api.discoveryObserve(
        pngBase64: base64Encode(bytes),
        detail: f.name,
      );
      if (!mounted) return;
      final ood = res['ood'] == true;
      final src = res['source'] == 'vision' ? '视觉服务 25071' : 'PIL 离线启发式兜底';
      setState(() {
        notice = '截图检测完成（$src）：${ood ? '发现疑似新界面候选' : '已记录（未触发 OOD）'}'
            ' · 页面 ${res['page'] ?? '未知'} · 置信度 ${res['confidence'] ?? '—'}';
      });
      await refreshAll();
    } catch (e) {
      if (mounted) setState(() => notice = '截图检测失败：$e');
    }
  }

  Future<void> confirmCandidate(Map<String, dynamic> row) async {
    final sha8 = '${row['id'] ?? ''}';
    if (sha8.isEmpty) return;
    final ctrl = TextEditingController(text: '${row['label'] ?? 'page_new_activity'}');
    final label = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('确认新界面候选 · $sha8'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: '页面标签名（例如 page_new_event）',
            hintText: 'page_new_activity',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('确认归类')),
        ],
      ),
    );
    ctrl.dispose();
    if (label == null || label.isEmpty || !mounted) return;
    try {
      await widget.api.discoveryConfirm(sha8, label);
      if (mounted) setState(() => notice = '已确认候选 $sha8 → $label（仅记录标签，不触发设备）');
      await refreshAll();
    } catch (e) {
      if (mounted) setState(() => notice = '确认候选失败：$e');
    }
  }

  Future<void> rejectCandidate(String sha8) async {
    try {
      await widget.api.discoveryReject(sha8);
      if (mounted) setState(() => notice = '已忽略候选 $sha8');
      await refreshAll();
    } catch (e) {
      if (mounted) setState(() => notice = '忽略候选失败：$e');
    }
  }

  Future<void> checkPolicy([String? preset]) async {
    if (preset != null) policyTarget.text = preset;
    final t = policyTarget.text.trim();
    if (t.isEmpty) return;
    try {
      final res = await widget.api.explorationPolicy(t);
      if (mounted) setState(() => policyResult = res);
    } catch (e) {
      if (mounted) setState(() => notice = '策略查询失败：$e');
    }
  }

  Future<void> registerNewTask() async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final res = await showDialog<(String, String)>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('注册新学习任务（需二次确认）'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: idCtrl,
                decoration: const InputDecoration(labelText: '任务英文 ID（例如 NewActivity）'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '任务中文名称（例如 新活动副本）'),
              ),
              const SizedBox(height: 12),
              const Text(
                '说明：注册后门禁默认占位为「无数据（NO_DATA）」，不可直接实机运行；'
                '待积累成功轨迹后，autotrain（tasks="all"）会自动纳入 CfC 训练。',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(c, (idCtrl.text.trim(), nameCtrl.text.trim())),
            child: const Text('确认注册'),
          ),
        ],
      ),
    );
    idCtrl.dispose();
    nameCtrl.dispose();
    if (res == null || res.$1.isEmpty || !mounted) return;
    try {
      final r = await widget.api.registerLearnedTask(
        res.$1,
        res.$2.isEmpty ? res.$1 : res.$2,
        confirm: true,
      );
      if (!mounted) return;
      setState(() {
        notice = r['registered'] == true
            ? '新任务 ${r['id']}（${r['name']}）已注册 · 门禁占位 NO_DATA · 自动纳入训练'
            : '未注册：${r['reason'] ?? r}';
      });
      widget.onTasksChanged?.call();
      await refreshAll();
    } catch (e) {
      if (mounted) setState(() => notice = '注册新任务失败：$e');
    }
  }

  Future<void> bootstrapTask(String taskId) async {
    try {
      final r = await widget.api.bootstrapLearnedTask(taskId);
      if (!mounted) return;
      setState(() {
        notice = r['bootstrapped'] == true
            ? '已生成 $taskId 的候选训练快照：${r['snapshot']}（不伪造专家标签）'
            : '未能准备快照（$taskId）：${r['reason'] == 'no_trajectory' ? '尚无该任务的只读安全轨迹' : r['reason']}';
      });
      await refreshAll();
    } catch (e) {
      if (mounted) setState(() => notice = '准备快照失败：$e');
    }
  }

  Future<void> runHybridSimulation() async {
    if (simBusy) return;
    setState(() {
      simBusy = true;
      notice = simUseLlm ? '正在调用配置好的外部大模型 API 做带教离散决策…' : '';
    });
    try {
      final r = await widget.api.hybridDecide({
        'state': {'page': simPage.text.trim(), 'task': simTask.text.trim(), 'area_mask': 0},
        'task': simTask.text.trim(),
        'local_prediction': simPred.text.trim().isEmpty ? null : simPred.text.trim(),
        'local_confidence': simConf,
        'local_learned': simLearned,
        'use_llm': simUseLlm,
        'use_oas': true,
      });
      if (mounted) {
        setState(() {
          simResult = r;
          notice = simUseLlm
              ? '大模型带教决策完成：选中 ${r['action'] ?? '弃权停下'}（模型：${r['used_model'] ?? r['source'] ?? '本地'}）'
              : '离线决策模拟完成：${r['action'] ?? '停下等人'}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '混合决策模拟失败：$e');
    } finally {
      if (mounted) setState(() => simBusy = false);
    }
  }

  Future<void> _openApiSettingsFromLearning() async {
    final saved = await showLlmApiSettingsDialog(context, widget.api);
    if (saved && mounted) {
      await refreshAll();
      widget.onTasksChanged?.call();
    }
  }

  Future<void> _quickTestLlmApi() async {
    if (llmTestBusy) return;
    setState(() {
      llmTestBusy = true;
      notice = '正在体检外部大模型 API（对话 + 原生工具干活 + 带教离散 JSON）…';
    });
    try {
      final res = await widget.api.testLlmConfig();
      if (!mounted) return;
      setState(() {
        llmQuickTestResult = res;
        notice = res['ok'] == true
            ? 'API 体检通过：对话=${res['chat_ok']} · 工具干活=${res['tools_ok']} · 带教决策=${res['teacher_json_ok']}（${res['total_latency_ms'] ?? 0} ms）'
            : 'API 体检未通过：${res['chat_error'] ?? res['models_error'] ?? res['error'] ?? '请检查配置'}';
      });
    } catch (e) {
      if (mounted) setState(() => notice = 'API 体检失败：$e');
    } finally {
      if (mounted) setState(() => llmTestBusy = false);
    }
  }

  Future<void> _startTeacherDistill({bool useAutoWeak = false}) async {
    if (distillBusy) return;
    final parsedTasks = useAutoWeak
        ? <String>['auto_weak']
        : distillTasksCtrl.text
            .split(RegExp(r'[,，\s]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
    setState(() {
      distillBusy = true;
      notice = '正在启动后台大模型带教蒸馏 → 训练 Liquid CfC 液态小模型作业（不触碰模拟器）…';
    });
    try {
      final res = await widget.api.startTeacherDistill(
        tasks: parsedTasks.isEmpty ? <String>['auto_weak'] : parsedTasks,
        consultLlm: distillConsultLlm,
        epochs: distillEpochs,
      );
      if (!mounted) return;
      final job = res['job'] is Map ? Map<String, dynamic>.from(res['job'] as Map) : <String, dynamic>{};
      setState(() {
        notice = '已启动带教蒸馏作业 ${job['id'] ?? ''}（任务：${(job['tasks'] as List? ?? []).join('、')}）';
      });
      final latest = await widget.api.teacherDistillJobs();
      if (mounted && latest.isNotEmpty) setState(() => distillData = latest);
    } catch (e) {
      if (mounted) setState(() => notice = '启动带教蒸馏失败：$e');
    } finally {
      if (mounted) setState(() => distillBusy = false);
    }
  }

  Future<void> updateBotPermission({
    bool? screenshotVision,
    bool? directGameOp,
    bool? autoSelfHeal,
  }) async {
    if (permBusy) return;
    if (directGameOp == true || autoSelfHeal == true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('确认授予安全自愈 / 直接操作权限'),
          content: const Text(
            '开启后仍永久受 action_policy fail-closed 护栏约束（严禁充值/购买/抽卡/分解/切号及限时活动/六道之门），'
            '且仅在单设备锁保护下执行有界安全恢复。是否确认授权？',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认授权')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => permBusy = true);
    try {
      final res = await widget.api.setBotPermissions(
        screenshotVision: screenshotVision,
        directGameOp: directGameOp,
        autoSelfHeal: autoSelfHeal,
      );
      if (mounted) {
        setState(() {
          botPerms = res;
          notice = '已更新 Bot 权限设置（永久遵守安全护栏）。';
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '更新权限失败：$e');
    } finally {
      if (mounted) setState(() => permBusy = false);
    }
  }

  Future<void> inspectCurrentScreen() async {
    if (permBusy) return;
    final prof = _effectiveInspectProfile;
    if (prof.isEmpty) {
      setState(() => notice = '暂未检测到本机模拟器窗口，请先启动模拟器或手动绑定设备。');
      return;
    }
    setState(() => permBusy = true);
    try {
      final res = await widget.api.botScreen(profile: prof);
      if (mounted) {
        final modeCn = ocrFusionModeLabel('${res['fusion_mode'] ?? ''}');
        final ocrCnt = (res['ocr_items'] as List? ?? []).length;
        setState(() {
          screenResult = res;
          notice = res['ok'] == true
              ? '[$prof] 只读识图完成：${screenPageLabel('${res['page_guess'] ?? ''}')}'
                  ' · $modeCn · 安全按钮 ${(res['visible_safe_buttons'] as List? ?? []).length} 个'
                  '${ocrCnt > 0 ? ' · OCR 文本 $ocrCnt 条' : ''}'
              : '[$prof] 识图未完成：${res['error'] ?? res}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '[$prof] 只读识图失败：$e');
    } finally {
      if (mounted) setState(() => permBusy = false);
    }
  }

  Future<void> runSafeSelfHeal() async {
    if (permBusy) return;
    final prof = _effectiveInspectProfile;
    if (prof.isEmpty) {
      setState(() => notice = '暂未检测到本机模拟器窗口，请先启动模拟器或手动绑定设备。');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('确认对窗口「$prof」执行一次有界安全自愈'),
        content: Text(
          '将在 $prof 的独立设备锁与 action_policy fail-closed 护栏保护下，对当前卡点界面最多执行 2 次安全恢复点击，'
          '并在点击前后做 OpenCV 帧差确认画面变化。严禁充值/购买/抽卡/分解/切号。是否继续？',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认执行自愈')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => permBusy = true);
    try {
      final res = await widget.api.botSelfHeal(profile: prof, maxClicks: 2);
      if (mounted) {
        final acts = (res['actions_taken'] as List? ?? []).length;
        setState(() {
          selfHealResult = res;
          notice = res['ok'] == true
              ? '安全自愈完成：执行 $acts 次恢复点击 · 处理后界面 ${screenPageLabel('${res['page_after'] ?? ''}')}'
              : '安全自愈未生效：${res['error'] ?? res['note'] ?? res}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => notice = '安全自愈失败：$e');
    } finally {
      if (mounted) setState(() => permBusy = false);
    }
  }

  Future<void> recognizeLocalScreenshot() async {
    if (visionBusy) return;
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (picked == null || !mounted) return;
    final f = picked.files.single;
    if (f.size > 10 * 1024 * 1024) {
      setState(() => notice = '请选择小于 10 MB 的截图文件');
      return;
    }
    setState(() => visionBusy = true);
    try {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final res = await widget.api.visionRecognize(imageBase64: base64Encode(bytes));
      if (!mounted) return;
      setState(() {
        localVisionResult = res;
        notice = '本地 OpenCV + OCR 联合识别完成（${f.name}）：${screenPageLabel('${res['page_guess'] ?? ''}')}'
            ' · ${ocrFusionModeLabel('${res['fusion_mode'] ?? ''}')}'
            ' · 耗时 ${res['elapsed_ms'] ?? '—'} ms';
      });
    } catch (e) {
      if (mounted) setState(() => notice = '联合识别失败：$e');
    } finally {
      if (mounted) setState(() => visionBusy = false);
    }
  }

  Future<void> detectLocalOcr() async {
    if (visionBusy) return;
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (picked == null || !mounted) return;
    final f = picked.files.single;
    if (f.size > 10 * 1024 * 1024) {
      setState(() => notice = '请选择小于 10 MB 的图片文件');
      return;
    }
    setState(() => visionBusy = true);
    try {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final res = await widget.api.ocrDetect(imageBase64: base64Encode(bytes));
      if (!mounted) return;
      setState(() {
        ocrDetectResult = res;
        notice = '本地 PP-OCRv6 全图检测完成（${f.name}）：识别到 ${res['count'] ?? (res['items'] as List? ?? []).length} 处文本'
            ' · 耗时 ${res['elapsed_ms'] ?? '—'} ms';
      });
    } catch (e) {
      if (mounted) setState(() => notice = 'OCR 全图检测失败：$e');
    } finally {
      if (mounted) setState(() => visionBusy = false);
    }
  }

  String _dur(dynamic seconds) {
    if (seconds is! num || !seconds.isFinite) return '—';
    final s = seconds.round().clamp(0, 999999);
    if (s < 60) return '${s}秒';
    final m = s ~/ 60;
    if (m < 60) return '${m}分${s % 60}秒';
    return '${m ~/ 60}时${m % 60}分';
  }

  @override
  Widget build(BuildContext context) {
    const tabs = ['训练飞轮 · CfC', '本地视觉 · OCR', '新界面发现', '安全策略与探索', '新任务注册', '混合决策与归档', '协同进化 · 更新'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (int i = 0; i < tabs.length; i++)
                ChoiceChip(
                  label: Text(tabs[i]),
                  selected: section == i,
                  selectedColor: const Color(0x335EC8E8),
                  onSelected: (_) => setState(() => section = i),
                ),
              IconButton(
                tooltip: '刷新自动学习数据',
                onPressed: loading ? null : refreshAll,
                icon: loading
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '自动学习闭环（Tomoe AI 阶段一～六 + 本地 PP-OCRv6/OpenCV 融合引擎）：全程默认只读与人工门控，支持勾选贡献训练数据与一键拉取官方模型迭代。',
            style: TextStyle(fontSize: 12, color: Colors.white54),
          ),
          if (notice.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0x225EC8E8),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0x445EC8E8)),
              ),
              child: SelectableText(notice, style: const TextStyle(fontSize: 12, color: Colors.white)),
            ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (section) {
              0 => _buildFlywheel(),
              1 => _buildVisionOcr(),
              2 => _buildDiscovery(),
              3 => _buildExploration(),
              4 => _buildLearnedTasks(),
              5 => _buildHybrid(),
              _ => _buildContributionAndUpdates(),
            },
          ),
        ],
      ),
    );
  }

  Widget _kv(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 3),
            Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          ],
        ),
      );

  Widget _buildFlywheel() {
    final s = trainStatus;
    final cur = s['current'] is Map ? Map<String, dynamic>.from(s['current']) : <String, dynamic>{};
    final recent = (s['recent'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final progress = (s['progress'] is num) ? (s['progress'] as num).toDouble().clamp(0.0, 1.0) : 0.0;
    final alive = s['alive'] == true;
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('液态神经网络 CfC 训练飞轮', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: alive ? const Color(0x333DDC97) : Colors.white10,
                      label: Text('${s['state_label'] ?? (s.isEmpty ? '未连接' : '未知')}'),
                    ),
                    const Spacer(),
                    Text(
                      alive ? '进程 PID ${s['pid'] ?? '—'} · 心跳 ${s['heartbeat_age_seconds'] ?? '—'} 秒前' : '训练进程未运行',
                      style: const TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress, minHeight: 6, color: sceneAccent, backgroundColor: Colors.white12),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('训练轮次', s['cycle'] != null ? '#${s['cycle']}' : '—'),
                    _kv('当前阶段', '${s['phase_label'] ?? '—'}'),
                    _kv('本轮耗时 / 距下轮', s['state'] == 'running' ? _dur(s['elapsed_seconds']) : _dur(s['next_in_seconds'])),
                    _kv('最近耗时', _dur(s['last_seconds'])),
                    _kv('快照', '${s['snapshot'] ?? '—'}'),
                  ],
                ),
                if ('${s['note'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('说明：${s['note']}', style: const TextStyle(fontSize: 12, color: Colors.amberAccent)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (acceptanceReport['summary'] is Map || teacherScope['acceptance_summary'] is Map) ...[
          Builder(
            builder: (_) {
              final sum = Map<String, dynamic>.from(
                (acceptanceReport['summary'] is Map
                    ? acceptanceReport['summary']
                    : teacherScope['acceptance_summary']) as Map,
              );
              final grades = sum['grades'] is Map ? Map<String, dynamic>.from(sum['grades'] as Map) : const <String, dynamic>{};
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('43 任务 Liquid CfC 小模型验收总览', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          if ('${acceptanceReport['generated_at'] ?? ''}'.isNotEmpty)
                            Text(
                              '报告生成：${acceptanceReport['generated_at']}',
                              style: const TextStyle(fontSize: 11.5, color: Colors.white54),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          _kv('验收通过', '${sum['passed_count'] ?? '—'} / ${sum['total_runnable'] ?? '—'}'),
                          _kv('实机轨迹 / 带教蒸馏', '${sum['real_log_models'] ?? '—'} / ${sum['teacher_distilled_models'] ?? '—'}'),
                          _kv('宏平均 Top-1', formatPercent(sum['macro_top1'])),
                          _kv('高置信精确率', formatPercent(sum['macro_precision_at_conf'])),
                          _kv('安全违规', '${sum['safety_violations'] ?? 0}'),
                        ],
                      ),
                      if (grades.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in grades.entries)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text('${cfcGradeLabel(entry.key)}：${entry.value} 项'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('当前线上动作模型指标（shadow-only 门禁保护）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('版本 / 动作标签数', 'v${cur['version'] ?? modelInfo['version'] ?? '—'} · ${cur['n_labels'] ?? modelInfo['n_labels'] ?? '—'} 类'),
                    _kv('Top-1 准确率', formatPercent(cur['top1'] ?? (modelInfo['metrics'] as Map?)?['top1'])),
                    _kv('宏平均 Top-1', formatPercent(cur['macro_top1'])),
                    _kv('高置信精确率', formatPercent(cur['precision_at_conf'])),
                    _kv('高置信覆盖率', formatPercent(cur['coverage_at_conf'])),
                    _kv('门禁认证', cur['certified'] == true ? '已认证' : '未认证 / 观察中'),
                  ],
                ),
                if (recent.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('最近训练轮次', style: TextStyle(fontSize: 12, color: Colors.white60)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in recent.reversed.take(8))
                        Chip(
                          label: Text(
                            '#${r['cycle']} · ${r['decision'] == 'promote' ? '已发布' : r['decision'] == 'would_promote' ? '可发布' : '保留当前'}'
                            ' · Top1 ${formatPercent(r['top1'])}',
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVisionOcr() {
    final oh = ocrHealth;
    final ok = oh['ok'] == true;
    final loaded = oh['loaded'] == true;
    final no22268 = oh['uses_oas_22268'] == false || ok;
    final cache = oh['cache'] is Map ? Map<String, dynamic>.from(oh['cache'] as Map) : const <String, dynamic>{};
    final stats = oh['stats'] is Map ? Map<String, dynamic>.from(oh['stats'] as Map) : const <String, dynamic>{};
    final activeRec = localVisionResult ?? screenResult;
    final cvDiag = activeRec?['cv_diagnostics'] is Map
        ? Map<String, dynamic>.from(activeRec!['cv_diagnostics'] as Map)
        : const <String, dynamic>{};
    final ocrSignals = activeRec?['ocr_signals'] is Map
        ? Map<String, dynamic>.from(activeRec!['ocr_signals'] as Map)
        : const <String, dynamic>{};
    final anchors = (activeRec?['matched_anchors'] as List? ?? []).whereType<Map>().toList();
    final safeBtns = (activeRec?['visible_safe_buttons'] as List? ?? []).whereType<Map>().toList();
    final ocrClicks = (activeRec?['ocr_clickable_elements'] as List? ?? []).whereType<Map>().toList();
    final compSignals = (ocrSignals['completion_signals'] as List? ?? []).whereType<Map>().toList();
    final ocrItems = (ocrDetectResult?['items'] as List? ?? activeRec?['ocr_items'] as List? ?? [])
        .whereType<Map>()
        .toList();

    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('本地集成 ONNX PP-OCRv6 + OpenCV 融合引擎', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: ok ? const Color(0x333DDC97) : Colors.white10,
                      label: Text(ok ? (loaded ? '已就绪 · 已预热' : '已就绪 · 按需加载') : '未连接 / 旧版控制端'),
                    ),
                    if (no22268)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Color(0x2A5EC8E8),
                        label: Text('独立本地视觉引擎'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('视觉引擎', '${oh['engine'] ?? '—'}'),
                    _kv('OCR 模型版本', '${oh['ocr_version'] ?? '—'}'),
                    _kv('OpenCV 版本', '${oh['opencv_version'] ?? '—'}'),
                    _kv('字库规模', oh['dict_size'] != null ? '${oh['dict_size']} 字' : '—'),
                    _kv('线程数 / 限边', '${oh['threads'] ?? '—'} / ${oh['det_limit_side_len'] ?? '—'}'),
                    _kv('缓存命中 / 未中', '${cache['hits'] ?? 0} / ${cache['misses'] ?? 0}'),
                    if (stats.isNotEmpty)
                      _kv(
                        '调用统计',
                        '单行 ${stats['single_line_calls'] ?? 0} · 检测 ${stats['detect_calls'] ?? 0}',
                      ),
                  ],
                ),
                if ('${oh['error'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('引擎提示：${oh['error']}', style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('OpenCV + OCR 联合识别检验（只读，不派发设备点击）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                const Text(
                  '可上传任意本地游戏截图调用 :22271 的 /tomoe-ai/vision/recognize 或 /tomoe-ai/ocr/detect 验证页面、弹窗、红点与文字识别效果。',
                  style: TextStyle(fontSize: 12, color: Colors.white54),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: visionBusy ? null : recognizeLocalScreenshot,
                      icon: const Icon(Icons.document_scanner_outlined, size: 17),
                      label: const Text('上传截图联合识别（OpenCV + OCR）'),
                    ),
                    OutlinedButton.icon(
                      onPressed: visionBusy ? null : detectLocalOcr,
                      icon: const Icon(Icons.text_fields_rounded, size: 17),
                      label: const Text('上传截图全文 OCR 检测'),
                    ),
                    DropdownButton<String>(
                      value: _inspectProfileOptions.contains(_effectiveInspectProfile)
                          ? _effectiveInspectProfile
                          : null,
                      hint: const Text('未检测到窗口', style: TextStyle(fontSize: 12, color: Colors.white54)),
                      isDense: true,
                      items: [
                        for (final p in _inspectProfileOptions)
                          DropdownMenuItem(value: p, child: Text('窗口：$p', style: const TextStyle(fontSize: 12))),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => selectedInspectProfile = v);
                      },
                    ),
                    OutlinedButton.icon(
                      onPressed: permBusy || botPerms['screenshot_vision'] != true || _effectiveInspectProfile.isEmpty
                          ? null
                          : inspectCurrentScreen,
                      icon: const Icon(Icons.visibility_outlined, size: 17),
                      label: Text(
                        _effectiveInspectProfile.isEmpty
                            ? '实时真机只读识图（未检测到窗口）'
                            : '实时真机只读识图（$_effectiveInspectProfile）',
                      ),
                    ),
                    if (visionBusy || permBusy)
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ],
                ),
                if (activeRec != null) ...[
                  const Divider(height: 22),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _kv('识别界面', screenPageLabel('${activeRec['page_guess'] ?? ''}')),
                      _kv('融合模式', ocrFusionModeLabel('${activeRec['fusion_mode'] ?? ''}')),
                      _kv('综合置信度', formatPercent(activeRec['confidence'])),
                      _kv('识别耗时', activeRec['elapsed_ms'] != null ? '${activeRec['elapsed_ms']} ms' : '—'),
                      _kv('OpenCV 锚点 / 安全按钮', '${anchors.length} / ${safeBtns.length}'),
                      _kv('OCR 可点击项 / 红点', '${ocrClicks.length} / ${(cvDiag['red_dots'] as List? ?? []).length}'),
                    ],
                  ),
                  if (cvDiag.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'OpenCV 画面诊断：平均亮度 ${cvDiag['luma_mean'] ?? '—'} · 清晰度 ${cvDiag['sharpness_laplacian'] ?? '—'}'
                      ' · 弹窗遮罩提示 ${cvDiag['modal_overlay_hint'] == true ? '是' : '否'}'
                      ' · 暗屏/加载 ${cvDiag['is_dark_or_loading'] == true ? '是' : '否'}',
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ],
                  if (anchors.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '命中锚点：${anchors.take(6).map((a) => '${a['asset']}(${formatPercent(a['score'])}${a['dimmed'] == true ? '·变暗' : ''})').join('、')}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF9DF0C7)),
                    ),
                  ],
                  if (safeBtns.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '可见安全按钮：${safeBtns.take(6).map((b) => '${b['label']}(${formatPercent(b['score'])})').join('、')}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF91E6DF)),
                    ),
                  ],
                  if (ocrClicks.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'OCR 识别可点文案：${ocrClicks.take(8).map((e) => '${e['text']}[${e['tag']}]').join('、')}',
                      style: const TextStyle(fontSize: 12, color: Colors.amberAccent),
                    ),
                  ],
                  if (compSignals.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'OCR 终态/任务信号：${compSignals.take(6).map((s) => '${s['reason']}(${s['text']})').join('、')}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF3DDC97)),
                    ),
                  ],
                  if ('${activeRec['ocr_text_summary'] ?? ''}'.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      'OCR 文字摘要：${activeRec['ocr_text_summary']}',
                      style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.45),
                    ),
                  ],
                ],
                if (ocrItems.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('OCR 文本检测明细（显示前 ${ocrItems.length > 20 ? 20 : ocrItems.length} / ${ocrItems.length} 条）',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final it in ocrItems.take(20))
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${it['ocr_text'] ?? it['text'] ?? ''} (${formatPercent(it['score'])})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDiscovery() {
    const filters = [
      ('all', '全部'),
      ('pending', '待确认'),
      ('confirmed', '已确认'),
      ('rejected', '已忽略'),
      ('observed', '已知观测'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: observeScreenshot,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('上传截图做只读 OOD 检测'),
            ),
            for (final (key, label) in filters)
              ChoiceChip(
                label: Text(label),
                selected: candidateFilter == key,
                onSelected: (_) {
                  setState(() => candidateFilter = key);
                  refreshAll();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: candidates.isEmpty
              ? const Center(child: Text('当前筛选下暂无新界面候选。可上传游戏截图做只读检测。', style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: candidates.length,
                  itemBuilder: (_, i) {
                    final r = candidates[i];
                    final sha8 = '${r['id'] ?? ''}';
                    final st = '${r['status'] ?? ''}';
                    final src = r['source'] == 'vision' ? '视觉服务 25071' : '启发式兜底';
                    return Card(
                      child: ListTile(
                        title: Text(
                          '候选 $sha8 · ${discoveryStatusLabel(st)}${r['label'] != null ? ' · 标签 ${r['label']}' : ''}',
                        ),
                        subtitle: Text(
                          '来源：$src · 猜测页：${r['page'] ?? '未知'} · 置信度：${r['confidence'] ?? '—'} · OOD：${r['ood'] == true ? '是' : '否'}\n'
                          '原因：${r['reason'] ?? '无'} · 说明：${r['detail'] ?? '无'} · 时间：${r['observed_at'] ?? ''}',
                        ),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () => confirmCandidate(r),
                              child: const Text('确认打标'),
                            ),
                            TextButton(
                              onPressed: st == 'rejected' ? null : () => rejectCandidate(sha8),
                              child: const Text('忽略'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildExploration() {
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('动作安全策略测试（fail-closed 护栏：充值 / 购买 / 抽卡 / 分解一律拦截）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: policyTarget,
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: Color(0x14FFFFFF),
                          hintText: '输入动作标识，例如 I_AREA_BOSS、I_S_BUY_UP、I_SUMMON',
                        ),
                        onSubmitted: (_) => checkPolicy(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => checkPolicy(), child: const Text('检测策略')),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sample in const ['I_AREA_BOSS', 'UI_UI_BACK_YELLOW', 'I_S_BUY_UP', 'I_SUMMON', 'UNKNOWN_X'])
                      ActionChip(label: Text(sample), onPressed: () => checkPolicy(sample)),
                  ],
                ),
                if (policyResult != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '判定：${policyClassLabel('${policyResult!['class'] ?? ''}')}'
                    ' · 安全放行：${policyResult!['safe'] == true ? '是' : '否'}'
                    '${policyResult!['deny_reason'] != null ? ' · 拦截类别：${policyReasonLabel('${policyResult!['deny_reason']}')}' : ''}'
                    '${policyResult!['allow_category'] != null ? ' · 放行类别：${policyReasonLabel('${policyResult!['allow_category']}')}' : ''}',
                    style: TextStyle(
                      fontSize: 13,
                      color: policyResult!['class'] == 'deny'
                          ? Colors.redAccent
                          : policyResult!['safe'] == true
                              ? const Color(0xFF3DDC97)
                              : Colors.amberAccent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('已确认新界面采集引导（${guideRows.length} 项 · 仅线索不触发设备）', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (guideRows.isEmpty)
                  const Text('暂无已确认的新界面采集引导；可在「新界面发现」确认候选后生成。', style: TextStyle(fontSize: 12, color: Colors.white54))
                else
                  for (final g in guideRows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${g['label'] ?? g['sha8']}（${g['sha8']}）'),
                      subtitle: Text('${g['detail'] ?? '无补充说明'} · 需要受控采集'),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('只读安全轨迹审计（${trajectories.length} 条）', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (trajectories.isEmpty)
                  const Text('暂无已构建的只读探索轨迹。', style: TextStyle(fontSize: 12, color: Colors.white54))
                else
                  for (final t in trajectories.reversed.take(20))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${t['task'] ?? ''} · 轨迹 ${t['id'] ?? ''}'),
                      subtitle: Text(
                        '总步数 ${t['step_count'] ?? 0} · 安全步数 ${t['safe_step_count'] ?? 0}'
                        ' · 拦截 ${(t['rejected'] as List? ?? []).length} 步'
                        ' · ${t['execution_dispatched'] == false ? '未派发设备输入' : ''}',
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLearnedTasks() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: registerNewTask,
              icon: const Icon(Icons.add_task, size: 18),
              label: const Text('注册新任务（confirm 门控）'),
            ),
            const Text(
              '已注册任务默认门禁 NO_DATA，autotrain（tasks="all"）有成功轨迹后自动纳入 CfC 训练。',
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: learnedList.isEmpty
              ? const Center(child: Text('台账中暂无新注册任务。', style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: learnedList.length,
                  itemBuilder: (_, i) {
                    final t = learnedList[i];
                    final id = '${t['id'] ?? ''}';
                    final boot = t['bootstrap'] is Map ? t['bootstrap'] as Map : null;
                    return Card(
                      child: ListTile(
                        title: Text('${t['name'] ?? id}（$id）'),
                        subtitle: Text(
                          '状态：${t['status'] ?? 'registered'} · 注册时间：${t['registered_at'] ?? '—'}\n'
                          'Bootstrap：${boot != null ? '已准备快照 ${boot['snapshot'] ?? boot['trajectory']}' : '尚未准备快照'}',
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => bootstrapTask(id),
                          child: const Text('准备快照'),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildHybrid() {
    final llm = hybridPolicy['llm'] is Map ? Map<String, dynamic>.from(hybridPolicy['llm']) : <String, dynamic>{};
    final activeProvider = '${llmConfigData['provider'] ?? llm['provider'] ?? 'kilo'}';
    final activeBaseUrl = '${llmConfigData['base_url'] ?? llm['base_url'] ?? '—'}';
    final activeAgentModel = '${llmConfigData['agent_model'] ?? llm['agent_model'] ?? llmConfigData['model'] ?? '—'}';
    final activeTeacherModel = '${llmConfigData['teacher_model'] ?? llm['teacher_model'] ?? llmConfigData['model'] ?? '—'}';
    final distillJobs = (distillData['jobs'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final recWeak = (distillData['recommended_weak_tasks'] as List? ?? []).map((e) => '$e').toList();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('外部大模型 API 引擎（工具干活 · 带教液态小模型）', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    OutlinedButton.icon(
                      onPressed: llmTestBusy ? null : _quickTestLlmApi,
                      icon: llmTestBusy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.science_outlined, size: 16),
                      label: const Text('一键体检 API'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _openApiSettingsFromLearning,
                      icon: const Icon(Icons.api, size: 16),
                      label: const Text('配置 / 更换 API'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('API 供应商', activeProvider == 'openai' ? 'OpenAI 兼容 API' : activeProvider),
                    _kv('接口地址', activeBaseUrl),
                    _kv('干活代理模型', activeAgentModel),
                    _kv('带教小模型 Teacher', activeTeacherModel),
                    _kv('工具干活模式', (llmConfigData['agent_tools_enabled'] != false) ? '已开启（13 项工具）' : '已关闭'),
                  ],
                ),
                if (llmQuickTestResult != null) ...[
                  const Divider(height: 16),
                  Text(
                    '最近体检：对话 ${llmQuickTestResult!['chat_ok'] == true ? '✓' : '✗'}'
                    ' · 工具干活 ${llmQuickTestResult!['tools_ok'] == true ? '✓' : '✗'}'
                    ' · 带教选动作 ${llmQuickTestResult!['teacher_json_ok'] == true ? '✓ (${llmQuickTestResult!['teacher_selected']})' : '✗'}'
                    ' · 总耗时 ${llmQuickTestResult!['total_latency_ms'] ?? 0} ms',
                    style: TextStyle(
                      fontSize: 12,
                      color: llmQuickTestResult!['ok'] == true ? const Color(0xFF3DDC97) : Colors.orangeAccent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('三级混合执行决策规则（阶段六）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('一层 · 本地小模型', '置信度 ≥ ${hybridPolicy['local_confidence_threshold'] ?? 0.7} + 已学过 + 画面可点'),
                    _kv('二层 · 大模型 API 带教', '当前 $activeTeacherModel · 仅选离散候选 · 禁止坐标 · 禁代理直连（${llm['proxy'] ?? 'disabled'}）· 限流自动换模'),
                    _kv('三层 · 人工接管', '选不出或无安全候选即停下等人（${hybridTierLabel('${llm['on_no_selection'] ?? 'stop_wait_human'}')}）'),
                    _kv('回灌归档规则', learningPolicy['archive_only_success'] == false ? '未启用' : '仅成功步骤标准归档 · 失败不记 · 坐标只取本地模板'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('API 大模型带教蒸馏 → 训练液态小模型（Liquid CfC · 离线不碰模拟器）', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    OutlinedButton.icon(
                      onPressed: distillBusy ? null : () => _startTeacherDistill(useAutoWeak: true),
                      icon: const Icon(Icons.auto_fix_high, size: 16),
                      label: const Text('自动强化薄弱任务'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: distillBusy ? null : () => _startTeacherDistill(useAutoWeak: false),
                      icon: distillBusy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.school_outlined, size: 16),
                      label: const Text('启动带教蒸馏训练'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '推荐优先强化的薄弱/缺数据任务：${recWeak.isNotEmpty ? recWeak.join('、') : '加载中…'}。'
                  '启动后将由当前配置的大模型 API（$activeTeacherModel）审查动作链，生成教学轨迹并训练 Liquid CfC 小模型权重。',
                  style: const TextStyle(fontSize: 12, color: Colors.white60, height: 1.45),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: distillTasksCtrl,
                        decoration: const InputDecoration(
                          labelText: '带教任务列表（英文任务 ID，逗号分隔；留空自动挑薄弱任务）',
                          hintText: 'FallenSun, EternitySea, Orochi',
                          filled: true,
                          fillColor: Color(0x14FFFFFF),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    DropdownButton<int>(
                      value: distillEpochs,
                      items: const [
                        DropdownMenuItem(value: 8, child: Text('8 轮（快速）')),
                        DropdownMenuItem(value: 12, child: Text('12 轮（均衡）')),
                        DropdownMenuItem(value: 16, child: Text('16 轮（精细）')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => distillEpochs = v);
                      },
                    ),
                    const SizedBox(width: 8),
                    Checkbox(
                      value: distillConsultLlm,
                      onChanged: (v) => setState(() => distillConsultLlm = v ?? true),
                    ),
                    const Text('API 大模型逐项审查', style: TextStyle(fontSize: 12)),
                  ],
                ),
                if (distillJobs.isNotEmpty) ...[
                  const Divider(height: 16),
                  for (final job in distillJobs.take(3))
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '作业 ${job['id']} · 状态：${job['status']} · 任务：${(job['tasks'] as List? ?? []).join('、')} · 耗时 ${job['elapsed_s'] ?? 0}s',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: job['status'] == 'done'
                                  ? const Color(0xFF3DDC97)
                                  : job['status'] == 'running'
                                      ? const Color(0xFF5EC8E8)
                                      : Colors.orangeAccent,
                            ),
                          ),
                          if ('${job['tail'] ?? ''}'.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            SelectableText(
                              '${job['tail']}',
                              style: const TextStyle(fontFamily: 'Consolas', fontSize: 11, color: Colors.white70, height: 1.4),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('实时识图与遇卡自愈权限（/tomoe-ai/bot/permissions）', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    OutlinedButton.icon(
                      onPressed: permBusy || botPerms['screenshot_vision'] != true ? null : inspectCurrentScreen,
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('只读识图检测画面'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: permBusy ||
                              botPerms['screenshot_vision'] != true ||
                              botPerms['direct_game_op'] != true
                          ? null
                          : runSafeSelfHeal,
                      icon: const Icon(Icons.healing_outlined, size: 16),
                      label: const Text('执行安全自愈'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${botPerms['safety_boundary'] ?? 'action_policy fail-closed（永久禁止充值/购买/抽卡/分解/切号及限时活动/六道之门）'}',
                  style: const TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('实时截图与画面识别（screenshot_vision）', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('仅只读截屏并使用本地 OpenCV + PP-OCRv6 联合识别页面与按钮，不点击设备', style: TextStyle(fontSize: 11.5)),
                  value: botPerms['screenshot_vision'] == true,
                  onChanged: permBusy ? null : (v) => updateBotPermission(screenshotVision: v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('安全围栏内直接操作（direct_game_op）', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('允许在单设备锁保护下执行有界安全恢复点击（默认关闭）', style: TextStyle(fontSize: 11.5)),
                  value: botPerms['direct_game_op'] == true,
                  onChanged: permBusy ? null : (v) => updateBotPermission(directGameOp: v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('队列遇卡自动自愈重试（auto_self_heal）', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('自动跑队列遇非超时异常或未回庭院时最多自动安全重试 1 次', style: TextStyle(fontSize: 11.5)),
                  value: botPerms['auto_self_heal'] == true,
                  onChanged: permBusy ? null : (v) => updateBotPermission(autoSelfHeal: v),
                ),
                if (screenResult != null) ...[
                  const Divider(height: 16),
                  Text(
                    '最近只读识图：${screenPageLabel('${screenResult!['page_guess'] ?? ''}')}'
                    ' · ${ocrFusionModeLabel('${screenResult!['fusion_mode'] ?? ''}')}'
                    '${screenResult!['confidence'] is num ? '（${formatPercent(screenResult!['confidence'])}）' : ''}'
                    ' · 命中锚点 ${(screenResult!['matched_anchors'] as List? ?? []).length} 个'
                    ' · 安全按钮 ${(screenResult!['visible_safe_buttons'] as List? ?? []).length} 个'
                    '${screenResult!['elapsed_ms'] != null ? ' · ${screenResult!['elapsed_ms']} ms' : ''}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF91E6DF)),
                  ),
                  if ('${screenResult!['ocr_text_summary'] ?? ''}'.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'OCR 摘要：${screenResult!['ocr_text_summary']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                      ),
                    ),
                ],
                if (selfHealResult != null) ...[
                  const Divider(height: 14),
                  Text(
                    '最近安全自愈：${selfHealResult!['ok'] == true ? '已执行' : '未生效'}'
                    ' · 动作 ${(selfHealResult!['actions_taken'] as List? ?? []).length} 次'
                    ' · 恢复后界面 ${screenPageLabel('${selfHealResult!['page_after'] ?? ''}')}'
                    '${selfHealResult!['note'] != null ? ' · ${selfHealResult!['note']}' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      color: selfHealResult!['ok'] == true ? const Color(0xFF3DDC97) : Colors.orangeAccent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('混合带教决策测试（接口 /tomoe-ai/hybrid/decide，可勾选调用真实大模型 API 带教选动作，不碰设备）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 200,
                      child: TextField(
                        controller: simPage,
                        decoration: const InputDecoration(labelText: '模拟页面', filled: true, fillColor: Color(0x14FFFFFF)),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: TextField(
                        controller: simTask,
                        decoration: const InputDecoration(labelText: '模拟任务', filled: true, fillColor: Color(0x14FFFFFF)),
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: simPred,
                        decoration: const InputDecoration(labelText: '小模型预测动作（可空）', filled: true, fillColor: Color(0x14FFFFFF)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('本地置信度 ${simConf.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: simConf,
                        min: 0,
                        max: 1,
                        divisions: 20,
                        onChanged: (v) => setState(() => simConf = v),
                      ),
                    ),
                    Checkbox(value: simLearned, onChanged: (v) => setState(() => simLearned = v ?? false)),
                    const Text('该动作已学过', style: TextStyle(fontSize: 12)),
                    const SizedBox(width: 8),
                    Checkbox(value: simUseLlm, onChanged: (v) => setState(() => simUseLlm = v ?? false)),
                    const Text('调用真实大模型 API 带教', style: TextStyle(fontSize: 12, color: Color(0xFF91E6DF))),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: simBusy ? null : runHybridSimulation,
                      child: Text(simBusy ? '研判中…' : (simUseLlm ? '调用 API 带教选动作' : '模拟决策')),
                    ),
                  ],
                ),
                if (simResult != null) ...[
                  const Divider(height: 20),
                  Text(
                    '命中层级：${hybridTierLabel('${simResult!['tier'] ?? ''}')}\n'
                    '推荐离散动作：${simResult!['action'] ?? '无（停下等待人工）'}\n'
                    '${simResult!['used_model'] != null ? '带教模型：${simResult!['used_model']}\n' : ''}'
                    '原因：${simResult!['reason'] ?? '—'} · 派发设备输入：${simResult!['execution_dispatched'] == true ? '是' : '否（只读研判）'}\n'
                    '安全候选集合（${(simResult!['candidates'] as List? ?? []).length}）：${(simResult!['candidates'] as List? ?? []).join('、')}',
                    style: const TextStyle(fontSize: 13, height: 1.55),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  Future<void> _saveContribution({
    bool? enabled,
    bool? shareTrainingData,
    bool? shareModelIterations,
    bool? autoSync,
    bool saveEndpoints = false,
  }) async {
    if (contribBusy) return;
    setState(() => contribBusy = true);
    try {
      final res = await widget.api.setContributionConfig(
        enabled: enabled,
        shareTrainingData: shareTrainingData,
        shareModelIterations: shareModelIterations,
        autoSync: autoSync,
        hubUrl: saveEndpoints ? hubUrlCtrl.text.trim() : null,
        updateManifestUrl: saveEndpoints ? manifestUrlCtrl.text.trim() : null,
        uploadKey: saveEndpoints ? uploadKeyCtrl.text.trim() : null,
        consentSource: 'tomoe_bot_checkbox',
      );
      if (!mounted) return;
      setState(() => notice = '${res['message'] ?? '已保存协同优化设置'}');
      await refreshAll(preserveNotice: true);
    } catch (e) {
      if (mounted) setState(() => notice = '保存协同设置失败：$e');
    } finally {
      if (mounted) setState(() => contribBusy = false);
    }
  }

  Future<void> _previewContribution() async {
    if (contribBusy) return;
    setState(() => contribBusy = true);
    try {
      final res = await widget.api.contributionPreview();
      if (!mounted) return;
      setState(() {
        contribPreview = res;
        notice = '待上传扫描完成：脱敏训练数据 ${res['training_data_count'] ?? 0} 份 · '
            '本地迭代模型 ${res['model_iteration_count'] ?? 0} 份 · 合计 ${res['total_mb'] ?? 0} MB';
      });
    } catch (e) {
      if (mounted) setState(() => notice = '预览失败：$e');
    } finally {
      if (mounted) setState(() => contribBusy = false);
    }
  }

  Future<void> _ensureDefaultEndpointsOnBackend() async {
    final cCfg = contribData['config'] is Map ? Map<String, dynamic>.from(contribData['config']) : const <String, dynamic>{};
    final srvHub = '${cCfg['hub_url'] ?? ''}'.trim();
    final srvManifest = '${cCfg['update_manifest_url'] ?? ''}'.trim();
    final effHub = hubUrlCtrl.text.trim().isNotEmpty ? hubUrlCtrl.text.trim() : kDefaultTomoeHubUrl;
    final effManifest = manifestUrlCtrl.text.trim().isNotEmpty ? manifestUrlCtrl.text.trim() : kDefaultTomoeManifestUrl;
    if (hubUrlCtrl.text.trim().isEmpty) hubUrlCtrl.text = effHub;
    if (manifestUrlCtrl.text.trim().isEmpty) manifestUrlCtrl.text = effManifest;
    if (srvHub.isEmpty || srvManifest.isEmpty) {
      try {
        await widget.api.setContributionConfig(
          hubUrl: srvHub.isEmpty ? effHub : null,
          updateManifestUrl: srvManifest.isEmpty ? effManifest : null,
          consentSource: 'tomoe_bot_default_endpoint',
        );
      } catch (_) {}
    }
  }

  Future<void> _restoreDefaultEndpoints() async {
    hubUrlCtrl.text = kDefaultTomoeHubUrl;
    manifestUrlCtrl.text = kDefaultTomoeManifestUrl;
    await _saveContribution(saveEndpoints: true);
  }

  Future<void> _syncContributionNow({bool exportOnly = false}) async {
    if (contribBusy) return;
    setState(() => contribBusy = true);
    try {
      if (!exportOnly) {
        await _ensureDefaultEndpointsOnBackend();
      }
      final res = await widget.api.contributionSync(exportOnly: exportOnly);
      if (!mounted) return;
      setState(() {
        notice = res['message']?.toString().isNotEmpty == true
            ? '${res['message']}'
            : '协同同步完成（${res['status']}）：已上传 ${res['uploaded_files'] ?? 0} 个文件';
      });
      await refreshAll(preserveNotice: true);
    } catch (e) {
      if (mounted) setState(() => notice = '同步未完成：$e');
    } finally {
      if (mounted) setState(() => contribBusy = false);
    }
  }

  Future<void> _checkOfficialUpdate() async {
    if (updateBusy) return;
    setState(() => updateBusy = true);
    try {
      await _ensureDefaultEndpointsOnBackend();
      final explicitUrl = manifestUrlCtrl.text.trim();
      final useExplicit = explicitUrl.isNotEmpty && explicitUrl != kDefaultTomoeManifestUrl;
      final res = await widget.api.checkUpdate(manifestUrl: useExplicit ? explicitUrl : null);
      if (!mounted) return;
      final hasUp = res['has_update'] == true;
      final latest = res['latest'] is Map ? Map<String, dynamic>.from(res['latest']) : null;
      setState(() {
        updateCheckResult = res;
        notice = hasUp && latest != null
            ? '发现官方新版本 v${latest['version']}（${latest['size_mb'] ?? 0} MB）：${latest['notes'] ?? ''}'
            : '${res['message'] ?? res['error'] ?? '当前已是最新版本'}';
      });
    } catch (e) {
      if (mounted) setState(() => notice = '检查更新失败：$e');
    } finally {
      if (mounted) setState(() => updateBusy = false);
    }
  }

  Future<void> _applyOfficialUpdate() async {
    if (updateBusy) return;
    final latest = updateCheckResult?['latest'] is Map
        ? Map<String, dynamic>.from(updateCheckResult!['latest'])
        : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('确认拉取并应用更新${latest != null ? ' v${latest['version']}' : ''}'),
        content: const Text(
          '将下载官方更新包并校验 SHA256，自动备份当前旧版（支持一键回滚），'
          '不会覆盖你的模拟器配置、勾选设置或大模型密钥。若包含引擎/客户端二进制更新，将于下次重启自动切换。是否继续？',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认拉取更新')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      updateBusy = true;
      updateProgressData = {'running': true, 'stage': 'starting', 'percent': 0.0, 'message': '正在连接官方更新源…'};
      notice = '正在准备下载官方更新…';
    });
    try {
      await _ensureDefaultEndpointsOnBackend();
      final explicitUrl = manifestUrlCtrl.text.trim();
      final useExplicit = explicitUrl.isNotEmpty && explicitUrl != kDefaultTomoeManifestUrl;
      Map<String, dynamic> res;
      bool usedAsync = false;
      try {
        final asyncRes = await widget.api.applyUpdateAsync(
          confirm: true,
          manifestUrl: useExplicit ? explicitUrl : null,
        );
        usedAsync = asyncRes['started'] == true || asyncRes['already_running'] == true;
      } catch (e) {
        final msg = '$e';
        if (!msg.contains('HTTP 404') && !msg.contains('HTTP 405')) rethrow;
      }
      if (usedAsync) {
        final deadline = DateTime.now().add(const Duration(minutes: 15));
        Map<String, dynamic>? finalResult;
        while (DateTime.now().isBefore(deadline)) {
          await Future.delayed(const Duration(milliseconds: 800));
          if (!mounted) return;
          final prog = await widget.api.updateProgress();
          if (!mounted) return;
          final stage = '${prog['stage'] ?? ''}';
          final running = prog['running'] == true;
          setState(() {
            updateProgressData = prog;
            if ('${prog['message'] ?? ''}'.trim().isNotEmpty) {
              notice = '${prog['message']}';
            }
          });
          if (!running && stage == 'done') {
            finalResult = prog['result'] is Map ? Map<String, dynamic>.from(prog['result']) : <String, dynamic>{};
            break;
          }
          if (!running && stage == 'error') {
            throw Exception('${prog['error'] ?? prog['message'] ?? '更新失败'}');
          }
        }
        if (finalResult == null) {
          throw TimeoutException('拉取更新超过 15 分钟仍未完成，请检查网络或代理后重试');
        }
        res = finalResult;
      } else {
        if (mounted) {
          setState(() => notice = '正在下载并校验官方更新包（旧版后端同步模式，请稍候）…');
        }
        res = await widget.api.applyUpdate(
          confirm: true,
          manifestUrl: useExplicit ? explicitUrl : null,
        );
      }
      if (!mounted) return;
      final restart = res['restart_required'] == true;
      setState(() {
        updateProgressData = null;
        notice = '已更新至 v${res['updated_to']}：即时生效 ${res['updated_live_count'] ?? 0} 项'
            '${restart ? '，待重启切换 ${res['staged_restart_count'] ?? 0} 项（重启 Tomoe AI 后完成）' : '（更新已写入，建议点击顶部「重启 Tomoe AI」立即加载最新引擎）'}';
      });
      await refreshAll(preserveNotice: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          updateProgressData = null;
          notice = '应用更新失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => updateBusy = false);
    }
  }

  Future<void> _rollbackOfficialUpdate() async {
    if (updateBusy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('确认回滚至上一版本？'),
        content: const Text('将从本地自动备份中恢复更新前的模型与文件。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确认回滚')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => updateBusy = true);
    try {
      final res = await widget.api.rollbackUpdate();
      if (!mounted) return;
      setState(() => notice = '回滚成功：已恢复 ${res['restored_files'] ?? 0} 个文件（版本 ${res['version'] ?? res['restored_from']}）');
      await refreshAll(preserveNotice: true);
    } catch (e) {
      if (mounted) setState(() => notice = '回滚失败：$e');
    } finally {
      if (mounted) setState(() => updateBusy = false);
    }
  }

  Widget _buildContributionAndUpdates() {
    final cfg = contribData['config'] is Map ? Map<String, dynamic>.from(contribData['config']) : <String, dynamic>{};
    final pending = contribData['pending'] is Map ? Map<String, dynamic>.from(contribData['pending']) : <String, dynamic>{};
    final installed = updateStatusData['installed'] is Map
        ? Map<String, dynamic>.from(updateStatusData['installed'])
        : (contribData['installed_version'] is Map
            ? Map<String, dynamic>.from(contribData['installed_version'])
            : <String, dynamic>{});
    final backups = (updateStatusData['backups'] as List? ?? []).map((e) => '$e').toList();
    final enabled = cfg['enabled'] == true;
    final shareData = cfg['share_training_data'] != false;
    final shareModels = cfg['share_model_iterations'] != false;
    final autoSync = cfg['auto_sync'] != false;
    final latest = updateCheckResult?['latest'] is Map
        ? Map<String, dynamic>.from(updateCheckResult!['latest'])
        : null;
    final hasUpdate = updateCheckResult?['has_update'] == true;

    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '数据与模型协同优化（用户自主勾选 · 上传至官方仓库迭代）',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: enabled ? const Color(0x333DDC97) : Colors.white10,
                      label: Text(enabled ? '已勾选同意' : '默认关闭（未上传）'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${contribData['privacy_notice'] ?? '默认关闭；仅在你主动勾选后才上传脱敏操作轨迹与本地训练的模型权重迭代，绝不上传账号、密码、API 密钥或本机路径。'}',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('我同意共享脱敏训练数据与本地模型迭代，用于优化 Tomoe AI 模型', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  subtitle: const Text('取消勾选后立即停止全部上传；重新勾选随时生效', style: TextStyle(fontSize: 11.5)),
                  value: enabled,
                  onChanged: contribBusy ? null : (v) => _saveContribution(enabled: v ?? false),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: Column(
                    children: [
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('共享脱敏操作轨迹与纠错样本（用于训练模型）', style: TextStyle(fontSize: 12.5)),
                        value: shareData,
                        onChanged: contribBusy ? null : (v) => _saveContribution(shareTrainingData: v ?? true),
                      ),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('共享本地微调/蒸馏迭代后的模型权重与门禁指标（上传至仓库汇总迭代）', style: TextStyle(fontSize: 12.5)),
                        value: shareModels,
                        onChanged: contribBusy ? null : (v) => _saveContribution(shareModelIterations: v ?? true),
                      ),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('训练迭代完成后自动后台同步', style: TextStyle(fontSize: 12.5)),
                        value: autoSync,
                        onChanged: contribBusy ? null : (v) => _saveContribution(autoSync: v ?? true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('匿名贡献 ID', '${cfg['client_id'] ?? '—'}'),
                    _kv(
                      '待同步轨迹',
                      pending['scanned'] == true ? '${pending['training_data_count'] ?? 0} 份' : '未扫描',
                    ),
                    _kv(
                      '待同步模型迭代',
                      pending['scanned'] == true ? '${pending['model_iteration_count'] ?? 0} 份' : '未扫描',
                    ),
                    _kv(
                      '最近同步',
                      '${contribSyncStatusLabel('${contribData['last_sync_status'] ?? 'idle'}')}'
                      '${contribData['last_sync_at'] != null ? ' · ${contribData['last_sync_at']}' : ''}',
                    ),
                  ],
                ),
                if ('${contribData['last_sync_error'] ?? ''}'.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '上次同步异常：${contribData['last_sync_error']}',
                    style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: hubUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: '仓库中转与更新服务地址（Hub URL）',
                          hintText: kDefaultTomoeHubUrl,
                          filled: true,
                          fillColor: Color(0x14FFFFFF),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: uploadKeyCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: '可选上传口令（若中转端开启）',
                          filled: true,
                          fillColor: Color(0x14FFFFFF),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: contribBusy ? null : () => _saveContribution(saveEndpoints: true),
                      child: const Text('保存地址'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: contribBusy ? null : _restoreDefaultEndpoints,
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: manifestUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: '可选静态更新清单地址（update_manifest_url，默认 GitHub latest.json）',
                    hintText: kDefaultTomoeManifestUrl,
                    filled: true,
                    fillColor: Color(0x14FFFFFF),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: contribBusy ? null : _previewContribution,
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('预览将上传内容'),
                    ),
                    FilledButton.icon(
                      onPressed: (contribBusy || !enabled) ? null : () => _syncContributionNow(exportOnly: false),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                      label: const Text('立即上传至仓库'),
                    ),
                    OutlinedButton.icon(
                      onPressed: (contribBusy || !enabled) ? null : () => _syncContributionNow(exportOnly: true),
                      icon: const Icon(Icons.archive_outlined, size: 16),
                      label: const Text('仅导出本地贡献包'),
                    ),
                  ],
                ),
                if (contribPreview != null) ...[
                  const Divider(height: 18),
                  Text(
                    '预览：共 ${contribPreview!['total_files'] ?? 0} 个脱敏文件（${contribPreview!['total_mb'] ?? 0} MB）'
                    '${((contribPreview!['items'] as List?) ?? []).isEmpty ? ' · 暂无新增文件' : ''}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF91E6DF)),
                  ),
                  if (((contribPreview!['items'] as List?) ?? []).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in (contribPreview!['items'] as List).whereType<Map>().take(12))
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${item['kind'] == 'model_iteration' ? '模型' : '轨迹'} · ${item['rel_path']}'
                              ' (${(((item['size_bytes'] as num?) ?? 0) / 1024).toStringAsFixed(1)} KB)',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
                if (((contribData['history'] as List?) ?? []).isNotEmpty) ...[
                  const Divider(height: 18),
                  const Text('最近同步记录', style: TextStyle(fontSize: 12, color: Colors.white60)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final h in (contribData['history'] as List).whereType<Map>().toList().reversed.take(5))
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${h['mode'] == 'hub_upload' ? '仓库上传' : '本地导出'} · ${h['files'] ?? 0} 文件'
                            '${h['git_commit'] != null ? ' · git ${'${h['git_commit']}'.substring(0, '${h['git_commit']}'.length > 7 ? 7 : '${h['git_commit']}'.length)}' : ''}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('拉取官方迭代更新（模型权重与引擎升级）', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: const Color(0x225EC8E8),
                      label: Text('当前 v${installed['version'] ?? '1.0.0'}'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kv('当前版本', 'v${installed['version'] ?? '1.0.0'}'),
                    _kv('模型版本', '${installed['models_version'] ?? '—'}'),
                    _kv('可回滚备份', '${backups.length} 份'),
                  ],
                ),
                if (updateStatusData['pending_restart_update'] is Map &&
                    ('${(updateStatusData['pending_restart_update'] as Map)['target_version'] ?? ''}'.trim().isNotEmpty ||
                        ((updateStatusData['pending_restart_update'] as Map)['files'] is List &&
                            ((updateStatusData['pending_restart_update'] as Map)['files'] as List).isNotEmpty))) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0x22FFA726),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0x66FFA726)),
                    ),
                    child: Text(
                      '检测到待重启生效的二进制更新：v${(updateStatusData['pending_restart_update'] as Map)['target_version'] ?? '新版本'}'
                      '（${((updateStatusData['pending_restart_update'] as Map)['files'] as List? ?? []).length} 个文件）。'
                      '关闭并通过启动器重新打开 Tomoe Bot 后自动完成切换。',
                      style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: updateBusy ? null : _checkOfficialUpdate,
                      icon: const Icon(Icons.system_update_alt, size: 16),
                      label: const Text('检查最新更新'),
                    ),
                    if (hasUpdate && latest != null)
                      FilledButton.icon(
                        onPressed: updateBusy ? null : _applyOfficialUpdate,
                        icon: const Icon(Icons.download_for_offline_outlined, size: 16),
                        label: Text('拉取并应用 v${latest['version']} (${latest['size_mb'] ?? 0} MB)'),
                      ),
                    if (backups.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: updateBusy ? null : _rollbackOfficialUpdate,
                        icon: const Icon(Icons.restore, size: 16),
                        label: const Text('回滚上一版本'),
                      ),
                  ],
                ),
                if (updateProgressData != null && updateProgressData!['running'] == true) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: ((updateProgressData!['percent'] as num?) ?? 0) > 0
                        ? (((updateProgressData!['percent'] as num).toDouble()) / 100.0).clamp(0.0, 1.0)
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${updateProgressData!['message'] ?? '正在下载并应用官方更新…'}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF91E6DF)),
                  ),
                ],
                if (latest != null) ...[
                  const Divider(height: 18),
                  Text(
                    '远端版本：v${latest['version']}（${latest['kind'] ?? 'models'} · ${latest['size_mb'] ?? 0} MB）\n'
                    '更新说明：${latest['notes'] ?? '—'}\n'
                    'SHA256：${'${latest['sha256'] ?? ''}'.length > 16 ? '${latest['sha256']}'.substring(0, 16) : latest['sha256'] ?? '—'}…',
                    style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

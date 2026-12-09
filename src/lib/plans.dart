import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'oas_task_config_panel.dart';
import 'oasx_scheduler.dart';
import 'task_presentation.dart';
import 'theme.dart';

enum _OasxTab { overview, catalog, flows }

enum _CatalogFilter { all, enabled, disabled }

class Plans extends StatefulWidget {
  final BotApi api;
  final List<Map<String, dynamic>> tasks;
  final OasxSchedulerController scheduler;
  final Map<String, dynamic> status;
  final Map<String, dynamic>? currentGoal;
  final Map<String, Map<String, dynamic>> windowGoals;
  final Map<String, dynamic> loop;
  final bool active;
  final Future<String> Function(String profileName)? onStartScheduler;
  final Future<String> Function(String profileName)? onStopScheduler;
  final Future<String> Function(String profileName)? onRunAllNow;
  final Future<String> Function(String profileName, String taskId)? onRunTaskNow;
  final Future<String> Function(String profileName, FlowPresetModel flow)? onRunFlowNow;
  final VoidCallback? onExportErrorLogs;

  const Plans({
    super.key,
    required this.api,
    required this.tasks,
    required this.scheduler,
    this.status = const {},
    this.currentGoal,
    this.windowGoals = const {},
    this.loop = const {},
    this.active = false,
    this.onStartScheduler,
    this.onStopScheduler,
    this.onRunAllNow,
    this.onRunTaskNow,
    this.onRunFlowNow,
    this.onExportErrorLogs,
  });

  @override
  State<Plans> createState() => _PlansState();
}

class _PlansState extends State<Plans> {
  _OasxTab _tab = _OasxTab.overview;
  _CatalogFilter _catalogFilter = _CatalogFilter.all;
  final TextEditingController _overviewSearch = TextEditingController();
  final TextEditingController _catalogSearch = TextEditingController();
  final Set<String> _expandedGroups = <String>{'日常任务', '阴阳寮'};
  String _overviewQuery = '';
  String _catalogQuery = '';
  String? _editingTaskId;
  TaskScheduleConfig? _draftConfig;
  final GlobalKey<OasTaskConfigSectionState> _oasConfigKey = GlobalKey<OasTaskConfigSectionState>();
  Map<String, Map<String, dynamic>> _oasConfigSummary = const {};
  String _oasSummaryProfile = '';
  bool _oasConfigDirty = false;
  bool _savingParams = false;
  bool _dispatchBusy = false;
  bool _syncing = false;
  bool _hasSyncedRemote = false;
  String _toast = '';
  String? _toastActionLabel;
  VoidCallback? _toastAction;
  Timer? _toastTimer;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    widget.scheduler.addListener(_onSchedulerChanged);
    if (widget.tasks.isNotEmpty) {
      widget.scheduler.ensureCatalogTasks(widget.tasks);
    }
    if (widget.active) {
      _hasSyncedRemote = true;
      unawaited(_syncRemote());
    }
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && widget.active) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant Plans old) {
    super.didUpdateWidget(old);
    if (old.scheduler != widget.scheduler) {
      old.scheduler.removeListener(_onSchedulerChanged);
      widget.scheduler.addListener(_onSchedulerChanged);
    }
    if (widget.tasks.length != old.tasks.length && widget.tasks.isNotEmpty) {
      widget.scheduler.ensureCatalogTasks(widget.tasks);
    }
    if (widget.active && (!_hasSyncedRemote || old.api != widget.api)) {
      _hasSyncedRemote = true;
      unawaited(_syncRemote());
    }
  }

  @override
  void dispose() {
    widget.scheduler.removeListener(_onSchedulerChanged);
    _overviewSearch.dispose();
    _catalogSearch.dispose();
    _toastTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  void _onSchedulerChanged() {
    if (!mounted) return;
    setState(() {});
    final prof = widget.scheduler.activeProfile;
    if (widget.active && prof.isNotEmpty && prof != _oasSummaryProfile) {
      unawaited(_loadOasConfigSummary(force: true));
    }
  }

  Future<void> _loadOasConfigSummary({bool force = false}) async {
    final prof = widget.scheduler.activeProfile.trim();
    if (prof.isEmpty) return;
    if (!force && _oasSummaryProfile == prof && _oasConfigSummary.isNotEmpty) return;
    _oasSummaryProfile = prof;
    try {
      final resp = await widget.api.taskConfigsSummary(profile: prof);
      if (!mounted) return;
      final raw = resp['tasks'];
      if (raw is Map) {
        final parsed = <String, Map<String, dynamic>>{};
        raw.forEach((k, v) {
          if (v is Map) parsed['$k'] = Map<String, dynamic>.from(v);
        });
        setState(() => _oasConfigSummary = parsed);
      }
    } catch (_) {
      // Summary is optional enrichment; keep UI usable offline.
    }
  }

  void _showToast(String msg, {String? actionLabel, VoidCallback? onAction}) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() {
      _toast = msg;
      _toastActionLabel = actionLabel;
      _toastAction = onAction;
    });
    _toastTimer = Timer(Duration(seconds: onAction != null ? 6 : 4), () {
      if (mounted) {
        setState(() {
          _toast = '';
          _toastActionLabel = null;
          _toastAction = null;
        });
      }
    });
  }

  void _clearToast() {
    _toastTimer?.cancel();
    setState(() {
      _toast = '';
      _toastActionLabel = null;
      _toastAction = null;
    });
  }

  Future<void> _syncRemote() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      Map<String, dynamic>? ns;
      Map<String, dynamic>? auto;
      try {
        ns = await widget.api.nativeSchedules();
      } catch (_) {}
      try {
        auto = await widget.api.control('automation');
      } catch (_) {}
      if (!mounted) return;
      widget.scheduler.mergeRemoteData(nativeSchedules: ns, automation: auto);
      unawaited(_loadOasConfigSummary(force: true));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _togglePower(String profileName, bool nextEnabled) async {
    if (_dispatchBusy) return;
    setState(() => _dispatchBusy = true);
    try {
      if (nextEnabled) {
        if (widget.onStartScheduler != null) {
          final msg = await widget.onStartScheduler!(profileName);
          if (mounted) _showToast(msg);
          return;
        }
        widget.scheduler.setPower(profileName, true);
        try {
          await widget.api.setNativeSchedulesEnabled(true);
        } catch (_) {}
        final nextCfg = widget.scheduler.pickNextDueTask(
          profileName,
          status: widget.status,
          currentGoal: widget.currentGoal,
          windowGoals: widget.windowGoals,
          loop: widget.loop,
          isSupported: _isTaskSupported,
        );
        if (nextCfg != null) {
          try {
            final rec = await widget.api.run(
              nextCfg.taskId,
              nextCfg.maxActions.clamp(1, 100),
              config: profileName,
              confirmExecution: true,
            );
            widget.scheduler.recordDispatchedRun(profileName, nextCfg.taskId, '${rec['id'] ?? ''}');
            if (mounted) _showToast('$profileName 调度已启动，开始执行「${chineseTaskName(nextCfg.taskId)}」');
            return;
          } catch (e) {
            if (mounted) _showToast('$profileName 调度已开启，启动失败：$e');
            return;
          }
        }
        if (mounted) _showToast('$profileName 调度已启动');
      } else {
        if (widget.onStopScheduler != null) {
          final msg = await widget.onStopScheduler!(profileName);
          if (mounted) _showToast(msg);
          return;
        }
        widget.scheduler.setPower(profileName, false);
        if (!widget.scheduler.hasAnyActiveSchedulePower) {
          try {
            await widget.api.setNativeSchedulesEnabled(false);
          } catch (_) {}
        }
        final snap = widget.scheduler.snapshotFor(
          profileName: profileName,
          status: widget.status,
          currentGoal: widget.currentGoal,
          windowGoals: widget.windowGoals,
          loop: widget.loop,
        );
        final running = snap.runningTask;
        widget.scheduler.clearActiveDispatch(profileName, notice: '调度已停止');
        if (running != null && running.taskId.isNotEmpty) {
          try {
            await widget.api.stopTask(running.taskId, config: profileName);
          } catch (_) {}
        }
        if (mounted) {
          _showToast(running != null ? '$profileName 调度已停止，已请求中止「${running.chineseName}」' : '$profileName 调度已停止');
        }
      }
    } finally {
      if (mounted) setState(() => _dispatchBusy = false);
    }
  }

  Future<void> _runAllNow(String profileName) async {
    if (_dispatchBusy) return;
    setState(() => _dispatchBusy = true);
    try {
      if (widget.onRunAllNow != null) {
        final msg = await widget.onRunAllNow!(profileName);
        if (mounted) _showToast(msg);
        return;
      }
      final n = widget.scheduler.bulkQuickRunAll(profileName: profileName);
      if (n == 0) {
        if (mounted) _showToast('$profileName 当前暂无已启用任务，请先在「任务管理」勾选');
        return;
      }
      widget.scheduler.setPower(profileName, true);
      try {
        await widget.api.setNativeSchedulesEnabled(true);
      } catch (_) {}
      final nextCfg = widget.scheduler.pickNextDueTask(
        profileName,
        status: widget.status,
        currentGoal: widget.currentGoal,
        windowGoals: widget.windowGoals,
        loop: widget.loop,
        isSupported: _isTaskSupported,
      );
      if (nextCfg != null) {
        try {
          final rec = await widget.api.run(
            nextCfg.taskId,
            nextCfg.maxActions.clamp(1, 100),
            config: profileName,
            confirmExecution: true,
          );
          widget.scheduler.recordDispatchedRun(profileName, nextCfg.taskId, '${rec['id'] ?? ''}');
          if (mounted) {
            _showToast('已将 $n 项已启用任务全部加入队列并开始执行「${chineseTaskName(nextCfg.taskId)}」');
          }
          return;
        } catch (e) {
          if (mounted) _showToast('已加入队列并开启调度，启动失败：$e');
          return;
        }
      }
      if (mounted) _showToast('已将 $n 项已启用任务全部加入队列并开启调度');
    } finally {
      if (mounted) setState(() => _dispatchBusy = false);
    }
  }

  Future<void> _runTaskNow(String profileName, String taskId) async {
    if (_dispatchBusy) return;
    setState(() => _dispatchBusy = true);
    try {
      if (widget.onRunTaskNow != null) {
        final msg = await widget.onRunTaskNow!(profileName, taskId);
        if (mounted) _showToast(msg);
        return;
      }
      if (!_isTaskSupported(taskId)) {
        if (mounted) _showToast('「${chineseTaskName(taskId)}」暂不支持实机执行');
        return;
      }
      widget.scheduler.quickRunTask(taskId, profileName: profileName);
      final snap = widget.scheduler.snapshotFor(
        profileName: profileName,
        status: widget.status,
        currentGoal: widget.currentGoal,
        windowGoals: widget.windowGoals,
        loop: widget.loop,
      );
      if (snap.runningTask != null) {
        if (snap.runningTask!.taskId == taskId) {
          if (mounted) _showToast('「${chineseTaskName(taskId)}」正在执行中');
          return;
        }
        widget.scheduler.queuePriorityJump(profileName, taskId);
        widget.scheduler.setPower(profileName, true);
        if (mounted) _showToast('当前正在执行「${snap.runningTask!.chineseName}」，已将「${chineseTaskName(taskId)}」设为下一项优先执行');
        return;
      }
      final cfg = widget.scheduler.profiles[profileName]?.configFor(taskId);
      try {
        final rec = await widget.api.run(
          taskId,
          (cfg?.maxActions ?? 45).clamp(1, 100),
          config: profileName,
          confirmExecution: true,
        );
        widget.scheduler.recordDispatchedRun(
          profileName,
          taskId,
          '${rec['id'] ?? ''}',
          oneShot: widget.scheduler.profiles[profileName]?.powerEnabled != true,
        );
        if (mounted) _showToast('已在 $profileName 立即开始执行「${chineseTaskName(taskId)}」');
      } catch (e) {
        if (mounted) _showToast('启动「${chineseTaskName(taskId)}」失败：$e');
      }
    } finally {
      if (mounted) setState(() => _dispatchBusy = false);
    }
  }

  Future<void> _runFlowNow(FlowPresetModel flow) async {
    final activeProfile = widget.scheduler.currentProfileOrNull;
    if (activeProfile == null) {
      _showToast('请先在左侧新建一个配置实例后再执行流程');
      return;
    }
    if (_dispatchBusy) return;
    setState(() {
      _tab = _OasxTab.overview;
      _dispatchBusy = true;
    });
    try {
      if (widget.onRunFlowNow != null) {
        final msg = await widget.onRunFlowNow!(activeProfile.name, flow);
        if (mounted) _showToast(msg);
        return;
      }
      widget.scheduler.applyFlowToProfile(flow, profileName: activeProfile.name, runNow: true);
      widget.scheduler.setPower(activeProfile.name, true);
      final nextCfg = widget.scheduler.pickNextDueTask(
        activeProfile.name,
        status: widget.status,
        currentGoal: widget.currentGoal,
        windowGoals: widget.windowGoals,
        loop: widget.loop,
        isSupported: _isTaskSupported,
      );
      if (nextCfg != null) {
        try {
          final rec = await widget.api.run(
            nextCfg.taskId,
            nextCfg.maxActions.clamp(1, 100),
            config: activeProfile.name,
            confirmExecution: true,
          );
          widget.scheduler.recordDispatchedRun(activeProfile.name, nextCfg.taskId, '${rec['id'] ?? ''}');
          if (mounted) {
            _showToast('已将流程「${flow.name}」加入队列并开始执行「${chineseTaskName(nextCfg.taskId)}」');
          }
          return;
        } catch (e) {
          if (mounted) _showToast('流程已加入队列，启动失败：$e');
          return;
        }
      }
      if (mounted) _showToast('已将流程「${flow.name}」共 ${flow.tasks.length} 项加入队列并开启调度');
    } finally {
      if (mounted) setState(() => _dispatchBusy = false);
    }
  }

  List<Map<String, dynamic>> _resolvedCatalog() {
    if (widget.tasks.isNotEmpty) {
      return List<Map<String, dynamic>>.from(widget.tasks);
    }
    return [
      for (final e in taskLabels.entries)
        {
          'task': e.key,
          'name': e.value['name'] ?? e.key,
          'group': e.value['group'] ?? '其他',
          'supported': e.key != 'Script' &&
              e.key != 'GlobalGame' &&
              e.key != 'Restart' &&
              e.key != 'AutoCheckinBigGod',
        },
    ];
  }

  bool _isTaskSupported(String taskId) {
    if (taskId == 'Script' || taskId == 'GlobalGame') return false;
    if (widget.tasks.isEmpty) return true;
    final match = widget.tasks.where((t) => '${t['task']}' == taskId).firstOrNull;
    return match == null ? true : match['supported'] == true;
  }

  Future<void> _pickNextRun(String taskId, DateTime initial) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final updated = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (_editingTaskId == taskId && _draftConfig != null) {
      setState(() => _draftConfig!.nextRun = updated);
    } else {
      widget.scheduler.setTaskNextRun(taskId, updated);
      _showToast('${chineseTaskName(taskId)} 下次运行已设为 ${formatOasxDateTime(updated)}');
    }
  }

  void _openTaskParams(String taskId) {
    final cfg = widget.scheduler.currentProfile.configFor(taskId).copy();
    setState(() {
      _editingTaskId = taskId;
      _draftConfig = cfg;
      _oasConfigDirty = false;
      _tab = _OasxTab.catalog;
    });
  }

  Future<void> _saveTaskParams() async {
    final id = _editingTaskId;
    final draft = _draftConfig;
    if (id == null || draft == null || _savingParams) return;
    final hasScheduler = id != 'Script' && id != 'GlobalGame';
    final oasState = _oasConfigKey.currentState;
    final hadOasDirty = oasState?.hasUnsavedChanges ?? false;

    setState(() => _savingParams = true);
    try {
      if (hasScheduler) {
        widget.scheduler.updateTaskConfig(id, draft);
      }
      var oasSavedOk = true;
      if (oasState != null && hadOasDirty) {
        oasSavedOk = await oasState.saveChanges();
      }
      if (!mounted) return;
      if (!oasSavedOk) {
        _showToast('${chineseTaskName(id)} 调度参数已保存，但任务专属参数写入失败，请检查下方提示');
        return;
      }
      if (hadOasDirty) {
        unawaited(_loadOasConfigSummary(force: true));
      }
      setState(() {
        _editingTaskId = null;
        _draftConfig = null;
        _oasConfigDirty = false;
      });
      _showToast(
        hadOasDirty
            ? '${chineseTaskName(id)} 调度与任务参数已保存'
            : (hasScheduler ? '${chineseTaskName(id)} 调度参数已保存' : '${chineseTaskName(id)} 参数未改动'),
      );
    } finally {
      if (mounted) setState(() => _savingParams = false);
    }
  }

  String _suggestNextProfileName() {
    var idx = 0;
    while (widget.scheduler.profiles.containsKey('mumu-$idx')) {
      idx++;
    }
    return 'mumu-$idx';
  }

  Future<void> _showProfileDialog({String? editingName}) async {
    final isEdit = editingName != null && widget.scheduler.profiles.containsKey(editingName);
    final existingProfile = isEdit ? widget.scheduler.profiles[editingName] : null;
    var nameText = isEdit ? editingName : _suggestNextProfileName();
    var copyFrom = (!isEdit && widget.scheduler.profiles.containsKey(widget.scheduler.activeProfile))
        ? widget.scheduler.activeProfile
        : '';
    var scheduleRule = existingProfile?.scheduleRule ?? 'filter';
    String? errorText;
    final savedName = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: Text(isEdit ? '编辑配置实例 · $editingName' : '添加新配置实例'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: nameText,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: '配置名称',
                    hintText: '例如：mumu-0、ld-0 或 主号',
                    errorText: errorText,
                    filled: true,
                    fillColor: const Color(0x18FFFFFF),
                  ),
                  onChanged: (v) {
                    nameText = v;
                    if (errorText != null) setModal(() => errorText = null);
                  },
                ),
                if (!isEdit && widget.scheduler.profiles.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: copyFrom,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '初始配置模板',
                      filled: true,
                      fillColor: Color(0x18FFFFFF),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('空白默认模板（任务默认关闭）', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      for (final key in widget.scheduler.profiles.keys)
                        DropdownMenuItem(
                          value: key,
                          child: Text('复用 $key 的任务定时配置', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setModal(() {
                          copyFrom = v;
                          final src = widget.scheduler.profiles[v];
                          if (src != null) scheduleRule = src.scheduleRule;
                        });
                      }
                    },
                  ),
                ],
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: scheduleRule,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '任务调度规则',
                    filled: true,
                    fillColor: Color(0x18FFFFFF),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'filter',
                      child: Text('过滤器优先 (Filter)', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'priority',
                      child: Text('高优先级优先 (Priority)', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'fifo',
                      child: Text('先来后到 (FIFO)', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setModal(() => scheduleRule = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final trimmed = nameText.trim();
                if (trimmed.isEmpty) {
                  setModal(() => errorText = '请输入配置实例名称');
                  return;
                }
                if (isEdit) {
                  if (trimmed != editingName && widget.scheduler.profiles.containsKey(trimmed)) {
                    setModal(() => errorText = '已存在同名配置实例「$trimmed」');
                    return;
                  }
                  final ok = widget.scheduler.renameProfile(
                    editingName,
                    trimmed,
                    scheduleRule: scheduleRule,
                  );
                  if (ok) Navigator.pop(ctx, trimmed);
                } else {
                  if (widget.scheduler.profiles.containsKey(trimmed)) {
                    setModal(() => errorText = '已存在同名配置实例「$trimmed」');
                    return;
                  }
                  final ok = widget.scheduler.addProfile(
                    trimmed,
                    copyFrom: copyFrom.isEmpty ? null : copyFrom,
                    scheduleRule: scheduleRule,
                  );
                  if (ok) Navigator.pop(ctx, trimmed);
                }
              },
              child: Text(isEdit ? '保存' : '创建'),
            ),
          ],
        ),
      ),
    );
    if (savedName != null) {
      if (isEdit) {
        _showToast(savedName == editingName ? '已更新配置实例 $savedName' : '配置实例已重命名为 $savedName');
      } else {
        setState(() {
          _editingTaskId = null;
          _draftConfig = null;
        });
        _showToast('已创建并切换到配置实例 $savedName');
      }
    }
  }

  Future<void> _confirmDeleteProfile(String profileName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除配置实例'),
        content: Text('确定删除配置实例「$profileName」吗？该实例独立的任务开关与定时配置将被移除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD9534F),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final wasActive = widget.scheduler.activeProfile == profileName;
    if (widget.scheduler.deleteProfile(profileName)) {
      if (wasActive) {
        setState(() {
          _editingTaskId = null;
          _draftConfig = null;
        });
      }
      _showToast('已删除配置实例 $profileName');
    }
  }

  void _deleteFlow(FlowPresetModel flow) {
    final deleted = widget.scheduler.deleteFlow(flow.id);
    final removed = deleted.flow;
    if (removed == null) return;
    _showToast(
      '已删除流程「${removed.name}」',
      actionLabel: '撤销',
      onAction: () {
        widget.scheduler.restoreDeletedFlow(
          removed,
          index: deleted.index < 0 ? 0 : deleted.index,
          removedTimers: deleted.removedTimers,
        );
        _showToast('已恢复流程「${removed.name}」');
      },
    );
  }

  Future<void> _showFlowEditorDialog({FlowPresetModel? existing}) async {
    var nameText = existing?.name ?? '';
    var noteText = existing?.note ?? '';
    final selectedSteps = <String>[...(existing?.tasks ?? const <String>[])];
    final catalog = _resolvedCatalog();
    final saved = await showDialog<FlowPresetModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: Text(existing == null ? '新建流程编排' : '编辑流程 · ${existing.name}'),
          content: SizedBox(
            width: 620,
            height: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        initialValue: nameText,
                        onChanged: (v) => nameText = v,
                        decoration: const InputDecoration(
                          hintText: '流程名称（例如：早间收菜一条龙）',
                          filled: true,
                          fillColor: Color(0x18FFFFFF),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: TextFormField(
                        initialValue: noteText,
                        onChanged: (v) => noteText = v,
                        decoration: const InputDecoration(
                          hintText: '备注说明（选填）',
                          filled: true,
                          fillColor: Color(0x18FFFFFF),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已选执行顺序（${selectedSteps.length} 步，可左右调序或移除）：',
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ),
                    if (selectedSteps.isNotEmpty)
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => setModal(() => selectedSteps.clear()),
                        child: const Text('清空', style: TextStyle(fontSize: 11.5, color: Colors.white54)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(minHeight: 48, maxHeight: 102),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kTomoeLine),
                  ),
                  child: selectedSteps.isEmpty
                      ? const Center(
                          child: Text('请从下方点选任务按顺序加入流程链', style: TextStyle(fontSize: 12, color: Colors.white38)),
                        )
                      : SingleChildScrollView(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (var i = 0; i < selectedSteps.length; i++)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0x285EC8E8),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0x555EC8E8)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (i > 0)
                                        InkWell(
                                          borderRadius: BorderRadius.circular(4),
                                          onTap: () => setModal(() {
                                            final item = selectedSteps.removeAt(i);
                                            selectedSteps.insert(i - 1, item);
                                          }),
                                          child: const Padding(
                                            padding: EdgeInsets.all(2),
                                            child: Icon(Icons.chevron_left_rounded, size: 15, color: Colors.white70),
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 3),
                                        child: Text(
                                          '${i + 1}. ${chineseTaskName(selectedSteps[i])}',
                                          style: const TextStyle(fontSize: 12, color: Colors.white),
                                        ),
                                      ),
                                      if (i + 1 < selectedSteps.length)
                                        InkWell(
                                          borderRadius: BorderRadius.circular(4),
                                          onTap: () => setModal(() {
                                            final item = selectedSteps.removeAt(i);
                                            selectedSteps.insert(i + 1, item);
                                          }),
                                          child: const Padding(
                                            padding: EdgeInsets.all(2),
                                            child: Icon(Icons.chevron_right_rounded, size: 15, color: Colors.white70),
                                          ),
                                        ),
                                      const SizedBox(width: 2),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(4),
                                        onTap: () => setModal(() => selectedSteps.removeAt(i)),
                                        child: const Padding(
                                          padding: EdgeInsets.all(2),
                                          child: Icon(Icons.close_rounded, size: 14, color: Colors.white60),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                const Text('点选添加任务：', style: TextStyle(fontSize: 12, color: Colors.white70)),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView(
                    children: [
                      for (final group in kOasxGroupOrder)
                        Builder(
                          builder: (_) {
                            final items = catalog.where((t) => '${t['group'] ?? '其他'}' == group).toList();
                            if (items.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(group, style: const TextStyle(fontSize: 11, color: kTomoeCyanSoft, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final item in items)
                                        FilterChip(
                                          visualDensity: VisualDensity.compact,
                                          selected: selectedSteps.contains('${item['task']}'),
                                          label: Text('${item['name']}'),
                                          onSelected: (on) => setModal(() {
                                            final id = '${item['task']}';
                                            if (on) {
                                              selectedSteps.add(id);
                                            } else {
                                              selectedSteps.remove(id);
                                            }
                                          }),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                if (selectedSteps.isEmpty) return;
                final title = nameText.trim().isEmpty
                    ? selectedSteps.take(3).map(chineseTaskName).join(' → ')
                    : nameText.trim();
                Navigator.pop(
                  ctx,
                  FlowPresetModel(
                    id: existing?.id ?? 'flow_${DateTime.now().millisecondsSinceEpoch}',
                    name: title,
                    tasks: selectedSteps,
                    profiles: existing?.profiles ??
                        (widget.scheduler.activeProfile.isEmpty ? const <String>[] : [widget.scheduler.activeProfile]),
                    note: noteText.trim(),
                    builtin: false,
                  ),
                );
              },
              child: const Text('保存流程'),
            ),
          ],
        ),
      ),
    );
    if (saved != null) {
      widget.scheduler.upsertFlow(saved);
      _showToast('流程「${saved.name}」已保存');
      // Best-effort sync to backend workflows when creating a new flow; rebind ID to prevent duplicates on sync.
      if (existing == null) {
        final localId = saved.id;
        unawaited(() async {
          try {
            final resp = await widget.api.control('workflows', {
              'instruction': saved.tasks.map(chineseTaskName).join('，'),
            });
            final wfId = '${resp['id'] ?? ''}'.trim();
            if (wfId.isNotEmpty && resp['status'] == 'executable_tasks') {
              widget.scheduler.rebindFlowId(localId, 'wf_$wfId');
            }
          } catch (_) {}
        }());
      }
    }
  }

  Future<void> _showTimerDialog({TimerEntryModel? existing}) async {
    if (widget.scheduler.flows.isEmpty) {
      _showToast('请先创建一个流程');
      return;
    }
    var nameText = existing?.name ?? '定时日常';
    var flowId = existing != null && widget.scheduler.flows.any((f) => f.id == existing.flowId)
        ? existing.flowId
        : widget.scheduler.flows.first.id;
    final parts = (existing?.hhmm ?? '08:00').split(':');
    var tod = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 8,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );
    final saved = await showDialog<TimerEntryModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final hhmm = '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';
          return AlertDialog(
            title: Text(existing == null ? '添加定时计划' : '编辑定时计划'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    initialValue: nameText,
                    onChanged: (v) => nameText = v,
                    decoration: const InputDecoration(
                      labelText: '定时名称',
                      filled: true,
                      fillColor: Color(0x18FFFFFF),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(context: ctx, initialTime: tod);
                      if (picked != null) setModal(() => tod = picked);
                    },
                    icon: const Icon(Icons.access_time_rounded, size: 18),
                    label: Text('每日触发时间：$hhmm'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: flowId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '关联执行流程',
                      filled: true,
                      fillColor: Color(0x18FFFFFF),
                    ),
                    items: [
                      for (final f in widget.scheduler.flows)
                        DropdownMenuItem(
                          value: f.id,
                          child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setModal(() => flowId = v);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  TimerEntryModel(
                    id: existing?.id ?? 'timer_${DateTime.now().millisecondsSinceEpoch}',
                    name: nameText.trim().isEmpty ? '定时计划' : nameText.trim(),
                    hhmm: hhmm,
                    flowId: flowId,
                    enabled: existing?.enabled ?? true,
                  ),
                ),
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != null) {
      widget.scheduler.upsertTimer(saved);
      _showToast('定时规则 ${saved.hhmm} 已保存');
    }
  }

  Color _toneColor(String tone) => switch (tone) {
        'running' => const Color(0xFF3DDC97),
        'pending' => const Color(0xFFF2C14E),
        'active' => kTomoeCyan,
        _ => Colors.white38,
      };

  @override
  Widget build(BuildContext context) {
    final activeSnap = widget.scheduler.snapshotFor(
      status: widget.status,
      currentGoal: widget.currentGoal,
      windowGoals: widget.windowGoals,
      loop: widget.loop,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 880;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_toast.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0x265EC8E8),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0x555EC8E8)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_outline_rounded, size: 15, color: kTomoeCyan),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_toast, style: const TextStyle(fontSize: 12, color: Colors.white))),
                      if (_toastActionLabel != null && _toastAction != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            final action = _toastAction;
                            _clearToast();
                            action?.call();
                          },
                          child: Text(
                            _toastActionLabel!,
                            style: const TextStyle(fontSize: 12, color: kTomoeCyan, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: _clearToast,
                        child: const Icon(Icons.close, size: 14, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 268,
                            child: _buildConfigCollectionPanel(),
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: _buildActiveWorkbench(activeSnap)),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildCompactProfileStrip(),
                          const SizedBox(height: 10),
                          Expanded(child: _buildActiveWorkbench(activeSnap)),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Left Pane: OASX `ConfigCollectionPanel` showing script instances + Current/Next task preview.
  Widget _buildConfigCollectionPanel() {
    final activeProfile = widget.scheduler.currentProfileOrNull;
    final rule = activeProfile?.scheduleRule ?? 'filter';
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xC20E151E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kTomoeLine),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.dns_outlined, size: 16, color: kTomoeCyan),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  '配置实例',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.5),
                ),
              ),
              IconButton(
                tooltip: '添加新配置',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                onPressed: _showProfileDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
              ),
              IconButton(
                tooltip: '同步调度状态',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                onPressed: _syncing ? null : _syncRemote,
                icon: _syncing
                    ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8))
                    : const Icon(Icons.refresh_rounded, size: 17),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: widget.scheduler.profiles.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.layers_clear_outlined, size: 28, color: Colors.white24),
                          const SizedBox(height: 8),
                          const Text(
                            '暂无配置实例',
                            style: TextStyle(fontSize: 13, color: Colors.white60, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '点击上方 + 或下方按钮自定义新建',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: Colors.white38),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: _showProfileDialog,
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('新建实例', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      for (final profileName in widget.scheduler.profiles.keys)
                        Builder(
                          builder: (_) {
                            final snap = widget.scheduler.snapshotFor(
                              profileName: profileName,
                              status: widget.status,
                              currentGoal: widget.currentGoal,
                              windowGoals: widget.windowGoals,
                              loop: widget.loop,
                            );
                            final selected = widget.scheduler.activeProfile == profileName;
                            final accent = _toneColor(snap.stateTone);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: selected ? const Color(0x285EC8E8) : const Color(0x10FFFFFF),
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    setState(() {
                                      _editingTaskId = null;
                                      _draftConfig = null;
                                    });
                                    widget.scheduler.selectProfile(profileName);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: selected ? const Color(0x665EC8E8) : const Color(0x18FFFFFF),
                                      ),
                                    ),
                                    child: IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          Container(
                                            width: 3.5,
                                            decoration: BoxDecoration(
                                              color: accent,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        profileName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 14,
                                                          fontWeight: FontWeight.w600,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      snap.stateLabel,
                                                      style: TextStyle(fontSize: 10, color: accent),
                                                    ),
                                                    const SizedBox(width: 2),
                                                    SizedBox(
                                                      width: 24,
                                                      height: 26,
                                                      child: IconButton(
                                                        tooltip: '编辑/重命名实例',
                                                        padding: EdgeInsets.zero,
                                                        onPressed: () => _showProfileDialog(editingName: profileName),
                                                        icon: const Icon(
                                                          Icons.edit_outlined,
                                                          size: 14,
                                                          color: Colors.white60,
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 24,
                                                      height: 26,
                                                      child: IconButton(
                                                        tooltip: '删除实例',
                                                        padding: EdgeInsets.zero,
                                                        onPressed: () => _confirmDeleteProfile(profileName),
                                                        icon: const Icon(
                                                          Icons.delete_outline_rounded,
                                                          size: 14.5,
                                                          color: Colors.white54,
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 26,
                                                      height: 26,
                                                      child: IconButton(
                                                        tooltip: snap.powerEnabled ? '停止此配置调度' : '启动此配置调度',
                                                        padding: EdgeInsets.zero,
                                                        onPressed: () => _togglePower(profileName, !snap.powerEnabled),
                                                        icon: Icon(
                                                          Icons.power_settings_new_rounded,
                                                          size: 15.5,
                                                          color: snap.powerEnabled ? const Color(0xFF3DDC97) : Colors.white54,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                _OasxMiniPreviewRow(
                                                  icon: Icons.bolt_rounded,
                                                  color: snap.runningTask != null ? const Color(0xFF3DDC97) : Colors.white54,
                                                  label: '当前任务',
                                                  value: snap.currentTaskText,
                                                ),
                                                const SizedBox(height: 4),
                                                _OasxMiniPreviewRow(
                                                  icon: snap.nextTaskIsPending ? Icons.layers_rounded : Icons.schedule_rounded,
                                                  color: snap.nextTaskIsPending ? const Color(0xFFF2C14E) : Colors.white60,
                                                  label: '下个任务',
                                                  value: snap.nextTaskText,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
          ),
          if (activeProfile != null) ...[
            const Divider(height: 18),
            const Text('任务调度规则', style: TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              key: ValueKey('rule_${activeProfile.name}_$rule'),
              initialValue: rule,
              isExpanded: true,
              isDense: true,
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                filled: true,
                fillColor: const Color(0x14FFFFFF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: kTomoeLine),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: kTomoeLine),
                ),
              ),
              style: DefaultTextStyle.of(context).style.copyWith(fontSize: 12, color: Colors.white),
              dropdownColor: const Color(0xFF121C26),
              items: const [
                DropdownMenuItem(
                  value: 'filter',
                  child: Text('过滤器优先 (Filter)', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                DropdownMenuItem(
                  value: 'priority',
                  child: Text('高优先级优先 (Priority)', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                DropdownMenuItem(
                  value: 'fifo',
                  child: Text('先来后到 (FIFO)', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  widget.scheduler.setScheduleRule(v);
                  _showToast('调度规则已切换为 $v');
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactProfileStrip() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final name in widget.scheduler.profiles.keys)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                label: Text(name),
                selected: widget.scheduler.activeProfile == name,
                onSelected: (_) => widget.scheduler.selectProfile(name),
                deleteButtonTooltipMessage: '删除实例',
                onDeleted: () => _confirmDeleteProfile(name),
              ),
            ),
          if (widget.scheduler.hasProfiles)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.edit_outlined, size: 14),
                label: const Text('编辑当前实例'),
                onPressed: () => _showProfileDialog(editingName: widget.scheduler.activeProfile),
              ),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 15),
            label: const Text('新增配置'),
            onPressed: _showProfileDialog,
          ),
        ],
      ),
    );
  }

  /// Right Pane: OASX `ActiveConfigPanel` with HeaderBar + SegmentedTabStrip + Content.
  Widget _buildActiveWorkbench(OasxOverviewSnapshot snap) {
    final activeProfile = widget.scheduler.currentProfileOrNull;
    final accent = _toneColor(snap.stateTone);
    final enabledCount = activeProfile == null
        ? 0
        : activeProfile.tasks.values
            .where((t) => t.enabled && t.taskId != 'Script' && t.taskId != 'GlobalGame')
            .length;
    final runtimeHint = activeProfile == null ? '' : (widget.scheduler.lastDispatchNotice[snap.profileName] ?? '');
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xC6101822),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kTomoeLine),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // OASX _HeaderBar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 8)],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        snap.profileName,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                      Text(
                        activeProfile == null
                            ? '当前没有配置实例 · 请先新建实例'
                            : '${snap.stateLabel}  ·  已启用 $enabledCount 项  ·  队列 ${snap.pendingTasks.length}  ·  等待 ${snap.waitingTasks.length}',
                        style: const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                      if (runtimeHint.isNotEmpty)
                        Text(
                          runtimeHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10.5, color: kTomoeCyanSoft),
                        ),
                    ],
                  ),
                ],
              ),
              if (activeProfile == null)
                FilledButton.icon(
                  onPressed: _showProfileDialog,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('新建配置实例', style: TextStyle(fontSize: 12)),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: (enabledCount == 0 || _dispatchBusy)
                          ? null
                          : () => unawaited(_runAllNow(snap.profileName)),
                      icon: const Icon(Icons.flash_on_rounded, size: 16, color: Color(0xFFF2C14E)),
                      label: const Text('全部立即执行', style: TextStyle(fontSize: 12)),
                    ),
                    OutlinedButton.icon(
                      onPressed: snap.pendingTasks.isEmpty
                          ? null
                          : () {
                              final n = widget.scheduler.bulkQuickWaitAll(profileName: snap.profileName);
                              _showToast('已将 $n 项到期任务推迟至下一周期');
                            },
                      icon: const Icon(Icons.schedule_rounded, size: 16),
                      label: const Text('全部立即等待', style: TextStyle(fontSize: 12)),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: snap.powerEnabled ? const Color(0xFF284840) : kTomoeCyan,
                        foregroundColor: snap.powerEnabled ? const Color(0xFF3DDC97) : Colors.black,
                      ),
                      onPressed: _dispatchBusy
                          ? null
                          : () => unawaited(_togglePower(snap.profileName, !snap.powerEnabled)),
                      icon: Icon(
                        snap.powerEnabled ? Icons.stop_circle_outlined : Icons.play_arrow_rounded,
                        size: 18,
                      ),
                      label: Text(snap.powerEnabled ? '停止调度' : '启动调度', style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          // OASX SegmentedTabStrip
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x1FFFFFFF)),
            ),
            child: Row(
              children: [
                _buildTabButton(_OasxTab.overview, Icons.view_agenda_outlined, '总览（队列与等待）'),
                _buildTabButton(_OasxTab.catalog, Icons.tune_rounded, '任务管理与定时设置'),
                _buildTabButton(_OasxTab.flows, Icons.account_tree_outlined, '流程编排与定时触发'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: switch (_tab) {
              _OasxTab.overview => activeProfile == null ? _buildNoProfileState() : _buildOverviewTab(snap),
              _OasxTab.catalog => activeProfile == null
                  ? _buildNoProfileState()
                  : (_editingTaskId != null ? _buildParameterEditor() : _buildCatalogTab()),
              _OasxTab.flows => _buildFlowsTab(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildNoProfileState() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.dns_outlined, size: 38, color: Colors.white24),
            const SizedBox(height: 10),
            const Text('暂无配置实例', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70)),
            const SizedBox(height: 6),
            const Text(
              '请新建一个配置实例来管理任务开关、调度队列与定时参数',
              style: TextStyle(fontSize: 12.5, color: Colors.white54),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _showProfileDialog,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('新建配置实例', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      );

  Widget _buildTabButton(_OasxTab value, IconData icon, String label) {
    final selected = _tab == value;
    return Expanded(
      child: Material(
        color: selected ? const Color(0x335EC8E8) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => setState(() {
            _tab = value;
            if (value != _OasxTab.catalog) {
              _editingTaskId = null;
              _draftConfig = null;
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: selected ? kTomoeCyan : Colors.white60),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? Colors.white : Colors.white60,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tab 0: OASX `TaskStatusPanel` (Running -> Pending -> Waiting + Failed Retry section).
  Widget _buildOverviewTab(OasxOverviewSnapshot snap) {
    final allRows = <OasxTaskRowData>[
      if (snap.runningTask != null) snap.runningTask!,
      ...snap.pendingTasks,
      ...snap.waitingTasks,
    ].where((r) {
      if (_overviewQuery.isEmpty) return true;
      return '${r.chineseName} ${r.taskId} ${r.group}'.toLowerCase().contains(_overviewQuery);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kTomoeLine),
                ),
                child: TextField(
                  controller: _overviewSearch,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: Colors.white54),
                    hintText: '搜索队列或等待中的任务…',
                  ),
                  onChanged: (v) => setState(() => _overviewQuery = v.trim().toLowerCase()),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _bucketBadge('运行中', snap.runningTask != null ? 1 : 0, const Color(0xFF3DDC97)),
            const SizedBox(width: 6),
            _bucketBadge('队列中', snap.pendingTasks.length, const Color(0xFFF2C14E)),
            const SizedBox(width: 6),
            _bucketBadge('等待中', snap.waitingTasks.length, kTomoeCyan),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          flex: 3,
          child: allRows.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.inbox_outlined, size: 34, color: Colors.white24),
                      const SizedBox(height: 8),
                      Text(
                        _overviewQuery.isEmpty ? '当前配置暂无已启用任务，可在「任务管理」中开启' : '未找到匹配的任务',
                        style: const TextStyle(fontSize: 13, color: Colors.white54),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: allRows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _buildOverviewRow(snap.profileName, allRows[i]),
                ),
        ),
        const Divider(height: 22),
        Row(
          children: [
            Text(
              '失败任务（${snap.failedTasks.length}）',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '主任务优先；异常记录可一键提回队列重试或打开调度参数调整',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ),
            if (widget.onExportErrorLogs != null) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey('plans_export_error_logs_button'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  side: BorderSide(
                    color: snap.failedTasks.isNotEmpty
                        ? Colors.orangeAccent.withValues(alpha: 0.65)
                        : kTomoeLine,
                  ),
                ),
                onPressed: widget.onExportErrorLogs,
                icon: Icon(
                  Icons.bug_report_outlined,
                  size: 14,
                  color: snap.failedTasks.isNotEmpty ? Colors.orangeAccent : kTomoeCyanSoft,
                ),
                label: Text(
                  '导出报错日志',
                  style: TextStyle(
                    fontSize: 11,
                    color: snap.failedTasks.isNotEmpty ? Colors.orangeAccent : kTomoeCyanSoft,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: snap.failedTasks.isEmpty ? 42 : 92,
          child: snap.failedTasks.isEmpty
              ? Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0x0DFFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0x18FFFFFF)),
                  ),
                  child: const Text('暂无失败任务', style: TextStyle(fontSize: 12, color: Colors.white38)),
                )
              : ListView.separated(
                  itemCount: snap.failedTasks.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final f = snap.failedTasks[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0x1AF07167),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x44F07167)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 18, color: Colors.redAccent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _formatFailedHeader(snap.powerEnabled, f),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                                ),
                                Text(
                                  f.reason,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: Colors.white60),
                                ),
                              ],
                            ),
                          ),
                          _oasxIconBtn(
                            Icons.flash_on_rounded,
                            '立即重试执行',
                            _dispatchBusy
                                ? null
                                : () {
                                    widget.scheduler.dismissFailedRun(f.runId);
                                    unawaited(_runTaskNow(snap.profileName, f.taskId));
                                  },
                            color: const Color(0xFFF2C14E),
                          ),
                          _oasxIconBtn(
                            Icons.tune_rounded,
                            '编辑任务参数',
                            () => _openTaskParams(f.taskId),
                          ),
                          _oasxIconBtn(
                            Icons.close_rounded,
                            '移除此条失败提示',
                            () => widget.scheduler.dismissFailedRun(f.runId),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _formatFailedHeader(bool powerEnabled, OasxFailedRowData f) {
    if (f.autoRetryScheduled && f.nextRetry != null) {
      return '${f.chineseName}  ·  计划重试 ${formatOasxDateTime(f.nextRetry!)}';
    }
    if (f.failedAt != null) {
      final suffix = !powerEnabled ? '未开调度' : '任务未启用';
      return '${f.chineseName}  ·  失败于 ${formatOasxDateTime(f.failedAt!)}（$suffix）';
    }
    if (f.nextRetry != null) {
      return '${f.chineseName}  ·  计划重试 ${formatOasxDateTime(f.nextRetry!)}';
    }
    return '${f.chineseName}  ·  执行失败';
  }

  Widget _bucketBadge(String label, int count, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text('$label $count', style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w500)),
      );

  Widget _buildOverviewRow(String profileName, OasxTaskRowData row) {
    final (IconData icon, Color tint, Color bg, String tag) = switch (row.bucket) {
      OasxBucketType.running => (Icons.bolt_rounded, const Color(0xFF3DDC97), const Color(0x223DDC97), '运行中'),
      OasxBucketType.pending => (Icons.layers_rounded, const Color(0xFFF2C14E), const Color(0x1FF2C14E), '队列中'),
      OasxBucketType.waiting => (Icons.schedule_rounded, kTomoeCyan, const Color(0x12FFFFFF), '等待中'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: row.bucket == OasxBucketType.waiting ? 0.24 : 0.45)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: tint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      row.chineseName,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(tag, style: TextStyle(fontSize: 10, color: tint)),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${row.group} · P${row.priority}',
                      style: const TextStyle(fontSize: 11, color: Colors.white38),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                if (row.nextRun != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => _pickNextRun(row.taskId, row.nextRun!),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '下次运行：${formatOasxDateTime(row.nextRun!)}',
                              style: const TextStyle(fontSize: 12, color: kTomoeCyanSoft),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.edit_calendar_outlined, size: 13, color: Colors.white54),
                          ],
                        ),
                      ),
                      if (row.dynamicHint.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            row.dynamicHint,
                            style: const TextStyle(fontSize: 11, color: Colors.white60),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  )
                else
                  Text(row.subtitle, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ],
            ),
          ),
          // OASX TaskStatusActionBar
          if (row.bucket == OasxBucketType.running)
            _oasxIconBtn(
              Icons.stop_circle_outlined,
              '停止当前任务',
              _dispatchBusy ? null : () => unawaited(_togglePower(profileName, false)),
              color: Colors.redAccent,
            )
          else
            _oasxIconBtn(
              Icons.flash_on_rounded,
              '立即执行此任务',
              _dispatchBusy ? null : () => unawaited(_runTaskNow(profileName, row.taskId)),
              color: const Color(0xFFF2C14E),
            ),
          _oasxIconBtn(
            Icons.schedule_rounded,
            '立即等待（推迟至下一周期）',
            () {
              widget.scheduler.quickWaitTask(row.taskId, profileName: profileName);
              final next = widget.scheduler.currentProfile.configFor(row.taskId).nextRun;
              _showToast('${row.chineseName} 已推迟至 ${formatOasxDateTime(next)}');
            },
          ),
          _oasxIconBtn(
            Icons.tune_rounded,
            '编辑调度器参数',
            () => _openTaskParams(row.taskId),
          ),
          _oasxIconBtn(
            Icons.power_off_outlined,
            '停用此任务调度',
            () {
              widget.scheduler.setTaskEnabled(row.taskId, false);
              _showToast('${row.chineseName} 已停用调度');
            },
          ),
        ],
      ),
    );
  }

  Widget _oasxIconBtn(IconData icon, String tooltip, VoidCallback? onPressed, {Color? color}) => IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 34, height: 34),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: color ?? Colors.white70),
      );

  /// Tab 1: OASX `TaskCatalogPanel` (Grouped collapsible task list with check-circle toggles & quick actions).
  Widget _buildCatalogTab() {
    final catalog = _resolvedCatalog();
    final profile = widget.scheduler.currentProfile;

    final filtered = catalog.where((row) {
      final id = '${row['task'] ?? ''}';
      final cfg = profile.configFor(id);
      final matchFilter = switch (_catalogFilter) {
        _CatalogFilter.all => true,
        _CatalogFilter.enabled => cfg.enabled,
        _CatalogFilter.disabled => !cfg.enabled,
      };
      if (!matchFilter) return false;
      if (_catalogQuery.isEmpty) return true;
      return '${row['name']} $id ${row['group']}'.toLowerCase().contains(_catalogQuery);
    }).toList();

    final orderedGroups = <String>[
      for (final g in kOasxGroupOrder)
        if (filtered.any((r) => '${r['group'] ?? '其他'}' == g)) g,
      for (final g in filtered.map((r) => '${r['group'] ?? '其他'}').toSet())
        if (!kOasxGroupOrder.contains(g)) g,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kTomoeLine),
                ),
                child: TextField(
                  controller: _catalogSearch,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: Colors.white54),
                    hintText: '搜索任务中文名或英文标识…',
                  ),
                  onChanged: (v) => setState(() => _catalogQuery = v.trim().toLowerCase()),
                ),
              ),
            ),
            const SizedBox(width: 10),
            for (final (f, label) in const [
              (_CatalogFilter.all, '全部任务'),
              (_CatalogFilter.enabled, '已启用'),
              (_CatalogFilter.disabled, '未启用'),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: _catalogFilter == f,
                  onSelected: (_) => setState(() => _catalogFilter = f),
                ),
              ),
            TextButton(
              onPressed: () => setState(() {
                if (_expandedGroups.length >= orderedGroups.length) {
                  _expandedGroups.clear();
                } else {
                  _expandedGroups.addAll(orderedGroups);
                }
              }),
              child: Text(
                _expandedGroups.length >= orderedGroups.length ? '全部收起' : '全部展开',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: orderedGroups.isEmpty
              ? const Center(child: Text('未找到匹配的任务', style: TextStyle(color: Colors.white54)))
              : ListView.separated(
                  itemCount: orderedGroups.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final group = orderedGroups[idx];
                    final groupTasks = filtered.where((r) => '${r['group'] ?? '其他'}' == group).toList();
                    final allGroupTasks = catalog.where((r) => '${r['group'] ?? '其他'}' == group).toList();
                    final enabledInGroup = allGroupTasks.where((r) => profile.configFor('${r['task']}').enabled).length;
                    final expanded = _catalogQuery.isNotEmpty || _expandedGroups.contains(group);
                    return Container(
                      decoration: BoxDecoration(
                        color: const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kTomoeLine),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() {
                              if (_expandedGroups.contains(group)) {
                                _expandedGroups.remove(group);
                              } else {
                                _expandedGroups.add(group);
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              child: Row(
                                children: [
                                  Icon(
                                    expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                                    size: 20,
                                    color: kTomoeCyan,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    group,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: enabledInGroup > 0 ? const Color(0x263DDC97) : Colors.white10,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '已启用 $enabledInGroup / ${allGroupTasks.length}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: enabledInGroup > 0 ? const Color(0xFF3DDC97) : Colors.white54,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                  onPressed: () => widget.scheduler.setGroupEnabled(
                                    allGroupTasks
                                        .map((e) => '${e['task']}')
                                        .where((tid) => tid != 'Script' && tid != 'GlobalGame'),
                                    true,
                                  ),
                                  child: const Text('全开', style: TextStyle(fontSize: 11.5)),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  onPressed: () => widget.scheduler.setGroupEnabled(
                                    allGroupTasks
                                        .map((e) => '${e['task']}')
                                        .where((tid) => tid != 'Script' && tid != 'GlobalGame'),
                                    false,
                                  ),
                                    child: const Text('全关', style: TextStyle(fontSize: 11.5, color: Colors.white54)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (expanded) ...[
                            const Divider(height: 1),
                            for (final row in groupTasks)
                              Builder(
                                builder: (_) {
                                  final id = '${row['task']}';
                                  final cfg = profile.configFor(id);
                                  final supported = row['supported'] == true;
                                  final isSystemOnly = id == 'Script' || id == 'GlobalGame';
                                  final oasMeta = _oasConfigSummary[id];
                                  final hasSoul = oasMeta?['has_switch_soul'] == true;
                                  final soulOn = oasMeta?['switch_soul_enabled'] == true;
                                  final soulLabel = '${oasMeta?['switch_soul_label'] ?? ''}'.trim();
                                  final modeHighlights = (oasMeta?['mode_highlights'] as List? ?? const [])
                                      .map((e) => '$e'.trim())
                                      .where((s) => s.isNotEmpty)
                                      .toList();
                                  final grpCount = (oasMeta?['group_count'] as num?)?.toInt() ?? 0;
                                  return InkWell(
                                    onTap: () => _openTaskParams(id),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                      child: Row(
                                        children: [
                                          if (isSystemOnly)
                                            const SizedBox(
                                              width: 30,
                                              height: 30,
                                              child: Icon(Icons.settings_outlined, size: 18, color: kTomoeCyanSoft),
                                            )
                                          else
                                            IconButton(
                                              tooltip: cfg.enabled ? '点击关闭调度' : '点击开启调度',
                                              visualDensity: VisualDensity.compact,
                                              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => widget.scheduler.setTaskEnabled(id, !cfg.enabled),
                                              icon: Icon(
                                                cfg.enabled
                                                    ? Icons.check_circle_rounded
                                                    : Icons.radio_button_unchecked_rounded,
                                                size: 20,
                                                color: cfg.enabled ? const Color(0xFF3DDC97) : Colors.white38,
                                              ),
                                            ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Wrap(
                                              spacing: 7,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  '${row['name']}',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: (cfg.enabled || isSystemOnly) ? FontWeight.w500 : FontWeight.w400,
                                                    color: (cfg.enabled || isSystemOnly) ? Colors.white : Colors.white70,
                                                  ),
                                                ),
                                                Text(id, style: const TextStyle(fontSize: 11, color: Colors.white38)),
                                                if (supported)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0x1E5EC8E8),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      '支持派发',
                                                      style: TextStyle(fontSize: 10, color: kTomoeCyanSoft),
                                                    ),
                                                  ),
                                                if (hasSoul)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: soulOn ? const Color(0x283DDC97) : const Color(0x22F2C14E),
                                                      borderRadius: BorderRadius.circular(4),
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
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0x16FFFFFF),
                                                      borderRadius: BorderRadius.circular(4),
                                                      border: Border.all(color: const Color(0x2AFFFFFF)),
                                                    ),
                                                    child: Text(
                                                      modeHighlights.join(' · '),
                                                      style: const TextStyle(fontSize: 10, color: Colors.white70),
                                                    ),
                                                  )
                                                else if (grpCount > 0)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0x14FFFFFF),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      '$grpCount 组选项',
                                                      style: const TextStyle(fontSize: 10, color: Colors.white54),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          if (!isSystemOnly && cfg.enabled)
                                            Padding(
                                              padding: const EdgeInsets.only(right: 8),
                                              child: Text(
                                                '下次 ${formatOasxShortNextTime(cfg.nextRun)}',
                                                style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                                              ),
                                            ),
                                          if (!isSystemOnly) ...[
                                            _oasxIconBtn(
                                              Icons.flash_on_rounded,
                                              '立即执行',
                                              _dispatchBusy
                                                  ? null
                                                  : () => unawaited(_runTaskNow(profile.name, id)),
                                              color: const Color(0xFFF2C14E),
                                            ),
                                            _oasxIconBtn(
                                              Icons.schedule_rounded,
                                              '立即等待',
                                              () {
                                                widget.scheduler.quickWaitTask(id, profileName: profile.name);
                                                _showToast('${row['name']} 已开启并排入下一周期');
                                              },
                                            ),
                                          ],
                                          _oasxIconBtn(
                                            Icons.tune_rounded,
                                            '编辑任务调度、换御魂与模式参数',
                                            () => _openTaskParams(id),
                                            color: kTomoeCyanSoft,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Inline OASX `TaskParameterPanel` (`Scheduler` + all OAS task-specific parameter groups).
  Widget _buildParameterEditor() {
    final id = _editingTaskId!;
    final draft = _draftConfig!;
    final title = chineseTaskName(id);
    final hasScheduler = id != 'Script' && id != 'GlobalGame';
    final activeProfile = widget.scheduler.activeProfile.trim().isEmpty
        ? (widget.scheduler.profiles.isNotEmpty ? widget.scheduler.profiles.keys.first : '')
        : widget.scheduler.activeProfile.trim();

    Widget argRow(String name, String desc, Widget control) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Colors.white)),
                    const SizedBox(height: 3),
                    Text(desc, style: const TextStyle(fontSize: 11.5, color: Colors.white54, height: 1.35)),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(flex: 5, child: control),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '返回任务列表',
              onPressed: () => setState(() {
                _editingTaskId = null;
                _draftConfig = null;
                _oasConfigDirty = false;
              }),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                hasScheduler ? '$title（$id） · 调度与任务参数' : '$title（$id） · 全局 / 脚本设置',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
            if (hasScheduler)
              OutlinedButton(
                onPressed: () => setState(() {
                  _draftConfig = TaskScheduleConfig.defaultFor(id);
                }),
                child: const Text('恢复默认', style: TextStyle(fontSize: 12)),
              ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _savingParams ? null : _saveTaskParams,
              icon: _savingParams
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : const Icon(Icons.save_outlined, size: 16),
              label: Text(_oasConfigDirty ? '保存参数（有未保存改动）' : '保存参数', style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kTomoeLine),
            ),
            child: ListView(
              children: [
                if (hasScheduler) ...[
                  const Text(
                    '调度器 (Scheduler)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kTomoeCyanSoft),
                  ),
                if (id == 'KekkaiActivation' || id == 'KekkaiUtilize') ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: kTomoeCyan.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kTomoeCyan.withValues(alpha: 0.28)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(Icons.auto_awesome_rounded, size: 15, color: kTomoeCyan),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            id == 'KekkaiActivation'
                                ? '挂卡动态排程：每次执行后自动读取结界卡实际剩余时长并设定下次运行时间（不固定每天 08:00），且同步领取经验酒壶、体力食盒（饭盒）与结界经验。'
                                : '蹭卡收益最大化：每 6 小时可蹭一次，自动扫描同区与跨区好友高星结界卡按收益最大化寄养并按实际倒计时排程，同时自动领取经验酒壶、体力食盒（饭盒）与寄养/结界经验。',
                            style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Divider(height: 20),
                argRow(
                  '启用该功能',
                  '将此任务加入当前实例（${widget.scheduler.activeProfile}）的自动调度队列',
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Switch(
                      value: draft.enabled,
                      onChanged: (v) => setState(() => draft.enabled = v),
                    ),
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '下次运行时间',
                  '小于等于当前时间则进入「队列中」，大于当前时间则在「等待中」排队',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _pickNextRun(id, draft.nextRun),
                        icon: const Icon(Icons.calendar_today_outlined, size: 15),
                        label: Text(formatOasxDateTime(draft.nextRun)),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('设为现在', style: TextStyle(fontSize: 11)),
                            onPressed: () => setState(() => draft.nextRun = DateTime.now()),
                          ),
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('1小时后', style: TextStyle(fontSize: 11)),
                            onPressed: () => setState(() => draft.nextRun = DateTime.now().add(const Duration(hours: 1))),
                          ),
                          if (id == 'KekkaiUtilize')
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text('6小时后', style: TextStyle(fontSize: 11)),
                              onPressed: () =>
                                  setState(() => draft.nextRun = DateTime.now().add(const Duration(hours: 6))),
                            ),
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('明早 08:00', style: TextStyle(fontSize: 11)),
                            onPressed: () => setState(() {
                              final n = DateTime.now().add(const Duration(days: 1));
                              draft.nextRun = DateTime(n.year, n.month, n.day, 8, 0);
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '任务优先级 (Priority)',
                  '范围 0 - 15，数值越小优先级越高（当调度规则为优先级优先时生效）',
                  Row(
                    children: [
                      IconButton(
                        onPressed: draft.priority > 0 ? () => setState(() => draft.priority--) : null,
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                      ),
                      Container(
                        width: 48,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0x18FFFFFF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('${draft.priority}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        onPressed: draft.priority < 15 ? () => setState(() => draft.priority++) : null,
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '成功运行间隔 (DD HH:MM:SS)',
                  '任务成功完成或点击「立即等待」后自动顺延的时间间隔',
                  _TimeDeltaSelector(
                    value: draft.successInterval,
                    onChanged: (v) => setState(() => draft.successInterval = v),
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '失败重试间隔 (DD HH:MM:SS)',
                  '任务执行异常或受阻后自动排入重试队列的间隔',
                  _TimeDeltaSelector(
                    value: draft.failureInterval,
                    onChanged: (v) => setState(() => draft.failureInterval = v),
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '服务器跨天刷新时间',
                  '设置固定时间（如 08:00:00 或 17:30:00）后，等待周期将对齐到该时间点',
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final parts = draft.serverUpdate.split(':');
                          final init = TimeOfDay(
                            hour: parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8,
                            minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
                          );
                          final picked = await showTimePicker(context: context, initialTime: init);
                          if (picked != null && mounted) {
                            setState(() {
                              draft.serverUpdate =
                                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00';
                            });
                          }
                        },
                        icon: const Icon(Icons.access_time_rounded, size: 15),
                        label: Text(draft.serverUpdate.isEmpty ? '未设置（按间隔顺延）' : draft.serverUpdate),
                      ),
                      if (draft.serverUpdate.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => setState(() => draft.serverUpdate = ''),
                          child: const Text('清除', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1),
                argRow(
                  '单次动作步数上限',
                  '派发到模型执行器时的单轮安全步数保护上限',
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final n in const [10, 20, 45, 50, 100])
                        ChoiceChip(
                          label: Text(n == 45 ? '45 步（推荐）' : '$n 步'),
                          selected: draft.maxActions == n,
                          onSelected: (_) => setState(() => draft.maxActions = n),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ],
                OasTaskConfigSection(
                  key: _oasConfigKey,
                  api: widget.api,
                  taskId: id,
                  profile: activeProfile,
                  includeScheduler: false,
                  showOwnSaveBar: false,
                  onDirtyChanged: (d) {
                    if (mounted && _oasConfigDirty != d) {
                      setState(() => _oasConfigDirty = d);
                    }
                  },
                  onSaved: (_) => unawaited(_loadOasConfigSummary(force: true)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Tab 2: Visual Flow Chains & Cron Timers.
  Widget _buildFlowsTab() {
    return ListView(
      children: [
        Row(
          children: [
            const Icon(Icons.alarm_rounded, size: 18, color: kTomoeCyan),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '定时触发计划',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _showTimerDialog(),
              icon: const Icon(Icons.add_alarm_rounded, size: 16),
              label: const Text('添加定时点', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final t in widget.scheduler.timers)
              Builder(
                builder: (_) {
                  final flow = widget.scheduler.flows.where((f) => f.id == t.flowId).firstOrNull;
                  return Container(
                    width: 270,
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    decoration: BoxDecoration(
                      color: t.enabled ? const Color(0x1E5EC8E8) : const Color(0x10FFFFFF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: t.enabled ? const Color(0x555EC8E8) : kTomoeLine,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _showTimerDialog(existing: t),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.hhmm,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w600,
                                    color: t.enabled ? Colors.white : Colors.white54,
                                    letterSpacing: 1,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  t.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                                ),
                                Text(
                                  '关联：${flow?.name ?? t.flowId}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: kTomoeCyanSoft),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Column(
                          children: [
                            Switch(
                              value: t.enabled,
                              onChanged: (v) => widget.scheduler.toggleTimer(t.id, v),
                            ),
                            InkWell(
                              onTap: () => widget.scheduler.deleteTimer(t.id),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.delete_outline_rounded, size: 16, color: Colors.white38),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            const Icon(Icons.account_tree_outlined, size: 18, color: kTomoeCyan),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '预设任务流程链',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _showFlowEditorDialog(),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('新建流程', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.scheduler.flows.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: const Color(0x10FFFFFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kTomoeLine),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_tree_outlined, size: 20, color: Colors.white38),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    '暂无预设任务流程链，点击上方「新建流程」自定义',
                    style: TextStyle(fontSize: 12.5, color: Colors.white60),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    widget.scheduler.restoreDefaultFlows();
                    _showToast('已恢复默认示例流程');
                  },
                  child: const Text('恢复默认示例', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        for (final flow in widget.scheduler.flows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kTomoeLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            flow.name,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                          ),
                          if (flow.note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(flow.note, style: const TextStyle(fontSize: 11.5, color: Colors.white54)),
                            ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        if (!widget.scheduler.applyFlowToProfile(flow, runNow: true)) {
                          _showToast('请先在左侧新建一个配置实例后再排入队列');
                          return;
                        }
                        setState(() => _tab = _OasxTab.overview);
                        _showToast('已将「${flow.name}」共 ${flow.tasks.length} 项排入当前队列');
                      },
                      icon: const Icon(Icons.playlist_add_check_rounded, size: 16),
                      label: const Text('排入队列', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _dispatchBusy ? null : () => unawaited(_runFlowNow(flow)),
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text('立即执行流程', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '编辑流程',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showFlowEditorDialog(existing: flow),
                      icon: const Icon(Icons.edit_outlined, size: 17, color: Colors.white70),
                    ),
                    IconButton(
                      tooltip: '删除流程',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _deleteFlow(flow),
                      icon: const Icon(Icons.delete_outline_rounded, size: 17, color: Colors.white54),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (var i = 0; i < flow.tasks.length; i++) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0x225EC8E8),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0x445EC8E8)),
                        ),
                        child: Text(
                          '${i + 1}. ${chineseTaskName(flow.tasks[i])}',
                          style: const TextStyle(fontSize: 12, color: Colors.white),
                        ),
                      ),
                      if (i + 1 < flow.tasks.length)
                        const Icon(Icons.arrow_forward_rounded, size: 13, color: Colors.white38),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OasxMiniPreviewRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _OasxMiniPreviewRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$label：', style: const TextStyle(color: Colors.white54)),
                TextSpan(
                  text: value,
                  style: TextStyle(color: value.startsWith('暂无') ? Colors.white54 : Colors.white),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}

class _TimeDeltaSelector extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _TimeDeltaSelector({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final dur = parseOasxTimeDelta(value);
    final days = dur.inDays.clamp(0, 30);
    final hours = (dur.inHours % 24).clamp(0, 23);
    final mins = (dur.inMinutes % 60).clamp(0, 59);

    String fmt(int d, int h, int m) =>
        '${d.toString().padLeft(2, '0')} ${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:00';

    Widget unitBox(String suffix, int current, List<int> choices, ValueChanged<int> onPick) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: const Color(0x18FFFFFF),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: kTomoeLine),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: choices.contains(current) ? current : choices.first,
              isDense: true,
              dropdownColor: const Color(0xFF121C26),
              style: const TextStyle(fontSize: 12.5, color: Colors.white),
              items: [
                for (final c in choices) DropdownMenuItem(value: c, child: Text('$c $suffix')),
              ],
              onChanged: (v) {
                if (v != null) onPick(v);
              },
            ),
          ),
        );

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        unitBox('天', days, const [0, 1, 2, 3, 7, 14], (d) => onChanged(fmt(d, hours, mins))),
        unitBox('小时', hours, [for (var i = 0; i < 24; i++) i], (h) => onChanged(fmt(days, h, mins))),
        unitBox('分钟', mins, const [0, 5, 10, 15, 20, 30, 40, 45, 50], (m) => onChanged(fmt(days, hours, m))),
      ],
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'api.dart';
import 'goal_panel.dart';
import 'task_presentation.dart';
import 'theme.dart';

String _taskCnName(String id) => taskLabels[id]?['name'] ?? id;

String _providerBadgeLabel(String provider) => switch (provider.toLowerCase()) {
      'mumu' => 'MuMu',
      'ldplayer' => '雷电',
      'adb' => 'ADB',
      _ => '实例',
    };

Color _providerBadgeColor(String provider) => switch (provider.toLowerCase()) {
      'mumu' => kTomoeCyan,
      'ldplayer' => const Color(0xFFF2C14E),
      'adb' => const Color(0xFF9E8CFF),
      _ => Colors.white60,
    };

Color _goalStateColor(String state) => switch (state) {
      'running' || 'dispatching' => const Color(0xFF3DDC97),
      'pausing' => const Color(0xFFF2C14E),
      'completed' => const Color(0xFF4BE3AC),
      'failed' || 'blocked' => Colors.redAccent,
      'needs_verification' => Colors.orangeAccent,
      'paused' => kTomoeCyanSoft,
      _ => Colors.white54,
    };

/// 多开游戏窗口并行总控台：同屏展示所有模拟器/ADB 窗口状态、独立目标队列、
/// 实时按需画面预览，并支持单窗口独立启停/核实与批量启动/全部紧急暂停。
class MultiWindowGoalDeck extends StatefulWidget {
  final BotApi api;
  final String activeProfile;
  final List<Map<String, dynamic>> emulatorInstances;
  final Map<String, Map<String, dynamic>> allGoals;
  final Map<String, Map<String, dynamic>> devices;
  final List<String> schedulerProfiles;
  final int maxConcurrentRuns;
  final bool defaultAutoRun;
  final ValueChanged<String> onSelectProfile;
  final VoidCallback onOpenEmulatorManager;
  final VoidCallback onGoalsMutated;

  const MultiWindowGoalDeck({
    super.key,
    required this.api,
    required this.activeProfile,
    required this.emulatorInstances,
    required this.allGoals,
    required this.devices,
    required this.schedulerProfiles,
    this.maxConcurrentRuns = 4,
    this.defaultAutoRun = false,
    required this.onSelectProfile,
    required this.onOpenEmulatorManager,
    required this.onGoalsMutated,
  });

  @override
  State<MultiWindowGoalDeck> createState() => _MultiWindowGoalDeckState();
}

class _MultiWindowGoalDeckState extends State<MultiWindowGoalDeck> {
  final Set<String> _busyProfiles = <String>{};
  final Set<String> _previewLoading = <String>{};
  final Map<String, Uint8List> _previewBytes = <String, Uint8List>{};
  final Map<String, String> _previewPages = <String, String>{};
  bool _batchBusy = false;
  bool _collapsed = false;
  String _statusBanner = '';
  bool _statusIsError = false;

  List<String> _orderedProfiles() {
    final ordered = <String>[];
    void add(String p) {
      final c = p.trim();
      if (c.isNotEmpty && !ordered.contains(c)) ordered.add(c);
    }

    for (final inst in widget.emulatorInstances) {
      add('${inst['profile'] ?? ''}');
    }
    for (final p in widget.allGoals.keys) {
      add(p);
    }
    // Only fall back to local scheduler profiles when no live emulator/goal data is present.
    if (ordered.isEmpty) {
      for (final p in widget.schedulerProfiles) {
        add(p);
      }
    }
    if (ordered.isEmpty && widget.activeProfile.trim().isNotEmpty) {
      add(widget.activeProfile);
    }
    return ordered;
  }

  Map<String, dynamic>? _instanceFor(String profile) {
    for (final inst in widget.emulatorInstances) {
      if ('${inst['profile'] ?? ''}' == profile) return inst;
    }
    return null;
  }

  void _setBanner(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusBanner = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _refreshPreview(String profile, {bool fresh = true}) async {
    if (_previewLoading.contains(profile)) return;
    setState(() => _previewLoading.add(profile));
    try {
      final res = await widget.api.botPreview(profile: profile, fresh: fresh, maxWidth: 440);
      if (!mounted) return;
      final b64 = '${res['image_base64'] ?? ''}';
      if (res['ok'] == true && b64.isNotEmpty) {
        setState(() {
          _previewBytes[profile] = base64Decode(b64);
          final pg = '${res['page_guess'] ?? ''}'.trim();
          if (pg.isNotEmpty) _previewPages[profile] = pg;
        });
      } else {
        _setBanner('$profile 画面预览暂不可用：${res['error'] ?? '未授权截图或设备离线'}', isError: true);
      }
    } catch (e) {
      _setBanner('$profile 画面预览失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _previewLoading.remove(profile));
    }
  }

  Future<void> _resumeOne(String profile, Map<String, dynamic> goal) async {
    if (_busyProfiles.contains(profile)) return;
    final gid = '${goal['id'] ?? ''}';
    if (gid.isEmpty) return;
    final steps = goal['steps'] as List? ?? [];
    final idx = (goal['index'] as num? ?? 0).toInt();
    final stepName = idx < steps.length ? _taskCnName('${steps[idx]}') : '—';
    var useAuto = goal['auto_continue'] == true || widget.defaultAutoRun;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: Text('确认启动窗口「$profile」'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('目标：${goal['name'] ?? ''}'),
              const SizedBox(height: 4),
              Text('当前步骤 ${idx + 1}/${steps.length}：$stepName'),
              const SizedBox(height: 10),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('确认后自动连跑该窗口队列', style: TextStyle(fontSize: 13)),
                subtitle: const Text('遇错、超时、未回庭院或点暂停立刻停下；绝不影响其他窗口', style: TextStyle(fontSize: 11)),
                value: useAuto,
                onChanged: (v) => setLocal(() => useAuto = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('保持暂停')),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(useAuto ? '确认启动自动跑' : '确认执行本步'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busyProfiles.add(profile));
    try {
      await widget.api.control('goals/$gid/resume', {
        'confirm_execution': true,
        'request_id': 'deck-$profile-${DateTime.now().microsecondsSinceEpoch}',
        'auto_continue': useAuto,
      });
      _setBanner('窗口 $profile 已派发执行（${useAuto ? '自动跑' : '单步确认'}）');
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('窗口 $profile 启动未确认：$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyProfiles.remove(profile));
    }
  }

  Future<void> _pauseOne(String profile, Map<String, dynamic> goal) async {
    if (_busyProfiles.contains(profile)) return;
    final gid = '${goal['id'] ?? ''}';
    if (gid.isEmpty) return;
    setState(() => _busyProfiles.add(profile));
    try {
      await widget.api.control('goals/$gid/pause', {});
      _setBanner('已向窗口 $profile 发送暂停请求');
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('窗口 $profile 暂停失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyProfiles.remove(profile));
    }
  }

  Future<void> _resolveOne(String profile, Map<String, dynamic> goal, String action) async {
    if (_busyProfiles.contains(profile)) return;
    final gid = '${goal['id'] ?? ''}';
    if (gid.isEmpty) return;
    final isNext = action == 'next_step';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('人工核实窗口「$profile」'),
        content: Text(
          isNext
              ? '确认已核实 $profile 当前游戏画面正常，切至下一步待确认状态（不会自动点击）？'
              : '确认已核实 $profile 当前游戏画面正常，解锁重跑当前步骤（不会自动点击）？',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(isNext ? '切到下一步' : '解锁重跑')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busyProfiles.add(profile));
    try {
      await widget.api.control('goals/$gid/resolve', {
        'action': action,
        'confirm_human_review': true,
      });
      _setBanner('窗口 $profile 已人工核实解锁');
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('窗口 $profile 核实解锁失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyProfiles.remove(profile));
    }
  }

  Future<void> _launchOne(String profile) async {
    if (_busyProfiles.contains(profile)) return;
    setState(() => _busyProfiles.add(profile));
    _setBanner('正在检测并拉起窗口 $profile（模拟器 + 阴阳师）…');
    try {
      final res = await widget.api.ensureEmulators(target: profile, launchEmulator: true, launchGame: true);
      final ok = res['ok'] == true;
      _setBanner('$profile：${res['summary'] ?? (ok ? '已就绪' : res['error'] ?? '拉起未完成')}', isError: !ok);
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('拉起窗口 $profile 失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyProfiles.remove(profile));
    }
  }

  Future<void> _batchResumePaused() async {
    if (_batchBusy) return;
    final pausedEntries = widget.allGoals.entries
        .where((e) => '${e.value['state'] ?? ''}' == 'paused')
        .toList();
    if (pausedEntries.isEmpty) {
      _setBanner('当前没有处于「已暂停 / 待确认」状态的窗口目标', isError: true);
      return;
    }
    var useAuto = widget.defaultAutoRun;
    final selected = pausedEntries.map((e) => e.key).toSet();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: const Text('批量并行启动多窗口目标'),
          content: SizedBox(
            width: 500,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '勾选要同时启动的游戏窗口；每个窗口运行在独立子进程与设备锁下，互不阻塞，单窗口异常自动隔离暂停：',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                for (final e in pausedEntries)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: selected.contains(e.key),
                    onChanged: (v) => setLocal(() {
                      if (v == true) {
                        selected.add(e.key);
                      } else {
                        selected.remove(e.key);
                      }
                    }),
                    title: Text(e.key, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      () {
                        final steps = e.value['steps'] as List? ?? [];
                        final idx = (e.value['index'] as num? ?? 0).toInt();
                        final cur = idx < steps.length ? _taskCnName('${steps[idx]}') : '—';
                        return '第 ${idx + 1}/${steps.length} 步：$cur · ${e.value['name'] ?? ''}';
                      }(),
                      style: const TextStyle(fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const Divider(height: 16),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用自动连跑模式', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('关闭则每个窗口仅执行当前 1 步后停下等待确认', style: TextStyle(fontSize: 11)),
                  value: useAuto,
                  onChanged: (v) => setLocal(() => useAuto = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text('确认并行启动 (${selected.length} 窗口)'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted || selected.isEmpty) return;
    setState(() => _batchBusy = true);
    try {
      final res = await widget.api.batchResumeGoals(
        confirmExecution: true,
        requestId: 'batch-ui-${DateTime.now().microsecondsSinceEpoch}',
        profiles: selected.toList(),
        autoContinue: useAuto,
      );
      final startedN = (res['started_count'] as num? ?? 0).toInt();
      final errs = res['errors'] is Map ? res['errors'] as Map : const {};
      _setBanner(
        errs.isEmpty
            ? '已并行启动 $startedN 个游戏窗口'
            : '已启动 $startedN 个窗口；部分未启动：${errs.entries.map((e) => '${e.key}(${e.value})').join('；')}',
        isError: errs.isNotEmpty,
      );
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('批量启动失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  Future<void> _batchPauseAll() async {
    if (_batchBusy) return;
    setState(() => _batchBusy = true);
    try {
      final res = await widget.api.batchPauseGoals();
      final pausedN = (res['paused_count'] as num? ?? 0).toInt();
      final stoppedRuns = (res['stopped_run_ids'] as List? ?? []).length;
      _setBanner('已发送全部暂停指令（暂停目标 $pausedN 个，停止在途进程 $stoppedRuns 个）');
      widget.onGoalsMutated();
    } catch (e) {
      _setBanner('全部暂停失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w500)),
      );

  Widget _buildWindowCard(String profile) {
    final inst = _instanceFor(profile);
    final goal = widget.allGoals[profile];
    final dev = widget.devices[profile];
    final isFocused = profile == widget.activeProfile;
    final busy = _busyProfiles.contains(profile) || _batchBusy;
    final provider = '${inst?['provider'] ?? inst?['source'] ?? 'mumu'}';
    final serial = '${inst?['serial'] ?? ''}';
    final resolution = '${inst?['resolution'] ?? ''}';
    final resOk = inst?['resolution_ok'];
    final emuUp = inst?['emulator_running'] == true || inst?['adb_online'] == true;
    final gameState = '${inst?['game_state'] ?? (emuUp ? 'not_running' : 'emulator_offline')}';
    final gState = '${goal?['state'] ?? ''}';
    final steps = goal?['steps'] as List? ?? [];
    final idx = (goal?['index'] as num? ?? 0).toInt();
    final curStepLabel = (goal != null && idx < steps.length) ? _taskCnName('${steps[idx]}') : '尚未安排目标';
    final isRunning = ['running', 'dispatching', 'pausing'].contains(gState);
    final canResolve = ['needs_verification', 'failed', 'blocked'].contains(gState);
    final preview = _previewBytes[profile];
    final previewLoading = _previewLoading.contains(profile);
    final occupied = dev?['state'] == 'occupied';

    final (gameText, gameColor) = switch (gameState) {
      'foreground' => ('游戏前台', const Color(0xFF3DDC97)),
      'background' => ('游戏后台', kTomoeCyan),
      'not_running' => ('未开游戏', Colors.orangeAccent),
      'not_installed' => ('未装阴阳师', Colors.white54),
      _ => ('离线', Colors.white38),
    };

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isFocused ? const Color(0x205EC8E8) : const Color(0x160C1622),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isRunning
              ? const Color(0x883DDC97)
              : (isFocused ? const Color(0x885EC8E8) : kTomoeLine),
          width: isFocused || isRunning ? 1.2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${inst?['name'] ?? profile}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    _chip(_providerBadgeLabel(provider), _providerBadgeColor(provider)),
                    _chip(gameText, gameColor),
                    if (isFocused) _chip('详情聚焦', kTomoeCyan),
                  ],
                ),
              ),
              Tooltip(
                message: '刷新该窗口实时缩略图（只读截屏）',
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: previewLoading ? null : () => _refreshPreview(profile, fresh: true),
                  icon: previewLoading
                      ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8))
                      : const Icon(Icons.photo_camera_outlined, size: 15, color: Colors.white70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              '配置 $profile',
              if (serial.isNotEmpty) serial,
              if (resolution.isNotEmpty) resOk == false ? '分辨率 $resolution (建议1280×720)' : resolution,
              if (occupied) '执行进程占用中',
            ].join(' · '),
            style: TextStyle(
              fontSize: 10.5,
              color: resOk == false ? Colors.orangeAccent : Colors.white54,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (preview != null) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('$profile 画面预览${_previewPages[profile] != null ? ' · ${_previewPages[profile]}' : ''}'),
                  content: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760, maxHeight: 460),
                    child: Image.memory(preview, fit: BoxFit.contain),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭')),
                  ],
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Stack(
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Image.memory(preview, fit: BoxFit.cover),
                    ),
                    if (_previewPages[profile] != null)
                      Positioned(
                        left: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _previewPages[profile]!,
                            style: const TextStyle(fontSize: 10, color: Color(0xFF9DF0C7)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 7),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: _goalStateColor(gState), shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  goal == null
                      ? '暂无目标 · 在下方勾选此窗口并保存任务'
                      : '${goalStateLabel(gState)} · ${idx + 1}/${steps.length} $curStepLabel',
                  style: TextStyle(fontSize: 11.5, color: _goalStateColor(gState), fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (goal != null && '${goal['reason'] ?? ''}'.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              '${goal['reason']}',
              style: const TextStyle(fontSize: 10.5, color: Colors.white60),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (goal != null && gState == 'paused')
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  onPressed: busy ? null : () => _resumeOne(profile, goal),
                  icon: const Icon(Icons.play_arrow_rounded, size: 15),
                  label: const Text('启动', style: TextStyle(fontSize: 11)),
                ),
              if (goal != null && isRunning)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: const Color(0x33FFA726),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  onPressed: busy ? null : () => _pauseOne(profile, goal),
                  icon: const Icon(Icons.pause_rounded, size: 15),
                  label: const Text('暂停', style: TextStyle(fontSize: 11)),
                ),
              if (goal != null && canResolve)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  ),
                  onPressed: busy ? null : () => _resolveOne(profile, goal, 'retry_step'),
                  child: const Text('核实重跑', style: TextStyle(fontSize: 11)),
                ),
              if (goal != null && canResolve && idx + 1 < steps.length)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  ),
                  onPressed: busy ? null : () => _resolveOne(profile, goal, 'next_step'),
                  child: const Text('下一步', style: TextStyle(fontSize: 11)),
                ),
              if (gameState != 'foreground')
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: busy ? null : () => _launchOne(profile),
                  icon: const Icon(Icons.rocket_launch_outlined, size: 13),
                  label: const Text('拉起游戏', style: TextStyle(fontSize: 11)),
                ),
              if (!isFocused)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: () => widget.onSelectProfile(profile),
                  child: const Text('聚焦详情', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _orderedProfiles();
    final runningN = widget.allGoals.values
        .where((g) => ['running', 'dispatching', 'pausing'].contains('${g['state'] ?? ''}'))
        .length;
    final pausedN = widget.allGoals.values.where((g) => '${g['state'] ?? ''}' == 'paused').length;
    final reviewN = widget.allGoals.values.where((g) => '${g['state'] ?? ''}' == 'needs_verification').length;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kTomoeGlassStrong,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x445EC8E8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.grid_view_rounded, size: 17, color: kTomoeCyan),
              Text(
                '多开窗口并行总控台（${profiles.length} 窗口 · 并行上限 ${widget.maxConcurrentRuns}）',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
              ),
              _chip('运行中 $runningN', runningN > 0 ? const Color(0xFF3DDC97) : Colors.white54),
              _chip('待确认 $pausedN', pausedN > 0 ? kTomoeCyanSoft : Colors.white54),
              if (reviewN > 0) _chip('待核实 $reviewN', Colors.orangeAccent),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                onPressed: (_batchBusy || pausedN == 0) ? null : _batchResumePaused,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: Text('批量并行启动 ($pausedN)', style: const TextStyle(fontSize: 11.5)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: runningN > 0 ? Colors.orangeAccent : Colors.white60,
                  side: BorderSide(color: runningN > 0 ? Colors.orangeAccent.withValues(alpha: 0.6) : kTomoeLine),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                ),
                onPressed: _batchBusy ? null : _batchPauseAll,
                icon: const Icon(Icons.pause_circle_outline, size: 15),
                label: const Text('全部紧急暂停', style: TextStyle(fontSize: 11.5)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: widget.onOpenEmulatorManager,
                icon: const Icon(Icons.devices_other_rounded, size: 15),
                label: const Text('管理多开/雷电/ADB', style: TextStyle(fontSize: 11.5)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => setState(() => _collapsed = !_collapsed),
                icon: Icon(_collapsed ? Icons.expand_more : Icons.expand_less, size: 16),
                label: Text(_collapsed ? '展开卡片墙' : '收起卡片墙', style: const TextStyle(fontSize: 11)),
              ),
            ],
          ),
          if (_statusBanner.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _statusBanner,
              style: TextStyle(
                fontSize: 11.5,
                color: _statusIsError ? Colors.orangeAccent : const Color(0xFF9DF0C7),
              ),
            ),
          ],
          if (!_collapsed) ...[
            const SizedBox(height: 10),
            if (profiles.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(
                  color: const Color(0x140C1622),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kTomoeLine),
                ),
                child: const Text(
                  '暂未检测到本机模拟器或 ADB 窗口。请先启动 MuMu / 雷电模拟器，或点击上方「管理多开/雷电/ADB」刷新检测或手动绑定设备。',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
              )
            else
              LayoutBuilder(
                builder: (_, constraints) {
                  final cols = constraints.maxWidth >= 980 ? 3 : (constraints.maxWidth >= 600 ? 2 : 1);
                  final spacing = 10.0;
                  final cardWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final p in profiles)
                        SizedBox(
                          width: cardWidth,
                          child: _buildWindowCard(p),
                        ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

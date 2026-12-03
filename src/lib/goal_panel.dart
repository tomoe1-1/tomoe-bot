import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'api.dart';
import 'task_presentation.dart';
import 'theme.dart';

String goalStateLabel(String state) => const {
      'paused': '已暂停 · 待确认',
      'running': '执行中',
      'pausing': '正在暂停',
      'dispatching': '正在派发',
      'completed': '已完成',
      'failed': '执行失败',
      'blocked': '暂不支持',
      'needs_verification': '待人工核实',
      'abandoned': '已未完成搁置（非完成）',
    }[state] ?? '暂无目标';

Color _goalAccent(String state, bool hasError) {
  if (hasError) return Colors.orangeAccent;
  return switch (state) {
    'running' || 'dispatching' => const Color(0xFF3DDC97),
    'completed' => const Color(0xFF4BE3AC),
    'pausing' => const Color(0xFFF2C14E),
    'needs_verification' => Colors.orangeAccent,
    'failed' || 'blocked' => const Color(0xFFFF6B6B),
    'paused' => kTomoeCyan,
    'abandoned' => const Color(0xFF94A3B8),
    _ => Colors.white54,
  };
}

IconData _goalIcon(String state, bool hasError) {
  if (hasError) return Icons.wifi_off_rounded;
  return switch (state) {
    'running' || 'dispatching' => Icons.play_arrow_rounded,
    'completed' => Icons.check_circle_rounded,
    'pausing' => Icons.hourglass_top_rounded,
    'needs_verification' => Icons.verified_user_outlined,
    'failed' || 'blocked' => Icons.error_outline_rounded,
    'paused' => Icons.pause_circle_outline_rounded,
    'abandoned' => Icons.layers_clear_outlined,
    _ => Icons.flag_outlined,
  };
}

class GoalPanel extends StatefulWidget {
  final BotApi api;
  final ValueChanged<Map<String, dynamic>?>? onGoalChanged;
  final ValueChanged<Map<String, Map<String, dynamic>>>? onAllGoalsChanged;
  final bool autoRunMode;
  final ValueChanged<bool>? onAutoRunModeChanged;
  final String activeProfile;
  const GoalPanel({
    super.key,
    required this.api,
    this.onGoalChanged,
    this.onAllGoalsChanged,
    this.autoRunMode = false,
    this.onAutoRunModeChanged,
    this.activeProfile = 'tomoe1',
  });
  @override
  State<GoalPanel> createState() => GoalPanelState();
}

class GoalPanelState extends State<GoalPanel> {
  Map<String, dynamic>? goal;
  String error = '', receiptError = '';
  Map<String, dynamic>? reconciliation;
  bool reconciling = false;
  Map<String, dynamic> device = {};
  bool busy = false, loading = false;
  bool? localAutoRunOverride;
  bool _showDetails = false;
  Timer? timer;

  bool get effectiveAutoRun => localAutoRunOverride ?? widget.autoRunMode;

  Future<void> toggleAutoRun(bool value) async {
    setState(() => localAutoRunOverride = value);
    widget.onAutoRunModeChanged?.call(value);
    final g = goal;
    final state = '${g?['state'] ?? ''}';
    if (g != null && !['completed', 'abandoned'].contains(state)) {
      try {
        final data = await widget.api.control('goals/${g['id']}/mode', {'auto_continue': value});
        if (mounted && data['goal'] is Map) {
          setState(() => goal = Map<String, dynamic>.from(data['goal']));
        }
      } catch (e) {
        if (mounted) setState(() => error = '执行模式同步失败：$e');
      }
    }
  }

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => load());
  }

  @override
  void didUpdateWidget(covariant GoalPanel old) {
    super.didUpdateWidget(old);
    if (old.autoRunMode != widget.autoRunMode) {
      localAutoRunOverride = null;
    }
    if (old.api != widget.api || old.activeProfile != widget.activeProfile) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  String get _effectiveProfile => widget.activeProfile.trim().isEmpty ? 'tomoe1' : widget.activeProfile.trim();

  void _emitAllGoalsFrom(Map<String, dynamic> data) {
    final raw = data['goals'];
    if (raw is Map && widget.onAllGoalsChanged != null) {
      final parsed = <String, Map<String, dynamic>>{};
      raw.forEach((k, v) {
        if (v is Map) parsed['$k'] = Map<String, dynamic>.from(v);
      });
      widget.onAllGoalsChanged?.call(parsed);
    }
  }

  Future<void> load() async {
    if (loading) return;
    loading = true;
    try {
      final prof = _effectiveProfile;
      final endpoint = prof == 'tomoe1'
          ? 'goals/current'
          : 'goals/current?profile=${Uri.encodeQueryComponent(prof)}';
      final data = await widget.api.control(endpoint);
      if (mounted) {
        Map<String, dynamic>? next;
        if (data['goals'] is Map) {
          final rawForProf = (data['goals'] as Map)[prof];
          if (rawForProf is Map) {
            next = Map<String, dynamic>.from(rawForProf);
          }
        } else if (data['goal'] is Map) {
          next = Map<String, dynamic>.from(data['goal'] as Map);
        }
        final changed = next?['id'] != goal?['id'] ||
            next?['state'] != goal?['state'] ||
            next?['index'] != goal?['index'] ||
            next?['run_id'] != goal?['run_id'] ||
            next?['config'] != goal?['config'];
        setState(() {
          if (next?['id'] != goal?['id'] || next?['run_id'] != goal?['run_id']) {
            reconciliation = null;
            receiptError = '';
            _showDetails = false;
          }
          goal = next;
          device = Map<String, dynamic>.from(data['device'] as Map? ?? {});
          error = '';
        });
        _emitAllGoalsFrom(data);
        if (changed) widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '控制端离线 / 未知，缓存不是实时状态：$e');
    } finally {
      loading = false;
    }
  }

  Future<void> prepare(List<String> steps, int budget, {String text = '', String? profile}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final targetProfile = (profile ?? widget.activeProfile).trim().isEmpty
          ? 'tomoe1'
          : (profile ?? widget.activeProfile).trim();
      final data = await widget.api.control('goals/prepare', {
        'steps': steps,
        'max_actions': budget,
        'text': text,
        'config': targetProfile,
      });
      if (mounted) {
        final next = Map<String, dynamic>.from(data['goal']);
        setState(() {
          goal = next;
          reconciliation = null;
          receiptError = '';
          _showDetails = false;
          error = '';
        });
        _emitAllGoalsFrom(data);
        widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '目标未保存，未执行：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pause() async {
    if (busy || goal == null) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.control('goals/${goal!['id']}/pause', {});
      if (mounted) {
        final next = Map<String, dynamic>.from(data['goal']);
        setState(() => goal = next);
        widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '暂停未确认：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> abandon() async {
    if (busy || goal == null) return;
    final id = goal!['id'];
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('搁置当前目标'),
        content: Text(
          '目标：${goal!['name']}\n'
          '搁置后可重新保存新目标，不会标记完成，也不会操作游戏。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton.tonal(onPressed: () => Navigator.pop(c, true), child: const Text('确认未完成搁置')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.control('goals/$id/abandon', {});
      if (mounted) {
        final next = Map<String, dynamic>.from(data['goal']);
        setState(() {
          goal = next;
          error = '';
        });
        widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '未完成搁置失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clearGoal() async {
    if (busy || goal == null) return;
    final current = goal!;
    final id = '${current['id'] ?? ''}'.trim();
    if (id.isEmpty) return;
    final state = '${current['state'] ?? ''}';
    if (['running', 'pausing', 'dispatching'].contains(state)) return;
    final goalProfile = '${current['config'] ?? _effectiveProfile}'.trim().isEmpty
        ? _effectiveProfile
        : '${current['config'] ?? _effectiveProfile}'.trim();
    final isTerminal = state == 'abandoned' || state == 'completed';
    if (!isTerminal) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('清空任务目标（$goalProfile）'),
          content: Text(
            '目标：${current['name'] ?? ''}\n'
            '当前状态：${goalStateLabel(state)}\n'
            '清空后将移除该窗口的当前任务目标显示，不会标记完成，也不会操作游戏。',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton.tonal(onPressed: () => Navigator.pop(c, true), child: const Text('确认清空')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      final data = await widget.api.control('goals/${Uri.encodeComponent(id)}/clear', {});
      if (mounted) {
        setState(() {
          goal = null;
          reconciliation = null;
          receiptError = '';
          _showDetails = false;
          error = '';
        });
        _emitAllGoalsFrom(data);
        widget.onGoalChanged?.call(null);
      }
    } catch (e) {
      if (mounted) setState(() => error = '清空任务目标失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resolve(String action) async {
    if (busy || goal == null) return;
    final id = goal!['id'];
    final steps = goal!['steps'] as List? ?? [];
    final idx = (goal!['index'] as num? ?? 0).toInt();
    final curTask = idx < steps.length ? '${steps[idx]}' : '';
    final curLabel = taskLabels[curTask]?['name'] ?? curTask;
    final isNext = action == 'next_step';
    final nextTask = isNext && idx + 1 < steps.length ? '${steps[idx + 1]}' : '';
    final nextLabel = taskLabels[nextTask]?['name'] ?? nextTask;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(isNext ? '人工核实并进入下一步' : '人工核实并解锁重跑'),
        content: Text(
          isNext
              ? '当前 ${idx + 1}/${steps.length}：$curLabel → 下一步：$nextLabel\n\n确认游戏画面正常后切到下一步「待确认」状态（不会自动点击）。'
              : '当前 ${idx + 1}/${steps.length}：$curLabel\n\n确认游戏画面正常后解锁为「待确认」状态（不会自动点击）。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(isNext ? '确认切到下一步' : '确认解锁重试'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.control('goals/$id/resolve', {
        'action': action,
        'confirm_human_review': true,
      });
      if (mounted) {
        final next = Map<String, dynamic>.from(data['goal']);
        setState(() {
          goal = next;
          reconciliation = null;
          receiptError = '';
          _showDetails = false;
          error = '';
        });
        _emitAllGoalsFrom(data);
        widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '人工核实解锁失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resume({bool? autoContinueOverride}) async {
    if (busy || goal == null) return;
    final id = goal!['id'];
    final useAuto = autoContinueOverride ?? effectiveAutoRun;
    final steps = goal!['steps'] as List? ?? [];
    final idx = (goal!['index'] as num? ?? 0).toInt();
    final goalProfile = '${goal!['config'] ?? _effectiveProfile}'.trim().isEmpty
        ? _effectiveProfile
        : '${goal!['config'] ?? _effectiveProfile}'.trim();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(useAuto ? '确认启动「自动跑」队列（$goalProfile）' : '确认执行当前步骤（$goalProfile）'),
        content: Text(
          useAuto
              ? '目标：${goal!['name']}（${idx + 1}/${steps.length}）\n按顺序自动跑完队列，遇错、受阻或点暂停即停。'
              : '目标：${goal!['name']}（${idx + 1}/${steps.length}）\n仅执行当前 1 步，完成后暂停等待下次确认。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('保持暂停')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(useAuto ? '确认启动自动跑' : '确认本次执行'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.control('goals/$id/resume', {
        'confirm_execution': true,
        'request_id': 'ui-${DateTime.now().microsecondsSinceEpoch}',
        if (useAuto) 'auto_continue': true,
      });
      if (mounted) {
        final next = Map<String, dynamic>.from(data['goal']);
        setState(() {
          goal = next;
          reconciliation = null;
          receiptError = '';
          _showDetails = false;
          error = '';
        });
        _emitAllGoalsFrom(data);
        widget.onGoalChanged?.call(next);
      }
    } catch (e) {
      if (mounted) setState(() => error = '本次派发结果未确认，不会重发：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reconcile() async {
    if (reconciling || goal?['run_id'] == null) return;
    final id = goal!['id'], runId = goal!['run_id'];
    setState(() {
      reconciling = true;
      receiptError = '';
    });
    try {
      // No body means GET. This endpoint never confirms execution or mutates goals.
      final data = await widget.api.control('goals/$id/reconcile');
      if (mounted && goal?['id'] == id && goal?['run_id'] == runId) {
        setState(() {
          reconciliation = Map<String, dynamic>.from(data);
          _showDetails = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => receiptError = '只读对账失败；未重试、未执行：$e');
    } finally {
      if (mounted) setState(() => reconciling = false);
    }
  }

  Widget _pill(
    String text,
    Color fg, {
    Color? bg,
    Color? border,
    IconData? icon,
    bool dot = false,
    VoidCallback? onTap,
  }) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? fg.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border ?? fg.withValues(alpha: 0.34)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w500, height: 1.2),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: child,
    );
  }

  Widget _buildModeSwitch() {
    Widget seg(String label, bool active, Color activeFg, Color activeBg, Color activeBorder, VoidCallback? onTap) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? activeBorder : Colors.transparent),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? activeFg : Colors.white54,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0x7A070A0F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kTomoeLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg(
            '人工确认',
            !effectiveAutoRun,
            kTomoeCyanSoft,
            const Color(0x2B5EC8E8),
            const Color(0x665EC8E8),
            busy ? null : () => toggleAutoRun(false),
          ),
          const SizedBox(width: 2),
          seg(
            '自动跑',
            effectiveAutoRun,
            const Color(0xFF56E8A8),
            const Color(0x2B3DDC97),
            const Color(0x663DDC97),
            busy ? null : () => toggleAutoRun(true),
          ),
        ],
      ),
    );
  }

  Widget _buildClearButton(Map<String, dynamic>? g, String state) {
    final isActiveRun = ['running', 'pausing', 'dispatching'].contains(state);
    final canClear = g != null && !isActiveRun;
    final enabled = canClear && !busy && error.isEmpty;
    final tooltipMsg = g == null
        ? '当前暂无可清空的任务目标'
        : isActiveRun
            ? '目标执行或停止中，请先暂停后再清空'
            : '清空当前窗口的任务目标（不会操作游戏）';
    return Tooltip(
      message: tooltipMsg,
      child: SizedBox(
        height: 30,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            backgroundColor: enabled ? const Color(0x66080B10) : Colors.transparent,
            foregroundColor: Colors.white70,
            disabledForegroundColor: Colors.white30,
            side: BorderSide(
              color: enabled ? kTomoeLine : Colors.white.withValues(alpha: 0.08),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: enabled ? clearGoal : null,
          icon: const Icon(Icons.delete_outline_rounded, size: 14.5),
          label: const Text('清空目标', style: TextStyle(fontSize: 11.5)),
        ),
      ),
    );
  }

  Widget _buildPrimaryAction(String state) {
    final isActiveRun = ['running', 'pausing', 'dispatching'].contains(state);
    if (isActiveRun) {
      return SizedBox(
        height: 30,
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0x2EFFA726),
            foregroundColor: Colors.orangeAccent,
            side: const BorderSide(color: Color(0x55FFA726)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: busy || error.isNotEmpty ? null : pause,
          icon: const Icon(Icons.pause_rounded, size: 15),
          label: const Text('暂停目标', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      );
    }

    final enabled = !busy && error.isEmpty && state == 'paused';
    final tooltipMsg = state == 'paused'
        ? (effectiveAutoRun ? '二次确认后按顺序自动跑完队列' : '二次确认后执行当前 1 步')
        : (state == 'needs_verification' || state == 'failed' || state == 'blocked')
            ? '需先核实解锁本步或搁置后再启动'
            : '请先在下方选择任务并保存目标';

    return Tooltip(
      message: tooltipMsg,
      child: SizedBox(
        height: 30,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: effectiveAutoRun
                ? const Color(0xFF3DDC97)
                : kTomoeCyan.withValues(alpha: 0.92),
            foregroundColor: const Color(0xFF061015),
            disabledBackgroundColor: Colors.white.withValues(alpha: 0.06),
            disabledForegroundColor: Colors.white38,
            side: enabled ? BorderSide.none : BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: enabled ? () => resume() : null,
          icon: const Icon(Icons.play_arrow_rounded, size: 16),
          label: Text(
            effectiveAutoRun ? '确认启动自动跑' : '确认执行 / 续接',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _buildNoticeBar({
    required Color color,
    required IconData icon,
    required String text,
    List<Widget> actions = const [],
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final textRow = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: color, height: 1.35),
                ),
              ),
            ],
          );
          if (actions.isEmpty) return textRow;
          final actionsWrap = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
          if (constraints.maxWidth >= 620) {
            return Row(
              children: [
                Expanded(child: textRow),
                const SizedBox(width: 10),
                actionsWrap,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              textRow,
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: actionsWrap),
            ],
          );
        },
      ),
    );
  }

  bool _isRedundantReason(String reason, String state) {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) return true;
    final stateLbl = goalStateLabel(state);
    if (trimmed == stateLbl) return true;
    if (state == 'abandoned' && trimmed.contains('未完成搁置')) return true;
    if (state == 'completed' && trimmed == '已完成') return true;
    if (state == 'paused' && (trimmed == '目标已保存' || trimmed.startsWith('目标已保存'))) return true;
    if (state == 'needs_verification' && (trimmed == '待核验' || trimmed == '待人工核实')) return true;
    if (state == 'pausing' && trimmed == '等待在途动作退出') return true;
    return false;
  }

  @override
  Widget build(BuildContext c) {
    final g = goal;
    final state = '${g?['state'] ?? ''}';
    final steps = g?['steps'] as List? ?? [];
    final rawVerification = reconciliation?['verification'] ?? g?['last_verification'];
    final verification = rawVerification is Map ? rawVerification : null;
    final evidenceState = '${verification?['state'] ?? ''}';
    final evidenceLabel = const {
      'completed': '回执一致',
      'failed': '失败',
      'unknown': '未知',
      'needs_verification': '待验证',
    }[evidenceState] ?? evidenceState;
    final cleanup = verification?['cleanup_verification'] is Map
        ? Map<String, dynamic>.from(verification!['cleanup_verification'] as Map)
        : null;
    final certificate = verification?['certificate'] is Map
        ? Map<String, dynamic>.from(verification!['certificate'] as Map)
        : null;
    final canAbandon = ['needs_verification', 'paused', 'blocked', 'failed'].contains(state);
    final canResolve = ['needs_verification', 'failed', 'blocked'].contains(state);
    final curIndex = (g?['index'] as num? ?? 0).toInt();
    final canNextStep = canResolve && curIndex + 1 < steps.length;
    final runningAuto = g?['auto_continue'] == true && ['running', 'dispatching'].contains(state);
    final stepResults = g?['step_results'] as List? ?? [];
    final lastResult = g?['last_result'] is Map ? Map<String, dynamic>.from(g!['last_result'] as Map) : null;
    final lastStatus = '${lastResult?['status'] ?? ''}';
    final lastStats = lastResult?['stats'] is Map ? Map<String, dynamic>.from(lastResult!['stats'] as Map) : null;
    final lastCleanup = lastStats?['cleanup'] is Map ? Map<String, dynamic>.from(lastStats!['cleanup'] as Map) : null;
    final rawReason = '${verification?['reported_reason'] ?? verification?['terminal_reason'] ?? lastStats?['reason'] ?? lastResult?['reason'] ?? ''}'.trim();
    final reasonCn = terminalReasonLabel(rawReason);
    final courtyardVerified = cleanup?['verified'] == true ||
        (lastCleanup?['state'] == 'courtyard_observed' && lastCleanup?['at_courtyard'] == true) ||
        lastStats?['courtyard_verified'] == true ||
        verification?['courtyard_verified'] == true;
    final taskCompleted = lastStats?['task_completed'] == true || evidenceState == 'completed' || state == 'completed';
    final isBadReason = isUnconfirmedOrFailureReason(rawReason);
    final actionsNum = lastStats?['actions'];
    final healCounts = g?['self_heal_counts'] is Map ? Map<String, dynamic>.from(g!['self_heal_counts'] as Map) : const <String, dynamic>{};
    final totalHeals = healCounts.values.fold<int>(0, (sum, v) => sum + (v is num ? v.toInt() : 0));

    final accent = _goalAccent(state, error.isNotEmpty);
    final devStateRaw = '${device['state'] ?? ''}';
    final devOwners = (device['owners'] as List? ?? []).length;
    final devColor = switch (devStateRaw) {
      'free' => const Color(0xFF7DD3C0),
      'occupied' => Colors.orangeAccent,
      _ => Colors.white54,
    };
    final devText = device.isEmpty
        ? _effectiveProfile
        : '$_effectiveProfile · ${deviceStateLabel(devStateRaw)}${devOwners > 0 ? ' ($devOwners)' : ''}';
    final devTooltip = '${device['reason'] ?? ''}'.trim().isNotEmpty
        ? '${device['reason']}（占用进程 $devOwners）'
        : '目标窗口：$_effectiveProfile';

    final curTaskId = curIndex < steps.length ? '${steps[curIndex]}' : '';
    final curTaskCn = taskLabels[curTaskId]?['name'] ?? '';
    final curPrimaryTitle = curTaskCn.isNotEmpty ? curTaskCn : (curTaskId.isNotEmpty ? curTaskId : '${g?['name'] ?? '—'}');
    final curSubId = curTaskCn.isNotEmpty && curTaskId.isNotEmpty && curTaskCn != curTaskId ? curTaskId : '';
    final goalNameRaw = '${g?['name'] ?? ''}'.trim();
    final isTechnicalSlug = goalNameRaw.contains('-') && (curTaskId.isNotEmpty && goalNameRaw.contains(curTaskId));
    final showGoalNameTag = goalNameRaw.isNotEmpty &&
        goalNameRaw != curPrimaryTitle &&
        goalNameRaw != curTaskId &&
        !isTechnicalSlug;
    final gReason = '${g?['reason'] ?? ''}'.trim();
    final hasExtraReason = !_isRedundantReason(gReason, state);
    final hasDetails = verification != null ||
        cleanup != null ||
        (certificate != null && '${certificate['claim'] ?? ''}'.isNotEmpty) ||
        reconciliation != null ||
        hasExtraReason ||
        isTechnicalSlug;
    final detailsVisible = _showDetails && hasDetails;

    final evidenceColor = switch (evidenceState) {
      'completed' => const Color(0xFF3DDC97),
      'failed' => const Color(0xFFFF6B6B),
      'needs_verification' => const Color(0xFFF2C14E),
      _ => Colors.white60,
    };

    String shortStepLabel(Object? raw) {
      final id = '$raw';
      final cn = taskLabels[id]?['name'];
      return cn != null && cn.isNotEmpty ? cn : id;
    }

    final hasProofPills = (g?['run_id'] != null &&
            (reasonCn.isNotEmpty ||
                courtyardVerified ||
                totalHeals > 0 ||
                lastStats?['ka_invite_verified'] == true ||
                lastStats?['ku_placed_verified'] == true)) ||
        (verification != null && !detailsVisible);
    final hasProofRow = hasProofPills || (hasDetails && detailsVisible);

    final headerLeft = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: accent.withValues(alpha: 0.38)),
          ),
          child: Icon(_goalIcon(state, error.isNotEmpty), size: 15, color: accent),
        ),
        const Text(
          '任务目标',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kTomoeText),
        ),
        _pill(
          error.isNotEmpty ? '连接/回执待核实' : goalStateLabel(state),
          accent,
          dot: true,
        ),
        Tooltip(
          message: devTooltip,
          child: _pill(
            devText,
            devColor,
            bg: Colors.white.withValues(alpha: 0.05),
            border: Colors.white.withValues(alpha: 0.12),
            dot: device.isNotEmpty,
          ),
        ),
        if (runningAuto)
          _pill(
            '自动连跑中',
            const Color(0xFF3DDC97),
            icon: Icons.bolt_rounded,
          ),
      ],
    );

    final headerRight = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _buildClearButton(g, state),
        _buildModeSwitch(),
        Tooltip(
          message: '刷新目标回执',
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: load,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: const Color(0x66080B10),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: kTomoeLine),
              ),
              child: const Icon(Icons.refresh_rounded, size: 15, color: Colors.white70),
            ),
          ),
        ),
        if (canAbandon && !canResolve)
          SizedBox(
            height: 30,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: kTomoeLine),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: busy || error.isNotEmpty ? null : abandon,
              child: const Text('未完成搁置', style: TextStyle(fontSize: 11.5)),
            ),
          ),
        _buildPrimaryAction(state),
      ],
    );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x36000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(accent.withValues(alpha: 0.05), const Color(0xDF121620)),
                    const Color(0xD90D1017),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: (['running', 'dispatching', 'needs_verification', 'failed', 'blocked'].contains(state) ||
                          error.isNotEmpty)
                      ? accent.withValues(alpha: 0.42)
                      : kTomoeLine,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  LayoutBuilder(
                    builder: (_, constraints) {
                      if (constraints.maxWidth >= 740) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: headerLeft),
                            const SizedBox(width: 12),
                            headerRight,
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          headerLeft,
                          const SizedBox(height: 8),
                          Align(alignment: Alignment.centerRight, child: headerRight),
                        ],
                      );
                    },
                  ),
                  if (g == null)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0x55080B10),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.playlist_add_rounded, size: 16, color: Colors.white38),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '暂无目标，在下方勾选任务并保存后即可确认执行',
                              style: TextStyle(fontSize: 12, color: Colors.white54),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0x66080B10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LayoutBuilder(
                            builder: (_, constraints) {
                              final stepBadge = Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: accent.withValues(alpha: 0.32)),
                                ),
                                child: Text(
                                  '${steps.isEmpty ? 0 : (curIndex + 1).clamp(1, steps.length)}/${steps.length}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              );

                              final taskInfo = Wrap(
                                spacing: 7,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  stepBadge,
                                  Text(
                                    curPrimaryTitle,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: kTomoeText,
                                    ),
                                  ),
                                  if (curSubId.isNotEmpty)
                                    Text(
                                      curSubId,
                                      style: const TextStyle(fontSize: 11.5, color: Colors.white38),
                                    ),
                                  if (showGoalNameTag)
                                    Text(
                                      '· $goalNameRaw',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5, color: Colors.white38),
                                    ),
                                  if (stepResults.length > 1)
                                    _pill(
                                      '已跑 ${stepResults.length} 步',
                                      const Color(0xFF91E6DF),
                                      bg: const Color(0x1691E6DF),
                                      border: const Color(0x3891E6DF),
                                    ),
                                ],
                              );

                              Widget detailsToggle() => InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(() => _showDetails = !_showDetails),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            detailsVisible ? '收起' : '详情',
                                            style: const TextStyle(fontSize: 11, color: Colors.white54),
                                          ),
                                          Icon(
                                            detailsVisible ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                            size: 15,
                                            color: Colors.white54,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );

                              final showInlineDetailsToggle = hasDetails && !hasProofRow;
                              final hasRightControls = g['run_id'] != null || showInlineDetailsToggle;
                              final receiptControls = !hasRightControls
                                  ? null
                                  : Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        if (g['run_id'] != null) ...[
                                          SelectableText(
                                            '#${g['run_id']} · ${lastStatus.isNotEmpty ? runStatusLabel(lastStatus) : '等待回执'}',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.white54,
                                              fontFeatures: [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                          InkWell(
                                            borderRadius: BorderRadius.circular(8),
                                            onTap: reconciling || busy ? null : reconcile,
                                            child: Container(
                                              height: 26,
                                              padding: const EdgeInsets.symmetric(horizontal: 9),
                                              decoration: BoxDecoration(
                                                color: const Color(0x165EC8E8),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(color: const Color(0x405EC8E8)),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (reconciling)
                                                    const SizedBox(
                                                      width: 11,
                                                      height: 11,
                                                      child: CircularProgressIndicator(strokeWidth: 1.6, color: kTomoeCyanSoft),
                                                    )
                                                  else
                                                    const Icon(Icons.fact_check_outlined, size: 13.5, color: kTomoeCyanSoft),
                                                  const SizedBox(width: 5),
                                                  const Text(
                                                    '只读回执对账',
                                                    style: TextStyle(fontSize: 11, color: kTomoeCyanSoft, fontWeight: FontWeight.w500),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                        if (showInlineDetailsToggle) detailsToggle(),
                                      ],
                                    );

                              if (receiptControls == null) return taskInfo;
                              if (constraints.maxWidth >= 600) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(child: taskInfo),
                                    const SizedBox(width: 12),
                                    receiptControls,
                                  ],
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  taskInfo,
                                  const SizedBox(height: 6),
                                  Align(alignment: Alignment.centerRight, child: receiptControls),
                                ],
                              );
                            },
                          ),
                          if (steps.length > 1) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                SizedBox(
                                  width: 88,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: ((curIndex +
                                                  (state == 'completed'
                                                      ? 1.0
                                                      : (['running', 'dispatching'].contains(state) ? 0.35 : 0.18))) /
                                              steps.length)
                                          .clamp(0.08, 1.0),
                                      minHeight: 4,
                                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    curIndex + 1 < steps.length
                                        ? '后续：${steps.skip(curIndex + 1).take(4).map(shortStepLabel).join(' → ')}${steps.length - curIndex - 1 > 4 ? ' 等' : ''}'
                                        : '当前为队列最后一步',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (hasProofRow) ...[
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (g['run_id'] != null && reasonCn.isNotEmpty)
                                        _pill(
                                          '终态结果：$reasonCn${actionsNum is num ? ' · 动作 ${actionsNum.toInt()} 次' : ''}',
                                          taskCompleted
                                              ? const Color(0xFF3DDC97)
                                              : isBadReason
                                                  ? Colors.orangeAccent
                                                  : const Color(0xFF91E6DF),
                                          icon: taskCompleted
                                              ? Icons.check_rounded
                                              : isBadReason
                                                  ? Icons.warning_amber_rounded
                                                  : Icons.timeline_rounded,
                                        ),
                                      if (g['run_id'] != null && courtyardVerified)
                                        _pill(
                                          '已安全回庭院 (page_main)',
                                          const Color(0xFF3DDC97),
                                          icon: Icons.home_outlined,
                                        ),
                                      if (g['run_id'] != null && lastStats?['ka_invite_verified'] == true)
                                        _pill(
                                          '结界邀请状态已复核',
                                          const Color(0xFF3DDC97),
                                          icon: Icons.verified_outlined,
                                        ),
                                      if (g['run_id'] != null && lastStats?['ku_placed_verified'] == true)
                                        _pill(
                                          '寄养落地已复核',
                                          const Color(0xFF3DDC97),
                                          icon: Icons.verified_outlined,
                                        ),
                                      if (g['run_id'] != null && totalHeals > 0)
                                        _pill(
                                          '遇卡自愈 $totalHeals 次',
                                          const Color(0xFF91E6DF),
                                          icon: Icons.healing_outlined,
                                        ),
                                      if (verification != null && !detailsVisible)
                                        _pill(
                                          '证据：$evidenceLabel${verification['partial'] == true ? ' · 局部动作' : ''}',
                                          evidenceColor,
                                          dot: true,
                                          onTap: () => setState(() => _showDetails = true),
                                        ),
                                    ],
                                  ),
                                ),
                                if (hasDetails) ...[
                                  const SizedBox(width: 8),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(() => _showDetails = !_showDetails),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            detailsVisible ? '收起' : '详情',
                                            style: const TextStyle(fontSize: 11, color: Colors.white54),
                                          ),
                                          Icon(
                                            detailsVisible ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                            size: 15,
                                            color: Colors.white54,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (canResolve)
                    Builder(
                      builder: (_) {
                        final noticeColor = isBadReason || state == 'failed' || state == 'blocked'
                            ? Colors.orangeAccent
                            : kTomoeCyanSoft;
                        final resolveBtnStyle = FilledButton.styleFrom(
                          backgroundColor: noticeColor.withValues(alpha: 0.16),
                          foregroundColor: noticeColor,
                          side: BorderSide(color: noticeColor.withValues(alpha: 0.42)),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        );
                        final failedErr = '${verification?['reported_error'] ?? lastStats?['error'] ?? ''}'.trim();
                        final failedMsg = failedErr.isNotEmpty
                            ? '执行失败：${failedErr.length > 72 ? '${failedErr.substring(0, 72)}…' : failedErr}'
                            : '执行失败，请核实画面后重跑或搁置';
                        return _buildNoticeBar(
                          color: noticeColor,
                          icon: isBadReason || state == 'failed' || state == 'blocked'
                              ? Icons.warning_amber_rounded
                              : Icons.visibility_outlined,
                          text: state == 'needs_verification'
                              ? (isBadReason && reasonCn.isNotEmpty
                                  ? '未通过终态验收，请核实模拟器画面后重跑或搁置'
                                  : '待人工核实画面，确认正常后可解锁继续')
                              : (state == 'failed' ? failedMsg : '当前步骤受阻，请核实后处理'),
                          actions: [
                            SizedBox(
                              height: 28,
                              child: FilledButton.tonal(
                                style: resolveBtnStyle,
                                onPressed: busy || error.isNotEmpty ? null : () => resolve('retry_step'),
                                child: const Text('已核实·重跑本步', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
                              ),
                            ),
                            if (canNextStep)
                              SizedBox(
                                height: 28,
                                child: FilledButton.tonal(
                                  style: resolveBtnStyle,
                                  onPressed: busy || error.isNotEmpty ? null : () => resolve('next_step'),
                                  child: Text(
                                    '已核实·进入下一步(${curIndex + 2}/${steps.length})',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ),
                            if (canAbandon)
                              SizedBox(
                                height: 28,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white70,
                                    side: const BorderSide(color: kTomoeLine),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    minimumSize: const Size(0, 28),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: busy || error.isNotEmpty ? null : abandon,
                                  child: const Text('未完成搁置', style: TextStyle(fontSize: 11.5)),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  if (detailsVisible)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0x5206080C),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isTechnicalSlug)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '目标标识：$goalNameRaw',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Colors.white54),
                              ),
                            ),
                          if (verification != null) ...[
                            Text(
                              '${verification['historical'] == true ? '历史资料 · ' : ''}证据 ${verification['task'] ?? ''} · ${verification['run_id'] ?? ''}：$evidenceLabel${verification['partial'] == true ? ' · 仅见局部动作' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: evidenceColor, fontWeight: FontWeight.w500),
                            ),
                            if ('${verification['reason'] ?? ''}'.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '${verification['reason']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: Colors.white60, height: 1.35),
                                ),
                              ),
                          ],
                          if (cleanup != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '自动回庭院核验：${cleanup['verified'] == true ? '已核验' : '未核验'}${cleanup['last_frame'] != null ? '（${cleanup['last_frame']}）' : ''}${'${cleanup['reason'] ?? ''}'.trim().isNotEmpty ? ' · ${cleanup['reason']}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cleanup['verified'] == true ? const Color(0xFF3DDC97) : Colors.white60,
                                ),
                              ),
                            ),
                          if (certificate != null && '${certificate['claim'] ?? ''}'.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '回执凭证：${certificate['issued'] == true ? '已签发' : '未签发'} · ${certificate['claim']}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Colors.white60),
                              ),
                            ),
                          if (hasExtraReason)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '备注：$gReason',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Colors.white54),
                              ),
                            ),
                          if (reconciliation != null)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                '只读对账 · 目标状态未改变 · 未执行或重放',
                                style: TextStyle(fontSize: 10.5, color: Colors.white38),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (receiptError.isNotEmpty)
                    _buildNoticeBar(
                      color: Colors.orangeAccent,
                      icon: Icons.error_outline_rounded,
                      text: receiptError,
                    ),
                  if (error.isNotEmpty)
                    _buildNoticeBar(
                      color: Colors.orangeAccent,
                      icon: Icons.wifi_off_rounded,
                      text: error,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

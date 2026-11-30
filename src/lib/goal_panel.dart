import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'task_presentation.dart';

String goalStateLabel(String state) => const {
      'paused': '已暂停 / 待确认',
      'running': '执行中',
      'pausing': '正在暂停，等待在途动作退出',
      'dispatching': '正在派发',
      'completed': '有证据确认完成',
      'failed': '执行失败',
      'blocked': '尚未支持',
      'needs_verification': '等待人工核实（未自动重放）',
      'abandoned': '已未完成搁置（非完成）',
    }[state] ?? '尚无目标';

class GoalPanel extends StatefulWidget {
  final BotApi api;
  final ValueChanged<Map<String, dynamic>?>? onGoalChanged;
  final bool autoRunMode;
  final ValueChanged<bool>? onAutoRunModeChanged;
  final String activeProfile;
  const GoalPanel({
    super.key,
    required this.api,
    this.onGoalChanged,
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
    if (old.api != widget.api) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    loading = true;
    try {
      final data = await widget.api.control('goals/current');
      if (mounted) {
        final next = data['goal'] is Map ? Map<String, dynamic>.from(data['goal']) : null;
        final changed = next?['id'] != goal?['id'] ||
            next?['state'] != goal?['state'] ||
            next?['index'] != goal?['index'] ||
            next?['run_id'] != goal?['run_id'];
        setState(() {
          if (next?['id'] != goal?['id'] || next?['run_id'] != goal?['run_id']) {
            reconciliation = null;
            receiptError = '';
          }
          goal = next;
          device = Map<String, dynamic>.from(data['device'] as Map? ?? {});
          error = '';
        });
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
          error = '';
        });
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
        title: const Text('确认未完成搁置当前目标'),
        content: Text(
          '目标：${goal!['name']}\n'
          '将把此目标标记为「未完成搁置」以解除新目标保存锁定。\n'
          '注意：搁置绝不代表任务完成，不会推进步骤，也不会派发任何游戏操作。',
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
        title: Text(isNext ? '人工核实并进入下一步' : '人工核实并解锁重试本步'),
        content: Text(
          isNext
              ? '当前步骤 ${idx + 1}/${steps.length}：$curLabel（$curTask）\n'
                  '下一步 ${idx + 2}/${steps.length}：$nextLabel（$nextTask）\n\n'
                  '请先确认模拟器当前画面已离开战斗/异常弹窗。点击确认仅把目标切到下一步的「待确认」状态，不会自动点击游戏，也不会伪造完成证明。'
              : '当前步骤 ${idx + 1}/${steps.length}：$curLabel（$curTask）\n\n'
                  '请先确认模拟器当前画面正常。点击确认仅解锁当前步骤为「待确认」状态，不会自动点击游戏，之后需再点「确认执行 / 续接」。',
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
          error = '';
        });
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
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(useAuto ? '确认启动「自动跑」队列' : '确认一次有界实机尝试'),
        content: Text(
          useAuto
              ? '目标：${goal!['name']}\n当前步骤 ${idx + 1}/${steps.length}\n'
                  '模式：自动跑（亲手点一次确认后按顺序连续跑完队列）。\n'
                  '遇到报错、超时、受阻或点击「暂停目标」立刻停下；重启或聊天绝不自动触发。'
              : '目标：${goal!['name']}\n当前步骤 ${idx + 1}/${steps.length}\n'
                  '模式：人工确认（仅执行当前 1 步，完成后暂停等待下次确认）。\n'
                  '将调用现有模型执行器操作 tomoe1。暂停不等于撤销已派发动作；未知回执不会自动重试。',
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
          error = '';
        });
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
        setState(() => reconciliation = Map<String, dynamic>.from(data));
      }
    } catch (e) {
      if (mounted) setState(() => receiptError = '只读对账失败；未重试、未执行：$e');
    } finally {
      if (mounted) setState(() => reconciling = false);
    }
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
      'completed': '完成回执一致',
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
    Widget proofPill(String text, Color fg, Color bg, Color border) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
        );
    String stepText(Object? raw) {
      final id = '$raw';
      final cn = taskLabels[id]?['name'];
      return cn != null && cn.isNotEmpty ? '$cn($id)' : id;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  error.isNotEmpty ? '任务目标 · 连接/回执待核实' : '任务目标 · ${goalStateLabel(state)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                ChoiceChip(
                  label: const Text('人工确认', style: TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  selected: !effectiveAutoRun,
                  onSelected: busy ? null : (_) => toggleAutoRun(false),
                ),
                ChoiceChip(
                  label: const Text('自动跑', style: TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  selected: effectiveAutoRun,
                  selectedColor: const Color(0x443DDC97),
                  onSelected: busy ? null : (_) => toggleAutoRun(true),
                ),
                if (runningAuto)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0x283DDC97),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0x663DDC97)),
                    ),
                    child: const Text('自动连续推进中 · 遇错/点暂停即停', style: TextStyle(fontSize: 10, color: Color(0xFF3DDC97))),
                  ),
                IconButton(tooltip: '刷新目标回执', onPressed: load, icon: const Icon(Icons.refresh, size: 18)),
                if (canResolve)
                  FilledButton.tonal(
                    onPressed: busy || error.isNotEmpty ? null : () => resolve('retry_step'),
                    child: const Text('已核实·重跑本步'),
                  ),
                if (canNextStep)
                  FilledButton.tonal(
                    onPressed: busy || error.isNotEmpty ? null : () => resolve('next_step'),
                    child: Text('已核实·进入下一步(${curIndex + 2}/${steps.length})'),
                  ),
                if (canAbandon)
                  OutlinedButton(
                    onPressed: busy || error.isNotEmpty ? null : abandon,
                    child: const Text('未完成搁置'),
                  ),
                if (['running', 'pausing', 'dispatching'].contains(state))
                  FilledButton.tonal(onPressed: busy || error.isNotEmpty ? null : pause, child: const Text('暂停目标'))
                else
                  Tooltip(
                    message: state == 'paused'
                        ? (effectiveAutoRun ? '点击后二次确认，按顺序自动连续跑完队列' : '点击后二次确认，执行当前 1 步')
                        : (state == 'needs_verification' || state == 'failed' || state == 'blocked')
                            ? '当前目标待核实，按钮暂时锁定：请先点「已核实·重跑本步」解锁本步，或点「未完成搁置」后重选任务'
                            : '请先在下方选择任务并点「保存所选目标」或「载入全部已支持任务」',
                    child: FilledButton(
                      onPressed: busy || error.isNotEmpty || state != 'paused' ? null : () => resume(),
                      child: Text(effectiveAutoRun ? '确认启动自动跑' : '确认执行 / 续接'),
                    ),
                  ),
              ],
            ),
            if (stepResults.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '本轮已执行 ${stepResults.length} 步',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF91E6DF)),
                ),
              ),
            if (device.isNotEmpty)
              Text(
                '设备 ${deviceStateLabel('${device['state'] ?? ''}')} · ${device['reason'] ?? ''} · 占用进程 ${(device['owners'] as List? ?? []).length}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
            if (g != null)
              Text(
                '${g['name']}\n'
                '步骤 ${curIndex + 1}/${steps.length} · 当前：${curIndex < steps.length ? stepText(steps[curIndex]) : '—'}'
                '${steps.length > 1 ? ' · 后续：${steps.skip(curIndex + 1).take(4).map(stepText).join(' → ')}${steps.length - curIndex - 1 > 4 ? ' 等' : ''}' : ''}\n'
                '${g['reason'] ?? ''}',
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
              ),
            if (state == 'completed')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '已完成并双帧确认返回游戏庭院（page_main）${reasonCn.isNotEmpty ? ' · $reasonCn' : ''}。',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF3DDC97), fontWeight: FontWeight.w500),
                ),
              ),
            if (state == 'needs_verification')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  isBadReason && reasonCn.isNotEmpty
                      ? '提示：本次运行未通过终态验收（$reasonCn），系统已自动拦截并锁定「确认启动」按钮。请查看模拟器画面后先点「已核实·重跑本步」解锁，或点「未完成搁置」清空旧目标。'
                      : (lastStatus == 'finished' && courtyardVerified && reasonCn.isNotEmpty)
                          ? '提示：本次实机已正常结束（$reasonCn）并确认返回庭院；因按安全策略待核实，「确认启动」按钮暂灰显。请先点「已核实·重跑本步」/「已核实·进入下一步」解锁，或点「未完成搁置」后再保存新目标。'
                          : '提示：当前目标处于「等待人工核实」，「确认启动」按钮暂灰显。请看一眼模拟器画面，先点「已核实·重跑本步」解锁后再启动，或点「未完成搁置」清空旧目标后重选任务。',
                  style: TextStyle(
                    fontSize: 11,
                    color: isBadReason ? Colors.orangeAccent : const Color(0xFF91E6DF),
                  ),
                ),
              ),
            if (g?['run_id'] != null)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  SelectableText(
                    '回执 ${g!['run_id']} · ${lastStatus.isNotEmpty ? runStatusLabel(lastStatus) : '等待回执'}',
                  ),
                  TextButton.icon(
                    onPressed: reconciling || busy ? null : reconcile,
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('只读回执对账'),
                  ),
                ],
              ),
            if (g?['run_id'] != null &&
                (reasonCn.isNotEmpty ||
                    courtyardVerified ||
                    totalHeals > 0 ||
                    lastStats?['ka_invite_verified'] == true ||
                    lastStats?['ku_placed_verified'] == true))
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (reasonCn.isNotEmpty)
                      proofPill(
                        '终态结果：$reasonCn${actionsNum is num ? ' · 动作 ${actionsNum.toInt()} 次' : ''}',
                        taskCompleted
                            ? const Color(0xFF3DDC97)
                            : isBadReason
                                ? Colors.orangeAccent
                                : const Color(0xFF91E6DF),
                        taskCompleted
                            ? const Color(0x283DDC97)
                            : isBadReason
                                ? const Color(0x26FFA726)
                                : const Color(0x225EC8E8),
                        taskCompleted
                            ? const Color(0x663DDC97)
                            : isBadReason
                                ? const Color(0x66FFA726)
                                : const Color(0x555EC8E8),
                      ),
                    if (courtyardVerified)
                      proofPill(
                        '已安全回庭院 (page_main)',
                        const Color(0xFF3DDC97),
                        const Color(0x243DDC97),
                        const Color(0x663DDC97),
                      ),
                    if (lastStats?['ka_invite_verified'] == true)
                      proofPill(
                        '结界邀请状态已复核',
                        const Color(0xFF3DDC97),
                        const Color(0x243DDC97),
                        const Color(0x663DDC97),
                      ),
                    if (lastStats?['ku_placed_verified'] == true)
                      proofPill(
                        '寄养落地已复核',
                        const Color(0xFF3DDC97),
                        const Color(0x243DDC97),
                        const Color(0x663DDC97),
                      ),
                    if (totalHeals > 0)
                      proofPill(
                        '已触发遇卡自愈 $totalHeals 次',
                        const Color(0xFF91E6DF),
                        const Color(0x225EC8E8),
                        const Color(0x555EC8E8),
                      ),
                  ],
                ),
              ),
            if (verification != null)
              Text(
                '${verification['historical'] == true ? '历史资料 · ' : ''}证据 ${verification['task'] ?? ''} · ${verification['run_id'] ?? ''}：$evidenceLabel${verification['partial'] == true ? ' · 仅见局部动作' : ''}\n${verification['reason'] ?? ''}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.amber),
              ),
            if (cleanup != null)
              Text(
                '自动回庭院核验：${cleanup['verified'] == true ? '已核验' : '未核验'}${cleanup['last_frame'] != null ? '（${cleanup['last_frame']}）' : ''} · ${cleanup['reason'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: cleanup['verified'] == true ? const Color(0xFF3DDC97) : Colors.white60,
                ),
              ),
            if (certificate != null && '${certificate['claim'] ?? ''}'.isNotEmpty)
              Text(
                '回执凭证：${certificate['issued'] == true ? '已签发' : '未签发'} · ${certificate['claim']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white60),
              ),
            if (reconciliation != null)
              const Text('只读对账 · 目标状态未改变 · 没有执行或重放', style: TextStyle(fontSize: 11, color: Colors.white54)),
            if (receiptError.isNotEmpty)
              Text(receiptError, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.orangeAccent)),
            if (g == null)
              const Text('先选任务并保存目标，或从流程页载入步骤；保存不会执行。任意目标自主拆解尚未支持。'),
            if (error.isNotEmpty)
              Text(error, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.orangeAccent)),
            const Text('复用现有 model 执行器 · tomoe1 · 默认暂停 · 仅有完成证据才推进下一步', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
      ),
    );
  }
}

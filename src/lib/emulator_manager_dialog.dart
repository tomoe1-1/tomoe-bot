import 'package:flutter/material.dart';
import 'api.dart';
import 'theme.dart';

/// 多开模拟器与阴阳师游戏管理弹窗：支持探测本机所有模拟器实例及各自阴阳师状态，
/// 支持单个或全部一键拉起（未开模拟器先拉起模拟器，未开游戏/后台再拉起阴阳师到前台）。
Future<void> showEmulatorManagerDialog(
  BuildContext context, {
  required BotApi api,
  required String activeProfile,
  required List<Map<String, dynamic>> initialInstances,
  required ValueChanged<String> onSelectProfile,
  required ValueChanged<Map<String, dynamic>> onSummaryUpdated,
}) async {
  await showDialog<void>(
    context: context,
    builder: (c) => _EmulatorManagerDialog(
      api: api,
      activeProfile: activeProfile,
      initialInstances: initialInstances,
      onSelectProfile: onSelectProfile,
      onSummaryUpdated: onSummaryUpdated,
    ),
  );
}

class _EmulatorManagerDialog extends StatefulWidget {
  final BotApi api;
  final String activeProfile;
  final List<Map<String, dynamic>> initialInstances;
  final ValueChanged<String> onSelectProfile;
  final ValueChanged<Map<String, dynamic>> onSummaryUpdated;

  const _EmulatorManagerDialog({
    required this.api,
    required this.activeProfile,
    required this.initialInstances,
    required this.onSelectProfile,
    required this.onSummaryUpdated,
  });

  @override
  State<_EmulatorManagerDialog> createState() => _EmulatorManagerDialogState();
}

class _EmulatorManagerDialogState extends State<_EmulatorManagerDialog> {
  late List<Map<String, dynamic>> instances = widget.initialInstances
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  late String currentProfile = widget.activeProfile;
  bool loading = false;
  String? launchingTarget;
  String statusNote = '';
  bool statusError = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (loading) return;
    setState(() => loading = true);
    try {
      final data = await widget.api.emulators(includeGame: true);
      if (!mounted) return;
      final rows = (data['instances'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        if (data.isNotEmpty) {
          instances = rows;
        }
        statusError = false;
        if (data.isEmpty) {
          statusNote = '未能读取 /tomoe-ai/emulators，请先确认 Tomoe AI 控制服务在线。';
          statusError = true;
        }
      });
      if (data.isNotEmpty) widget.onSummaryUpdated(data);
    } catch (e) {
      if (mounted) {
        setState(() {
          statusNote = '刷新模拟器列表失败：$e';
          statusError = true;
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _launchTarget(String target, String displayLabel) async {
    if (launchingTarget != null) return;
    setState(() {
      launchingTarget = target;
      statusError = false;
      statusNote = '正在检测并拉起「$displayLabel」（未开模拟器将自动开机，未开游戏将自动启动阴阳师）…';
    });
    try {
      final res = await widget.api.ensureEmulators(
        target: target,
        launchEmulator: true,
        launchGame: true,
      );
      if (!mounted) return;
      final rows = (res['instances'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final ok = res['ok'] == true;
      final summary = '${res['summary'] ?? (ok ? '拉起完成' : '部分未就绪')}';
      final err = '${res['error'] ?? ''}'.trim();
      setState(() {
        if (rows.isNotEmpty) instances = rows;
        statusError = !ok;
        statusNote = err.isNotEmpty && !ok ? '$summary（$err）' : summary;
      });
      widget.onSummaryUpdated({
        'ok': true,
        'count': instances.length,
        'running_count': instances.where((r) => r['emulator_running'] == true || r['adb_online'] == true).length,
        'game_foreground_count': instances.where((r) => r['game_state'] == 'foreground').length,
        'instances': instances,
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          statusError = true;
          statusNote = '拉起失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => launchingTarget = null);
    }
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.48)),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w500)),
      );

  (String, Color) _gameBadge(String state) => switch (state) {
        'foreground' => ('阴阳师前台就绪', const Color(0xFF3DDC97)),
        'background' => ('阴阳师在后台', kTomoeCyan),
        'not_running' => ('阴阳师未启动', Colors.orangeAccent),
        'not_installed' => ('未安装阴阳师', Colors.white54),
        'emulator_booting' => ('模拟器开机中', kTomoeCyanSoft),
        _ => ('等待模拟器启动', Colors.white54),
      };

  String _actionButtonText(Map<String, dynamic> inst) {
    final emuUp = inst['emulator_running'] == true || inst['adb_online'] == true;
    final gs = '${inst['game_state'] ?? ''}';
    if (!emuUp) return '拉起模拟器并开游戏';
    if (gs == 'background') return '切回阴阳师前台';
    if (gs == 'not_running') return '启动阴阳师';
    if (gs == 'foreground') return '已就绪';
    return '检测并拉起';
  }

  @override
  Widget build(BuildContext context) {
    final busy = launchingTarget != null;
    final runningN = instances.where((r) => r['emulator_running'] == true || r['adb_online'] == true).length;
    final fgN = instances.where((r) => r['game_state'] == 'foreground').length;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.devices_other_rounded, size: 20, color: kTomoeCyan),
          const SizedBox(width: 8),
          const Expanded(child: Text('多开模拟器与阴阳师游戏管理')),
          Text(
            '模拟器 $runningN/${instances.length} · 游戏前台 $fgN',
            style: const TextStyle(fontSize: 12, color: Colors.white60, fontWeight: FontWeight.w400),
          ),
        ],
      ),
      content: SizedBox(
        width: 660,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '支持本机多个 MuMu 模拟器并行运行（每个模拟器运行一个阴阳师游戏实例）。'
              '若检测到模拟器未启动会自动拉起模拟器，若阴阳师未启动或在后台会自动拉起到前台；任务派发前也会自动执行同等检查。',
              style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.45),
            ),
            const SizedBox(height: 12),
            if (loading && instances.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (instances.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text('未检测到本机模拟器实例，请确认 MuMu 模拟器已安装或 Tomoe AI 服务已在线。', style: TextStyle(color: Colors.white54)),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: instances.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final inst = instances[idx];
                    final profile = '${inst['profile'] ?? ''}';
                    final name = '${inst['name'] ?? profile}';
                    final vmIdx = '${inst['vm_index'] ?? ''}';
                    final serial = '${inst['serial'] ?? ''}';
                    final ver = '${inst['android_version'] ?? ''}';
                    final emuUp = inst['emulator_running'] == true || inst['adb_online'] == true;
                    final gameState = '${inst['game_state'] ?? 'emulator_offline'}';
                    final (gameLabel, gameColor) = _gameBadge(gameState);
                    final isCurrent = profile.isNotEmpty && profile == currentProfile;
                    final isLaunchingThis = launchingTarget == profile || launchingTarget == 'all' || launchingTarget == 'configured';
                    final ready = emuUp && gameState == 'foreground';

                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isCurrent ? const Color(0x1E5EC8E8) : const Color(0x12FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isCurrent ? const Color(0x775EC8E8) : kTomoeLine,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white),
                                    ),
                                    if (isCurrent) _chip('当前工作台实例', kTomoeCyan),
                                    _chip(
                                      emuUp ? '模拟器运行中' : '模拟器未启动',
                                      emuUp ? const Color(0xFF3DDC97) : Colors.orangeAccent,
                                    ),
                                    _chip(gameLabel, gameColor),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  [
                                    if (profile.isNotEmpty) '配置：$profile',
                                    if (vmIdx.isNotEmpty) 'VM #$vmIdx',
                                    if (serial.isNotEmpty) 'ADB：$serial',
                                    if (ver.isNotEmpty) 'Android $ver',
                                    if ('${inst['game_package'] ?? ''}'.isNotEmpty) '${inst['game_package']}',
                                  ].join('  ·  '),
                                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: (busy || ready || profile.isEmpty)
                                    ? null
                                    : () => _launchTarget(profile, name),
                                icon: isLaunchingThis && !ready
                                    ? const SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Icon(ready ? Icons.check_circle_outline : Icons.play_arrow_rounded, size: 16),
                                label: Text(_actionButtonText(inst), style: const TextStyle(fontSize: 11.5)),
                              ),
                              if (!isCurrent && profile.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  ),
                                  onPressed: busy
                                      ? null
                                      : () {
                                          widget.onSelectProfile(profile);
                                          setState(() => currentProfile = profile);
                                        },
                                  child: const Text('切为当前实例', style: TextStyle(fontSize: 11)),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (statusNote.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                statusNote,
                style: TextStyle(
                  fontSize: 12,
                  color: statusError ? Colors.orangeAccent : const Color(0xFF91E6DF),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: (loading || busy) ? null : _refresh,
          icon: const Icon(Icons.refresh, size: 15),
          label: const Text('刷新检测'),
        ),
        OutlinedButton.icon(
          onPressed: (busy || instances.isEmpty)
              ? null
              : () => _launchTarget('configured', '全部已配置实例'),
          icon: const Icon(Icons.playlist_play_rounded, size: 16),
          label: const Text('拉起已配置实例'),
        ),
        FilledButton.icon(
          onPressed: (busy || instances.isEmpty)
              ? null
              : () => _launchTarget('all', '全部模拟器与游戏'),
          icon: const Icon(Icons.rocket_launch_outlined, size: 15),
          label: const Text('拉起全部模拟器与游戏'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

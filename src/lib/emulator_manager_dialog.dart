import 'package:flutter/material.dart';
import 'api.dart';
import 'theme.dart';

/// 多开模拟器（MuMu / 雷电 / 通用 ADB）与阴阳师游戏管理弹窗：
/// - 自动探测本机 MuMu 多开、雷电多开与在线 ADB 设备及其阴阳师与分辨率状态；
/// - 支持单个、勾选批量、全部已配置或全部一键拉起；
/// - 支持手动绑定/解绑自定义 ADB 设备或模拟器实例配置。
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
  final Set<String> selectedProfiles = <String>{};
  bool loading = false;
  String? launchingTarget;
  String statusNote = '';
  bool statusError = false;
  bool showBindForm = false;
  bool savingProfile = false;

  final TextEditingController _bindProfileCtrl = TextEditingController();
  final TextEditingController _bindSerialCtrl = TextEditingController();
  final TextEditingController _bindLabelCtrl = TextEditingController();
  final TextEditingController _bindVmCtrl = TextEditingController();
  String _bindProvider = 'adb';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _bindProfileCtrl.dispose();
    _bindSerialCtrl.dispose();
    _bindLabelCtrl.dispose();
    _bindVmCtrl.dispose();
    super.dispose();
  }

  void _notifyParentSummary() {
    widget.onSummaryUpdated({
      'ok': true,
      'count': instances.length,
      'running_count': instances.where((r) => r['emulator_running'] == true || r['adb_online'] == true).length,
      'game_foreground_count': instances.where((r) => r['game_state'] == 'foreground').length,
      'instances': instances,
    });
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

  Future<void> _launchTarget(String target, String displayLabel, {List<String>? targets}) async {
    if (launchingTarget != null) return;
    setState(() {
      launchingTarget = target;
      statusError = false;
      statusNote = '正在检测并拉起「$displayLabel」（未开模拟器将自动开机，未开游戏将自动启动阴阳师）…';
    });
    try {
      final res = await widget.api.ensureEmulators(
        target: targets == null ? target : null,
        targets: targets,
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
      _notifyParentSummary();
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

  Future<void> _saveCustomProfile() async {
    final prof = _bindProfileCtrl.text.trim();
    final serial = _bindSerialCtrl.text.trim();
    if (prof.isEmpty || serial.isEmpty) {
      setState(() {
        statusError = true;
        statusNote = '请填写实例名称（如 ld-0 / adb-1）和 ADB 地址（如 emulator-5554 / 127.0.0.1:5555）。';
      });
      return;
    }
    setState(() => savingProfile = true);
    try {
      final res = await widget.api.saveEmulatorProfile(
        profile: prof,
        serial: serial,
        label: _bindLabelCtrl.text.trim().isEmpty ? prof : _bindLabelCtrl.text.trim(),
        provider: _bindProvider,
        vmIndex: _bindVmCtrl.text.trim().isEmpty ? null : _bindVmCtrl.text.trim(),
      );
      if (!mounted) return;
      final rows = (res['instances'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        if (rows.isNotEmpty) instances = rows;
        showBindForm = false;
        _bindProfileCtrl.clear();
        _bindSerialCtrl.clear();
        _bindLabelCtrl.clear();
        _bindVmCtrl.clear();
        statusError = false;
        statusNote = '已保存设备绑定：$prof ($serial)，并自动生成隔离配置。';
      });
      _notifyParentSummary();
    } catch (e) {
      if (mounted) {
        setState(() {
          statusError = true;
          statusNote = '保存设备绑定失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => savingProfile = false);
    }
  }

  Future<void> _deleteCustomProfile(String prof) async {
    setState(() => savingProfile = true);
    try {
      final res = await widget.api.deleteEmulatorProfile(prof);
      if (!mounted) return;
      final rows = (res['instances'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        instances = rows;
        selectedProfiles.remove(prof);
        statusError = false;
        statusNote = '已移除自定义绑定：$prof';
      });
      _notifyParentSummary();
    } catch (e) {
      if (mounted) {
        setState(() {
          statusError = true;
          statusNote = '移除失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => savingProfile = false);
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

  (String, Color) _providerBadge(String provider) => switch (provider.toLowerCase()) {
        'mumu' => ('MuMu', kTomoeCyan),
        'ldplayer' => ('雷电', const Color(0xFFF2C14E)),
        'adb' => ('ADB', const Color(0xFF9E8CFF)),
        _ => ('已配置', Colors.white60),
      };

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
    final busy = launchingTarget != null || savingProfile;
    final runningN = instances.where((r) => r['emulator_running'] == true || r['adb_online'] == true).length;
    final fgN = instances.where((r) => r['game_state'] == 'foreground').length;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.devices_other_rounded, size: 20, color: kTomoeCyan),
          const SizedBox(width: 8),
          const Text('多开模拟器与阴阳师游戏管理'),
          const SizedBox(width: 8),
          _chip('MuMu / 雷电 / ADB', kTomoeCyanSoft),
          const Spacer(),
          Text(
            '在线 $runningN/${instances.length} · 游戏前台 $fgN',
            style: const TextStyle(fontSize: 12, color: Colors.white60, fontWeight: FontWeight.w400),
          ),
        ],
      ),
      content: SizedBox(
        width: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '支持本机多个 MuMu 多开、雷电多开及任意 ADB 设备并行运行（每窗口独立设备锁与目标队列）。建议模拟器分辨率设为 1280×720。',
                    style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: busy ? null : () => setState(() => showBindForm = !showBindForm),
                  icon: Icon(showBindForm ? Icons.close : Icons.add_link_rounded, size: 15),
                  label: Text(showBindForm ? '收起绑定' : '手动绑定设备', style: const TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
            if (showBindForm) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x1E5EC8E8),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x555EC8E8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('新增 / 修改模拟器或 ADB 设备绑定（保存到 data/profiles.json）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _bindProfileCtrl,
                            decoration: const InputDecoration(isDense: true, labelText: '实例名（如 ld-0 / tomoe3）'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _bindSerialCtrl,
                            decoration: const InputDecoration(isDense: true, labelText: 'ADB 序列号（如 emulator-5554 / 127.0.0.1:5555）'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        DropdownButton<String>(
                          value: _bindProvider,
                          items: const [
                            DropdownMenuItem(value: 'adb', child: Text('通用 ADB')),
                            DropdownMenuItem(value: 'ldplayer', child: Text('雷电模拟器')),
                            DropdownMenuItem(value: 'mumu', child: Text('MuMu 模拟器')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _bindProvider = v);
                          },
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _bindLabelCtrl,
                            decoration: const InputDecoration(isDense: true, labelText: '显示备注（可选）'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 96,
                          child: TextField(
                            controller: _bindVmCtrl,
                            decoration: const InputDecoration(isDense: true, labelText: 'VM 索引'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: busy ? null : _saveCustomProfile,
                          child: const Text('保存绑定'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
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
                  child: Text('未检测到本机模拟器或 ADB 设备，可点击右上角「手动绑定设备」添加。', style: TextStyle(color: Colors.white54)),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 350),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: instances.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final inst = instances[idx];
                    final profile = '${inst['profile'] ?? ''}';
                    final name = '${inst['name'] ?? profile}';
                    final provider = '${inst['provider'] ?? inst['source'] ?? 'mumu'}';
                    final (provLabel, provColor) = _providerBadge(provider);
                    final vmIdx = '${inst['vm_index'] ?? ''}';
                    final serial = '${inst['serial'] ?? ''}';
                    final ver = '${inst['android_version'] ?? ''}';
                    final resolution = '${inst['resolution'] ?? ''}';
                    final resOk = inst['resolution_ok'];
                    final emuUp = inst['emulator_running'] == true || inst['adb_online'] == true;
                    final gameState = '${inst['game_state'] ?? 'emulator_offline'}';
                    final (gameLabel, gameColor) = _gameBadge(gameState);
                    final isCurrent = profile.isNotEmpty && profile == currentProfile;
                    final isChecked = selectedProfiles.contains(profile);
                    final isLaunchingThis = launchingTarget == profile ||
                        launchingTarget == 'all' ||
                        launchingTarget == 'configured' ||
                        (launchingTarget == 'selected' && isChecked);
                    final ready = emuUp && gameState == 'foreground';
                    final isCustomSource = '${inst['source'] ?? ''}' == 'profile';

                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: isCurrent ? const Color(0x1E5EC8E8) : const Color(0x12FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isCurrent ? const Color(0x775EC8E8) : kTomoeLine,
                        ),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            visualDensity: VisualDensity.compact,
                            value: isChecked,
                            onChanged: (busy || profile.isEmpty)
                                ? null
                                : (v) => setState(() {
                                      if (v == true) {
                                        selectedProfiles.add(profile);
                                      } else {
                                        selectedProfiles.remove(profile);
                                      }
                                    }),
                          ),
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
                                    _chip(provLabel, provColor),
                                    if (isCurrent) _chip('当前聚焦窗口', kTomoeCyan),
                                    _chip(
                                      emuUp ? '模拟器在线' : '未启动',
                                      emuUp ? const Color(0xFF3DDC97) : Colors.orangeAccent,
                                    ),
                                    _chip(gameLabel, gameColor),
                                    if (resolution.isNotEmpty)
                                      _chip(
                                        resOk == false ? '$resolution (需1280×720)' : resolution,
                                        resOk == false ? Colors.orangeAccent : const Color(0xFF9DF0C7),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  [
                                    if (profile.isNotEmpty) '配置：$profile',
                                    if (vmIdx.isNotEmpty && vmIdx != 'null') 'VM #$vmIdx',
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
                          const SizedBox(width: 8),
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
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!isCurrent && profile.isNotEmpty)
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
                                      child: const Text('切为聚焦窗口', style: TextStyle(fontSize: 11)),
                                    ),
                                  if (isCustomSource && profile != 'tomoe1' && profile != 'tomoe2')
                                    IconButton(
                                      tooltip: '移除自定义绑定',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: busy ? null : () => _deleteCustomProfile(profile),
                                      icon: const Icon(Icons.delete_outline, size: 15, color: Colors.white54),
                                    ),
                                ],
                              ),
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
        if (selectedProfiles.isNotEmpty)
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () => _launchTarget('selected', '已勾选的 ${selectedProfiles.length} 个窗口', targets: selectedProfiles.toList()),
            icon: const Icon(Icons.checklist_rounded, size: 16),
            label: Text('拉起勾选 (${selectedProfiles.length})'),
          ),
        OutlinedButton.icon(
          onPressed: (busy || instances.isEmpty)
              ? null
              : () => _launchTarget('configured', '全部已配置实例'),
          icon: const Icon(Icons.playlist_play_rounded, size: 16),
          label: const Text('拉起已配置'),
        ),
        FilledButton.icon(
          onPressed: (busy || instances.isEmpty)
              ? null
              : () => _launchTarget('all', '全部模拟器与游戏'),
          icon: const Icon(Icons.rocket_launch_outlined, size: 15),
          label: const Text('拉起全部'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

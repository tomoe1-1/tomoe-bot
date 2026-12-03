import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'task_presentation.dart';
import 'theme.dart';

/// Displays and edits a task's complete OAS parameter groups
/// (e.g. switch_soul / mode & layer selection / general_battle / invite / shop toggles).
class OasTaskConfigSection extends StatefulWidget {
  final BotApi api;
  final String taskId;
  final String profile;
  final bool includeScheduler;
  final bool showOwnSaveBar;
  final ValueChanged<Map<String, dynamic>>? onSaved;
  final ValueChanged<bool>? onDirtyChanged;

  const OasTaskConfigSection({
    super.key,
    required this.api,
    required this.taskId,
    required this.profile,
    this.includeScheduler = false,
    this.showOwnSaveBar = true,
    this.onSaved,
    this.onDirtyChanged,
  });

  @override
  State<OasTaskConfigSection> createState() => OasTaskConfigSectionState();
}

class OasTaskConfigSectionState extends State<OasTaskConfigSection> {
  bool _loading = true;
  bool _saving = false;
  String _error = '';
  String _statusMsg = '';
  String _searchQuery = '';
  int _payloadEpoch = 0;
  List<Map<String, dynamic>> _groups = const [];
  final Map<String, Map<String, dynamic>> _draft = {};
  final Map<String, Map<String, dynamic>> _original = {};
  final Set<String> _expanded = <String>{};
  final Map<String, TextEditingController> _textControllers = {};

  bool get hasUnsavedChanges => _collectDirtyGroups().isNotEmpty;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  @override
  void didUpdateWidget(covariant OasTaskConfigSection old) {
    super.didUpdateWidget(old);
    if (old.taskId != widget.taskId || old.profile != widget.profile || old.api != widget.api) {
      unawaited(reload());
    }
  }

  @override
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    _textControllers.clear();
    super.dispose();
  }

  void _disposeControllers() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    _textControllers.clear();
  }

  String _ctrlKey(String gkey, String argName) => '$gkey::$argName';

  TextEditingController _controllerFor(String gkey, String argName, String initialText) {
    final key = _ctrlKey(gkey, argName);
    final existing = _textControllers[key];
    if (existing != null) return existing;
    final ctrl = TextEditingController(text: initialText);
    _textControllers[key] = ctrl;
    return ctrl;
  }

  dynamic _deepCopyVal(dynamic v) {
    if (v is List) return v.map(_deepCopyVal).toList();
    if (v is Map) return v.map((k, val) => MapEntry('$k', _deepCopyVal(val)));
    return v;
  }

  bool _valuesEqual(dynamic a, dynamic b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_valuesEqual(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  void _applyPayload(Map<String, dynamic> data, {bool preserveExpanded = false}) {
    final rawGroups = (data['groups'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((g) => widget.includeScheduler || '${g['category'] ?? ''}' != 'scheduler')
        .toList();

    _disposeControllers();
    _payloadEpoch++;
    _groups = rawGroups;
    _draft.clear();
    _original.clear();
    if (!preserveExpanded) {
      _expanded.clear();
    }

    for (final g in rawGroups) {
      final gkey = '${g['key'] ?? ''}';
      final cat = '${g['category'] ?? 'mode'}';
      final dMap = <String, dynamic>{};
      final oMap = <String, dynamic>{};
      for (final rawArg in (g['args'] as List? ?? const [])) {
        if (rawArg is! Map) continue;
        final name = '${rawArg['name'] ?? ''}';
        final val = rawArg['value'];
        dMap[name] = _deepCopyVal(val);
        oMap[name] = _deepCopyVal(val);
      }
      _draft[gkey] = dMap;
      _original[gkey] = oMap;
      if (!preserveExpanded) {
        // Default expand mode & switch_soul groups so users see 换御魂 / 打哪些模式 right away
        if (cat == 'mode' || cat == 'switch_soul' || rawGroups.length <= 4) {
          _expanded.add(gkey);
        }
      }
    }
    widget.onDirtyChanged?.call(false);
  }

  Future<void> reload({bool preserveExpanded = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final data = await widget.api.taskConfig(widget.taskId, profile: widget.profile);
      if (!mounted) return;
      setState(() {
        _applyPayload(data, preserveExpanded: preserveExpanded);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取任务参数失败：$e';
      });
    }
  }

  Map<String, Map<String, dynamic>> _collectDirtyGroups() {
    final out = <String, Map<String, dynamic>>{};
    for (final entry in _draft.entries) {
      final gkey = entry.key;
      final orig = _original[gkey] ?? const {};
      final changed = <String, dynamic>{};
      entry.value.forEach((argName, val) {
        if (!_valuesEqual(val, orig[argName])) {
          changed[argName] = val;
        }
      });
      if (changed.isNotEmpty) {
        out[gkey] = changed;
      }
    }
    return out;
  }

  void _setField(String gkey, String argName, dynamic value) {
    setState(() {
      _draft.putIfAbsent(gkey, () => <String, dynamic>{})[argName] = value;
      _statusMsg = '';
    });
    widget.onDirtyChanged?.call(hasUnsavedChanges);
  }

  /// Saves any dirty OAS task parameters. Returns true if saved or no changes needed.
  Future<bool> saveChanges({Map<String, Map<String, dynamic>>? extraGroups}) async {
    final dirty = _collectDirtyGroups();
    if (extraGroups != null) {
      extraGroups.forEach((gkey, map) {
        if (map.isNotEmpty) {
          dirty.putIfAbsent(gkey, () => <String, dynamic>{}).addAll(map);
        }
      });
    }
    if (dirty.isEmpty) {
      return true;
    }
    if (_saving) return false;
    setState(() {
      _saving = true;
      _error = '';
      _statusMsg = '';
    });
    try {
      final resp = await widget.api.saveTaskConfig(
        widget.taskId,
        dirty,
        profile: widget.profile,
      );
      if (!mounted) return true;
      setState(() {
        _applyPayload(resp, preserveExpanded: true);
        _saving = false;
        final cnt = (resp['updated_fields'] as List?)?.length ?? dirty.length;
        _statusMsg = '已保存 $cnt 项任务参数到 ${widget.profile}.json';
      });
      widget.onSaved?.call(resp);
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _error = '保存任务参数失败：$e';
      });
      return false;
    }
  }

  Future<void> resetGroupOrAll({String? groupKey}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = '';
      _statusMsg = '';
    });
    try {
      final resp = await widget.api.resetTaskConfig(
        widget.taskId,
        profile: widget.profile,
        group: groupKey,
      );
      if (!mounted) return;
      setState(() {
        _applyPayload(resp, preserveExpanded: true);
        _saving = false;
        _statusMsg = groupKey == null ? '已恢复全部任务参数为默认值' : '已恢复该组参数为默认值';
      });
      widget.onSaved?.call(resp);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '恢复默认失败：$e';
      });
    }
  }

  (IconData, Color, String) _categoryStyle(String category) => switch (category) {
        'switch_soul' => (Icons.auto_awesome_rounded, const Color(0xFFF2C14E), '换御魂'),
        'battle' => (Icons.shield_outlined, const Color(0xFF3DDC97), '战斗设置'),
        'invite' => (Icons.group_add_outlined, const Color(0xFF8EA8FF), '组队邀请'),
        'scheduler' => (Icons.schedule_rounded, kTomoeCyanSoft, '调度器'),
        _ => (Icons.tune_rounded, kTomoeCyan, '模式 / 玩法'),
      };

  String _groupQuickStatus(Map<String, dynamic> group) {
    final gkey = '${group['key'] ?? ''}';
    final cat = '${group['category'] ?? ''}';
    final cur = _draft[gkey] ?? const {};
    if (cat == 'switch_soul') {
      final hasNamed = cur['enable_switch_by_name'] == true;
      final hasExtraSwitch = cur.entries.any((e) => e.key.startsWith('enable_switch_') && e.value == true);
      final enabled = cur['enable'] == true || hasNamed || cur['auto_switch_soul'] == true || hasExtraSwitch;
      if (!enabled) return '未启用';
      if (cur['auto_switch_soul'] == true) return '已开启 · 按层自动换御魂';
      if (hasNamed &&
          '${cur['group_name'] ?? ''}'.trim().isNotEmpty &&
          '${cur['team_name'] ?? ''}'.trim().isNotEmpty) {
        return '已开启 · ${cur['group_name']}/${cur['team_name']}';
      }
      final gt = '${cur['switch_group_team'] ?? ''}'.trim();
      if (gt.isNotEmpty && gt != '-1,-1') return '已开启 · 预设 $gt';
      if (gkey == 'demon_soul_config') return '已开启 · 按周几逢魔换御魂';
      if (gkey == 'best_demon_soul_config') return '已开启 · 极逢魔换御魂';
      if (gkey == 'bondling_switch_soul') return '已开启 · 契灵预设换御魂';
      return '已开启';
    }
    final args = (group['args'] as List? ?? const []).whereType<Map>();
    final enabledCnt = args.where((a) => a['type'] == 'boolean' && cur['${a['name']}'] == true).length;
    if (args.isNotEmpty && args.every((a) => a['type'] == 'boolean')) {
      return '已勾选 $enabledCnt / ${args.length}';
    }
    return '${args.length} 项设置';
  }

  bool _isGroupDirty(String gkey) {
    final cur = _draft[gkey] ?? const {};
    final orig = _original[gkey] ?? const {};
    for (final k in cur.keys) {
      if (!_valuesEqual(cur[k], orig[k])) return true;
    }
    return false;
  }

  String _hintForStringArg(String argName) {
    final lower = argName.toLowerCase();
    if (lower == 'switch_group_team' || lower.endsWith('_switch')) {
      return '格式：组,队（如 1,2），-1,-1 表示不切换';
    }
    if (lower.contains('group_name')) return '游戏内御魂预设分组名称';
    if (lower.contains('team_name')) return '游戏内御魂预设队伍名称';
    if (lower.contains('friend')) return '每行填写一个好友昵称';
    return '输入参数值';
  }

  Widget _buildArgControl(String gkey, Map<String, dynamic> arg) {
    final name = '${arg['name'] ?? ''}';
    final type = '${arg['type'] ?? 'string'}';
    final value = _draft[gkey]?[name];

    switch (type) {
      case 'boolean':
        return Align(
          alignment: Alignment.centerLeft,
          child: Switch(
            value: value == true,
            onChanged: (v) => _setField(gkey, name, v),
          ),
        );

      case 'enum':
        final rawOpts = (arg['options'] as List? ?? const []).whereType<Map>().toList();
        final curStr = value == null ? '' : '$value';
        final hasCurrent = rawOpts.any((o) => '${o['value']}' == curStr);
        final items = <DropdownMenuItem<String>>[
          for (final o in rawOpts)
            DropdownMenuItem<String>(
              value: '${o['value']}',
              child: Text(
                '${o['label'] ?? o['value']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (!hasCurrent && curStr.isNotEmpty)
            DropdownMenuItem<String>(
              value: curStr,
              child: Text(curStr, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ];
        return DropdownButtonFormField<String>(
          key: ValueKey('dd_${widget.taskId}_${gkey}_${name}_$_payloadEpoch'),
          initialValue: items.any((i) => i.value == curStr) ? curStr : (items.isNotEmpty ? items.first.value : null),
          isExpanded: true,
          dropdownColor: const Color(0xFF121C26),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            filled: true,
            fillColor: const Color(0x18FFFFFF),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
          ),
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          items: items,
          onChanged: (v) {
            if (v != null) _setField(gkey, name, v);
          },
        );

      case 'multi_enum':
        final rawOpts = (arg['options'] as List? ?? const []).whereType<Map>().toList();
        final selected = (value is List ? value : const []).map((e) => '$e').toList();
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final o in rawOpts)
              Builder(
                builder: (_) {
                  final optVal = '${o['value']}';
                  final optLabel = '${o['label'] ?? optVal}';
                  final isOn = selected.contains(optVal);
                  return FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(optLabel, style: const TextStyle(fontSize: 11.5)),
                    selected: isOn,
                    onSelected: (checked) {
                      final next = List<String>.from(selected);
                      if (checked) {
                        if (!next.contains(optVal)) next.add(optVal);
                      } else {
                        next.remove(optVal);
                      }
                      _setField(gkey, name, next);
                    },
                  );
                },
              ),
          ],
        );

      case 'integer':
        final intVal = value is num ? value.toInt() : (int.tryParse('$value') ?? 0);
        final ctrl = _controllerFor(gkey, name, '$intVal');
        return Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final next = intVal - 1;
                ctrl.text = '$next';
                _setField(gkey, name, next);
              },
              icon: const Icon(Icons.remove_circle_outline, size: 19),
            ),
            Expanded(
              child: TextField(
                controller: ctrl,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  filled: true,
                  fillColor: const Color(0x18FFFFFF),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: kTomoeLine),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: kTomoeLine),
                  ),
                ),
                onChanged: (s) {
                  final parsed = int.tryParse(s.trim());
                  if (parsed != null) _setField(gkey, name, parsed);
                },
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final next = intVal + 1;
                ctrl.text = '$next';
                _setField(gkey, name, next);
              },
              icon: const Icon(Icons.add_circle_outline, size: 19),
            ),
          ],
        );

      case 'number':
        final ctrl = _controllerFor(gkey, name, '${value ?? 0}');
        return TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          style: const TextStyle(fontSize: 13, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            filled: true,
            fillColor: const Color(0x18FFFFFF),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
          ),
          onChanged: (s) {
            final parsed = double.tryParse(s.trim());
            if (parsed != null) _setField(gkey, name, parsed);
          },
        );

      case 'time':
        final curText = '${value ?? '00:00:00'}';
        final ctrl = _controllerFor(gkey, name, curText);
        return Row(
          children: [
            Expanded(
              child: TextField(
                controller: ctrl,
                style: const TextStyle(fontSize: 12.5, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'HH:MM:SS',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  filled: true,
                  fillColor: const Color(0x18FFFFFF),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: kTomoeLine),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: kTomoeLine),
                  ),
                ),
                onChanged: (s) => _setField(gkey, name, s.trim()),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: '选择时间',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                final parts = ctrl.text.split(':');
                final init = TimeOfDay(
                  hour: (parts.isNotEmpty ? int.tryParse(parts[0]) : 0)?.clamp(0, 23) ?? 0,
                  minute: (parts.length > 1 ? int.tryParse(parts[1]) : 0)?.clamp(0, 59) ?? 0,
                );
                final picked = await showTimePicker(context: context, initialTime: init);
                if (picked != null && mounted) {
                  final formatted =
                      '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00';
                  ctrl.text = formatted;
                  _setField(gkey, name, formatted);
                }
              },
              icon: const Icon(Icons.access_time_rounded, size: 18, color: kTomoeCyanSoft),
            ),
          ],
        );

      case 'multi_line':
        final ctrl = _controllerFor(gkey, name, '${value ?? ''}');
        return TextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 5,
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            hintText: _hintForStringArg(name),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            filled: true,
            fillColor: const Color(0x18FFFFFF),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
          ),
          onChanged: (s) => _setField(gkey, name, s),
        );

      default: // string / date_time / time_delta
        final ctrl = _controllerFor(gkey, name, '${value ?? ''}');
        return TextField(
          controller: ctrl,
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            hintText: type == 'time_delta'
                ? 'DD HH:MM:SS'
                : (type == 'date_time' ? 'YYYY-MM-DD HH:MM:SS' : _hintForStringArg(name)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            filled: true,
            fillColor: const Color(0x18FFFFFF),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kTomoeLine),
            ),
          ),
          onChanged: (s) => _setField(gkey, name, s),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kTomoeLine),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('正在加载任务专属参数（换御魂 / 副本与模式设置）…', style: TextStyle(fontSize: 12.5, color: Colors.white70)),
          ],
        ),
      );
    }

    if (_error.isNotEmpty && _groups.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0x1AF07167),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x44F07167)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, size: 18, color: Colors.orangeAccent),
            const SizedBox(width: 10),
            Expanded(child: Text(_error, style: const TextStyle(fontSize: 12, color: Colors.white70))),
            TextButton.icon(
              onPressed: () => reload(),
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('重试', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }

    if (_groups.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0x10FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kTomoeLine),
        ),
        child: const Text(
          '该任务仅包含调度器配置，无额外副本模式或换御魂选项。',
          style: TextStyle(fontSize: 12, color: Colors.white54),
        ),
      );
    }

    final q = _searchQuery.trim().toLowerCase();
    final dirtyCount = _collectDirtyGroups().values.fold<int>(0, (acc, m) => acc + m.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section header & quick group overview pills
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0x16FFFFFF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kTomoeLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.extension_rounded, size: 17, color: kTomoeCyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '任务专属参数 · 实例 ${widget.profile}（共 ${_groups.length} 组）',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kTomoeCyanSoft),
                    ),
                  ),
                  if (_groups.length > 2)
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => setState(() {
                        if (_expanded.length >= _groups.length) {
                          _expanded.clear();
                        } else {
                          _expanded.addAll(_groups.map((g) => '${g['key']}'));
                        }
                      }),
                      child: Text(
                        _expanded.length >= _groups.length ? '全部收起' : '全部展开',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  if (widget.showOwnSaveBar) ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: _saving ? null : () => resetGroupOrAll(),
                      child: const Text('恢复默认', style: TextStyle(fontSize: 11.5)),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: (_saving || dirtyCount == 0) ? null : () => saveChanges(),
                      icon: _saving
                          ? const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.save_outlined, size: 15),
                      label: Text(
                        dirtyCount > 0 ? '保存改动 ($dirtyCount)' : '已同步',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in _groups)
                    Builder(
                      builder: (_) {
                        final gkey = '${g['key'] ?? ''}';
                        final cat = '${g['category'] ?? 'mode'}';
                        final (icon, color, _) = _categoryStyle(cat);
                        final isExp = _expanded.contains(gkey);
                        final gDirty = _isGroupDirty(gkey);
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(icon, size: 14, color: color),
                          backgroundColor: isExp ? color.withValues(alpha: 0.16) : const Color(0x12FFFFFF),
                          side: BorderSide(color: gDirty ? const Color(0xFFF2C14E) : color.withValues(alpha: 0.35)),
                          label: Text(
                            '${g['title'] ?? gkey}${gDirty ? ' •' : ''}',
                            style: TextStyle(fontSize: 11.5, color: isExp ? Colors.white : Colors.white70),
                          ),
                          onPressed: () => setState(() {
                            if (_expanded.contains(gkey)) {
                              _expanded.remove(gkey);
                            } else {
                              _expanded.add(gkey);
                            }
                          }),
                        );
                      },
                    ),
                ],
              ),
              if (_groups.length >= 4) ...[
                const SizedBox(height: 10),
                TextField(
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 16, color: Colors.white54),
                    hintText: '筛选该任务下的具体选项（如 御魂、层数、加成、绿标…）',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    filled: true,
                    fillColor: const Color(0x14FFFFFF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: kTomoeLine),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: kTomoeLine),
                    ),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_error, style: const TextStyle(fontSize: 11.5, color: Colors.orangeAccent)),
              ],
              if (_statusMsg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_statusMsg, style: const TextStyle(fontSize: 11.5, color: Color(0xFF3DDC97))),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Individual collapsible OAS config group cards
        for (final g in _groups)
          Builder(
            builder: (_) {
              final gkey = '${g['key'] ?? ''}';
              final title = '${g['title'] ?? gkey}';
              final cat = '${g['category'] ?? 'mode'}';
              final (icon, color, badgeText) = _categoryStyle(cat);
              final allArgs = (g['args'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
              final visibleArgs = q.isEmpty
                  ? allArgs
                  : allArgs.where((a) {
                      final hay = '${a['label']} ${a['name']} ${a['description']} $title $gkey'.toLowerCase();
                      return hay.contains(q);
                    }).toList();
              if (q.isNotEmpty && visibleArgs.isEmpty) {
                return const SizedBox.shrink();
              }
              final isExpanded = q.isNotEmpty || _expanded.contains(gkey);
              final gDirty = _isGroupDirty(gkey);
              final quickStatus = _groupQuickStatus(g);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: gDirty
                        ? const Color(0x88F2C14E)
                        : (cat == 'switch_soul' ? const Color(0x44F2C14E) : kTomoeLine),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () => setState(() {
                        if (_expanded.contains(gkey)) {
                          _expanded.remove(gkey);
                        } else {
                          _expanded.add(gkey);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        child: Row(
                          children: [
                            Icon(
                              isExpanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                              size: 19,
                              color: color,
                            ),
                            const SizedBox(width: 6),
                            Icon(icon, size: 17, color: color),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                title,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(badgeText, style: TextStyle(fontSize: 10, color: color)),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              quickStatus,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: quickStatus.startsWith('已开启') ? const Color(0xFF3DDC97) : Colors.white54,
                              ),
                            ),
                            if (gDirty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0x33F2C14E),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Text('未保存', style: TextStyle(fontSize: 10, color: Color(0xFFF2C14E))),
                              ),
                            ],
                            const Spacer(),
                            IconButton(
                              tooltip: '将本组恢复为默认值',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                              padding: EdgeInsets.zero,
                              onPressed: _saving ? null : () => resetGroupOrAll(groupKey: gkey),
                              icon: const Icon(Icons.restart_alt_rounded, size: 16, color: Colors.white54),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isExpanded) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        child: Column(
                          children: [
                            for (var i = 0; i < visibleArgs.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              Builder(
                                builder: (_) {
                                  final arg = visibleArgs[i];
                                  final aname = '${arg['name'] ?? ''}';
                                  final alabel = '${arg['label'] ?? aname}';
                                  final adesc = '${arg['description'] ?? ''}'.trim();
                                  final argDirty = !_valuesEqual(_draft[gkey]?[aname], _original[gkey]?[aname]);
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      alabel,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w500,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                  if (argDirty) ...[
                                                    const SizedBox(width: 6),
                                                    const Text(
                                                      '• 已改',
                                                      style: TextStyle(fontSize: 10.5, color: Color(0xFFF2C14E)),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              if (adesc.isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  adesc,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: Colors.white54,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        Expanded(flex: 5, child: _buildArgControl(gkey, arg)),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Standalone modal dialog to inspect & edit a task's OAS options (换御魂 / 模式选择)
/// directly from Task Center or anywhere in the app.
Future<void> showOasTaskConfigDialog(
  BuildContext context, {
  required BotApi api,
  required String taskId,
  required String profile,
  VoidCallback? onSaved,
}) async {
  final cn = taskLabels[taskId]?['name'] ?? taskId;
  final sectionKey = GlobalKey<OasTaskConfigSectionState>();
  var dirty = false;
  var saving = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModal) => AlertDialog(
        backgroundColor: const Color(0xFF0E161F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: kTomoeLine),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        title: Row(
          children: [
            const Icon(Icons.tune_rounded, size: 20, color: kTomoeCyan),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$cn（$taskId） · 任务配置', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  Text(
                    '实例：$profile · 包含换御魂、副本/层数、战斗与邀请等全部任务参数',
                    style: const TextStyle(fontSize: 11.5, color: Colors.white54, fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '关闭',
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close_rounded, size: 19),
            ),
          ],
        ),
        content: SizedBox(
          width: 780,
          height: 540,
          child: SingleChildScrollView(
            child: OasTaskConfigSection(
              key: sectionKey,
              api: api,
              taskId: taskId,
              profile: profile,
              includeScheduler: false,
              showOwnSaveBar: false,
              onDirtyChanged: (d) => setModal(() => dirty = d),
              onSaved: (_) => onSaved?.call(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () async {
                    setModal(() => saving = true);
                    await sectionKey.currentState?.resetGroupOrAll();
                    if (ctx.mounted) setModal(() => saving = false);
                  },
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: saving || !dirty
                ? null
                : () async {
                    setModal(() => saving = true);
                    final ok = await (sectionKey.currentState?.saveChanges() ?? Future.value(false));
                    if (ctx.mounted) {
                      setModal(() => saving = false);
                      if (ok) Navigator.pop(ctx);
                    }
                  },
            icon: const Icon(Icons.save_outlined, size: 16),
            label: Text(dirty ? '保存参数' : '无改动'),
          ),
        ],
      ),
    ),
  );
}

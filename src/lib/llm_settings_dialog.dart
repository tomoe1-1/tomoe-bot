import 'package:flutter/material.dart';
import 'api.dart';

/// 打开自定义大模型 API 接口配置、多方案切换、模型拉取与能力体检对话框（对话 · 工具干活 · 带教小模型）。
Future<bool> showLlmApiSettingsDialog(BuildContext context, BotApi api) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => _LlmApiSettingsDialog(api: api),
  );
  return saved == true;
}

class _ApiPreset {
  final String label;
  final String provider;
  final String baseUrl;
  final List<String> models;
  final bool supportsVision;
  final bool clearKey;
  const _ApiPreset({
    required this.label,
    required this.provider,
    required this.baseUrl,
    required this.models,
    this.supportsVision = false,
    this.clearKey = false,
  });
}

const List<_ApiPreset> _kApiPresets = [
  _ApiPreset(
    label: 'Tomoe 公益内置（免 Key）',
    provider: 'openai',
    baseUrl: 'https://tomoe-ai-hub.tomoe-ai.workers.dev/v1',
    models: ['wujing-285b', 'wenshu-750b', 'xiaobailong-9b', 'jinchanzi-816b'],
    supportsVision: false,
    clearKey: true,
  ),
  _ApiPreset(
    label: 'DeepSeek 官方',
    provider: 'openai',
    baseUrl: 'https://api.deepseek.com/v1',
    models: ['deepseek-chat', 'deepseek-reasoner'],
    supportsVision: false,
  ),
  _ApiPreset(
    label: 'OpenRouter',
    provider: 'openai',
    baseUrl: 'https://openrouter.ai/api/v1',
    models: ['deepseek/deepseek-chat', 'openai/gpt-4o-mini'],
    supportsVision: true,
  ),
  _ApiPreset(
    label: '硅基流动',
    provider: 'openai',
    baseUrl: 'https://api.siliconflow.cn/v1',
    models: ['Qwen/Qwen2.5-72B-Instruct', 'deepseek-ai/DeepSeek-V3'],
    supportsVision: false,
  ),
  _ApiPreset(
    label: '本地 Ollama',
    provider: 'openai',
    baseUrl: 'http://127.0.0.1:11434/v1',
    models: ['qwen2.5:14b', 'llama3.1:8b'],
    supportsVision: false,
    clearKey: true,
  ),
  _ApiPreset(
    label: 'Kilo 免费池',
    provider: 'kilo',
    baseUrl: 'https://api.kilo.ai/api/gateway',
    models: ['stealth/glyph-cluster', 'reflection/beam-free', 'kilo-auto/free', 'nvidia/nemotron-3.5-super-vl:free'],
    supportsVision: true,
    clearKey: true,
  ),
];

class _LlmApiSettingsDialog extends StatefulWidget {
  final BotApi api;
  const _LlmApiSettingsDialog({required this.api});

  @override
  State<_LlmApiSettingsDialog> createState() => _LlmApiSettingsDialogState();
}

class _LlmApiSettingsDialogState extends State<_LlmApiSettingsDialog> {
  bool loading = true;
  bool busy = false;
  String provider = 'openai';
  bool hasSavedKey = false;
  String savedKeyMasked = '';
  bool clearApiKey = false;
  bool agentToolsEnabled = true;
  bool fallbackToKilo = true;
  bool supportsVision = false;

  final baseUrlCtrl = TextEditingController();
  final apiKeyCtrl = TextEditingController();
  final modelCtrl = TextEditingController();
  final agentModelCtrl = TextEditingController();
  final teacherModelCtrl = TextEditingController();
  final modelsChainCtrl = TextEditingController();
  final timeoutCtrl = TextEditingController(text: '45');
  final teacherTimeoutCtrl = TextEditingController(text: '25');
  final profileNameCtrl = TextEditingController();

  List<String> discoveredModels = [];
  List<Map<String, dynamic>> savedProfiles = [];
  String statusNote = '';
  Map<String, dynamic>? testResult;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    baseUrlCtrl.dispose();
    apiKeyCtrl.dispose();
    modelCtrl.dispose();
    agentModelCtrl.dispose();
    teacherModelCtrl.dispose();
    modelsChainCtrl.dispose();
    timeoutCtrl.dispose();
    teacherTimeoutCtrl.dispose();
    profileNameCtrl.dispose();
    super.dispose();
  }

  void _applyConfigMap(Map<String, dynamic> cfg) {
    final models = (cfg['models'] as List? ?? []).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
    final profs = (cfg['profiles'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    provider = '${cfg['provider'] ?? 'openai'}';
    baseUrlCtrl.text = '${cfg['base_url'] ?? ''}';
    hasSavedKey = cfg['has_api_key'] == true;
    savedKeyMasked = '${cfg['api_key_masked'] ?? ''}';
    clearApiKey = false;
    apiKeyCtrl.clear();
    modelCtrl.text = '${cfg['model'] ?? (models.isNotEmpty ? models.first : '')}';
    agentModelCtrl.text = '${cfg['agent_model'] ?? modelCtrl.text}';
    teacherModelCtrl.text = '${cfg['teacher_model'] ?? modelCtrl.text}';
    modelsChainCtrl.text = models.join(', ');
    timeoutCtrl.text = '${(cfg['timeout'] is num) ? (cfg['timeout'] as num).round() : 45}';
    teacherTimeoutCtrl.text = '${(cfg['teacher_timeout'] is num) ? (cfg['teacher_timeout'] as num).round() : 25}';
    discoveredModels = models;
    savedProfiles = profs;
    agentToolsEnabled = cfg['agent_tools_enabled'] != false;
    fallbackToKilo = cfg['fallback_to_kilo'] != false;
    supportsVision = cfg['supports_vision'] == true;
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      statusNote = '';
    });
    final cfg = await widget.api.llmConfig();
    if (!mounted) return;
    if (cfg.isEmpty) {
      setState(() {
        loading = false;
        statusNote = '无法读取控制端 /tomoe-ai/llm/config，请先确认控制服务（:22271）在线。';
      });
      return;
    }
    setState(() {
      loading = false;
      _applyConfigMap(cfg);
    });
  }

  void _applyPreset(_ApiPreset p) {
    setState(() {
      provider = p.provider;
      baseUrlCtrl.text = p.baseUrl;
      modelsChainCtrl.text = p.models.join(', ');
      modelCtrl.text = p.models.isNotEmpty ? p.models.first : '';
      agentModelCtrl.text = p.models.isNotEmpty ? p.models.first : '';
      teacherModelCtrl.text = p.models.isNotEmpty ? p.models.first : '';
      discoveredModels = List<String>.from(p.models);
      supportsVision = p.supportsVision;
      if (p.clearKey) {
        apiKeyCtrl.clear();
        clearApiKey = true;
      } else {
        clearApiKey = false;
      }
      statusNote = '已填入「${p.label}」预设参数${p.clearKey ? '（免填 Key，点击保存即可生效）' : '，填入 API Key 后即可测试或保存'}。';
    });
  }

  Map<String, dynamic> _collectPayload() {
    final chain = modelsChainCtrl.text
        .split(RegExp(r'[,，\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final tOut = double.tryParse(timeoutCtrl.text.trim());
    final ttOut = double.tryParse(teacherTimeoutCtrl.text.trim());
    return {
      'provider': provider,
      'base_url': baseUrlCtrl.text.trim(),
      if (apiKeyCtrl.text.trim().isNotEmpty) 'api_key': apiKeyCtrl.text.trim(),
      if (clearApiKey) 'clear_api_key': true,
      'model': modelCtrl.text.trim(),
      'agent_model': agentModelCtrl.text.trim(),
      'teacher_model': teacherModelCtrl.text.trim(),
      'models': chain,
      'agent_tools_enabled': agentToolsEnabled,
      'fallback_to_kilo': fallbackToKilo,
      'supports_vision': supportsVision,
      if (tOut != null) 'timeout': tOut,
      if (ttOut != null) 'teacher_timeout': ttOut,
    };
  }

  Future<void> _fetchModels() async {
    if (busy) return;
    setState(() {
      busy = true;
      statusNote = '正在向目标 API 拉取 /models 列表…';
    });
    try {
      final res = await widget.api.fetchLlmModels(_collectPayload());
      if (!mounted) return;
      final ids = (res['models'] as List? ?? []).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
      setState(() {
        if (res['ok'] == true && ids.isNotEmpty) {
          discoveredModels = ids;
          if (modelsChainCtrl.text.trim().isEmpty) {
            modelsChainCtrl.text = ids.join(', ');
          }
          if (modelCtrl.text.trim().isEmpty) modelCtrl.text = ids.first;
          if (agentModelCtrl.text.trim().isEmpty) agentModelCtrl.text = ids.first;
          if (teacherModelCtrl.text.trim().isEmpty) teacherModelCtrl.text = ids.first;
          statusNote = '拉取成功：共发现 ${ids.length} 个可用模型（点击下方标签可快速设为干活/带教模型）。';
        } else {
          statusNote = '拉取失败：${res['error'] ?? '未返回可用模型'}';
        }
      });
    } catch (e) {
      if (mounted) setState(() => statusNote = '拉取失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _testApi() async {
    if (busy) return;
    setState(() {
      busy = true;
      testResult = null;
      statusNote = '正在综合体检：模型列表 + 中文对话 + 原生工具干活 + 带教离散 JSON 选动作…';
    });
    try {
      final res = await widget.api.testLlmConfig(_collectPayload());
      if (!mounted) return;
      final ids = (res['discovered_models'] as List? ?? []).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
      setState(() {
        testResult = res;
        if (ids.isNotEmpty) discoveredModels = ids;
        statusNote = res['ok'] == true
            ? 'API 体检完成（总耗时 ${res['total_latency_ms'] ?? 0} ms）'
            : 'API 体检未通过：${res['chat_error'] ?? res['models_error'] ?? res['error'] ?? '请检查地址与密钥'}';
      });
    } catch (e) {
      if (mounted) setState(() => statusNote = '体检请求失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveCurrentAsProfile() async {
    if (busy) return;
    final name = profileNameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => statusNote = '请先填写要保存的自定义方案名称（例如：我的中转站 / DeepSeek）。');
      return;
    }
    setState(() {
      busy = true;
      statusNote = '正在保存自定义 API 方案「$name」…';
    });
    try {
      final res = await widget.api.saveLlmProfile({'name': name, ..._collectPayload()});
      if (!mounted) return;
      setState(() {
        savedProfiles = (res['profiles'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        profileNameCtrl.clear();
        statusNote = '已保存自定义 API 方案「$name」，后续可随时一键切换。';
      });
    } catch (e) {
      if (mounted) setState(() => statusNote = '保存方案失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _activateProfile(String name) async {
    if (busy) return;
    setState(() {
      busy = true;
      statusNote = '正在切换到自定义 API 方案「$name」并热重载…';
    });
    try {
      final res = await widget.api.activateLlmProfile(name);
      if (!mounted) return;
      setState(() {
        _applyConfigMap(res);
        statusNote = '已切换并生效方案「$name」。';
      });
    } catch (e) {
      if (mounted) setState(() => statusNote = '切换方案失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _deleteProfile(String name) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final res = await widget.api.deleteLlmProfile(name);
      if (!mounted) return;
      setState(() {
        savedProfiles = (res['profiles'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        statusNote = '已删除方案「$name」。';
      });
    } catch (e) {
      if (mounted) setState(() => statusNote = '删除方案失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    if (busy) return;
    setState(() {
      busy = true;
      statusNote = '正在保存配置并热重载本地服务…';
    });
    try {
      final res = await widget.api.saveLlmConfig(_collectPayload());
      if (!mounted) return;
      if (res['ok'] == true) {
        Navigator.pop(context, true);
      } else {
        setState(() => statusNote = '保存失败：${res['error'] ?? res}');
      }
    } catch (e) {
      if (mounted) setState(() => statusNote = '保存失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _badge(String label, bool ok, {String? detail}) {
    final color = ok ? const Color(0xFF3DDC97) : Colors.orangeAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: .55)),
      ),
      child: Text(
        '${ok ? '✓' : '✗'} $label${detail != null && detail.isNotEmpty ? ' · $detail' : ''}',
        style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.api, size: 20, color: Color(0xFF5EC8E8)),
          SizedBox(width: 8),
          Text('自定义大模型 API 接口（对话 · 干活 · 带小模型）'),
        ],
      ),
      content: SizedBox(
        width: 660,
        child: loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '支持内置免 Key 公益代理，也支持任意 OpenAI 兼容自定义 API（中转站 / DeepSeek / OpenRouter / 硅基流动 / 本地 Ollama）。保存后同时驱动对话、13 项工具干活、遇卡自愈与带教液态小模型（Liquid CfC）。',
                      style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.45),
                    ),
                    const SizedBox(height: 10),
                    const Text('快捷接口预设（一键填充）：', style: TextStyle(fontSize: 11.5, color: Colors.white60)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in _kApiPresets)
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(preset.label, style: const TextStyle(fontSize: 11.5)),
                            onPressed: busy ? null : () => _applyPreset(preset),
                          ),
                      ],
                    ),
                    if (savedProfiles.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text('已保存的自定义 API 方案（点击一键切换生效）：', style: TextStyle(fontSize: 11.5, color: Color(0xFF91E6DF))),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final prof in savedProfiles)
                            InputChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                '${prof['name']} · ${prof['model'] ?? prof['provider']}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onPressed: busy ? null : () => _activateProfile('${prof['name']}'),
                              onDeleted: busy ? null : () => _deleteProfile('${prof['name']}'),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'openai', label: Text('OpenAI 兼容 API'), icon: Icon(Icons.bolt, size: 15)),
                        ButtonSegment(value: 'kilo', label: Text('Kilo 免费池'), icon: Icon(Icons.cloud_outlined, size: 15)),
                        ButtonSegment(value: 'ofm', label: Text('本地 OFM'), icon: Icon(Icons.computer, size: 15)),
                      ],
                      selected: {provider},
                      onSelectionChanged: busy
                          ? null
                          : (s) {
                              final next = s.first;
                              setState(() {
                                provider = next;
                                if (next == 'kilo' && baseUrlCtrl.text.trim().isEmpty) {
                                  baseUrlCtrl.text = 'https://api.kilo.ai/api/gateway';
                                } else if (next == 'ofm' && baseUrlCtrl.text.trim().isEmpty) {
                                  baseUrlCtrl.text = 'http://127.0.0.1:18900/v1';
                                }
                              });
                            },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: baseUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: '自定义 API Base URL（例如 https://api.example.com/v1）',
                        filled: true,
                        fillColor: Color(0x14FFFFFF),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: apiKeyCtrl,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: hasSavedKey
                                  ? 'API Key（已保存：$savedKeyMasked，留空保持不变）'
                                  : 'API Key（sk-...；公益内置代理 / Kilo / Ollama 可留空）',
                              filled: true,
                              fillColor: const Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: busy ? null : _fetchModels,
                          icon: const Icon(Icons.cloud_download_outlined, size: 16),
                          label: const Text('拉取模型'),
                        ),
                      ],
                    ),
                    if (hasSavedKey)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('清除已保存的 API Key', style: TextStyle(fontSize: 12, color: Colors.white60)),
                        value: clearApiKey,
                        onChanged: busy ? null : (v) => setState(() => clearApiKey = v ?? false),
                      ),
                    if (discoveredModels.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text('已发现模型（点击设为干活 + 带教主力模型）：', style: TextStyle(fontSize: 11.5, color: Colors.white60)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final mid in discoveredModels.take(16))
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(mid, style: const TextStyle(fontSize: 11.5)),
                              onPressed: busy
                                  ? null
                                  : () {
                                      setState(() {
                                        modelCtrl.text = mid;
                                        agentModelCtrl.text = mid;
                                        teacherModelCtrl.text = mid;
                                      });
                                    },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: modelCtrl,
                            decoration: const InputDecoration(
                              labelText: '对话默认模型 (model)',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: agentModelCtrl,
                            decoration: const InputDecoration(
                              labelText: '干活代理模型 (agent_model)',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: teacherModelCtrl,
                            decoration: const InputDecoration(
                              labelText: '带教小模型 (teacher_model)',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: modelsChainCtrl,
                            decoration: const InputDecoration(
                              labelText: '备选顺延模型链（逗号分隔，限流/超时自动切换）',
                              hintText: 'model-primary, model-backup-1, model-backup-2',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: timeoutCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '对话超时(s)',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: teacherTimeoutCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '带教超时(s)',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: profileNameCtrl,
                            decoration: const InputDecoration(
                              labelText: '另存为自定义方案（可选，如：我的DeepSeek / 自建中转）',
                              filled: true,
                              fillColor: Color(0x14FFFFFF),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: busy ? null : _saveCurrentAsProfile,
                          icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                          label: const Text('保存方案'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('开启 API 工具调用干活模式（Function Calling）', style: TextStyle(fontSize: 13)),
                      subtitle: const Text('对话时允许大模型主动调工具：识图诊断、查攻略、编排/执行任务、遇卡自愈与带教蒸馏训练小模型', style: TextStyle(fontSize: 11.5)),
                      value: agentToolsEnabled,
                      onChanged: busy ? null : (v) => setState(() => agentToolsEnabled = v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('主 API 不可用或发图片时自动回退 Kilo 免费池', style: TextStyle(fontSize: 13)),
                      value: fallbackToKilo,
                      onChanged: busy ? null : (v) => setState(() => fallbackToKilo = v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('当前主 API 原生支持多模态图片输入（supports_vision）', style: TextStyle(fontSize: 13)),
                      subtitle: const Text('纯文本编程/推理中转站请保持关闭（图片对话会自动切视觉回退，游戏识图仍由本地 ONNX PP-OCRv6 + OpenCV 完成）', style: TextStyle(fontSize: 11.5)),
                      value: supportsVision,
                      onChanged: busy ? null : (v) => setState(() => supportsVision = v),
                    ),
                    if (testResult != null) ...[
                      const Divider(height: 18),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _badge(
                            '模型拉取',
                            testResult!['models_ok'] == true,
                            detail: '${(testResult!['discovered_models'] as List? ?? []).length} 个',
                          ),
                          _badge(
                            '对话响应',
                            testResult!['chat_ok'] == true,
                            detail: testResult!['chat_latency_ms'] != null ? '${testResult!['chat_latency_ms']} ms' : null,
                          ),
                          _badge(
                            '工具干活',
                            testResult!['tools_ok'] == true,
                            detail: testResult!['tools_latency_ms'] != null ? '${testResult!['tools_latency_ms']} ms' : null,
                          ),
                          _badge(
                            '带教离散选动作',
                            testResult!['teacher_json_ok'] == true,
                            detail: testResult!['teacher_selected'] != null ? '${testResult!['teacher_selected']}' : null,
                          ),
                        ],
                      ),
                    ],
                    if (statusNote.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        statusNote,
                        style: TextStyle(
                          fontSize: 12,
                          color: statusNote.contains('失败') || statusNote.contains('未通过') || statusNote.contains('无法')
                              ? Colors.orangeAccent
                              : const Color(0xFF91E6DF),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        OutlinedButton.icon(
          onPressed: (loading || busy) ? null : _testApi,
          icon: busy
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.science_outlined, size: 16),
          label: const Text('测试连接 / 干活 / 带教'),
        ),
        FilledButton.icon(
          onPressed: (loading || busy) ? null : _save,
          icon: const Icon(Icons.save_outlined, size: 16),
          label: const Text('保存并生效'),
        ),
      ],
    );
  }
}

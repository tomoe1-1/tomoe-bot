import 'dart:io';
import 'api.dart';

/// Starts local chat_server on :22300 (Kilo free / OFM). Never launches a custom remote URL.
class ModelLauncher {
  static String _resolveHome() {
    final env = Platform.environment['TOMOE_BOT_HOME'];
    if (env != null && env.trim().isNotEmpty) return env.trim();
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      if (File('$exeDir/start_model.py').existsSync() ||
          File('$exeDir/start_model.pyc').existsSync() ||
          Directory('${Directory(exeDir).parent.path}/engine').existsSync()) {
        return exeDir;
      }
    } catch (_) {}
    return 'F:/tomoe-bot';
  }

  static String _resolveAiHome() {
    final env = Platform.environment['TOMOE_AI_HOME'];
    if (env != null && env.trim().isNotEmpty) return env.trim();
    try {
      final parent = Directory(_resolveHome()).parent.path;
      for (final sub in ['engine', 'tomoe-ai']) {
        final cand = '$parent/$sub';
        if (File('$cand/run_server.pyc').existsSync() || File('$cand/run_server.py').existsSync()) {
          return cand;
        }
      }
    } catch (_) {}
    return 'F:/tomoe-ai';
  }

  static final home = _resolveHome();
  static final aiHome = _resolveAiHome();
  static String get script {
    for (final cand in [
      '$home/start_model.pyc',
      '$home/start_model.py',
      '$aiHome/webui/chat_server.pyc',
      '$aiHome/webui/chat_server.py',
    ]) {
      if (File(cand).existsSync()) return cand;
    }
    return '$home/start_model.py';
  }

  static final List<String> pythonCandidates = [
    if (Platform.environment['TOMOE_PYTHON']?.isNotEmpty == true)
      Platform.environment['TOMOE_PYTHON']!,
    '$aiHome/runtime/python/pythonw.exe',
    '$aiHome/runtime/python/python.exe',
    '$aiHome/.stackvenv-313/Scripts/pythonw.exe',
    '$aiHome/.playvenv/Scripts/pythonw.exe',
    '$aiHome/training/vlm2b-20261025/venv/Scripts/pythonw.exe',
  ];

  static bool supports(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        uri.scheme == 'http' &&
        ['127.0.0.1', 'localhost'].contains(uri.host) &&
        uri.port == 22300;
  }

  /// Ready when chat_server answers /health with status ok|degraded (Kilo/OFM),
  /// or the legacy local Qwen identity.
  static bool isHealthyPayload(Map<String, dynamic> value) {
    final status = '${value['status'] ?? ''}'.toLowerCase();
    if (status != 'ok' && status != 'degraded') return false;
    final provider = '${value['provider'] ?? ''}'.toLowerCase();
    if (provider == 'kilo' || provider == 'ofm' || provider == 'openai' || provider == 'custom') return true;
    final model = '${value['model'] ?? ''}';
    if (model == 'Qwen3-VL-2B-Instruct') return true;
    if (model.isNotEmpty && value.containsKey('base_url')) return true;
    return false;
  }

  static Future<Map<String, dynamic>?> probe(BotApi api) async {
    try {
      final value = await api.request('/health').timeout(const Duration(seconds: 6));
      if (isHealthyPayload(value)) return value;
    } catch (_) {
      /* not ready */
    }
    return null;
  }

  static Future<String> _resolvePython() async {
    for (final path in pythonCandidates) {
      if (await File(path).exists()) return path;
    }
    throw FileSystemException('找不到可用于启动对话服务的 Python', script);
  }

  static Future<void> launch() async {
    final python = await _resolvePython();
    if (!await File(script).exists()) {
      throw FileSystemException('启动文件不存在', script);
    }
    await Process.start(
      python,
      ['-E', '-s', '-u', script],
      workingDirectory: aiHome,
      mode: ProcessStartMode.detached,
    );
  }

  static Future<String> diagnostics() async {
    final file = File('$home/model-start.log');
    if (!await file.exists()) {
      return '尚无启动日志；请确认已启动 $aiHome/webui/chat_server.py。';
    }
    final lines = (await file.readAsLines()).where((line) => line.trim().isNotEmpty).toList();
    return lines.skip(lines.length > 12 ? lines.length - 12 : 0).join('\n');
  }
}

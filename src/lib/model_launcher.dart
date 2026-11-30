import 'dart:io';
import 'api.dart';

class AiHomeInspection {
  final String path;
  final bool exists;
  final bool hasControlServer;
  final bool hasChatServer;
  final bool hasLauncherScript;
  final String? pythonPath;

  const AiHomeInspection({
    required this.path,
    required this.exists,
    required this.hasControlServer,
    required this.hasChatServer,
    required this.hasLauncherScript,
    required this.pythonPath,
  });

  bool get isValid => exists && (hasControlServer || hasChatServer || hasLauncherScript);

  bool get canDirectLaunchControl =>
      exists && ((hasControlServer && pythonPath != null) || hasLauncherScript);

  String get summary {
    if (path.isEmpty) return '未设置目录';
    if (!exists) return '目录不存在，请重新选择 Tomoe AI 文件夹';
    if (!isValid) return '未检测到 run_server.py / chat_server.py，请选择 Tomoe AI 根目录';
    final parts = <String>[
      if (hasControlServer) '控制端',
      if (hasChatServer) '对话网关',
      if (pythonPath != null) 'Python 运行时' else if (hasLauncherScript) '启动脚本',
    ];
    if (pythonPath == null && !hasLauncherScript) {
      return '已识别 Tomoe AI 目录（${parts.join(' + ')}），但未找到内置 Python（runtime/python 或 .stackvenv-313）';
    }
    return '已识别 Tomoe AI 目录（${parts.join(' + ')}）';
  }
}

class TomoeAiLaunchReport {
  final String aiDir;
  final bool controlOnline;
  final bool chatOnline;
  final bool controlStarted;
  final bool chatStarted;
  final String message;

  const TomoeAiLaunchReport({
    required this.aiDir,
    required this.controlOnline,
    required this.chatOnline,
    required this.controlStarted,
    required this.chatStarted,
    required this.message,
  });

  bool get allOnline => controlOnline && chatOnline;
}

/// Starts local Tomoe AI control service (:22271 / custom port) and chat_server (:22300).
/// Never launches remote URLs and never starts game tasks automatically.
class ModelLauncher {
  static String? configuredAiHome;

  static String normalizePath(String raw) {
    var v = raw.trim();
    if (v.length >= 2 &&
        ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'")))) {
      v = v.substring(1, v.length - 1).trim();
    }
    while (v.length > 3 && (v.endsWith('/') || v.endsWith('\\'))) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  static String _join(String base, String rel) {
    final clean = normalizePath(base).replaceAll('\\', '/');
    return clean.endsWith('/') ? '$clean$rel' : '$clean/$rel';
  }

  static String _resolveHome() {
    final env = Platform.environment['TOMOE_BOT_HOME'];
    if (env != null && env.trim().isNotEmpty) return normalizePath(env);
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      if (File('$exeDir/start_model.py').existsSync() ||
          File('$exeDir/start_model.pyc').existsSync() ||
          Directory('${Directory(exeDir).parent.path}/engine').existsSync()) {
        return normalizePath(exeDir);
      }
    } catch (_) {}
    return 'F:/tomoe-bot';
  }

  static String autoDetectedAiHome() {
    final env = Platform.environment['TOMOE_AI_HOME'];
    if (env != null && env.trim().isNotEmpty) return normalizePath(env);
    try {
      final parent = Directory(_resolveHome()).parent.path;
      for (final sub in ['engine', 'tomoe-ai']) {
        final cand = _join(parent, sub);
        if (File('$cand/run_server.pyc').existsSync() ||
            File('$cand/run_server.py').existsSync() ||
            File('$cand/data/installed_version.json').existsSync()) {
          return cand;
        }
      }
    } catch (_) {}
    return 'F:/tomoe-ai';
  }

  static String resolveAiHome([String? configured]) {
    final explicit = normalizePath(configured ?? configuredAiHome ?? '');
    if (explicit.isNotEmpty) return explicit;
    return autoDetectedAiHome();
  }

  static final home = _resolveHome();
  static String get aiHome => resolveAiHome();

  static String scriptFor(String aiDir) {
    for (final cand in [
      _join(home, 'start_model.pyc'),
      _join(home, 'start_model.py'),
      _join(aiDir, 'webui/chat_server.pyc'),
      _join(aiDir, 'webui/chat_server.py'),
    ]) {
      if (File(cand).existsSync()) return cand;
    }
    return _join(home, 'start_model.py');
  }

  static String get script => scriptFor(aiHome);

  static String? controlServerScriptFor(String aiDir) {
    for (final cand in [
      _join(aiDir, 'run_server.py'),
      _join(aiDir, 'run_server.pyc'),
    ]) {
      if (File(cand).existsSync()) return cand;
    }
    return null;
  }

  static List<String> pythonCandidatesFor(String aiDir) => [
        if (Platform.environment['TOMOE_PYTHON']?.isNotEmpty == true)
          Platform.environment['TOMOE_PYTHON']!,
        _join(aiDir, 'runtime/python/pythonw.exe'),
        _join(aiDir, 'runtime/python/python.exe'),
        _join(aiDir, '.stackvenv-313/Scripts/pythonw.exe'),
        _join(aiDir, '.stackvenv-313/Scripts/python.exe'),
        _join(aiDir, '.playvenv/Scripts/pythonw.exe'),
        _join(aiDir, '.playvenv/Scripts/python.exe'),
        _join(aiDir, 'training/vlm2b-20261025/venv/Scripts/pythonw.exe'),
      ];

  static List<String> get pythonCandidates => pythonCandidatesFor(aiHome);

  static AiHomeInspection inspectAiHome([String? rawPath]) {
    final dir = resolveAiHome(rawPath);
    final exists = dir.isNotEmpty && Directory(dir).existsSync();
    if (!exists) {
      return AiHomeInspection(
        path: dir,
        exists: false,
        hasControlServer: false,
        hasChatServer: false,
        hasLauncherScript: false,
        pythonPath: null,
      );
    }
    final hasControl = controlServerScriptFor(dir) != null;
    final hasChat = File(_join(dir, 'webui/chat_server.py')).existsSync() ||
        File(_join(dir, 'webui/chat_server.pyc')).existsSync();
    final parentDir = Directory(dir).parent.path;
    final hasLauncher = File(_join(dir, 'start-hidden.vbs')).existsSync() ||
        File(_join(dir, 'start.ps1')).existsSync() ||
        File(_join(parentDir, 'start_all.ps1')).existsSync();
    String? py;
    for (final cand in pythonCandidatesFor(dir)) {
      if (File(cand).existsSync()) {
        py = cand;
        break;
      }
    }
    return AiHomeInspection(
      path: dir,
      exists: true,
      hasControlServer: hasControl,
      hasChatServer: hasChat,
      hasLauncherScript: hasLauncher,
      pythonPath: py,
    );
  }

  static bool supports(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        uri.scheme == 'http' &&
        ['127.0.0.1', 'localhost'].contains(uri.host) &&
        uri.port == 22300;
  }

  static bool supportsControl(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        uri.scheme == 'http' &&
        ['127.0.0.1', 'localhost'].contains(uri.host) &&
        (!uri.hasPort || (uri.port >= 1 && uri.port <= 65535));
  }

  static int controlPortFor(String address) {
    final uri = Uri.tryParse(address);
    if (uri != null && uri.hasPort && uri.port >= 1 && uri.port <= 65535) {
      return uri.port;
    }
    return 22271;
  }

  /// Ready when chat_server answers /health with status ok|degraded (Kilo/OFM/OpenAI),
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

  static Future<Map<String, dynamic>?> probeControl(BotApi api) async {
    try {
      final url = Uri.parse(api.controlBase).resolve('/tomoe-ai/health').toString();
      final value = await api.request(url).timeout(const Duration(seconds: 4));
      final status = '${value['status'] ?? ''}'.toLowerCase();
      if (status == 'ok' || status == 'degraded') return value;
    } catch (_) {
      /* not ready */
    }
    return null;
  }

  static Future<String> _resolvePython(String aiDir) async {
    for (final path in pythonCandidatesFor(aiDir)) {
      if (await File(path).exists()) return path;
    }
    throw FileSystemException('找不到可用于启动 Tomoe AI 的 Python（请确认目录内存在 runtime/python 或 .stackvenv-313）', aiDir);
  }

  static Map<String, String> _childEnv(String aiDir, int controlPort) => {
        'TOMOE_AI_HOME': aiDir,
        'TOMOE_PORT': '$controlPort',
        'TOMOE_BOT_HOME': home,
      };

  static Future<void> launchControl({String? aiDir, String? controlBase}) async {
    final dir = resolveAiHome(aiDir);
    final port = controlPortFor(controlBase ?? 'http://127.0.0.1:22271');
    final info = inspectAiHome(dir);
    if (!info.isValid) {
      throw FileSystemException(info.summary, dir);
    }

    final env = _childEnv(dir, port);
    final runServer = controlServerScriptFor(dir);
    if (runServer != null && info.pythonPath != null) {
      await Process.start(
        info.pythonPath!,
        ['-B', runServer, '--host', '127.0.0.1', '--port', '$port'],
        workingDirectory: dir,
        environment: env,
        mode: ProcessStartMode.detached,
      );
      return;
    }

    final launcherPy = scriptFor(dir);
    final isStartModel = launcherPy.endsWith('start_model.py') || launcherPy.endsWith('start_model.pyc');
    if (isStartModel && await File(launcherPy).exists() && info.pythonPath != null) {
      await Process.start(
        info.pythonPath!,
        ['-E', '-s', '-u', launcherPy, '--control', '--ai-home', dir, '--port', '$port'],
        workingDirectory: dir,
        environment: env,
        mode: ProcessStartMode.detached,
      );
      return;
    }

    if (Platform.isWindows) {
      final winDir = dir.replaceAll('/', '\\');
      final vbs = '$winDir\\start-hidden.vbs';
      if (await File(vbs).exists()) {
        await Process.start(
          'wscript.exe',
          [vbs],
          workingDirectory: winDir,
          environment: env,
          mode: ProcessStartMode.detached,
        );
        return;
      }
      final startPs1 = '$winDir\\start.ps1';
      if (await File(startPs1).exists()) {
        await Process.start(
          'powershell.exe',
          ['-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', startPs1],
          workingDirectory: winDir,
          environment: env,
          mode: ProcessStartMode.detached,
        );
        return;
      }
      final startAll = '${Directory(winDir).parent.path}\\start_all.ps1';
      if (await File(startAll).exists()) {
        await Process.start(
          'powershell.exe',
          [
            '-NoLogo',
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            startAll,
            '-Port',
            '$port',
            '-NoBot',
          ],
          workingDirectory: Directory(winDir).parent.path,
          environment: env,
          mode: ProcessStartMode.detached,
        );
        return;
      }
    }

    throw FileSystemException('无法从该目录拉起 Tomoe AI 控制服务，请检查 Python 运行时或启动脚本', dir);
  }

  static Future<void> launch({String? aiDir, String? controlBase, bool chatOnly = false}) async {
    final dir = resolveAiHome(aiDir);
    final port = controlPortFor(controlBase ?? 'http://127.0.0.1:22271');
    final python = await _resolvePython(dir);
    final launchScript = scriptFor(dir);
    if (!await File(launchScript).exists()) {
      throw FileSystemException('启动文件不存在', launchScript);
    }
    final isStartModel = launchScript.endsWith('start_model.py') || launchScript.endsWith('start_model.pyc');
    final args = isStartModel
        ? <String>[
            '-E',
            '-s',
            '-u',
            launchScript,
            '--ai-home',
            dir,
            '--port',
            '$port',
            if (chatOnly) '--chat-only',
          ]
        : <String>['-B', '-u', launchScript];
    await Process.start(
      python,
      args,
      workingDirectory: dir,
      environment: _childEnv(dir, port),
      mode: ProcessStartMode.detached,
    );
  }

  static Future<TomoeAiLaunchReport> launchStack(
    BotApi api, {
    String? aiDir,
    Duration timeout = const Duration(seconds: 30),
    void Function(String status)? onProgress,
  }) async {
    final dir = resolveAiHome(aiDir);
    final inspect = inspectAiHome(dir);
    if (!inspect.isValid) {
      throw FileSystemException(inspect.summary, dir);
    }

    var controlReady = await probeControl(api) != null;
    var chatReady = await probe(api) != null;
    var controlStarted = false;
    var chatStarted = false;

    final canLaunchCtrl = supportsControl(api.controlBase);
    final canLaunchChat = supports(api.base);

    if (!controlReady && canLaunchCtrl) {
      onProgress?.call('正在拉起 Tomoe AI 控制服务（${api.controlBase}）…');
      await launchControl(aiDir: dir, controlBase: api.controlBase);
      controlStarted = true;
    }
    if (!chatReady && canLaunchChat) {
      onProgress?.call('正在拉起 Tomoe AI 对话网关（${api.base}）…');
      await launch(aiDir: dir, controlBase: api.controlBase, chatOnly: true);
      chatStarted = true;
    }

    if (controlStarted || chatStarted) {
      final watch = Stopwatch()..start();
      while (watch.elapsed < timeout) {
        if (!controlReady && canLaunchCtrl) {
          controlReady = await probeControl(api) != null;
        }
        if (!chatReady && canLaunchChat) {
          chatReady = await probe(api) != null;
        }
        final needControl = canLaunchCtrl && !controlReady;
        final needChat = canLaunchChat && !chatReady;
        if (!needControl && !needChat) break;
        onProgress?.call(
          '正在等待 Tomoe AI 就绪（控制端${controlReady ? '已在线' : '启动中'} · 对话网关${chatReady ? '已在线' : '启动中'}）… ${watch.elapsed.inSeconds} 秒',
        );
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }

    final summaryParts = <String>[
      '控制端${controlReady ? '已在线' : (canLaunchCtrl ? '尚未响应' : '为远端地址')}',
      '对话网关${chatReady ? '已在线' : (canLaunchChat ? '尚未响应' : '为远端地址')}',
    ];
    final prefix = (controlReady && (chatReady || !canLaunchChat))
        ? 'Tomoe AI 已拉起就绪'
        : '已尝试拉起 Tomoe AI';
    return TomoeAiLaunchReport(
      aiDir: dir,
      controlOnline: controlReady,
      chatOnline: chatReady,
      controlStarted: controlStarted,
      chatStarted: chatStarted,
      message: '$prefix（${summaryParts.join(' · ')}，未自动运行游戏任务）',
    );
  }

  static Future<String> diagnostics([String? aiDir]) async {
    final dir = resolveAiHome(aiDir);
    final sections = <String>[];
    for (final (label, path) in [
      ('控制服务日志', _join(dir, 'models/server.log')),
      ('控制启动日志', _join(home, 'control-start.log')),
      ('对话启动日志', _join(home, 'model-start.log')),
    ]) {
      final file = File(path);
      if (await file.exists()) {
        try {
          final lines = (await file.readAsLines()).where((line) => line.trim().isNotEmpty).toList();
          if (lines.isNotEmpty) {
            final tail = lines.skip(lines.length > 8 ? lines.length - 8 : 0).join('\n');
            sections.add('[$label]\n$tail');
          }
        } catch (_) {}
      }
    }
    if (sections.isEmpty) {
      return '尚无启动日志；请确认 Tomoe AI 目录（$dir）包含 run_server.py 与 Python 运行时。';
    }
    return sections.join('\n\n');
  }
}

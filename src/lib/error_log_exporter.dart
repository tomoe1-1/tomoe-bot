import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'model_launcher.dart';
import 'oasx_scheduler.dart';
import 'task_presentation.dart';

/// A client-side runtime error captured in memory for one-click troubleshooting export.
class ClientErrorEntry {
  final DateTime timestamp;
  final String source;
  final String message;
  final String? stackTrace;
  int count;

  ClientErrorEntry({
    required this.timestamp,
    required this.source,
    required this.message,
    this.stackTrace,
    this.count = 1,
  });

  String format() {
    final buf = StringBuffer()
      ..write('[${formatOasxDateTime(timestamp)}] [$source]');
    if (count > 1) {
      buf.write(' (连续发生 $count 次)');
    }
    buf.writeln(' $message');
    if (stackTrace != null && stackTrace!.trim().isNotEmpty) {
      final lines = stackTrace!
          .trim()
          .split(RegExp(r'\r?\n'))
          .take(24)
          .toList();
      for (final line in lines) {
        buf.writeln('  $line');
      }
    }
    return buf.toString().trimRight();
  }
}

/// Extracted error excerpts from a single local log file.
class ExtractedLogSection {
  final String label;
  final String path;
  final int totalBytes;
  final bool tailTruncated;
  final int matchedBlockCount;
  final int droppedLineCount;
  final String excerpt;
  final DateTime? lastModified;

  const ExtractedLogSection({
    required this.label,
    required this.path,
    required this.totalBytes,
    required this.tailTruncated,
    required this.matchedBlockCount,
    required this.droppedLineCount,
    required this.excerpt,
    this.lastModified,
  });

  bool get hasErrors => matchedBlockCount > 0 && excerpt.trim().isNotEmpty;
}

/// Summary and content of a one-click error log export.
class ErrorLogExportResult {
  final String filePath;
  final String content;
  final DateTime exportedAt;
  final int failedRunCount;
  final int workerErrorFileCount;
  final int serverErrorBlockCount;
  final int clientErrorCount;
  final int scannedFilesCount;
  final int byteLength;

  const ErrorLogExportResult({
    required this.filePath,
    required this.content,
    required this.exportedAt,
    required this.failedRunCount,
    required this.workerErrorFileCount,
    required this.serverErrorBlockCount,
    required this.clientErrorCount,
    required this.scannedFilesCount,
    required this.byteLength,
  });

  int get totalErrorSignals =>
      failedRunCount + workerErrorFileCount + serverErrorBlockCount + clientErrorCount;

  String get summary {
    final parts = <String>[
      if (failedRunCount > 0) '$failedRunCount 条异常任务',
      if (workerErrorFileCount > 0) '$workerErrorFileCount 份 Worker 报错',
      if (serverErrorBlockCount > 0) '$serverErrorBlockCount 处服务报错',
      if (clientErrorCount > 0) '$clientErrorCount 条客户端异常',
    ];
    if (parts.isEmpty) {
      return '未检测到明显报错，已导出运行环境与诊断摘要（已扫描 $scannedFilesCount 份日志）';
    }
    return '已导出报错日志：${parts.join(' · ')}';
  }
}

/// Collects and exports error-focused diagnostic logs across tomoe-bot and tomoe-ai.
///
/// Works cleanly both when the backend is online and when the backend is crashed/offline,
/// reads only bounded tails of huge log files (e.g., 100MB+ server.log), preserves full
/// Python/Dart tracebacks, avoids false positives from port numbers, and redacts secrets.
class ErrorLogExporter {
  static const int maxClientErrors = 100;
  static const int defaultServerTailBytes = 2 * 1024 * 1024; // 2 MB
  static const int defaultWorkerTailBytes = 256 * 1024; // 256 KB
  static const int defaultMaxRecentRunDirs = 18;

  static final List<ClientErrorEntry> _clientErrors = <ClientErrorEntry>[];
  static bool _hooksInstalled = false;

  /// Optional test override for [export].
  static Future<ErrorLogExportResult> Function({
    BotApi? api,
    String? aiDir,
    String? botHome,
    String? outputDir,
    String connection,
    String currentError,
    String modelNotice,
    String notice,
    bool modelReady,
    String activeProfile,
    Map<String, dynamic> status,
    Map<String, dynamic> health,
    Map<String, dynamic> updateStatus,
    List<Map<String, dynamic>> messages,
    List<OasxFailedRowData> schedulerFailedTasks,
    Map<String, String> schedulerDispatchNotices,
    DateTime? now,
  })? exportOverride;

  /// Optional test override for [revealInFileExplorer].
  static Future<bool> Function(String filePath)? revealOverride;

  static List<ClientErrorEntry> get clientErrors => List<ClientErrorEntry>.unmodifiable(_clientErrors);

  static int get clientErrorCount => _clientErrors.length;

  static void clearClientErrors() {
    _clientErrors.clear();
  }

  /// Installs non-destructive global Flutter / platform error listeners once.
  static void installGlobalErrorHooks() {
    if (_hooksInstalled) return;
    _hooksInstalled = true;

    final prevFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      recordClientError(
        'flutter_error',
        details.exceptionAsString(),
        details.stack,
      );
      if (prevFlutterError != null) {
        prevFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final prevPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordClientError('platform_error', error, stack);
      if (prevPlatformError != null) {
        return prevPlatformError(error, stack);
      }
      return false;
    };
  }

  static void recordClientError(
    String source,
    Object error, [
    StackTrace? stackTrace,
    DateTime? now,
  ]) {
    final msg = redactSecrets('$error').trim();
    if (msg.isEmpty) return;
    final ts = now ?? DateTime.now();
    final traceStr = stackTrace != null ? redactSecrets('$stackTrace').trim() : null;
    if (_clientErrors.isNotEmpty) {
      final last = _clientErrors.last;
      if (last.source == source &&
          last.message == msg &&
          ts.difference(last.timestamp).inSeconds.abs() <= 5) {
        last.count += 1;
        return;
      }
    }
    _clientErrors.add(
      ClientErrorEntry(
        timestamp: ts,
        source: source,
        message: msg,
        stackTrace: (traceStr != null && traceStr.isNotEmpty) ? traceStr : null,
      ),
    );
    if (_clientErrors.length > maxClientErrors) {
      _clientErrors.removeRange(0, _clientErrors.length - maxClientErrors);
    }
  }

  /// Redacts API keys, bearer tokens, passwords, and upload keys from exported logs.
  static String redactSecrets(String input) {
    var out = input;
    out = out.replaceAllMapped(
      RegExp(r'\b(Bearer\s+)[A-Za-z0-9._\-+/=]{8,}', caseSensitive: false),
      (m) => '${m.group(1)}***REDACTED***',
    );
    out = out.replaceAll(
      RegExp(r'\bsk-[A-Za-z0-9_\-]{12,}'),
      'sk-***REDACTED***',
    );
    out = out.replaceAllMapped(
      RegExp(
        r'("(?:api_key|apiKey|upload_key|access_token|refresh_token|authorization|password|secret)"\s*:\s*")[^"]+(")',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}***REDACTED***${m.group(2)}',
    );
    out = out.replaceAllMapped(
      RegExp(
        r'(\b(?:api_key|apiKey|upload_key|access_token|refresh_token|token|password|secret)\s*[=:]\s*)[^\s&",\x27\r\n]+',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}***REDACTED***',
    );
    return out;
  }

  static final RegExp _tracebackStartRe = RegExp(r'Traceback \(most recent call last\):');

  static final RegExp _camelExceptionRe = RegExp(r'\b[A-Z][A-Za-z0-9_.]*(?:Error|Exception):');

  static final RegExp _hardErrorLineRe = RegExp(
    r'(?:^|\s|[\[\(|│])(ERROR|CRITICAL|FATAL)\b'
    r'|\b(?:Traceback \(most recent call last\):'
    r'|Unhandled exception'
    r'|AssertionError|RuntimeError|TimeoutError|ConnectionError|ConnectionRefusedError'
    r'|ConnectionResetError|BrokenPipeError|FileNotFoundError|PermissionError|OSError'
    r'|ValueError|TypeError|KeyError|AttributeError|ImportError|ModuleNotFoundError'
    r'|JSONDecodeError|UnicodeDecodeError|MemoryError|ZeroDivisionError'
    r'|HttpException|SocketException|FormatException|StateError'
    r'|GameNotRunningError|GameStuckError|GameTooManyClickError|RequestHumanTakeover'
    r'|ScriptError|AdbError|EmulatorNotRunningError|BusyError)\b'
    r'|HTTP/1\.[01]"\s+[45]\d\d\b'
    r'|\b(?:execution_failed|worker exited|process crashed|exit code [1-9]\d*|returncode=[1-9]\d*)\b'
    r'|(?:Cannot goto page|ESC recovery|Repeated clicks paused|failed to start|启动失败|执行失败|连接异常|异常退出)',
    caseSensitive: false,
  );

  static final RegExp _warningLineRe = RegExp(
    r'(?:^|\s|[\[\(|│])WARNING\b'
    r'|\b(?:is offline|device offline|Page detect miss|Unrecognized page|Too many click|stuck|abstain)\b',
    caseSensitive: false,
  );

  static final RegExp _noisyRepeatKeyRe = RegExp(
    r'^(?:[A-Z]+\s+)?\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}(?:\.\d+)?\s*[│|]?\s*',
  );

  /// Reads at most the trailing [maxBytes] of [file] cleanly as UTF-8 (allowing malformed boundary bytes).
  static Future<({String text, int totalBytes, bool truncated, DateTime? lastModified})> readFileTail(
    File file, {
    int maxBytes = defaultServerTailBytes,
  }) async {
    final stat = await file.stat();
    final total = stat.size;
    if (total <= 0) {
      return (text: '', totalBytes: 0, truncated: false, lastModified: stat.modified);
    }
    final raf = await file.open(mode: FileMode.read);
    try {
      final truncated = total > maxBytes;
      final startOffset = truncated ? total - maxBytes : 0;
      if (startOffset > 0) {
        await raf.setPosition(startOffset);
      }
      final bytes = await raf.read(truncated ? maxBytes : total);
      var decoded = utf8.decode(bytes, allowMalformed: true);
      if (truncated) {
        final firstNl = decoded.indexOf('\n');
        if (firstNl >= 0 && firstNl + 1 < decoded.length) {
          decoded = decoded.substring(firstNl + 1);
        }
      }
      return (text: decoded, totalBytes: total, truncated: truncated, lastModified: stat.modified);
    } finally {
      await raf.close();
    }
  }

  /// Extracts error lines, full Python tracebacks, and bounded surrounding context from [rawText].
  ///
  /// When [includeWarnings] is true (e.g. for failed worker runs), warning lines are also kept
  /// while repetitive noisy warnings are collapsed to keep the report concise.
  static ({String excerpt, int blockCount, int droppedLines}) extractErrorExcerpts(
    String rawText, {
    bool includeWarnings = false,
    int contextBefore = 2,
    int contextAfter = 2,
    int maxOutputLines = 180,
  }) {
    if (rawText.trim().isEmpty) {
      return (excerpt: '', blockCount: 0, droppedLines: 0);
    }
    final rawLines = rawText.split(RegExp(r'\r?\n'));
    final n = rawLines.length;
    final ranges = <(int start, int end)>[];
    var i = 0;

    while (i < n) {
      final line = rawLines[i];
      if (_tracebackStartRe.hasMatch(line)) {
        final start = (i - contextBefore).clamp(0, n - 1);
        var j = i + 1;
        while (j < n) {
          final l = rawLines[j];
          final trimmed = l.trim();
          final isFrameOrIndent = l.startsWith('  ') ||
              l.startsWith('\t') ||
              trimmed.startsWith('File "') ||
              trimmed.startsWith('^') ||
              trimmed.startsWith('~') ||
              trimmed.startsWith('During handling of the above exception') ||
              trimmed.startsWith('The above exception was the direct cause');
          if (isFrameOrIndent) {
            j++;
            continue;
          }
          // Exception summary line terminating the Python traceback (e.g., `RuntimeError: ...`)
          if (trimmed.isNotEmpty) {
            j++;
          }
          break;
        }
        final end = ((j - 1) + contextAfter).clamp(start, n - 1);
        ranges.add((start, end));
        i = j;
        continue;
      }

      final isHard = _hardErrorLineRe.hasMatch(line) || _camelExceptionRe.hasMatch(line);
      final isWarn = includeWarnings && !isHard && _warningLineRe.hasMatch(line);
      if (isHard || isWarn) {
        final before = isHard ? contextBefore : 1;
        final after = isHard ? contextAfter : 0;
        final start = (i - before).clamp(0, n - 1);
        final end = (i + after).clamp(start, n - 1);
        ranges.add((start, end));
      }
      i++;
    }

    if (ranges.isEmpty) {
      return (excerpt: '', blockCount: 0, droppedLines: 0);
    }

    // Merge overlapping or adjacent ranges.
    final merged = <(int start, int end)>[];
    for (final r in ranges) {
      if (merged.isEmpty) {
        merged.add(r);
      } else {
        final prev = merged.last;
        if (r.$1 <= prev.$2 + 1) {
          merged[merged.length - 1] = (prev.$1, r.$2 > prev.$2 ? r.$2 : prev.$2);
        } else {
          merged.add(r);
        }
      }
    }

    // Render merged ranges while collapsing long consecutive duplicate messages.
    final outLines = <String>[];
    for (var idx = 0; idx < merged.length; idx++) {
      if (idx > 0) {
        outLines.add('---');
      }
      final (start, end) = merged[idx];
      String? prevKey;
      var dupCount = 0;

      void flushDups() {
        if (dupCount > 0) {
          outLines.add('... (同类日志重复 $dupCount 次已折叠)');
          dupCount = 0;
        }
      }

      for (var k = start; k <= end; k++) {
        final line = rawLines[k].trimRight();
        if (line.isEmpty) continue;
        final key = line.replaceFirst(_noisyRepeatKeyRe, '').trim();
        if (prevKey != null && key == prevKey && key.isNotEmpty) {
          dupCount++;
          continue;
        }
        flushDups();
        outLines.add(line);
        prevKey = key;
      }
      flushDups();
    }

    var dropped = 0;
    List<String> finalLines = outLines;
    if (outLines.length > maxOutputLines) {
      dropped = outLines.length - maxOutputLines;
      finalLines = outLines.sublist(outLines.length - maxOutputLines);
    }

    return (
      excerpt: redactSecrets(finalLines.join('\n')),
      blockCount: merged.length,
      droppedLines: dropped,
    );
  }

  /// Determines whether a backend run record represents an error, block, or abnormal termination.
  static bool isAbnormalRun(Map<String, dynamic> run) {
    final st = '${run['status'] ?? ''}'.trim().toLowerCase();
    if (const {'error', 'blocked', 'failed', 'timeout', 'aborted'}.contains(st)) {
      return true;
    }
    final stats = run['stats'] is Map ? run['stats'] as Map : const {};
    final err = '${stats['error'] ?? ''}'.trim();
    if (err.isNotEmpty && err.toLowerCase() != 'null') return true;
    final blocking = '${stats['blocking_reason'] ?? ''}'.trim();
    if (blocking.isNotEmpty && blocking.toLowerCase() != 'null') return true;
    final reason = '${stats['reason'] ?? run['reason'] ?? ''}'.trim().toLowerCase();
    if (reason.isNotEmpty &&
        RegExp(
          r'error|fail|abstain|stuck|offline|timeout|game_exited|budget_exhausted|exception|crash|blocked|unrecognized|takeover|invalid',
        ).hasMatch(reason)) {
      return true;
    }
    return false;
  }

  static bool _isAbnormalEvent(Map<String, dynamic> ev) {
    final type = '${ev['type'] ?? ''}'.trim().toLowerCase();
    if (const {
      'error',
      'exception',
      'failed',
      'blocked',
      'stuck',
      'abstain',
      'warning',
      'game_exited',
      'skill_persistence_error',
      'timeout',
      'crash',
    }.contains(type)) {
      return true;
    }
    if (ev['error'] != null && '${ev['error']}'.trim().isNotEmpty) return true;
    if (ev['blocking_reason'] != null && '${ev['blocking_reason']}'.trim().isNotEmpty) return true;
    final reason = '${ev['reason'] ?? ''}'.trim().toLowerCase();
    if (reason.isNotEmpty &&
        RegExp(
          r'error|fail|abstain|stuck|offline|timeout|game_exited|budget_exhausted|exception|crash|blocked|unrecognized|takeover|invalid',
        ).hasMatch(reason)) {
      return true;
    }
    final stats = ev['stats'];
    if (stats is Map) {
      if (stats['error'] != null && '${stats['error']}'.trim().isNotEmpty) return true;
      if (stats['blocking_reason'] != null && '${stats['blocking_reason']}'.trim().isNotEmpty) return true;
      final stReason = '${stats['reason'] ?? ''}'.trim().toLowerCase();
      if (stReason.isNotEmpty &&
          RegExp(
            r'error|fail|abstain|stuck|offline|timeout|game_exited|budget_exhausted|exception|crash|blocked|unrecognized|takeover|invalid',
          ).hasMatch(stReason)) {
        return true;
      }
    }
    return false;
  }

  static bool _isErrorMessage(Map<String, dynamic> m) {
    final role = '${m['role'] ?? ''}'.trim().toLowerCase();
    if (role == 'error') return true;
    final kind = '${m['kind'] ?? ''}'.trim().toLowerCase();
    if (const {'model_error', 'goal_error', 'self_heal_failed', 'error'}.contains(kind)) {
      return true;
    }
    if ('${m['technical_detail'] ?? ''}'.trim().isNotEmpty) return true;
    return false;
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  static String _timestampSlug(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year.toString().padLeft(4, '0')}${two(dt.month)}${two(dt.day)}-'
        '${two(dt.hour)}${two(dt.minute)}${two(dt.second)}';
  }

  static String _join(String base, String rel) {
    final clean = ModelLauncher.normalizePath(base).replaceAll('\\', '/');
    return clean.endsWith('/') ? '$clean$rel' : '$clean/$rel';
  }

  /// Collects error-focused logs from client state, failed runs, worker logs, and service logs,
  /// writes them to a timestamped UTF-8 `.log` file, and returns the export report.
  static Future<ErrorLogExportResult> export({
    BotApi? api,
    String? aiDir,
    String? botHome,
    String? outputDir,
    String connection = '',
    String currentError = '',
    String modelNotice = '',
    String notice = '',
    bool modelReady = false,
    String activeProfile = '',
    Map<String, dynamic> status = const {},
    Map<String, dynamic> health = const {},
    Map<String, dynamic> updateStatus = const {},
    List<Map<String, dynamic>> messages = const [],
    List<OasxFailedRowData> schedulerFailedTasks = const [],
    Map<String, String> schedulerDispatchNotices = const {},
    DateTime? now,
  }) async {
    final override = exportOverride;
    if (override != null) {
      return override(
        api: api,
        aiDir: aiDir,
        botHome: botHome,
        outputDir: outputDir,
        connection: connection,
        currentError: currentError,
        modelNotice: modelNotice,
        notice: notice,
        modelReady: modelReady,
        activeProfile: activeProfile,
        status: status,
        health: health,
        updateStatus: updateStatus,
        messages: messages,
        schedulerFailedTasks: schedulerFailedTasks,
        schedulerDispatchNotices: schedulerDispatchNotices,
        now: now,
      );
    }

    final exportedAt = now ?? DateTime.now();
    final resolvedHome = ModelLauncher.normalizePath(botHome ?? ModelLauncher.home);
    final resolvedAi = ModelLauncher.resolveAiHome(aiDir);
    final targetDirPath = ModelLauncher.normalizePath(
      outputDir ?? _join(resolvedHome, 'exported-logs'),
    );

    final scannedNoErrorFiles = <String>[];
    var scannedFilesCount = 0;

    // 1. Abnormal runs from live status + scheduler failed tasks.
    final allRuns = (status['runs'] as List? ?? const [])
        .whereType<Map>()
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    final abnormalRuns = allRuns.where(isAbnormalRun).toList();
    final abnormalRunIds = <String>{
      for (final r in abnormalRuns)
        if ('${r['id'] ?? ''}'.trim().isNotEmpty) '${r['id']}'.trim(),
      for (final f in schedulerFailedTasks)
        if (f.runId.trim().isNotEmpty) f.runId.trim(),
    };
    final uniqueAbnormalRunKeys = <String>{
      for (var idx = 0; idx < abnormalRuns.length; idx++)
        '${abnormalRuns[idx]['id'] ?? ''}'.trim().isNotEmpty
            ? '${abnormalRuns[idx]['id']}'.trim()
            : 'run-$idx-${abnormalRuns[idx]['task'] ?? ''}',
      for (final f in schedulerFailedTasks)
        f.runId.trim().isNotEmpty ? f.runId.trim() : 'sched-${f.taskId}',
    };
    final dedupFailedRunCount = uniqueAbnormalRunKeys.length;

    // Optionally enrich up to 6 most recent abnormal runs with live events if backend is online.
    final runEventsById = <String, List<Map<String, dynamic>>>{};
    if (api != null && abnormalRuns.isNotEmpty) {
      for (final run in abnormalRuns.take(6)) {
        final rid = '${run['id'] ?? ''}'.trim();
        if (rid.isEmpty) continue;
        try {
          final detail = await api.runDetail(rid);
          final evs = (detail['events'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (evs.isNotEmpty) {
            runEventsById[rid] = evs;
          }
        } catch (_) {}
      }
    }

    // 2. Scan service & launcher log files (tail-only so 100MB+ server.log stays instant).
    final serviceLogCandidates = <(String label, String path, int tailBytes)>[
      ('Tomoe AI 控制服务日志 (models/server.log)', _join(resolvedAi, 'models/server.log'), defaultServerTailBytes),
      ('Tomoe AI 控制服务 stderr (models/server.err.log)', _join(resolvedAi, 'models/server.err.log'), defaultWorkerTailBytes),
      ('Tomoe AI 页面服务报错 (models/page_server.err.log)', _join(resolvedAi, 'models/page_server.err.log'), defaultWorkerTailBytes),
      ('Tomoe AI 守护进程日志 (models/watchdog.log)', _join(resolvedAi, 'models/watchdog.log'), defaultWorkerTailBytes),
      ('控制服务启动日志 (control-start.log)', _join(resolvedHome, 'control-start.log'), defaultWorkerTailBytes),
      ('对话网关启动日志 (model-start.log)', _join(resolvedHome, 'model-start.log'), defaultWorkerTailBytes),
      ('对话模型报错日志 (chat-model-error.log)', _join(resolvedHome, 'chat-model-error.log'), defaultWorkerTailBytes),
      ('上下文服务报错日志 (context-service-error.log)', _join(resolvedHome, 'context-service-error.log'), defaultWorkerTailBytes),
    ];

    final serviceSections = <ExtractedLogSection>[];
    var serverErrorBlockCount = 0;

    for (final (label, path, tailBytes) in serviceLogCandidates) {
      final f = File(path);
      if (!await f.exists()) continue;
      scannedFilesCount++;
      try {
        final tail = await readFileTail(f, maxBytes: tailBytes);
        if (tail.text.trim().isEmpty) {
          scannedNoErrorFiles.add('$label（空文件）');
          continue;
        }
        final isDedicatedErrFile = path.toLowerCase().endsWith('error.log') ||
            path.toLowerCase().endsWith('.err.log');
        final extracted = extractErrorExcerpts(
          tail.text,
          includeWarnings: isDedicatedErrFile,
          contextBefore: 2,
          contextAfter: 2,
          maxOutputLines: 180,
        );
        if (extracted.blockCount > 0 && extracted.excerpt.trim().isNotEmpty) {
          serverErrorBlockCount += extracted.blockCount;
          serviceSections.add(
            ExtractedLogSection(
              label: label,
              path: path,
              totalBytes: tail.totalBytes,
              tailTruncated: tail.truncated,
              matchedBlockCount: extracted.blockCount,
              droppedLineCount: extracted.droppedLines,
              excerpt: extracted.excerpt,
              lastModified: tail.lastModified,
            ),
          );
        } else if (isDedicatedErrFile && tail.text.trim().isNotEmpty) {
          // Dedicated stderr log with non-empty lines that didn't match standard keywords.
          final lines = tail.text
              .split(RegExp(r'\r?\n'))
              .where((l) => l.trim().isNotEmpty)
              .toList();
          final kept = lines.length > 60 ? lines.sublist(lines.length - 60) : lines;
          serverErrorBlockCount += 1;
          serviceSections.add(
            ExtractedLogSection(
              label: label,
              path: path,
              totalBytes: tail.totalBytes,
              tailTruncated: tail.truncated,
              matchedBlockCount: 1,
              droppedLineCount: lines.length - kept.length,
              excerpt: redactSecrets(kept.join('\n')),
              lastModified: tail.lastModified,
            ),
          );
        } else {
          scannedNoErrorFiles.add(
            '$label（${_formatBytes(tail.totalBytes)}${tail.truncated ? '，已扫末尾' : ''}，无报错）',
          );
        }
      } catch (e) {
        serviceSections.add(
          ExtractedLogSection(
            label: label,
            path: path,
            totalBytes: 0,
            tailTruncated: false,
            matchedBlockCount: 1,
            droppedLineCount: 0,
            excerpt: '读取日志文件失败：$e',
          ),
        );
        serverErrorBlockCount += 1;
      }
    }

    // 3. Scan recent worker logs under <aiDir>/data/model-runs/<runId> and skill-runs/<runId>.
    final workerSections = <ExtractedLogSection>[];
    final runDirCandidates = <Directory>[];
    final seenRunDirPaths = <String>{};

    for (final runSub in ['data/model-runs', 'data/skill-runs']) {
      final parent = Directory(_join(resolvedAi, runSub));
      if (!await parent.exists()) continue;

      // Always prioritize explicitly known abnormal run IDs first.
      for (final rid in abnormalRunIds) {
        final d = Directory(_join(parent.path, rid));
        final normKey = ModelLauncher.normalizePath(d.path).replaceAll('\\', '/').toLowerCase();
        if (await d.exists() && seenRunDirPaths.add(normKey)) {
          runDirCandidates.add(d);
        }
      }

      // Then scan most recently modified run directories on disk (handles post-restart logs!).
      final entries = <({Directory dir, DateTime modified})>[];
      try {
        await for (final entity in parent.list(followLinks: false)) {
          if (entity is Directory) {
            try {
              final st = await entity.stat();
              entries.add((dir: entity, modified: st.modified));
            } catch (_) {}
          }
        }
      } catch (_) {}
      entries.sort((a, b) => b.modified.compareTo(a.modified));
      for (final e in entries.take(defaultMaxRecentRunDirs)) {
        final normKey = ModelLauncher.normalizePath(e.dir.path).replaceAll('\\', '/').toLowerCase();
        if (seenRunDirPaths.add(normKey)) {
          runDirCandidates.add(e.dir);
        }
      }
    }

    for (final runDir in runDirCandidates) {
      final runId = runDir.path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last;
      final isKnownFailed = abnormalRunIds.contains(runId);

      // Check events.jsonl on disk to identify run task/config and any terminal error events.
      final eventsFile = File(_join(runDir.path, 'events.jsonl'));
      String taskLabel = '';
      String configLabel = '';
      final diskErrorEvents = <String>[];
      var diskHasAbnormalEvent = false;
      if (await eventsFile.exists()) {
        scannedFilesCount++;
        try {
          final evTail = await readFileTail(eventsFile, maxBytes: defaultWorkerTailBytes);
          final evLines = evTail.text
              .split(RegExp(r'\r?\n'))
              .where((l) => l.trim().isNotEmpty)
              .toList();
          final parsedEvents = <Map<String, dynamic>>[];
          for (final l in evLines) {
            try {
              final decoded = jsonDecode(l);
              if (decoded is Map) {
                parsedEvents.add(Map<String, dynamic>.from(decoded));
              }
            } catch (_) {}
          }
          if (parsedEvents.isNotEmpty) {
            final first = parsedEvents.first;
            taskLabel = '${first['task'] ?? ''}'.trim();
            configLabel = '${first['config'] ?? ''}'.trim();
            for (final ev in parsedEvents) {
              if (_isAbnormalEvent(ev)) {
                diskHasAbnormalEvent = true;
                diskErrorEvents.add(redactSecrets(jsonEncode(ev)));
              }
            }
            if ((isKnownFailed || diskHasAbnormalEvent) && parsedEvents.isNotEmpty) {
              final tailEvents = parsedEvents.length > 5
                  ? parsedEvents.sublist(parsedEvents.length - 5)
                  : parsedEvents;
              for (final ev in tailEvents) {
                final line = redactSecrets(jsonEncode(ev));
                if (!diskErrorEvents.contains(line)) {
                  diskErrorEvents.add(line);
                }
              }
            }
          }
        } catch (_) {}
      }

      // Check worker.log
      final workerFile = File(_join(runDir.path, 'worker.log'));
      if (await workerFile.exists()) {
        scannedFilesCount++;
        try {
          final tail = await readFileTail(workerFile, maxBytes: defaultWorkerTailBytes);
          final includeWarn = isKnownFailed || diskHasAbnormalEvent;
          final extracted = extractErrorExcerpts(
            tail.text,
            includeWarnings: includeWarn,
            contextBefore: 2,
            contextAfter: 2,
            maxOutputLines: 120,
          );
          final hasContent = extracted.blockCount > 0 || (isKnownFailed && diskErrorEvents.isNotEmpty);
          if (hasContent) {
            final titleParts = <String>[
              'Worker $runId',
              if (taskLabel.isNotEmpty) '${chineseTaskName(taskLabel)} ($taskLabel)',
              if (configLabel.isNotEmpty) '窗口:$configLabel',
              if (isKnownFailed || diskHasAbnormalEvent) '[异常运行]',
            ];
            final bodyBuf = StringBuffer();
            if (extracted.excerpt.trim().isNotEmpty) {
              bodyBuf.writeln(extracted.excerpt.trimRight());
            } else if (isKnownFailed && tail.text.trim().isNotEmpty) {
              // Failed run without explicit ERROR keyword: include last 25 lines of worker.log.
              final allLines = tail.text
                  .split(RegExp(r'\r?\n'))
                  .where((l) => l.trim().isNotEmpty)
                  .toList();
              final lastLines = allLines.length > 25 ? allLines.sublist(allLines.length - 25) : allLines;
              bodyBuf.writeln('(未命中显式 ERROR 关键字，附失败运行末尾 ${lastLines.length} 行上下文)');
              bodyBuf.writeln(redactSecrets(lastLines.join('\n')));
            }
            if (diskErrorEvents.isNotEmpty) {
              bodyBuf.writeln('\n[events.jsonl 关键异常/末尾事件]');
              final keptEv = diskErrorEvents.length > 15
                  ? diskErrorEvents.sublist(diskErrorEvents.length - 15)
                  : diskErrorEvents;
              for (final e in keptEv) {
                bodyBuf.writeln(e);
              }
            }
            workerSections.add(
              ExtractedLogSection(
                label: titleParts.join(' · '),
                path: workerFile.path,
                totalBytes: tail.totalBytes,
                tailTruncated: tail.truncated,
                matchedBlockCount: extracted.blockCount > 0 ? extracted.blockCount : 1,
                droppedLineCount: extracted.droppedLines,
                excerpt: bodyBuf.toString().trimRight(),
                lastModified: tail.lastModified,
              ),
            );
          } else {
            scannedNoErrorFiles.add('Worker $runId（无报错）');
          }
        } catch (e) {
          workerSections.add(
            ExtractedLogSection(
              label: 'Worker $runId',
              path: workerFile.path,
              totalBytes: 0,
              tailTruncated: false,
              matchedBlockCount: 1,
              droppedLineCount: 0,
              excerpt: '读取 worker.log 失败：$e',
            ),
          );
        }
      }
    }

    // 4. Gather client-side error signals (ring buffer + current UI errors + failed chats + dispatch notices).
    final failedChatMessages = messages.where(_isErrorMessage).toList();
    final recentFailedChats = failedChatMessages.length > 15
        ? failedChatMessages.sublist(failedChatMessages.length - 15)
        : failedChatMessages;

    final errorDispatchNotices = <String, String>{};
    schedulerDispatchNotices.forEach((prof, msg) {
      if (RegExp(r'失败|异常|忙碌|超时|离线|错误|error|fail', caseSensitive: false).hasMatch(msg)) {
        errorDispatchNotices[prof] = msg;
      }
    });

    final hasUiErrorNotice = currentError.trim().isNotEmpty ||
        RegExp(r'失败|异常|离线|错误|超时|无效|未确认|error|fail', caseSensitive: false).hasMatch(modelNotice) ||
        RegExp(r'失败|异常|离线|错误|超时|无效|未确认|error|fail', caseSensitive: false).hasMatch(notice);

    final clientErrorTotal = _clientErrors.length +
        recentFailedChats.length +
        errorDispatchNotices.length +
        (hasUiErrorNotice ? 1 : 0);

    // 5. Assemble the structured diagnostic report.
    final report = StringBuffer();
    report.writeln('========================================================================');
    report.writeln('Tomoe Bot 异常报错诊断日志（一键导出）');
    report.writeln('========================================================================');
    report.writeln('导出时间        : ${formatOasxDateTime(exportedAt)}');
    report.writeln('客户端目录      : $resolvedHome');
    report.writeln('Tomoe AI 目录   : $resolvedAi');
    report.writeln('控制端地址      : ${api?.controlBase ?? '(未初始化)'}（$connection）');
    report.writeln('对话网关地址    : ${api?.base ?? '(未初始化)'}（${modelReady ? '在线' : '离线'}）');
    if (activeProfile.trim().isNotEmpty) {
      report.writeln('当前窗口实例    : $activeProfile');
    }
    if (updateStatus['installed'] is Map) {
      final inst = updateStatus['installed'] as Map;
      report.writeln('引擎与模型版本  : v${inst['version'] ?? '未知'} · 模型 ${inst['models_version'] ?? '—'}');
    }
    if (health.isNotEmpty) {
      report.writeln(
        '服务健康摘要    : status=${health['status'] ?? '—'} provider=${health['provider'] ?? '—'} model=${health['model'] ?? '—'}',
      );
    }
    report.writeln(
      '报错统计摘要    : 异常任务=$dedupFailedRunCount · '
      'Worker报错=${workerSections.length} · 服务报错块=$serverErrorBlockCount · '
      '客户端异常=$clientErrorTotal · 已扫日志=$scannedFilesCount',
    );
    report.writeln('隐私保护提示    : 已自动对 API Key / Bearer Token / 密码 / Upload Key 执行脱敏。');
    report.writeln('');

    // Section 1: Current UI errors & client runtime exceptions
    report.writeln('------------------------------------------------------------------------');
    report.writeln('[1] 客户端报错状态与运行期异常');
    report.writeln('------------------------------------------------------------------------');
    var wroteSection1 = false;
    if (currentError.trim().isNotEmpty) {
      report.writeln('• 当前连接错误: ${redactSecrets(currentError.trim())}');
      wroteSection1 = true;
    }
    if (modelNotice.trim().isNotEmpty &&
        RegExp(r'失败|异常|离线|错误|超时|无效|尚未响应|error|fail', caseSensitive: false).hasMatch(modelNotice)) {
      report.writeln('• 服务状态异常提示: ${redactSecrets(modelNotice.trim())}');
      wroteSection1 = true;
    }
    if (notice.trim().isNotEmpty &&
        notice.trim() != modelNotice.trim() &&
        RegExp(r'失败|异常|离线|错误|超时|无效|未确认|error|fail', caseSensitive: false).hasMatch(notice)) {
      report.writeln('• 最近界面异常提示: ${redactSecrets(notice.trim())}');
      wroteSection1 = true;
    }
    if (errorDispatchNotices.isNotEmpty) {
      report.writeln('• 调度派发异常提示:');
      errorDispatchNotices.forEach((prof, msg) {
        report.writeln('  - [$prof] ${redactSecrets(msg)}');
      });
      wroteSection1 = true;
    }
    if (_clientErrors.isNotEmpty) {
      report.writeln('• 客户端捕获异常记录（${_clientErrors.length} 条）:');
      for (final entry in _clientErrors) {
        report.writeln(entry.format());
      }
      wroteSection1 = true;
    }
    if (recentFailedChats.isNotEmpty) {
      report.writeln('• 对话请求异常记录（最近 ${recentFailedChats.length} 条）:');
      for (final m in recentFailedChats) {
        final role = '${m['role'] ?? ''}';
        final kind = '${m['kind'] ?? ''}';
        final meta = '${m['meta'] ?? ''}';
        final text = redactSecrets('${m['text'] ?? ''}').replaceAll('\n', ' ');
        final detail = redactSecrets('${m['technical_detail'] ?? ''}').trim();
        report.writeln(
          '  - [$role${kind.isNotEmpty ? '/$kind' : ''}${meta.isNotEmpty ? ' · $meta' : ''}] $text',
        );
        if (detail.isNotEmpty) {
          report.writeln('    技术详情: $detail');
        }
      }
      wroteSection1 = true;
    }
    if (!wroteSection1) {
      report.writeln('（无客户端运行期异常记录）');
    }
    report.writeln('');

    // Section 2: Failed / abnormal task runs
    report.writeln('------------------------------------------------------------------------');
    report.writeln('[2] 失败与异常任务运行记录');
    report.writeln('------------------------------------------------------------------------');
    if (schedulerFailedTasks.isEmpty && abnormalRuns.isEmpty) {
      report.writeln('（当前无失败或异常终止的任务运行记录）');
    } else {
      if (schedulerFailedTasks.isNotEmpty) {
        report.writeln('• 调度面板失败任务（${schedulerFailedTasks.length} 条）:');
        for (final f in schedulerFailedTasks) {
          final ts = f.failedAt != null ? formatOasxDateTime(f.failedAt!) : '未知时间';
          report.writeln(
            '  - ${f.chineseName} (${f.taskId}) · run=${f.runId} · 失败于=$ts · 原因=${redactSecrets(f.reason)}',
          );
        }
        report.writeln('');
      }
      if (abnormalRuns.isNotEmpty) {
        report.writeln('• 后端运行列表中的异常记录（${abnormalRuns.length} 条）:');
        for (final r in abnormalRuns.take(20)) {
          final rid = '${r['id'] ?? '—'}';
          final task = '${r['task'] ?? ''}';
          final name = '${r['name'] ?? chineseTaskName(task)}';
          final cfg = '${r['config'] ?? '默认'}';
          final st = '${r['status'] ?? ''}';
          final stats = r['stats'] is Map ? r['stats'] as Map : const {};
          final started = tryParseRunTimestamp(r['started']);
          final finished = tryParseRunTimestamp(r['finished']);
          final err = '${stats['error'] ?? ''}'.trim();
          final block = '${stats['blocking_reason'] ?? ''}'.trim();
          final reason = '${stats['reason'] ?? r['reason'] ?? ''}'.trim();
          report.writeln(
            '  - [$rid] $name ($task) · 窗口=$cfg · 状态=$st (${runStatusLabel(st)}) · 动作=${stats['actions'] ?? 0}',
          );
          if (started != null || finished != null) {
            report.writeln(
              '    时间: ${started != null ? formatOasxDateTime(started) : '—'} -> '
              '${finished != null ? formatOasxDateTime(finished) : '—'}',
            );
          }
          if (err.isNotEmpty) report.writeln('    error: ${redactSecrets(err)}');
          if (block.isNotEmpty) report.writeln('    blocking_reason: ${redactSecrets(block)}');
          if (reason.isNotEmpty && reason != err) {
            report.writeln('    reason: $reason (${terminalReasonLabel(reason)})');
          }
          final evs = runEventsById[rid];
          if (evs != null && evs.isNotEmpty) {
            final interesting = <Map<String, dynamic>>[
              ...evs.where(_isAbnormalEvent),
              ...evs.skip(evs.length > 5 ? evs.length - 5 : 0),
            ];
            final dedup = <String>{};
            report.writeln('    关键事件（${evs.length} 条中提取）:');
            for (final ev in interesting) {
              final line = redactSecrets(jsonEncode(ev));
              if (dedup.add(line)) {
                report.writeln('      $line');
              }
            }
          }
        }
      }
    }
    report.writeln('');

    // Section 3: Worker error logs
    report.writeln('------------------------------------------------------------------------');
    report.writeln('[3] 任务 Worker 报错日志（data/model-runs & skill-runs）');
    report.writeln('------------------------------------------------------------------------');
    if (workerSections.isEmpty) {
      report.writeln('（最近任务 Worker 日志中未发现报错）');
    } else {
      for (final sec in workerSections) {
        final mod = sec.lastModified != null ? ' · 更新于 ${formatOasxDateTime(sec.lastModified!)}' : '';
        final trunc = sec.tailTruncated ? ' · 已扫描末尾 ${_formatBytes(defaultWorkerTailBytes)}' : '';
        report.writeln('>>> ${sec.label}');
        report.writeln('    文件: ${sec.path}（${_formatBytes(sec.totalBytes)}$trunc$mod）');
        if (sec.droppedLineCount > 0) {
          report.writeln('    (仅保留最新报错片段，已省略较早的 ${sec.droppedLineCount} 行)');
        }
        report.writeln(sec.excerpt);
        report.writeln('');
      }
    }

    // Section 4: Backend service & launcher error logs
    report.writeln('------------------------------------------------------------------------');
    report.writeln('[4] 服务端与启动器报错日志（已过滤正常 200 OK 轮询）');
    report.writeln('------------------------------------------------------------------------');
    if (serviceSections.isEmpty) {
      report.writeln('（服务端与启动日志中未发现报错或 HTTP 4xx/5xx 异常）');
    } else {
      for (final sec in serviceSections) {
        final mod = sec.lastModified != null ? ' · 更新于 ${formatOasxDateTime(sec.lastModified!)}' : '';
        final trunc = sec.tailTruncated ? ' · 仅扫描末尾片段' : '';
        report.writeln('>>> ${sec.label}（命中 ${sec.matchedBlockCount} 处报错）');
        report.writeln('    文件: ${sec.path}（${_formatBytes(sec.totalBytes)}$trunc$mod）');
        if (sec.droppedLineCount > 0) {
          report.writeln('    (仅保留最新报错片段，已省略较早的 ${sec.droppedLineCount} 行)');
        }
        report.writeln(sec.excerpt);
        report.writeln('');
      }
    }

    if (scannedNoErrorFiles.isNotEmpty) {
      report.writeln('------------------------------------------------------------------------');
      report.writeln('[5] 已扫描且无报错的日志文件（${scannedNoErrorFiles.length} 份）');
      report.writeln('------------------------------------------------------------------------');
      for (final item in scannedNoErrorFiles) {
        report.writeln('  - $item');
      }
      report.writeln('');
    }

    final finalContent = report.toString();
    final outDir = Directory(targetDirPath);
    await outDir.create(recursive: true);
    final fileName = 'tomoe-error-log-${_timestampSlug(exportedAt)}.log';
    final outFile = File(_join(outDir.path, fileName));
    final utf8Bytes = utf8.encode(finalContent);
    await outFile.writeAsBytes(utf8Bytes, flush: true);

    return ErrorLogExportResult(
      filePath: outFile.path,
      content: finalContent,
      exportedAt: exportedAt,
      failedRunCount: dedupFailedRunCount,
      workerErrorFileCount: workerSections.length,
      serverErrorBlockCount: serverErrorBlockCount,
      clientErrorCount: clientErrorTotal,
      scannedFilesCount: scannedFilesCount,
      byteLength: utf8Bytes.length,
    );
  }

  /// Opens the platform file explorer highlighting [filePath] (Windows: `explorer.exe /select`).
  static Future<bool> revealInFileExplorer(String filePath) async {
    final override = revealOverride;
    if (override != null) return override(filePath);
    try {
      if (Platform.isWindows) {
        final winPath = filePath.replaceAll('/', '\\');
        await Process.start(
          'explorer.exe',
          ['/select,$winPath'],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      final parentDir = File(filePath).parent.path;
      if (Platform.isMacOS) {
        await Process.start('open', ['-R', filePath], mode: ProcessStartMode.detached);
        return true;
      }
      await Process.start('xdg-open', [parentDir], mode: ProcessStartMode.detached);
      return true;
    } catch (_) {
      return false;
    }
  }
}

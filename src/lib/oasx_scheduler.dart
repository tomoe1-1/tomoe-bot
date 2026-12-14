import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'task_presentation.dart';

/// OASX-style group ordering and localized group names.
const List<String> kOasxGroupOrder = <String>[
  '日常任务',
  '阴阳寮',
  '御魂副本',
  '肝帝专属',
  '每周任务',
  '限时活动',
  '脚本',
  '其他',
];

/// Default OASX filter execution order (mirrors OAS ConfigManual.SCHEDULER_PRIORITY).
const List<String> kOasxDefaultFilterOrder = <String>[
  'KekkaiUtilize',
  'KekkaiActivation',
  'DemonEncounter',
  'Hunt',
  'AbyssShadows',
  'GuildBanquet',
  'DemonRetreat',
  'Dokan',
  'DailyTrifles',
  'AreaBoss',
  'WantedQuests',
  'Pets',
  'SoulsTidy',
  'Delegation',
  'CollectiveMissions',
  'TalismanPass',
  'GoldYoukai',
  'ExperienceYoukai',
  'Nian',
  'Tako',
  'RealmRaid',
  'RyouToppa',
  'WeeklyTrifles',
  'WeeklyPurchase',
  'MysteryShop',
  'TrueOrochi',
  'Secret',
  'Duel',
  'Chess',
  'DraftDuel',
  'Orochi',
  'Sougenbi',
  'FallenSun',
  'EternitySea',
  'OtherWorldTwilight',
  'Exploration',
  'EvoZone',
  'GoryouRealm',
  'BondlingFairyland',
  'Hyakkiyakou',
  'HeroTest',
  'FindJade',
  'MemoryScrolls',
];

/// Formats DateTime into OASX standard `YYYY-MM-DD HH:MM:SS`.
String formatOasxDateTime(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year.toString().padLeft(4, '0')}-${two(dt.month)}-${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
}

/// Formats short time `HH:MM:SS` or `MM-DD HH:MM` if another day.
String formatOasxShortNextTime(DateTime dt, {DateTime? now}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final ref = now ?? DateTime.now();
  final sameDay = dt.year == ref.year && dt.month == ref.month && dt.day == ref.day;
  if (sameDay) {
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }
  return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

DateTime? tryParseOasxDateTime(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  final normalized = s.contains('T') ? s : s.replaceFirst(' ', 'T');
  return DateTime.tryParse(normalized)?.toLocal();
}

/// Parses a backend run timestamp (`finished` / `started`), supporting Unix epoch seconds (or ms) and ISO/OASX strings.
DateTime? tryParseRunTimestamp(dynamic raw) {
  if (raw is num) {
    final v = raw.toDouble();
    if (!v.isFinite || v <= 0) return null;
    final ms = v > 1e12 ? v.round() : (v * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final asNum = double.tryParse(s);
    if (asNum != null && asNum.isFinite && asNum > 0) {
      final ms = asNum > 1e12 ? asNum.round() : (asNum * 1000).round();
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return tryParseOasxDateTime(s);
  }
  return null;
}

/// Parses OASX `DD HH:MM:SS` time delta string into a [Duration].
Duration parseOasxTimeDelta(String raw, {Duration fallback = const Duration(days: 1)}) {
  final s = raw.trim();
  final match = RegExp(r'^(\d{1,2})\s+(\d{1,2}):(\d{1,2}):(\d{1,2})$').firstMatch(s);
  if (match == null) return fallback;
  final d = int.tryParse(match.group(1)!) ?? 0;
  final h = int.tryParse(match.group(2)!) ?? 0;
  final m = int.tryParse(match.group(3)!) ?? 0;
  final sec = int.tryParse(match.group(4)!) ?? 0;
  final dur = Duration(days: d, hours: h, minutes: m, seconds: sec);
  return dur.inSeconds <= 0 ? fallback : dur;
}

String normalizeOasxTimeDelta(String raw) {
  final dur = parseOasxTimeDelta(raw);
  final days = dur.inDays.clamp(0, 99);
  final hours = (dur.inHours % 24).clamp(0, 23);
  final mins = (dur.inMinutes % 60).clamp(0, 59);
  final secs = (dur.inSeconds % 60).clamp(0, 59);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(days)} ${two(hours)}:${two(mins)}:${two(secs)}';
}

/// Parses `HH:MM:SS` duration strings (supports >24h such as `25:59:55` for realm cards).
Duration? parseHmsDuration(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'(\d{1,3})\s*[:：]\s*([0-5]?\d)\s*[:：]\s*([0-5]?\d)').firstMatch(raw.trim());
  if (m == null) return null;
  final h = int.tryParse(m.group(1)!) ?? 0;
  final min = int.tryParse(m.group(2)!) ?? 0;
  final sec = int.tryParse(m.group(3)!) ?? 0;
  final total = h * 3600 + min * 60 + sec;
  return total > 0 ? Duration(seconds: total) : null;
}

String formatHmsDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(h)}:${two(m)}:${two(s)}';
}

String chineseTaskName(String taskId) => taskLabels[taskId]?['name'] ?? taskId;

String chineseTaskGroup(String taskId) => taskLabels[taskId]?['group'] ?? '其他';

class TaskScheduleConfig {
  final String taskId;
  bool enabled;
  DateTime nextRun;
  int priority;
  String successInterval; // DD HH:MM:SS
  String failureInterval; // DD HH:MM:SS
  String serverUpdate; // HH:MM:SS or empty
  int maxActions;
  String scheduleHint;
  String lastSyncedRunId;
  bool customServerUpdate;

  TaskScheduleConfig({
    required this.taskId,
    required this.enabled,
    required this.nextRun,
    this.priority = 5,
    this.successInterval = '01 00:00:00',
    this.failureInterval = '00 00:30:00',
    this.serverUpdate = '',
    this.maxActions = 20,
    this.scheduleHint = '',
    this.lastSyncedRunId = '',
    this.customServerUpdate = false,
  });

  TaskScheduleConfig copy() => TaskScheduleConfig(
        taskId: taskId,
        enabled: enabled,
        nextRun: nextRun,
        priority: priority,
        successInterval: successInterval,
        failureInterval: failureInterval,
        serverUpdate: serverUpdate,
        maxActions: maxActions,
        scheduleHint: scheduleHint,
        lastSyncedRunId: lastSyncedRunId,
        customServerUpdate: customServerUpdate,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'next_run': formatOasxDateTime(nextRun),
        'priority': priority,
        'success_interval': successInterval,
        'failure_interval': failureInterval,
        'server_update': serverUpdate,
        'max_actions': maxActions,
        if (scheduleHint.isNotEmpty) 'schedule_hint': scheduleHint,
        if (lastSyncedRunId.isNotEmpty) 'last_synced_run_id': lastSyncedRunId,
        if (customServerUpdate) 'custom_server_update': true,
      };

  factory TaskScheduleConfig.fromJson(String taskId, Map<String, dynamic> json, {DateTime? now}) {
    final defaults = TaskScheduleConfig.defaultFor(taskId, now: now);
    final rawSrvUpdate = '${json['server_update'] ?? defaults.serverUpdate}';
    final isCustomSrv = json['custom_server_update'] == true;
    // 旧版 KekkaiActivation 默认写死了 08:00:00，迁移为按结界卡实际时长动态排程（仅保留用户手动设定的固定时间）
    final resolvedSrvUpdate =
        (taskId == 'KekkaiActivation' && rawSrvUpdate == '08:00:00' && !isCustomSrv) ? '' : rawSrvUpdate;
    return TaskScheduleConfig(
      taskId: taskId,
      enabled: json['enabled'] == true,
      nextRun: tryParseOasxDateTime('${json['next_run'] ?? ''}') ?? defaults.nextRun,
      priority: (json['priority'] as num?)?.toInt().clamp(0, 15) ?? defaults.priority,
      successInterval: '${json['success_interval'] ?? defaults.successInterval}',
      failureInterval: '${json['failure_interval'] ?? defaults.failureInterval}',
      serverUpdate: resolvedSrvUpdate,
      maxActions: (json['max_actions'] as num?)?.toInt().clamp(5, 200) ?? defaults.maxActions,
      scheduleHint: '${json['schedule_hint'] ?? ''}',
      lastSyncedRunId: '${json['last_synced_run_id'] ?? ''}',
      customServerUpdate: isCustomSrv,
    );
  }

  factory TaskScheduleConfig.defaultFor(String taskId, {DateTime? now, bool defaultProfile = true}) {
    final base = now ?? DateTime.now();
    DateTime atTodayOrTomorrow(int hour, int minute) {
      var dt = DateTime(base.year, base.month, base.day, hour, minute);
      if (!dt.isAfter(base)) dt = dt.add(const Duration(days: 1));
      return dt;
    }

    final (bool enabled, int prio, String interval, DateTime next, String srvUpdate) = switch (taskId) {
      'KekkaiUtilize' => (defaultProfile, 2, '00 06:00:00', base.add(const Duration(minutes: 30)), ''),
      'KekkaiActivation' => (defaultProfile, 2, '01 00:00:00', base.add(const Duration(minutes: 35)), ''),
      'DemonEncounter' => (defaultProfile, 2, '01 00:00:00', atTodayOrTomorrow(17, 30), '17:30:00'),
      'Hunt' => (defaultProfile, 3, '01 00:00:00', atTodayOrTomorrow(19, 5), '19:00:00'),
      'DailyTrifles' => (defaultProfile, 4, '01 00:00:00', atTodayOrTomorrow(8, 0), '08:00:00'),
      'AreaBoss' => (defaultProfile, 5, '01 00:00:00', atTodayOrTomorrow(12, 30), '12:00:00'),
      'WantedQuests' => (defaultProfile, 5, '00 03:00:00', base.add(const Duration(hours: 1)), ''),
      'RyouToppa' => (defaultProfile, 5, '00 00:40:00', base.add(const Duration(minutes: 40)), ''),
      'RealmRaid' => (false, 5, '00 02:00:00', base.add(const Duration(hours: 2)), ''),
      'CollectiveMissions' => (defaultProfile, 5, '01 00:00:00', atTodayOrTomorrow(9, 0), '08:00:00'),
      'Pets' => (defaultProfile, 5, '01 00:00:00', atTodayOrTomorrow(8, 15), '08:00:00'),
      'SoulsTidy' => (false, 6, '01 00:00:00', atTodayOrTomorrow(21, 0), ''),
      'Delegation' => (defaultProfile, 5, '00 04:00:00', base.add(const Duration(hours: 2)), ''),
      'WeeklyTrifles' => (false, 6, '07 00:00:00', atTodayOrTomorrow(10, 0), ''),
      'WeeklyPurchase' => (false, 6, '07 00:00:00', atTodayOrTomorrow(10, 5), ''),
      'Secret' => (false, 6, '07 00:00:00', atTodayOrTomorrow(14, 0), ''),
      _ => (false, 5, '01 00:00:00', atTodayOrTomorrow(20, 0), ''),
    };
    return TaskScheduleConfig(
      taskId: taskId,
      enabled: enabled,
      nextRun: next,
      priority: prio,
      successInterval: interval,
      failureInterval: '00 00:30:00',
      serverUpdate: srvUpdate,
      maxActions: 20,
    );
  }

  /// Computes the next waiting timestamp when the user clicks "立即等待" (Quick Wait).
  DateTime computeNextWaitTime({DateTime? from}) {
    final ref = from ?? DateTime.now();
    if (serverUpdate.trim().isNotEmpty) {
      final parts = serverUpdate.trim().split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]) ?? 8;
        final m = int.tryParse(parts[1]) ?? 0;
        final s = parts.length >= 3 ? (int.tryParse(parts[2]) ?? 0) : 0;
        var candidate = DateTime(ref.year, ref.month, ref.day, h, m, s);
        if (!candidate.isAfter(ref)) {
          candidate = candidate.add(const Duration(days: 1));
        }
        return candidate;
      }
    }
    return ref.add(parseOasxTimeDelta(successInterval));
  }
}

class FlowPresetModel {
  String id;
  String name;
  List<String> tasks;
  List<String> profiles;
  String note;
  bool builtin;

  FlowPresetModel({
    required this.id,
    required this.name,
    required this.tasks,
    this.profiles = const [],
    this.note = '',
    this.builtin = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tasks': tasks,
        'profiles': profiles,
        'note': note,
        'builtin': builtin,
      };

  factory FlowPresetModel.fromJson(Map<String, dynamic> json) => FlowPresetModel(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? json['instruction'] ?? json['id'] ?? '预设流程'}',
        tasks: (json['tasks'] as List? ?? json['steps'] as List? ?? []).map((e) => '$e').where((s) => s.isNotEmpty).toList(),
        profiles: (json['profiles'] as List? ?? const []).map((e) => '$e').where((s) => s.trim().isNotEmpty).toList(),
        note: '${json['note'] ?? ''}',
        builtin: json['builtin'] == true,
      );
}

class TimerEntryModel {
  String id;
  String name;
  String hhmm; // HH:MM
  String flowId;
  bool enabled;

  TimerEntryModel({
    required this.id,
    required this.name,
    required this.hhmm,
    required this.flowId,
    this.enabled = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hhmm': hhmm,
        'flow': flowId,
        'enabled': enabled,
      };

  static String cronToHhmm(String cron, {String fallback = '08:00'}) {
    final parts = cron.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      final m = int.tryParse(parts[0]);
      final h = int.tryParse(parts[1]);
      if (m != null && h != null) {
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      }
    }
    return fallback;
  }

  factory TimerEntryModel.fromJson(Map<String, dynamic> json) {
    final hhmm = '${json['hhmm'] ?? json['at'] ?? ''}'.trim();
    final resolvedHhmm = RegExp(r'^\d{1,2}:\d{2}$').hasMatch(hhmm)
        ? hhmm.padLeft(5, '0')
        : cronToHhmm('${json['cron'] ?? ''}');
    return TimerEntryModel(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? json['note'] ?? json['id'] ?? '定时规则'}',
      hhmm: resolvedHhmm,
      flowId: '${json['flow'] ?? ''}',
      enabled: json['enabled'] == true,
    );
  }
}

class ScriptProfileSchedule {
  String name;
  bool powerEnabled;
  String scheduleRule; // filter | priority | fifo
  final Map<String, TaskScheduleConfig> tasks;
  final Set<String> dismissedFailedRunIds;

  ScriptProfileSchedule({
    required this.name,
    this.powerEnabled = false,
    this.scheduleRule = 'filter',
    Map<String, TaskScheduleConfig>? tasks,
    Set<String>? dismissedFailedRunIds,
  })  : tasks = tasks ?? <String, TaskScheduleConfig>{},
        dismissedFailedRunIds = dismissedFailedRunIds ?? <String>{};

  TaskScheduleConfig configFor(String taskId, {DateTime? now, bool defaultProfile = true}) {
    return tasks.putIfAbsent(
      taskId,
      () => TaskScheduleConfig.defaultFor(taskId, now: now, defaultProfile: defaultProfile),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'power_enabled': powerEnabled,
        'schedule_rule': scheduleRule,
        'dismissed_failed_runs': dismissedFailedRunIds.toList(),
        'tasks': {
          for (final e in tasks.entries) e.key: e.value.toJson(),
        },
      };

  factory ScriptProfileSchedule.fromJson(Map<String, dynamic> json, {DateTime? now}) {
    final name = '${json['name'] ?? ''}'.trim();
    final rawTasks = json['tasks'] as Map? ?? const {};
    final map = <String, TaskScheduleConfig>{};
    rawTasks.forEach((k, v) {
      if (v is Map) {
        map['$k'] = TaskScheduleConfig.fromJson('$k', Map<String, dynamic>.from(v), now: now);
      }
    });
    for (final id in taskLabels.keys) {
      if (id == 'GlobalGame') continue;
      map.putIfAbsent(id, () => TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: false));
    }
    return ScriptProfileSchedule(
      name: name,
      powerEnabled: json['power_enabled'] == true,
      scheduleRule: const ['filter', 'priority', 'fifo'].contains(json['schedule_rule'])
          ? '${json['schedule_rule']}'
          : 'filter',
      tasks: map,
      dismissedFailedRunIds: (json['dismissed_failed_runs'] as List? ?? []).map((e) => '$e').toSet(),
    );
  }

  factory ScriptProfileSchedule.seed(String name, {DateTime? now, bool defaultProfile = true}) {
    final map = <String, TaskScheduleConfig>{};
    for (final id in taskLabels.keys) {
      if (id == 'GlobalGame') continue;
      map[id] = TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: defaultProfile);
    }
    return ScriptProfileSchedule(name: name, powerEnabled: false, scheduleRule: 'filter', tasks: map);
  }
}

enum OasxBucketType { running, pending, waiting }

class OasxTaskRowData {
  final String taskId;
  final String chineseName;
  final String group;
  final OasxBucketType bucket;
  final DateTime? nextRun;
  final int priority;
  final String subtitle;
  final String dynamicHint;

  const OasxTaskRowData({
    required this.taskId,
    required this.chineseName,
    required this.group,
    required this.bucket,
    this.nextRun,
    this.priority = 5,
    this.subtitle = '',
    this.dynamicHint = '',
  });
}

class OasxFailedRowData {
  final String runId;
  final String taskId;
  final String chineseName;
  final String reason;
  final DateTime? failedAt;
  final DateTime? nextRetry;
  final bool autoRetryScheduled;

  const OasxFailedRowData({
    required this.runId,
    required this.taskId,
    required this.chineseName,
    required this.reason,
    this.failedAt,
    this.nextRetry,
    this.autoRetryScheduled = true,
  });
}

class OasxOverviewSnapshot {
  final String profileName;
  final bool powerEnabled;
  final String stateLabel;
  final String stateTone; // running | pending | active | idle
  final OasxTaskRowData? runningTask;
  final List<OasxTaskRowData> pendingTasks;
  final List<OasxTaskRowData> waitingTasks;
  final List<OasxFailedRowData> failedTasks;
  final String currentTaskText;
  final String nextTaskText;
  final bool nextTaskIsPending;

  const OasxOverviewSnapshot({
    required this.profileName,
    required this.powerEnabled,
    required this.stateLabel,
    required this.stateTone,
    required this.runningTask,
    required this.pendingTasks,
    required this.waitingTasks,
    required this.failedTasks,
    required this.currentTaskText,
    required this.nextTaskText,
    required this.nextTaskIsPending,
  });
}

class ScheduledRunRecord {
  final String profileName;
  final String taskId;
  final String runId;
  final DateTime startedAt;
  final bool oneShot;

  const ScheduledRunRecord({
    required this.profileName,
    required this.taskId,
    required this.runId,
    required this.startedAt,
    this.oneShot = false,
  });
}

/// Shared OASX-style scheduler controller for both the top status strip and the `流程与定时` workbench.
class OasxSchedulerController extends ChangeNotifier {
  static const Set<String> legacySeedProfileNames = {'tomoe1', 'tomoe2'};

  final File? storageFile;
  final Map<String, ScriptProfileSchedule> profiles = <String, ScriptProfileSchedule>{};
  String activeProfile = '';
  final List<FlowPresetModel> flows = <FlowPresetModel>[];
  final List<TimerEntryModel> timers = <TimerEntryModel>[];
  final Set<String> deletedFlowIds = <String>{};
  final Set<String> deletedTimerIds = <String>{};
  final Set<String> appliedDynamicRunIds = <String>{};
  final Map<String, ScheduledRunRecord> activeDispatches = <String, ScheduledRunRecord>{};
  final Map<String, String> priorityJumpTask = <String, String>{};
  final Map<String, DateTime> retryCooldownUntil = <String, DateTime>{};
  final Map<String, String> lastDispatchNotice = <String, String>{};
  final Set<String> _firedTimerKeys = <String>{};
  bool loadedFromDisk = false;
  Future<void> _writeChain = Future.value();

  bool get hasAnyActiveSchedulePower => profiles.values.any((p) => p.powerEnabled);
  bool get hasAnyPowerEnabled => hasAnyActiveSchedulePower || activeDispatches.isNotEmpty;

  OasxSchedulerController({this.storageFile}) {
    _initDefaults();
  }

  static List<FlowPresetModel> defaultFlowPresets() => [
        FlowPresetModel(
          id: 'daily_chain',
          name: '日常收菜全链',
          tasks: const ['DailyTrifles', 'AreaBoss', 'WantedQuests', 'Pets', 'Delegation', 'CollectiveMissions'],
          profiles: const [],
          note: '早间常规庭院与日常任务一键编排',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'kekkai_ryou',
          name: '结界与寮突破巡检',
          tasks: const ['KekkaiUtilize', 'KekkaiActivation', 'RyouToppa'],
          profiles: const [],
          note: '高频蹭卡、挂卡与寮突破轮巡',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'evening_events',
          name: '晚间逢魔与狩猎战',
          tasks: const ['DemonEncounter', 'Hunt'],
          profiles: const [],
          note: '17:30 - 21:00 晚间限时日常活动',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'weekly_pack',
          name: '每周清剿清单',
          tasks: const ['WeeklyTrifles', 'WeeklyPurchase', 'Secret', 'TrueOrochi'],
          profiles: const [],
          note: '每周例行奖励、商店与秘闻副本',
          builtin: false,
        ),
      ];

  void _initDefaults() {
    // Do NOT hardcode machine-specific profile names (e.g. tomoe1 / tomoe2).
    // Profiles are synced automatically from local detected emulators or added by the user.
    profiles.clear();
    activeProfile = '';
    flows
      ..clear()
      ..addAll(defaultFlowPresets());
    timers
      ..clear()
      ..addAll([
        TimerEntryModel(id: 't_morning', name: '早间日常巡检', hhmm: '08:00', flowId: 'daily_chain', enabled: true),
        TimerEntryModel(id: 't_noon', name: '午间结界补卡', hhmm: '12:30', flowId: 'kekkai_ryou', enabled: true),
        TimerEntryModel(id: 't_1730', name: '傍晚逢魔之时', hhmm: '17:30', flowId: 'evening_events', enabled: true),
        TimerEntryModel(id: 't_1905', name: '晚间阴阳寮狩猎', hhmm: '19:05', flowId: 'evening_events', enabled: false),
      ]);
  }

  bool get hasProfiles => profiles.isNotEmpty;

  ScriptProfileSchedule? get currentProfileOrNull =>
      profiles[activeProfile] ?? (profiles.isNotEmpty ? profiles.values.first : null);

  ScriptProfileSchedule get currentProfile =>
      currentProfileOrNull ?? ScriptProfileSchedule.seed(activeProfile.isEmpty ? 'default' : activeProfile);

  Future<void> restore() async {
    final file = storageFile;
    if (file == null) return;
    try {
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString()) as Map;
        final rawProfiles = decoded['profiles'] as Map?;
        if (rawProfiles != null) {
          profiles.clear();
          rawProfiles.forEach((k, v) {
            if (v is Map) {
              final prof = ScriptProfileSchedule.fromJson(Map<String, dynamic>.from(v));
              // Safety gate: never auto-execute tasks on fresh app startup.
              prof.powerEnabled = false;
              profiles['$k'] = prof;
            }
          });
        }
        final savedActive = '${decoded['active_profile'] ?? ''}';
        if (profiles.containsKey(savedActive)) {
          activeProfile = savedActive;
        } else if (profiles.isNotEmpty) {
          activeProfile = profiles.keys.first;
        } else {
          activeProfile = '';
        }
        final rawFlows = decoded['flows'] as List?;
        if (rawFlows != null) {
          flows
            ..clear()
            ..addAll(rawFlows.whereType<Map>().map((e) => FlowPresetModel.fromJson(Map<String, dynamic>.from(e))));
        }
        final rawTimers = decoded['timers'] as List?;
        if (rawTimers != null) {
          timers
            ..clear()
            ..addAll(rawTimers.whereType<Map>().map((e) => TimerEntryModel.fromJson(Map<String, dynamic>.from(e))));
        }
        final rawDeletedFlows = decoded['deleted_flow_ids'] as List?;
        if (rawDeletedFlows != null) {
          deletedFlowIds
            ..clear()
            ..addAll(rawDeletedFlows.map((e) => '$e').where((s) => s.isNotEmpty));
        }
        final rawDeletedTimers = decoded['deleted_timer_ids'] as List?;
        if (rawDeletedTimers != null) {
          deletedTimerIds
            ..clear()
            ..addAll(rawDeletedTimers.map((e) => '$e').where((s) => s.isNotEmpty));
        }
        final rawAppliedRuns = decoded['applied_dynamic_run_ids'] as List?;
        if (rawAppliedRuns != null) {
          appliedDynamicRunIds
            ..clear()
            ..addAll(rawAppliedRuns.map((e) => '$e').where((s) => s.isNotEmpty));
        }
      }
    } catch (_) {
      // Keep clean in-memory defaults if file is missing or malformed.
    }
    loadedFromDisk = true;
    notifyListeners();
  }

  Future<void> persist() {
    final file = storageFile;
    if (file == null) return Future.value();
    final appliedList = appliedDynamicRunIds.toList();
    final trimmedApplied = appliedList.length > 200 ? appliedList.sublist(appliedList.length - 200) : appliedList;
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'active_profile': activeProfile,
      'profiles': {for (final e in profiles.entries) e.key: e.value.toJson()},
      'flows': [for (final f in flows) f.toJson()],
      'timers': [for (final t in timers) t.toJson()],
      'deleted_flow_ids': deletedFlowIds.toList(),
      'deleted_timer_ids': deletedTimerIds.toList(),
      'applied_dynamic_run_ids': trimmedApplied,
    });
    _writeChain = _writeChain.catchError((Object _) {}).then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(file.path);
    });
    return _writeChain;
  }

  /// Merges remote `/tomoe-ai/schedules` and `/tomoe-ai/automation` data without losing user edits or deletions.
  void mergeRemoteData({Map<String, dynamic>? nativeSchedules, Map<String, dynamic>? automation}) {
    var changed = false;
    if (nativeSchedules != null && nativeSchedules.isNotEmpty) {
      for (final raw in nativeSchedules['flows'] as List? ?? const []) {
        if (raw is Map) {
          final id = '${raw['id'] ?? ''}';
          final tasks = (raw['tasks'] as List? ?? []).map((e) => '$e').where((t) => taskLabels.containsKey(t)).toList();
          if (id.isEmpty || tasks.isEmpty || deletedFlowIds.contains(id)) continue;
          if (!flows.any((f) => f.id == id)) {
            flows.add(FlowPresetModel(
              id: id,
              name: '${raw['name'] ?? id}',
              tasks: tasks,
              profiles: (raw['profiles'] as List? ?? const []).map((e) => '$e').where((s) => s.trim().isNotEmpty).toList(),
              note: '${raw['window'] ?? raw['note'] ?? ''}',
              builtin: false,
            ));
            changed = true;
          }
        }
      }
      for (final raw in nativeSchedules['timers'] as List? ?? const []) {
        if (raw is Map) {
          final id = '${raw['id'] ?? ''}';
          final flowId = '${raw['flow'] ?? ''}';
          if (id.isEmpty || deletedTimerIds.contains(id) || (flowId.isNotEmpty && deletedFlowIds.contains(flowId))) {
            continue;
          }
          if (!timers.any((t) => t.id == id)) {
            timers.add(TimerEntryModel.fromJson(Map<String, dynamic>.from(raw)));
            changed = true;
          }
        }
      }
      final dynNextRuns = nativeSchedules['dynamic_next_runs'] as Map?;
      if (dynNextRuns != null) {
        dynNextRuns.forEach((profKey, taskMap) {
          final profName = '$profKey'.trim();
          final p = profiles[profName];
          if (p == null || taskMap is! Map) return;
          taskMap.forEach((taskKey, entry) {
            final tid = '$taskKey'.trim();
            if (tid != 'KekkaiActivation' && tid != 'KekkaiUtilize') return;
            if (entry is! Map) return;
            final sig = '${entry['run_id'] ?? entry['updated'] ?? ''}';
            final applyKey = '$profName:$tid:$sig';
            if (sig.isNotEmpty && appliedDynamicRunIds.contains(applyKey)) return;
            final nextDt = tryParseOasxDateTime('${entry['next_run'] ?? ''}');
            if (nextDt == null) return;
            final cfg = p.configFor(tid);
            cfg.nextRun = nextDt;
            if (tid == 'KekkaiActivation' && !cfg.customServerUpdate) {
              cfg.serverUpdate = '';
            }
            cfg.scheduleHint = _buildDynamicHint(
              tid,
              remainingText: '${entry['remaining_text'] ?? ''}',
              source: '${entry['source'] ?? ''}',
              bestCardType: '${entry['ku_best_card_type'] ?? ''}',
              bestCardValue: (entry['ku_best_card_value'] as num?)?.toInt(),
            );
            if (sig.isNotEmpty) {
              cfg.lastSyncedRunId = sig;
              appliedDynamicRunIds.add(applyKey);
            }
            changed = true;
          });
        });
      }
    }
    if (automation != null) {
      for (final raw in automation['workflows'] as List? ?? const []) {
        if (raw is Map && raw['status'] == 'executable_tasks') {
          final id = 'wf_${raw['id'] ?? ''}';
          final steps = (raw['steps'] as List? ?? []).map((e) => '$e').where((s) => s.isNotEmpty).toList();
          if (steps.isEmpty || deletedFlowIds.contains(id)) continue;
          if (!flows.any((f) => f.id == id)) {
            flows.add(FlowPresetModel(
              id: id,
              name: '${raw['name'] ?? raw['instruction'] ?? id}',
              tasks: steps,
              profiles: activeProfile.isEmpty ? const <String>[] : [activeProfile],
              note: '已保存自定义任务链',
              builtin: false,
            ));
            changed = true;
          }
        }
      }
    }
    if (changed) notifyListeners();
  }

  static String _buildDynamicHint(
    String taskId, {
    String remainingText = '',
    String source = '',
    String bestCardType = '',
    int? bestCardValue,
  }) {
    final cleanRem = remainingText.trim();
    if (taskId == 'KekkaiActivation') {
      if (source == 'card_expired_retry_10m') {
        return '过期结界卡待收取 · 10分钟后重试';
      }
      return cleanRem.isNotEmpty ? '按结界卡剩余 $cleanRem 自动排程' : '按结界卡时长动态排程';
    }
    if (taskId == 'KekkaiUtilize') {
      if (source == 'foster_retry_10m') {
        return '暂未蹭到理想卡 · 10分钟后重试';
      }
      final cardInfo = (bestCardType.isNotEmpty && bestCardValue != null && bestCardValue > 0)
          ? '（最优$bestCardType $bestCardValue）'
          : '';
      if (cleanRem.isNotEmpty) {
        return '每6小时 · 寄养剩余 $cleanRem$cardInfo';
      }
      return '每6小时 · 寄养完成自动顺延$cardInfo';
    }
    return '';
  }

  /// Applies OAS-aligned Exploration -> RealmRaid yield when realm raid scrolls hit `scrolls_threshold`:
  /// defers Exploration by `scrolls_cd` (default 30m) and pulls enabled `RealmRaid` forward to run now.
  bool _applyExplorationScrollsYieldReceipt(
    Map<String, dynamic> r,
    String tid, {
    DateTime? now,
    Map<String, String>? latestExplorationRunByProfile,
    Map<String, DateTime>? latestFinishedByProfileTask,
  }) {
    if (tid != 'Exploration') return false;
    final st = '${r['status'] ?? ''}'.trim();
    if (st != 'finished' && st != 'done') return false;
    final runId = '${r['id'] ?? ''}'.trim();
    if (runId.isEmpty) return false;
    final stats = r['stats'] is Map ? Map<String, dynamic>.from(r['stats'] as Map) : const <String, dynamic>{};
    final rawReason = '${stats['reason'] ?? r['reason'] ?? ''}'.trim().toLowerCase();
    final source = '${stats['next_run_source'] ?? ''}'.trim();
    if (rawReason != 'exploration_scrolls_threshold' && source != 'exploration_scrolls_yield') {
      return false;
    }
    final profName = '${r['config'] ?? 'tomoe1'}'.trim();
    final p = profiles[profName] ?? (profName == 'tomoe1' ? currentProfileOrNull : null);
    if (p == null) return false;
    final latestExpId = latestExplorationRunByProfile?[p.name];
    if (latestExpId != null && latestExpId.isNotEmpty && latestExpId != runId) {
      return false;
    }
    final applyKey = '${p.name}:$tid:$runId';
    final cfg = p.configFor(tid, now: now);
    if (cfg.lastSyncedRunId == runId || appliedDynamicRunIds.contains(applyKey)) return false;

    final refNow = now ?? DateTime.now();
    final refTime = tryParseRunTimestamp(r['finished']) ?? refNow;
    final sec = (stats['next_run_seconds'] as num?)?.toInt();
    final target = tryParseOasxDateTime('${stats['recommended_next_run'] ?? ''}') ??
        refTime.add(Duration(seconds: (sec != null && sec > 0) ? sec : 1800));
    final triggerTask = '${stats['trigger_task'] ?? ''}'.trim().isNotEmpty
        ? '${stats['trigger_task']}'.trim()
        : 'RealmRaid';
    final cu = (stats['exp_scrolls_current'] as num?)?.toInt();
    final tot = (stats['exp_scrolls_total'] as num?)?.toInt();
    final ratioText = (cu != null && tot != null && tot > 0) ? ' $cu/$tot' : '';
    final expProg = formatExplorationProgress(stats);
    final progPrefix = expProg.isNotEmpty ? '$expProg · ' : '';

    cfg.nextRun = target;
    cfg.lastSyncedRunId = runId;
    appliedDynamicRunIds.add(applyKey);

    final rrCfg = p.configFor(triggerTask, now: refTime);
    final yieldStillActive = target.isAfter(refNow);
    final latestTriggerFinished = latestFinishedByProfileTask?['${p.name}:$triggerTask'];
    final alreadyTriggeredAfterYield =
        latestTriggerFinished != null && !latestTriggerFinished.isBefore(refTime);
    if (rrCfg.enabled) {
      cfg.scheduleHint = '${progPrefix}突破券$ratioText达上限让路 · 已提前${chineseTaskName(triggerTask)}';
      if (yieldStillActive && !alreadyTriggeredAfterYield && rrCfg.nextRun.isAfter(refTime)) {
        rrCfg.nextRun = refTime;
        rrCfg.scheduleHint = '探索突破券$ratioText满 · 优先清票';
      }
    } else {
      cfg.scheduleHint = '${progPrefix}突破券$ratioText达上限暂停（${chineseTaskName(triggerTask)}未启用）';
    }
    return true;
  }

  /// Applies server-side idle backoff (e.g. Delegation nothing_to_do, RealmRaid no ticket,
  /// RyouToppa no attackable target) so empty runs are not repeated on short fixed intervals.
  bool _applyIdleBackoffReceipt(Map<String, dynamic> r, String tid, {DateTime? now}) {
    if (tid.isEmpty) return false;
    final st = '${r['status'] ?? ''}'.trim();
    if (st != 'finished' && st != 'done') return false;
    final runId = '${r['id'] ?? ''}'.trim();
    if (runId.isEmpty) return false;
    final stats = r['stats'] is Map ? Map<String, dynamic>.from(r['stats'] as Map) : const <String, dynamic>{};
    final source = '${stats['next_run_source'] ?? ''}'.trim();
    if (!source.startsWith('backoff_')) return false;
    final target = tryParseOasxDateTime('${stats['recommended_next_run'] ?? ''}');
    if (target == null) return false;
    final profName = '${r['config'] ?? 'tomoe1'}'.trim();
    final p = profiles[profName] ?? (profName == 'tomoe1' ? currentProfileOrNull : null);
    if (p == null) return false;
    final applyKey = '${p.name}:$tid:$runId';
    final cfg = p.configFor(tid, now: now);
    if (cfg.lastSyncedRunId == runId || appliedDynamicRunIds.contains(applyKey)) return false;
    cfg.nextRun = target;
    const labels = {
      'backoff_delegation_idle_8h': '委派无事可做 · 8小时后再看',
      'backoff_realm_raid_no_ticket_3h': '突破券不足 · 3小时后再试',
      'backoff_ryou_no_target_2h': '寮突破暂无可攻击目标 · 2小时后再试',
      'backoff_game_exited_3m': '游戏闪退已重新拉起 · 3分钟后重试',
    };
    cfg.scheduleHint = labels[source] ?? '空跑退避 · 已顺延';
    cfg.lastSyncedRunId = runId;
    appliedDynamicRunIds.add(applyKey);
    return true;
  }

  /// Syncs dynamic `nextRun` for `KekkaiActivation` (by realm card duration) and `KekkaiUtilize` (6h foster timer)
  /// from finished run receipts reported by the control server.
  bool syncFromRunReceipts(Iterable<Map<String, dynamic>> runs, {DateTime? now}) {
    var changed = false;
    final latestExpTsByProfile = <String, DateTime>{};
    final latestExpRunByProfile = <String, String>{};
    final latestFinishedByProfileTask = <String, DateTime>{};
    for (final r in runs) {
      final st = '${r['status'] ?? ''}'.trim();
      if (st != 'finished' && st != 'done') continue;
      final tid = '${r['task'] ?? ''}'.trim();
      final runId = '${r['id'] ?? ''}'.trim();
      if (tid.isEmpty || runId.isEmpty) continue;
      final profName = '${r['config'] ?? 'tomoe1'}'.trim();
      final p = profiles[profName] ?? (profName == 'tomoe1' ? currentProfileOrNull : null);
      if (p == null) continue;
      final fin = tryParseRunTimestamp(r['finished']) ?? tryParseRunTimestamp(r['started']);
      if (fin != null) {
        final key = '${p.name}:$tid';
        final prev = latestFinishedByProfileTask[key];
        if (prev == null || fin.isAfter(prev)) {
          latestFinishedByProfileTask[key] = fin;
        }
        if (tid == 'Exploration') {
          final prevExp = latestExpTsByProfile[p.name];
          if (prevExp == null || fin.isAfter(prevExp)) {
            latestExpTsByProfile[p.name] = fin;
            latestExpRunByProfile[p.name] = runId;
          }
        }
      } else if (tid == 'Exploration' && !latestExpRunByProfile.containsKey(p.name)) {
        latestExpRunByProfile[p.name] = runId;
      }
    }
    for (final r in runs) {
      final tid = '${r['task'] ?? ''}'.trim();
      if (tid != 'KekkaiActivation' && tid != 'KekkaiUtilize') {
        if (_applyExplorationScrollsYieldReceipt(
          r,
          tid,
          now: now,
          latestExplorationRunByProfile: latestExpRunByProfile,
          latestFinishedByProfileTask: latestFinishedByProfileTask,
        )) {
          changed = true;
        }
        if (_applyIdleBackoffReceipt(r, tid, now: now)) changed = true;
        continue;
      }
      final st = '${r['status'] ?? ''}'.trim();
      if (st != 'finished' && st != 'done') continue;
      final runId = '${r['id'] ?? ''}'.trim();
      if (runId.isEmpty) continue;
      final profName = '${r['config'] ?? 'tomoe1'}'.trim();
      final p = profiles[profName] ?? (profName == 'tomoe1' ? currentProfileOrNull : null);
      if (p == null) continue;
      final applyKey = '${p.name}:$tid:$runId';
      final cfg = p.configFor(tid, now: now);
      if (cfg.lastSyncedRunId == runId || appliedDynamicRunIds.contains(applyKey)) continue;

      final stats = r['stats'] is Map ? Map<String, dynamic>.from(r['stats'] as Map) : const <String, dynamic>{};
      final refTime = tryParseRunTimestamp(r['finished']) ?? (now ?? DateTime.now());

      Duration? remDur;
      String remText = '';
      String source = '${stats['next_run_source'] ?? ''}'.trim();
      if (tid == 'KekkaiActivation') {
        final sec = (stats['ka_card_res_seconds'] as num?)?.toInt() ??
            (stats['next_run_seconds'] as num?)?.toInt();
        if (sec != null && sec > 0) {
          remDur = Duration(seconds: sec);
          remText = '${stats['ka_card_res_time'] ?? ''}'.trim();
          if (remText.isEmpty && source != 'card_expired_retry_10m') {
            remText = formatHmsDuration(remDur);
          }
        } else {
          final parsed = parseHmsDuration('${stats['ka_card_res_time'] ?? ''}');
          if (parsed != null) {
            remDur = parsed;
            remText = '${stats['ka_card_res_time'] ?? ''}'.trim();
          }
        }
        final reason = '${stats['reason'] ?? stats['ku_stop'] ?? ''}'.trim().toLowerCase();
        if (remDur == null && reason == 'card_expired_uncollected') {
          remDur = const Duration(minutes: 10);
          if (source.isEmpty) source = 'card_expired_retry_10m';
        }
        if (source.isEmpty) source = 'card_remaining_time';
      } else {
        final sec = (stats['ku_res_seconds'] as num?)?.toInt() ??
            (stats['next_run_seconds'] as num?)?.toInt();
        if (sec != null && sec > 0) {
          remDur = Duration(seconds: sec);
          remText = '${stats['ku_res_time'] ?? stats['ku_foster_timer'] ?? ''}'.trim();
          if (remText.isEmpty) remText = formatHmsDuration(remDur);
        } else {
          final rawTimer = '${stats['ku_res_time'] ?? stats['ku_foster_timer'] ?? ''}'.trim();
          final parsed = parseHmsDuration(rawTimer);
          if (parsed != null) {
            remDur = parsed;
            remText = rawTimer;
          }
        }
        final reason = '${stats['reason'] ?? stats['ku_stop'] ?? ''}'.trim().toLowerCase();
        if (remDur == null) {
          if (reason == 'hung' || stats['ku_placed_verified'] == true) {
            remDur = const Duration(hours: 6);
            remText = '06:00:00';
            if (source.isEmpty) source = 'foster_default_6h';
          } else if (const ['utilize_failed', 'no_cards', 'enter_failed'].contains(reason)) {
            remDur = const Duration(minutes: 10);
            remText = '00:10:00';
            if (source.isEmpty) source = 'foster_retry_10m';
          }
        }
        if (source.isEmpty) source = 'foster_res_time';
      }

      DateTime? target = tryParseOasxDateTime('${stats['recommended_next_run'] ?? ''}');
      if (target == null && remDur != null) {
        target = refTime.add(remDur);
      }
      if (target == null) continue;

      cfg.nextRun = target;
      if (tid == 'KekkaiActivation' && !cfg.customServerUpdate) {
        cfg.serverUpdate = '';
      }
      cfg.scheduleHint = _buildDynamicHint(
        tid,
        remainingText: remText,
        source: source,
        bestCardType: '${stats['ku_best_card_type'] ?? ''}',
        bestCardValue: (stats['ku_best_card_value'] as num?)?.toInt(),
      );
      cfg.lastSyncedRunId = runId;
      appliedDynamicRunIds.add(applyKey);
      changed = true;
    }
    if (changed) {
      unawaited(persist());
      notifyListeners();
    }
    return changed;
  }

  void ensureCatalogTasks(Iterable<Map<String, dynamic>> catalog) {
    var changed = false;
    final now = DateTime.now();
    for (final profile in profiles.values) {
      for (final row in catalog) {
        final id = '${row['task'] ?? ''}'.trim();
        if (id.isEmpty || id == 'GlobalGame') continue;
        if (!profile.tasks.containsKey(id)) {
          profile.tasks[id] = TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: profile.name == activeProfile);
          changed = true;
        }
      }
    }
    if (changed) notifyListeners();
  }

  /// Syncs locally detected emulator instances into the scheduler and auto-prunes
  /// legacy hardcoded `tomoe1`/`tomoe2` ghost profiles from older versions when they
  /// do not exist on this PC.
  bool syncDetectedProfiles(
    Iterable<String> detectedProfiles, {
    Set<String> keepProfiles = const <String>{},
    String? preferredActive,
  }) {
    final detected = <String>[];
    for (final raw in detectedProfiles) {
      final clean = raw.trim();
      if (clean.isNotEmpty && !detected.contains(clean)) detected.add(clean);
    }
    if (detected.isEmpty) return false;

    var changed = false;
    final now = DateTime.now();
    for (final prof in detected) {
      if (!profiles.containsKey(prof)) {
        profiles[prof] = ScriptProfileSchedule.seed(
          prof,
          now: now,
          defaultProfile: profiles.isEmpty,
        );
        changed = true;
      }
    }

    final detectedSet = detected.toSet();
    final staleLegacy = <String>[];
    for (final legacy in legacySeedProfileNames) {
      final existing = profiles[legacy];
      if (existing == null) continue;
      if (detectedSet.contains(legacy)) continue;
      if (keepProfiles.contains(legacy)) continue;
      if (existing.powerEnabled || activeDispatches.containsKey(legacy)) continue;
      staleLegacy.add(legacy);
    }
    if (staleLegacy.isNotEmpty) {
      for (final name in staleLegacy) {
        profiles.remove(name);
        priorityJumpTask.remove(name);
        retryCooldownUntil.remove(name);
        lastDispatchNotice.remove(name);
      }
      for (final f in flows) {
        if (f.profiles.any(staleLegacy.contains)) {
          f.profiles = f.profiles.where((p) => !staleLegacy.contains(p)).toList();
        }
      }
      changed = true;
    }

    final activeValid = activeProfile.isNotEmpty &&
        profiles.containsKey(activeProfile) &&
        (detectedSet.contains(activeProfile) ||
            keepProfiles.contains(activeProfile) ||
            activeDispatches.containsKey(activeProfile) ||
            (profiles[activeProfile]?.powerEnabled ?? false));
    if (!activeValid) {
      final pref = preferredActive?.trim() ?? '';
      final nextActive = (pref.isNotEmpty && profiles.containsKey(pref)) ? pref : detected.first;
      if (activeProfile != nextActive) {
        activeProfile = nextActive;
        changed = true;
      }
    }

    if (changed) {
      unawaited(persist());
      notifyListeners();
    }
    return changed;
  }

  void selectProfile(String name) {
    if (!profiles.containsKey(name) || activeProfile == name) return;
    activeProfile = name;
    unawaited(persist());
    notifyListeners();
  }

  bool addProfile(String name, {String? copyFrom, String? scheduleRule}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || profiles.containsKey(trimmed)) return false;
    final src = copyFrom != null ? profiles[copyFrom] : null;
    final resolvedRule = const ['filter', 'priority', 'fifo'].contains(scheduleRule)
        ? scheduleRule!
        : (src?.scheduleRule ?? 'filter');
    if (src != null) {
      profiles[trimmed] = ScriptProfileSchedule(
        name: trimmed,
        powerEnabled: false,
        scheduleRule: resolvedRule,
        tasks: {for (final e in src.tasks.entries) e.key: e.value.copy()},
      );
    } else {
      final seeded = ScriptProfileSchedule.seed(trimmed);
      seeded.scheduleRule = resolvedRule;
      profiles[trimmed] = seeded;
    }
    activeProfile = trimmed;
    unawaited(persist());
    notifyListeners();
    return true;
  }

  bool renameProfile(String oldName, String newName, {String? scheduleRule}) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || !profiles.containsKey(oldName)) return false;
    if (trimmed != oldName && profiles.containsKey(trimmed)) return false;
    final existing = profiles[oldName]!;
    if (const ['filter', 'priority', 'fifo'].contains(scheduleRule)) {
      existing.scheduleRule = scheduleRule!;
    }
    if (trimmed != oldName) {
      final reordered = <String, ScriptProfileSchedule>{};
      for (final entry in profiles.entries) {
        if (entry.key == oldName) {
          existing.name = trimmed;
          reordered[trimmed] = existing;
        } else {
          reordered[entry.key] = entry.value;
        }
      }
      profiles
        ..clear()
        ..addAll(reordered);
      if (activeProfile == oldName) {
        activeProfile = trimmed;
      }
      final activeRec = activeDispatches.remove(oldName);
      if (activeRec != null) {
        activeDispatches[trimmed] = ScheduledRunRecord(
          profileName: trimmed,
          taskId: activeRec.taskId,
          runId: activeRec.runId,
          startedAt: activeRec.startedAt,
          oneShot: activeRec.oneShot,
        );
      }
      final jump = priorityJumpTask.remove(oldName);
      if (jump != null) priorityJumpTask[trimmed] = jump;
      final cd = retryCooldownUntil.remove(oldName);
      if (cd != null) retryCooldownUntil[trimmed] = cd;
      final note = lastDispatchNotice.remove(oldName);
      if (note != null) lastDispatchNotice[trimmed] = note;
      for (final f in flows) {
        if (f.profiles.contains(oldName)) {
          f.profiles = [for (final p in f.profiles) p == oldName ? trimmed : p];
        }
      }
    }
    unawaited(persist());
    notifyListeners();
    return true;
  }

  bool deleteProfile(String name) {
    if (!profiles.containsKey(name)) return false;
    profiles.remove(name);
    activeDispatches.remove(name);
    priorityJumpTask.remove(name);
    retryCooldownUntil.remove(name);
    lastDispatchNotice.remove(name);
    for (final f in flows) {
      if (f.profiles.contains(name)) {
        f.profiles = f.profiles.where((p) => p != name).toList();
      }
    }
    if (activeProfile == name || !profiles.containsKey(activeProfile)) {
      activeProfile = profiles.isNotEmpty ? profiles.keys.first : '';
    }
    unawaited(persist());
    notifyListeners();
    return true;
  }

  void setPower(String profileName, bool enabled) {
    final p = profiles[profileName];
    if (p == null) return;
    p.powerEnabled = enabled;
    retryCooldownUntil.remove(profileName);
    if (!enabled) {
      priorityJumpTask.remove(profileName);
    }
    unawaited(persist());
    notifyListeners();
  }

  void stopAllPower() {
    var changed = false;
    for (final p in profiles.values) {
      if (p.powerEnabled) {
        p.powerEnabled = false;
        changed = true;
      }
    }
    if (activeDispatches.isNotEmpty || priorityJumpTask.isNotEmpty || retryCooldownUntil.isNotEmpty) {
      activeDispatches.clear();
      priorityJumpTask.clear();
      retryCooldownUntil.clear();
      changed = true;
    }
    if (changed) {
      unawaited(persist());
      notifyListeners();
    }
  }

  void setScheduleRule(String rule) {
    final p = currentProfileOrNull;
    if (p == null || !const ['filter', 'priority', 'fifo'].contains(rule)) return;
    p.scheduleRule = rule;
    unawaited(persist());
    notifyListeners();
  }

  void setTaskEnabled(String taskId, bool enabled, {String? profileName}) {
    final p = profiles[profileName ?? activeProfile] ?? currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId);
    cfg.enabled = enabled;
    unawaited(persist());
    notifyListeners();
  }

  void setGroupEnabled(Iterable<String> taskIds, bool enabled) {
    final p = currentProfileOrNull;
    if (p == null) return;
    for (final id in taskIds) {
      p.configFor(id).enabled = enabled;
    }
    unawaited(persist());
    notifyListeners();
  }

  void updateTaskConfig(String taskId, TaskScheduleConfig updated) {
    final p = currentProfileOrNull;
    if (p == null) return;
    final copy = updated.copy();
    copy.customServerUpdate = copy.serverUpdate.trim().isNotEmpty;
    p.tasks[taskId] = copy;
    unawaited(persist());
    notifyListeners();
  }

  /// OASX ⚡ 立即执行: enables the task and sets `nextRun` to `now` so it enters `队列中`.
  void quickRunTask(String taskId, {String? profileName, DateTime? now}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return;
    final ref = now ?? DateTime.now();
    final cfg = p.configFor(taskId, now: ref);
    cfg.enabled = true;
    cfg.nextRun = ref.subtract(const Duration(seconds: 1));
    unawaited(persist());
    notifyListeners();
  }

  /// OASX 🕒 立即等待: advances `nextRun` by the task's `successInterval` / `serverUpdate`.
  void quickWaitTask(String taskId, {String? profileName, DateTime? now}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId, now: now);
    cfg.enabled = true;
    cfg.nextRun = cfg.computeNextWaitTime(from: now);
    if (priorityJumpTask[p.name] == taskId) {
      priorityJumpTask.remove(p.name);
    }
    unawaited(persist());
    notifyListeners();
  }

  void setTaskNextRun(String taskId, DateTime nextRun, {String? profileName}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId);
    cfg.nextRun = nextRun;
    unawaited(persist());
    notifyListeners();
  }

  /// Pulls all enabled executable tasks in the profile immediately into `队列中` (`nextRun <= now`).
  int bulkQuickRunAll({String? profileName, DateTime? now}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return 0;
    final base = now ?? DateTime.now();
    final enabledConfigs = p.tasks.values
        .where((cfg) => cfg.enabled && cfg.taskId != 'Script' && cfg.taskId != 'GlobalGame')
        .toList();
    if (enabledConfigs.isEmpty) return 0;
    final total = enabledConfigs.length;
    for (var i = 0; i < total; i++) {
      enabledConfigs[i].nextRun = base.subtract(Duration(seconds: total - i));
    }
    unawaited(persist());
    notifyListeners();
    return total;
  }

  /// OASX 全部立即等待: pushes all currently due enabled tasks to their next waiting cycle.
  int bulkQuickWaitAll({String? profileName, DateTime? now}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return 0;
    final base = now ?? DateTime.now();
    var count = 0;
    for (final cfg in p.tasks.values) {
      if (cfg.enabled && cfg.taskId != 'Script' && cfg.taskId != 'GlobalGame' && !cfg.nextRun.isAfter(base)) {
        cfg.nextRun = cfg.computeNextWaitTime(from: base);
        count++;
      }
    }
    priorityJumpTask.remove(p.name);
    if (count > 0) {
      unawaited(persist());
      notifyListeners();
    }
    return count;
  }

  void dismissFailedRun(String runId) {
    final p = currentProfileOrNull;
    if (p == null) return;
    p.dismissedFailedRunIds.add(runId);
    unawaited(persist());
    notifyListeners();
  }

  /// Applies a flow preset into the profile's OASX queue in strict step order (`nextRun <= now`).
  bool applyFlowToProfile(FlowPresetModel flow, {String? profileName, bool runNow = true, DateTime? now}) {
    final p = (profileName != null ? profiles[profileName] : null) ?? currentProfileOrNull;
    if (p == null) return false;
    final base = now ?? DateTime.now();
    final executable = flow.tasks.where((id) => id != 'Script' && id != 'GlobalGame').toList();
    final total = executable.length;
    for (var i = 0; i < total; i++) {
      final id = executable[i];
      final cfg = p.configFor(id, now: base);
      cfg.enabled = true;
      if (runNow) {
        cfg.nextRun = base.subtract(Duration(seconds: total - i));
      }
    }
    unawaited(persist());
    notifyListeners();
    return true;
  }

  void recordDispatchedRun(
    String profileName,
    String taskId,
    String runId, {
    bool oneShot = false,
    DateTime? now,
  }) {
    activeDispatches[profileName] = ScheduledRunRecord(
      profileName: profileName,
      taskId: taskId,
      runId: runId,
      startedAt: now ?? DateTime.now(),
      oneShot: oneShot,
    );
    if (priorityJumpTask[profileName] == taskId) {
      priorityJumpTask.remove(profileName);
    }
    retryCooldownUntil.remove(profileName);
    lastDispatchNotice[profileName] = '正在执行：${chineseTaskName(taskId)}';
    notifyListeners();
  }

  void clearActiveDispatch(String profileName, {String? notice}) {
    final removed = activeDispatches.remove(profileName) != null;
    final removedJump = priorityJumpTask.remove(profileName) != null;
    if (notice != null) {
      lastDispatchNotice[profileName] = notice;
    }
    if (removed || removedJump || notice != null) {
      notifyListeners();
    }
  }

  void queuePriorityJump(String profileName, String taskId) {
    priorityJumpTask[profileName] = taskId;
    lastDispatchNotice[profileName] = '已插队：${chineseTaskName(taskId)}（当前任务完成后优先执行）';
    notifyListeners();
  }

  void setDispatchCooldown(String profileName, Duration duration, {String? notice, DateTime? now}) {
    retryCooldownUntil[profileName] = (now ?? DateTime.now()).add(duration);
    if (notice != null && notice.isNotEmpty) {
      lastDispatchNotice[profileName] = notice;
    }
    notifyListeners();
  }

  bool isInCooldown(String profileName, {DateTime? now}) {
    final until = retryCooldownUntil[profileName];
    if (until == null) return false;
    return until.isAfter(now ?? DateTime.now());
  }

  /// Reconciles tracked scheduler-dispatched runs with live backend run statuses.
  /// Automatically advances `nextRun` on completion/error and pauses power if stopped.
  List<String> reconcileWithRuns(Iterable<Map<String, dynamic>> runs, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    syncFromRunReceipts(runs, now: ref);

    final byId = <String, Map<String, dynamic>>{};
    for (final r in runs) {
      final rid = '${r['id'] ?? ''}'.trim();
      if (rid.isNotEmpty) byId[rid] = r;
    }

    final settledProfiles = <String>[];
    var changed = false;
    for (final entry in activeDispatches.entries.toList()) {
      final prof = entry.key;
      final tracked = entry.value;
      final r = tracked.runId.isEmpty ? null : byId[tracked.runId];
      if (r == null) {
        if (ref.difference(tracked.startedAt) > const Duration(seconds: 25)) {
          activeDispatches.remove(prof);
          final p = profiles[prof];
          if (p != null && p.powerEnabled) {
            p.powerEnabled = false;
          }
          lastDispatchNotice[prof] = '运行状态已重置，调度已安全暂停';
          settledProfiles.add(prof);
          changed = true;
        }
        continue;
      }
      final st = '${r['status'] ?? ''}'.trim().toLowerCase();
      if (st == 'running' || st == 'stopping') continue;

      activeDispatches.remove(prof);
      settledProfiles.add(prof);
      changed = true;

      final p = profiles[prof];
      if (p == null) continue;
      final cfg = p.configFor(tracked.taskId, now: ref);
      if (st == 'done' || st == 'finished') {
        final stats = r['stats'] is Map ? Map<String, dynamic>.from(r['stats'] as Map) : const <String, dynamic>{};
        final rawReason = '${stats['reason'] ?? r['reason'] ?? ''}'.trim();
        final lowReason = rawReason.toLowerCase();
        const benignNoCompletionReasons = {
          'wanted_unrevealed_mystery',
          'already_done',
          'already_bought',
          'not_open',
          'nothing_to_do',
          'nothing_to_claim',
          'kirin_already_defeated',
          'no_target',
          'no_actionable_target_left',
          'no_attackable_targets',
          'ryou_no_attackable_targets',
          'ryou_tickets_exhausted',
          'ticket_insufficient',
          'ticket_exhausted',
          'realm_raid_zero_tickets',
          'account_blocked',
          'target_checked_returned',
          'courtyard_drained',
          'hero_test_tickets_exhausted',
          'hero_test_level_max',
          'secret_already_cleared',
        };
        final explicitIncomplete = stats['task_completed'] == false &&
            (!benignNoCompletionReasons.contains(lowReason) || tracked.taskId == 'Exploration');
        final explorationTargetShort = tracked.taskId == 'Exploration' &&
            (isExplorationTargetShort(stats, rawReason) ||
                lowReason == 'battle_settled' ||
                lowReason == 'no_actionable_target_left');
        final hasFreshDynamic = cfg.lastSyncedRunId == tracked.runId && cfg.nextRun.isAfter(ref);
        final missingKekkaiDuration = tracked.taskId == 'KekkaiActivation' &&
            rawReason == 'already_activated' &&
            !hasFreshDynamic;
        final isScrollsYield = tracked.taskId == 'Exploration' &&
            lowReason == 'exploration_scrolls_threshold';
        final incomplete = isUnconfirmedOrFailureReason(rawReason) ||
            explicitIncomplete ||
            explorationTargetShort ||
            missingKekkaiDuration;
        final expProg = tracked.taskId == 'Exploration' ? formatExplorationProgress(stats) : '';
        if (!hasFreshDynamic &&
            tracked.taskId != 'KekkaiActivation' &&
            tracked.taskId != 'KekkaiUtilize' &&
            cfg.scheduleHint.isNotEmpty) {
          cfg.scheduleHint = '';
        }
        if (missingKekkaiDuration) {
          cfg.scheduleHint = '未读到结界卡剩余时长 · 稍后复查';
        }
        if (incomplete) {
          if (!hasFreshDynamic) {
            final endedAt = tryParseRunTimestamp(r['finished']) ?? tryParseRunTimestamp(r['started']) ?? ref;
            cfg.nextRun = endedAt.add(parseOasxTimeDelta(cfg.failureInterval, fallback: const Duration(minutes: 30)));
          }
          if (isScrollsYield) {
            final triggerTask = '${stats['trigger_task'] ?? ''}'.trim().isNotEmpty
                ? '${stats['trigger_task']}'.trim()
                : 'RealmRaid';
            final triggerEnabled = p.configFor(triggerTask, now: ref).enabled;
            final progPrefix = expProg.isNotEmpty ? '$expProg，' : '';
            lastDispatchNotice[prof] = triggerEnabled
                ? '${chineseTaskName(tracked.taskId)} 暂停让路（$progPrefix突破券已满，已优先排入${chineseTaskName(triggerTask)}），下次 ${formatOasxShortNextTime(cfg.nextRun, now: ref)}'
                : '${chineseTaskName(tracked.taskId)} 未完成（$progPrefix突破券已达上限，${chineseTaskName(triggerTask)}未启用），下次重试 ${formatOasxShortNextTime(cfg.nextRun, now: ref)}';
          } else {
            final cnReason = missingKekkaiDuration
                ? '未读到结界卡剩余时长'
                : (explorationTargetShort && lowReason == 'exploration_limit_reached'
                    ? '未打满目标只数'
                    : terminalReasonLabel(rawReason));
            final parts = <String>[
              if (expProg.isNotEmpty) expProg,
              if (cnReason.isNotEmpty) cnReason,
            ];
            lastDispatchNotice[prof] =
                '${chineseTaskName(tracked.taskId)} 未完成${parts.isNotEmpty ? '（${parts.join(' · ')}）' : ''}，下次重试 ${formatOasxShortNextTime(cfg.nextRun, now: ref)}';
          }
        } else {
          if (!hasFreshDynamic) {
            cfg.nextRun = cfg.computeNextWaitTime(from: ref);
          }
          final doneProg = expProg.isNotEmpty ? '（$expProg）' : '';
          lastDispatchNotice[prof] =
              '${chineseTaskName(tracked.taskId)} 已完成$doneProg，下次 ${formatOasxShortNextTime(cfg.nextRun, now: ref)}';
        }
      } else if (st == 'stopped') {
        p.powerEnabled = false;
        priorityJumpTask.remove(prof);
        lastDispatchNotice[prof] = '${chineseTaskName(tracked.taskId)} 已停止，自动调度已暂停';
      } else {
        final failedAt = tryParseRunTimestamp(r['finished']) ?? tryParseRunTimestamp(r['started']) ?? ref;
        cfg.nextRun = failedAt.add(parseOasxTimeDelta(cfg.failureInterval, fallback: const Duration(minutes: 30)));
        lastDispatchNotice[prof] = '${chineseTaskName(tracked.taskId)} 执行异常，已推迟等待重试';
      }
    }

    if (changed) {
      unawaited(persist());
      notifyListeners();
    }
    return settledProfiles;
  }

  /// Checks enabled daily timers and queues linked flows for profiles whose scheduler power is ON.
  List<String> evaluateDueTimers({DateTime? now}) {
    final ref = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final hhmmNow = '${two(ref.hour)}:${two(ref.minute)}';
    final dayKey = '${ref.year}-${two(ref.month)}-${two(ref.day)}';
    final triggered = <String>[];

    for (final t in timers) {
      if (!t.enabled || t.hhmm != hhmmNow) continue;
      final fireKey = '$dayKey:${t.id}:${t.hhmm}';
      if (_firedTimerKeys.contains(fireKey)) continue;
      final flow = flows.where((f) => f.id == t.flowId).firstOrNull;
      if (flow == null || flow.tasks.isEmpty) continue;

      final candidates = flow.profiles.isNotEmpty
          ? flow.profiles
          : (activeProfile.isNotEmpty ? [activeProfile] : const <String>[]);
      final armedTargets = candidates
          .where((prof) => profiles[prof]?.powerEnabled == true)
          .toList();
      if (armedTargets.isEmpty) continue;

      for (final prof in armedTargets) {
        applyFlowToProfile(flow, profileName: prof, runNow: true, now: ref);
        lastDispatchNotice[prof] = '定时「${t.name}」已触发，排入「${flow.name}」';
      }
      _firedTimerKeys.add(fireKey);
      triggered.add(t.id);
    }
    if (triggered.isNotEmpty) {
      notifyListeners();
    }
    return triggered;
  }

  /// Picks the next due supported task for an active (powered-on) profile.
  TaskScheduleConfig? pickNextDueTask(
    String profileName, {
    Map<String, dynamic>? status,
    Map<String, dynamic>? currentGoal,
    Map<String, Map<String, dynamic>>? windowGoals,
    Map<String, dynamic>? loop,
    bool Function(String taskId)? isSupported,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final p = profiles[profileName];
    if (p == null || !p.powerEnabled) return null;
    if (activeDispatches.containsKey(profileName)) return null;
    if (isInCooldown(profileName, now: ref)) return null;

    final snap = snapshotFor(
      profileName: profileName,
      status: status,
      currentGoal: currentGoal,
      windowGoals: windowGoals,
      loop: loop,
      now: ref,
    );
    if (snap.runningTask != null) return null;

    final jumpId = priorityJumpTask[profileName];
    if (jumpId != null &&
        jumpId.isNotEmpty &&
        jumpId != 'Script' &&
        jumpId != 'GlobalGame' &&
        (isSupported == null || isSupported(jumpId))) {
      return p.configFor(jumpId, now: ref);
    }

    for (final row in snap.pendingTasks) {
      if (row.taskId == 'Script' || row.taskId == 'GlobalGame') continue;
      if (isSupported != null && !isSupported(row.taskId)) continue;
      return p.configFor(row.taskId, now: ref);
    }
    return null;
  }

  void upsertFlow(FlowPresetModel flow) {
    deletedFlowIds.remove(flow.id);
    final idx = flows.indexWhere((f) => f.id == flow.id);
    if (idx >= 0) {
      flows[idx] = flow;
    } else {
      flows.insert(0, flow);
    }
    unawaited(persist());
    notifyListeners();
  }

  void rebindFlowId(String oldId, String newId) {
    if (oldId.isEmpty || newId.isEmpty || oldId == newId) return;
    final idx = flows.indexWhere((f) => f.id == oldId);
    if (idx >= 0) {
      if (flows.any((f) => f.id == newId)) {
        // Avoid colliding with an already existing flow with the target ID.
        return;
      }
      flows[idx].id = newId;
      deletedFlowIds.remove(newId);
      for (final t in timers) {
        if (t.flowId == oldId) t.flowId = newId;
      }
      unawaited(persist());
      notifyListeners();
    } else if (deletedFlowIds.contains(oldId)) {
      deletedFlowIds.add(newId);
      unawaited(persist());
    }
  }

  ({FlowPresetModel? flow, int index, List<TimerEntryModel> removedTimers}) deleteFlow(String flowId) {
    final idx = flows.indexWhere((f) => f.id == flowId);
    final removedFlow = idx >= 0 ? flows.removeAt(idx) : null;
    final removedTimers = timers.where((t) => t.flowId == flowId).toList();
    timers.removeWhere((t) => t.flowId == flowId);
    deletedFlowIds.add(flowId);
    for (final t in removedTimers) {
      deletedTimerIds.add(t.id);
    }
    unawaited(persist());
    notifyListeners();
    return (flow: removedFlow, index: idx, removedTimers: removedTimers);
  }

  void restoreDeletedFlow(
    FlowPresetModel flow, {
    int index = 0,
    List<TimerEntryModel> removedTimers = const [],
  }) {
    deletedFlowIds.remove(flow.id);
    if (!flows.any((f) => f.id == flow.id)) {
      final target = index.clamp(0, flows.length);
      flows.insert(target, flow);
    }
    for (final t in removedTimers) {
      deletedTimerIds.remove(t.id);
      if (!timers.any((existing) => existing.id == t.id)) {
        timers.add(t);
      }
    }
    unawaited(persist());
    notifyListeners();
  }

  void restoreDefaultFlows() {
    for (final preset in defaultFlowPresets()) {
      deletedFlowIds.remove(preset.id);
      if (!flows.any((f) => f.id == preset.id)) {
        flows.add(preset);
      }
    }
    unawaited(persist());
    notifyListeners();
  }

  void upsertTimer(TimerEntryModel timer) {
    deletedTimerIds.remove(timer.id);
    final idx = timers.indexWhere((t) => t.id == timer.id);
    if (idx >= 0) {
      timers[idx] = timer;
    } else {
      timers.add(timer);
    }
    unawaited(persist());
    notifyListeners();
  }

  void toggleTimer(String timerId, bool enabled) {
    final idx = timers.indexWhere((t) => t.id == timerId);
    if (idx < 0) return;
    timers[idx].enabled = enabled;
    unawaited(persist());
    notifyListeners();
  }

  void deleteTimer(String timerId) {
    timers.removeWhere((t) => t.id == timerId);
    deletedTimerIds.add(timerId);
    unawaited(persist());
    notifyListeners();
  }

  int _filterIndex(String taskId) {
    final idx = kOasxDefaultFilterOrder.indexOf(taskId);
    return idx >= 0 ? idx : 999;
  }

  List<TaskScheduleConfig> _sortPending(List<TaskScheduleConfig> list, String rule) {
    final copy = [...list];
    switch (rule) {
      case 'fifo':
        copy.sort((a, b) => a.nextRun.compareTo(b.nextRun));
      case 'priority':
        copy.sort((a, b) {
          final p = a.priority.compareTo(b.priority);
          return p != 0 ? p : a.nextRun.compareTo(b.nextRun);
        });
      default: // filter
        copy.sort((a, b) {
          final f = _filterIndex(a.taskId).compareTo(_filterIndex(b.taskId));
          return f != 0 ? f : a.nextRun.compareTo(b.nextRun);
        });
    }
    return copy;
  }

  /// Builds the live OASX overview snapshot (Running / Pending / Waiting / Failed + Current & Next task).
  OasxOverviewSnapshot snapshotFor({
    String? profileName,
    Map<String, dynamic>? status,
    Map<String, dynamic>? currentGoal,
    Map<String, Map<String, dynamic>>? windowGoals,
    Map<String, dynamic>? loop,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final p = profiles[profileName ?? activeProfile] ?? currentProfileOrNull;
    if (p == null) {
      return const OasxOverviewSnapshot(
        profileName: '未配置实例',
        powerEnabled: false,
        stateLabel: '未配置',
        stateTone: 'idle',
        runningTask: null,
        pendingTasks: <OasxTaskRowData>[],
        waitingTasks: <OasxTaskRowData>[],
        failedTasks: <OasxFailedRowData>[],
        currentTaskText: '暂无运行任务',
        nextTaskText: '暂无任务',
        nextTaskIsPending: false,
      );
    }
    final isPrimary = p.name == activeProfile;
    final runs = (status?['runs'] as List? ?? const []).whereType<Map>().toList();

    // 1. Detect live running task for this profile.
    OasxTaskRowData? running;
    for (final r in runs) {
      final cfg = '${r['config'] ?? ''}'.trim();
      if ((cfg == p.name || (isPrimary && cfg.isEmpty)) &&
          const ['running', 'stopping'].contains('${r['status'] ?? ''}')) {
        final tid = '${r['task'] ?? ''}';
        running = OasxTaskRowData(
          taskId: tid,
          chineseName: '${r['name'] ?? chineseTaskName(tid)}',
          group: chineseTaskGroup(tid),
          bucket: OasxBucketType.running,
          subtitle: r['status'] == 'stopping' ? '正在停止…' : '正在执行 · 已动作 ${(r['stats'] as Map?)?['actions'] ?? 0} 次',
        );
        break;
      }
    }
    if (running == null) {
      final tracked = activeDispatches[p.name];
      if (tracked != null) {
        running = OasxTaskRowData(
          taskId: tracked.taskId,
          chineseName: chineseTaskName(tracked.taskId),
          group: chineseTaskGroup(tracked.taskId),
          bucket: OasxBucketType.running,
          subtitle: '调度器已派发 · 正在启动…',
        );
      }
    }
    final profileGoal = windowGoals?[p.name] ??
        ((currentGoal != null &&
                ('${currentGoal['config'] ?? ''}'.trim() == p.name ||
                    (isPrimary && '${currentGoal['config'] ?? ''}'.trim().isEmpty)))
            ? currentGoal
            : null);
    final goalSteps = (profileGoal?['steps'] as List? ?? const []).map((e) => '$e').toList();
    final goalIdx = (profileGoal?['index'] as num?)?.toInt() ?? 0;
    final goalState = '${profileGoal?['state'] ?? ''}';
    if (running == null &&
        profileGoal != null &&
        const ['running', 'dispatching', 'pausing'].contains(goalState) &&
        goalIdx >= 0 &&
        goalIdx < goalSteps.length) {
      final tid = goalSteps[goalIdx];
      running = OasxTaskRowData(
        taskId: tid,
        chineseName: chineseTaskName(tid),
        group: chineseTaskGroup(tid),
        bucket: OasxBucketType.running,
        subtitle: '目标执行中 (${goalIdx + 1}/${goalSteps.length})',
      );
    }
    if (running == null && p.name == 'tomoe1' && '${loop?['state'] ?? ''}' == 'running') {
      running = const OasxTaskRowData(
        taskId: 'RyouToppa',
        chineseName: '结界突破循环',
        group: '阴阳寮',
        bucket: OasxBucketType.running,
        subtitle: '实机专用循环运行中',
      );
    }

    // 2. Partition enabled scheduled tasks into Pending (<= now) and Waiting (> now).
    final rawPending = <TaskScheduleConfig>[];
    final rawWaiting = <TaskScheduleConfig>[];
    for (final cfg in p.tasks.values) {
      if (!cfg.enabled) continue;
      if (cfg.taskId == 'Script' || cfg.taskId == 'GlobalGame') continue;
      if (running != null && cfg.taskId == running.taskId) continue;
      if (!cfg.nextRun.isAfter(ref)) {
        rawPending.add(cfg);
      } else {
        rawWaiting.add(cfg);
      }
    }
    final sortedPending = _sortPending(rawPending, p.scheduleRule);
    final jumpId = priorityJumpTask[p.name];
    if (jumpId != null && jumpId.isNotEmpty) {
      final jumpIdx = sortedPending.indexWhere((c) => c.taskId == jumpId);
      if (jumpIdx > 0) {
        final item = sortedPending.removeAt(jumpIdx);
        sortedPending.insert(0, item);
      }
    }
    rawWaiting.sort((a, b) => a.nextRun.compareTo(b.nextRun));

    final pendingRows = <OasxTaskRowData>[
      for (final cfg in sortedPending)
        OasxTaskRowData(
          taskId: cfg.taskId,
          chineseName: chineseTaskName(cfg.taskId),
          group: chineseTaskGroup(cfg.taskId),
          bucket: OasxBucketType.pending,
          nextRun: cfg.nextRun,
          priority: cfg.priority,
          subtitle: jumpId == cfg.taskId
              ? '优先插队 · 当前任务结束后立即执行'
              : '队列中 · 优先级 ${cfg.priority} · 计划 ${formatOasxDateTime(cfg.nextRun)}',
          dynamicHint: jumpId == cfg.taskId ? '已设为下一项优先执行' : cfg.scheduleHint,
        ),
    ];

    final waitingRows = <OasxTaskRowData>[
      for (final cfg in rawWaiting)
        OasxTaskRowData(
          taskId: cfg.taskId,
          chineseName: chineseTaskName(cfg.taskId),
          group: chineseTaskGroup(cfg.taskId),
          bucket: OasxBucketType.waiting,
          nextRun: cfg.nextRun,
          priority: cfg.priority,
          subtitle: formatOasxDateTime(cfg.nextRun),
          dynamicHint: cfg.scheduleHint,
        ),
    ];

    // 3. Collect failed tasks (latest run per task if status == error/blocked and not dismissed).
    final failedRows = <OasxFailedRowData>[];
    final seenFailedTasks = <String>{};
    for (final r in runs) {
      final cfg = '${r['config'] ?? ''}'.trim();
      if (cfg != p.name && !(isPrimary && cfg.isEmpty)) continue;
      final tid = '${r['task'] ?? ''}';
      if (tid.isEmpty || seenFailedTasks.contains(tid)) continue;
      seenFailedTasks.add(tid);
      final st = '${r['status'] ?? ''}';
      final rid = '${r['id'] ?? tid}';
      if (const ['error', 'blocked'].contains(st) && !p.dismissedFailedRunIds.contains(rid)) {
        final existingCfg = p.tasks[tid];
        final taskCfg = existingCfg ?? TaskScheduleConfig.defaultFor(tid, now: ref, defaultProfile: isPrimary);
        final errText = '${(r['stats'] as Map?)?['error'] ?? (r['stats'] as Map?)?['blocking_reason'] ?? runStatusLabel(st)}';
        final firstLine = errText.split('\n').first.trim();
        final failedAt = tryParseRunTimestamp(r['finished']) ?? tryParseRunTimestamp(r['started']);
        final retryDelta = parseOasxTimeDelta(taskCfg.failureInterval, fallback: const Duration(minutes: 30));
        final hasScheduledNext = existingCfg != null && existingCfg.enabled;
        final DateTime? nextRetry;
        if (hasScheduledNext && failedAt != null && existingCfg.nextRun.isAfter(failedAt)) {
          nextRetry = existingCfg.nextRun;
        } else if (failedAt != null) {
          nextRetry = failedAt.add(retryDelta);
        } else if (hasScheduledNext) {
          nextRetry = existingCfg.nextRun;
        } else {
          nextRetry = null;
        }
        failedRows.add(OasxFailedRowData(
          runId: rid,
          taskId: tid,
          chineseName: '${r['name'] ?? chineseTaskName(tid)}',
          reason: firstLine.length > 56 ? '${firstLine.substring(0, 56)}…' : firstLine,
          failedAt: failedAt,
          nextRetry: nextRetry,
          autoRetryScheduled: p.powerEnabled && hasScheduledNext,
        ));
      }
    }

    // 4. Resolve OASX Current Task & Next Task strings.
    final currentText = running != null ? running.chineseName : '暂无运行任务';

    String nextText = '暂无任务';
    var nextIsPending = false;
    if (profileGoal != null &&
        const ['running', 'dispatching'].contains(goalState) &&
        goalIdx + 1 < goalSteps.length) {
      nextText = chineseTaskName(goalSteps[goalIdx + 1]);
      nextIsPending = true;
    } else if (pendingRows.isNotEmpty) {
      nextText = pendingRows.first.chineseName;
      nextIsPending = true;
    } else if (profileGoal != null && goalState == 'paused' && goalIdx < goalSteps.length) {
      nextText = '${chineseTaskName(goalSteps[goalIdx])}（任务中心待确认）';
      nextIsPending = true;
    } else if (waitingRows.isNotEmpty) {
      final w = waitingRows.first;
      nextText = '${w.chineseName} ${formatOasxShortNextTime(w.nextRun!, now: ref)}';
      nextIsPending = false;
    }

    // 5. Resolve overall state badge.
    String stateLabel;
    String stateTone;
    if (running != null && p.powerEnabled) {
      stateLabel = '调度运行中';
      stateTone = 'running';
    } else if (running != null) {
      stateLabel = '单次运行中';
      stateTone = 'running';
    } else if (p.powerEnabled && pendingRows.isNotEmpty) {
      stateLabel = '队列待命 (${pendingRows.length})';
      stateTone = 'pending';
    } else if (p.powerEnabled) {
      stateLabel = '调度待命';
      stateTone = 'active';
    } else if (profileGoal != null && goalState == 'paused' && goalIdx < goalSteps.length) {
      stateLabel = '待确认执行';
      stateTone = 'pending';
    } else {
      stateLabel = '空闲';
      stateTone = 'idle';
    }

    return OasxOverviewSnapshot(
      profileName: p.name,
      powerEnabled: p.powerEnabled,
      stateLabel: stateLabel,
      stateTone: stateTone,
      runningTask: running,
      pendingTasks: pendingRows,
      waitingTasks: waitingRows,
      failedTasks: failedRows,
      currentTaskText: currentText,
      nextTaskText: nextText,
      nextTaskIsPending: nextIsPending,
    );
  }
}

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

  TaskScheduleConfig({
    required this.taskId,
    required this.enabled,
    required this.nextRun,
    this.priority = 5,
    this.successInterval = '01 00:00:00',
    this.failureInterval = '00 00:30:00',
    this.serverUpdate = '',
    this.maxActions = 20,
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
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'next_run': formatOasxDateTime(nextRun),
        'priority': priority,
        'success_interval': successInterval,
        'failure_interval': failureInterval,
        'server_update': serverUpdate,
        'max_actions': maxActions,
      };

  factory TaskScheduleConfig.fromJson(String taskId, Map<String, dynamic> json, {DateTime? now}) {
    final defaults = TaskScheduleConfig.defaultFor(taskId, now: now);
    return TaskScheduleConfig(
      taskId: taskId,
      enabled: json['enabled'] == true,
      nextRun: tryParseOasxDateTime('${json['next_run'] ?? ''}') ?? defaults.nextRun,
      priority: (json['priority'] as num?)?.toInt().clamp(0, 15) ?? defaults.priority,
      successInterval: '${json['success_interval'] ?? defaults.successInterval}',
      failureInterval: '${json['failure_interval'] ?? defaults.failureInterval}',
      serverUpdate: '${json['server_update'] ?? defaults.serverUpdate}',
      maxActions: (json['max_actions'] as num?)?.toInt().clamp(5, 200) ?? defaults.maxActions,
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
      'KekkaiActivation' => (defaultProfile, 2, '01 00:00:00', atTodayOrTomorrow(8, 5), '08:00:00'),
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
    this.profiles = const ['tomoe1'],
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
        profiles: (json['profiles'] as List? ?? const ['tomoe1']).map((e) => '$e').toList(),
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

  TaskScheduleConfig configFor(String taskId, {DateTime? now}) {
    return tasks.putIfAbsent(
      taskId,
      () => TaskScheduleConfig.defaultFor(taskId, now: now, defaultProfile: name == 'tomoe1'),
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
    final name = '${json['name'] ?? 'tomoe1'}';
    final rawTasks = json['tasks'] as Map? ?? const {};
    final map = <String, TaskScheduleConfig>{};
    rawTasks.forEach((k, v) {
      if (v is Map) {
        map['$k'] = TaskScheduleConfig.fromJson('$k', Map<String, dynamic>.from(v), now: now);
      }
    });
    for (final id in taskLabels.keys) {
      if (id == 'GlobalGame') continue;
      map.putIfAbsent(id, () => TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: name == 'tomoe1'));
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

  factory ScriptProfileSchedule.seed(String name, {DateTime? now}) {
    final map = <String, TaskScheduleConfig>{};
    for (final id in taskLabels.keys) {
      if (id == 'GlobalGame') continue;
      map[id] = TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: name == 'tomoe1');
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

  const OasxTaskRowData({
    required this.taskId,
    required this.chineseName,
    required this.group,
    required this.bucket,
    this.nextRun,
    this.priority = 5,
    this.subtitle = '',
  });
}

class OasxFailedRowData {
  final String runId;
  final String taskId;
  final String chineseName;
  final String reason;
  final DateTime nextRetry;

  const OasxFailedRowData({
    required this.runId,
    required this.taskId,
    required this.chineseName,
    required this.reason,
    required this.nextRetry,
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

/// Shared OASX-style scheduler controller for both the top status strip and the `流程与定时` workbench.
class OasxSchedulerController extends ChangeNotifier {
  final File? storageFile;
  final Map<String, ScriptProfileSchedule> profiles = <String, ScriptProfileSchedule>{};
  String activeProfile = 'tomoe1';
  final List<FlowPresetModel> flows = <FlowPresetModel>[];
  final List<TimerEntryModel> timers = <TimerEntryModel>[];
  final Set<String> deletedFlowIds = <String>{};
  final Set<String> deletedTimerIds = <String>{};
  bool loadedFromDisk = false;
  Future<void> _writeChain = Future.value();

  OasxSchedulerController({this.storageFile}) {
    _initDefaults();
  }

  static List<FlowPresetModel> defaultFlowPresets() => [
        FlowPresetModel(
          id: 'daily_chain',
          name: '日常收菜全链',
          tasks: const ['DailyTrifles', 'AreaBoss', 'WantedQuests', 'Pets', 'Delegation', 'CollectiveMissions'],
          profiles: const ['tomoe1', 'tomoe2'],
          note: '早间常规庭院与日常任务一键编排',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'kekkai_ryou',
          name: '结界与寮突破巡检',
          tasks: const ['KekkaiUtilize', 'KekkaiActivation', 'RyouToppa'],
          profiles: const ['tomoe1', 'tomoe2'],
          note: '高频蹭卡、挂卡与寮突破轮巡',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'evening_events',
          name: '晚间逢魔与狩猎战',
          tasks: const ['DemonEncounter', 'Hunt'],
          profiles: const ['tomoe1', 'tomoe2'],
          note: '17:30 - 21:00 晚间限时日常活动',
          builtin: false,
        ),
        FlowPresetModel(
          id: 'weekly_pack',
          name: '每周清剿清单',
          tasks: const ['WeeklyTrifles', 'WeeklyPurchase', 'Secret', 'TrueOrochi'],
          profiles: const ['tomoe1'],
          note: '每周例行奖励、商店与秘闻副本',
          builtin: false,
        ),
      ];

  void _initDefaults({DateTime? now}) {
    final ref = now ?? DateTime.now();
    profiles['tomoe1'] = ScriptProfileSchedule.seed('tomoe1', now: ref);
    profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: ref);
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
      currentProfileOrNull ?? ScriptProfileSchedule.seed(activeProfile.isEmpty ? 'tomoe1' : activeProfile);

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
              profiles['$k'] = ScriptProfileSchedule.fromJson(Map<String, dynamic>.from(v));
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
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'active_profile': activeProfile,
      'profiles': {for (final e in profiles.entries) e.key: e.value.toJson()},
      'flows': [for (final f in flows) f.toJson()],
      'timers': [for (final t in timers) t.toJson()],
      'deleted_flow_ids': deletedFlowIds.toList(),
      'deleted_timer_ids': deletedTimerIds.toList(),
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
      if (nativeSchedules['enabled'] is bool && !loadedFromDisk && currentProfileOrNull != null) {
        currentProfileOrNull!.powerEnabled = nativeSchedules['enabled'] as bool;
        changed = true;
      }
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
              profiles: (raw['profiles'] as List? ?? const ['tomoe1']).map((e) => '$e').toList(),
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

  void ensureCatalogTasks(Iterable<Map<String, dynamic>> catalog) {
    var changed = false;
    final now = DateTime.now();
    for (final profile in profiles.values) {
      for (final row in catalog) {
        final id = '${row['task'] ?? ''}'.trim();
        if (id.isEmpty || id == 'GlobalGame') continue;
        if (!profile.tasks.containsKey(id)) {
          profile.tasks[id] = TaskScheduleConfig.defaultFor(id, now: now, defaultProfile: profile.name == 'tomoe1');
          changed = true;
        }
      }
    }
    if (changed) notifyListeners();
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
    unawaited(persist());
    notifyListeners();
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
    p.tasks[taskId] = updated.copy();
    unawaited(persist());
    notifyListeners();
  }

  /// OASX ⚡ 立即执行: enables the task and sets `nextRun` to `now` so it enters `队列中`.
  void quickRunTask(String taskId, {DateTime? now}) {
    final p = currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId, now: now);
    cfg.enabled = true;
    cfg.nextRun = now ?? DateTime.now();
    unawaited(persist());
    notifyListeners();
  }

  /// OASX 🕒 立即等待: advances `nextRun` by the task's `successInterval` / `serverUpdate`.
  void quickWaitTask(String taskId, {DateTime? now}) {
    final p = currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId, now: now);
    cfg.enabled = true;
    cfg.nextRun = cfg.computeNextWaitTime(from: now);
    unawaited(persist());
    notifyListeners();
  }

  void setTaskNextRun(String taskId, DateTime nextRun) {
    final p = currentProfileOrNull;
    if (p == null) return;
    final cfg = p.configFor(taskId);
    cfg.nextRun = nextRun;
    unawaited(persist());
    notifyListeners();
  }

  /// OASX 全部立即执行: pulls all enabled tasks in the active profile into `队列中` (now).
  int bulkQuickRunAll({DateTime? now}) {
    final p = currentProfileOrNull;
    if (p == null) return 0;
    final base = now ?? DateTime.now();
    var count = 0;
    for (final cfg in p.tasks.values) {
      if (cfg.enabled) {
        cfg.nextRun = base.add(Duration(seconds: count));
        count++;
      }
    }
    if (count > 0) {
      unawaited(persist());
      notifyListeners();
    }
    return count;
  }

  /// OASX 全部立即等待: pushes all currently due enabled tasks to their next waiting cycle.
  int bulkQuickWaitAll({DateTime? now}) {
    final p = currentProfileOrNull;
    if (p == null) return 0;
    final base = now ?? DateTime.now();
    var count = 0;
    for (final cfg in p.tasks.values) {
      if (cfg.enabled && !cfg.nextRun.isAfter(base)) {
        cfg.nextRun = cfg.computeNextWaitTime(from: base);
        count++;
      }
    }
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

  /// Applies a flow preset into the active profile's OASX queue in order.
  bool applyFlowToProfile(FlowPresetModel flow, {bool runNow = true, DateTime? now}) {
    final p = currentProfileOrNull;
    if (p == null) return false;
    final base = now ?? DateTime.now();
    for (var i = 0; i < flow.tasks.length; i++) {
      final id = flow.tasks[i];
      final cfg = p.configFor(id, now: base);
      cfg.enabled = true;
      if (runNow) {
        cfg.nextRun = base.add(Duration(seconds: i));
      }
    }
    unawaited(persist());
    notifyListeners();
    return true;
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
    final isPrimary = p.name == 'tomoe1' || (!profiles.containsKey('tomoe1') && p.name == activeProfile);
    final runs = (status?['runs'] as List? ?? const []).whereType<Map>().toList();

    // 1. Detect live running task for this profile.
    OasxTaskRowData? running;
    for (final r in runs) {
      final cfg = '${r['config'] ?? 'tomoe1'}';
      if ((cfg == p.name || (isPrimary && cfg == 'tomoe1')) &&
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
    final goalSteps = (currentGoal?['steps'] as List? ?? const []).map((e) => '$e').toList();
    final goalIdx = (currentGoal?['index'] as num?)?.toInt() ?? 0;
    final goalState = '${currentGoal?['state'] ?? ''}';
    if (running == null &&
        isPrimary &&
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
    if (running == null && isPrimary && '${loop?['state'] ?? ''}' == 'running') {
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
      if (running != null && cfg.taskId == running.taskId) continue;
      if (!cfg.nextRun.isAfter(ref)) {
        rawPending.add(cfg);
      } else {
        rawWaiting.add(cfg);
      }
    }
    final sortedPending = _sortPending(rawPending, p.scheduleRule);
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
          subtitle: '队列中 · 优先级 ${cfg.priority} · 计划 ${formatOasxDateTime(cfg.nextRun)}',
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
        ),
    ];

    // 3. Collect failed tasks (latest run per task if status == error/blocked and not dismissed).
    final failedRows = <OasxFailedRowData>[];
    final seenFailedTasks = <String>{};
    for (final r in runs) {
      final cfg = '${r['config'] ?? 'tomoe1'}';
      if (cfg != p.name && !(isPrimary && cfg == 'tomoe1')) continue;
      final tid = '${r['task'] ?? ''}';
      if (tid.isEmpty || seenFailedTasks.contains(tid)) continue;
      seenFailedTasks.add(tid);
      final st = '${r['status'] ?? ''}';
      final rid = '${r['id'] ?? tid}';
      if (const ['error', 'blocked'].contains(st) && !p.dismissedFailedRunIds.contains(rid)) {
        final taskCfg = p.configFor(tid, now: ref);
        final errText = '${(r['stats'] as Map?)?['error'] ?? (r['stats'] as Map?)?['blocking_reason'] ?? runStatusLabel(st)}';
        final firstLine = errText.split('\n').first.trim();
        failedRows.add(OasxFailedRowData(
          runId: rid,
          taskId: tid,
          chineseName: '${r['name'] ?? chineseTaskName(tid)}',
          reason: firstLine.length > 56 ? '${firstLine.substring(0, 56)}…' : firstLine,
          nextRetry: ref.add(parseOasxTimeDelta(taskCfg.failureInterval, fallback: const Duration(minutes: 30))),
        ));
      }
    }

    // 4. Resolve OASX Current Task & Next Task strings.
    final currentText = running != null ? running.chineseName : '暂无运行任务';

    String nextText = '暂无任务';
    var nextIsPending = false;
    if (isPrimary &&
        const ['running', 'dispatching'].contains(goalState) &&
        goalIdx + 1 < goalSteps.length) {
      nextText = chineseTaskName(goalSteps[goalIdx + 1]);
      nextIsPending = true;
    } else if (isPrimary && goalState == 'paused' && goalIdx < goalSteps.length) {
      nextText = '${chineseTaskName(goalSteps[goalIdx])}（待确认）';
      nextIsPending = true;
    } else if (pendingRows.isNotEmpty) {
      nextText = pendingRows.first.chineseName;
      nextIsPending = true;
    } else if (waitingRows.isNotEmpty) {
      final w = waitingRows.first;
      nextText = '${w.chineseName} ${formatOasxShortNextTime(w.nextRun!, now: ref)}';
      nextIsPending = false;
    }

    // 5. Resolve overall state badge.
    String stateLabel;
    String stateTone;
    if (running != null) {
      stateLabel = '运行中';
      stateTone = 'running';
    } else if (isPrimary && goalState == 'paused' && goalIdx < goalSteps.length) {
      stateLabel = '待确认执行';
      stateTone = 'pending';
    } else if (p.powerEnabled && pendingRows.isNotEmpty) {
      stateLabel = '队列待命 (${pendingRows.length})';
      stateTone = 'pending';
    } else if (p.powerEnabled) {
      stateLabel = '调度运行中';
      stateTone = 'active';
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

import 'package:flutter_test/flutter_test.dart';
import 'package:tomoe_bot/oasx_scheduler.dart';
import 'package:tomoe_bot/task_presentation.dart';

void main() {
  test('WantedQuests unfinished or unverified runs retry on failureInterval instead of showing completed', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 4, 22, 50, 0);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final cfg = ctrl.profiles['tomoe2']!.configFor('WantedQuests', now: now);
    cfg.successInterval = '00 03:00:00';
    cfg.failureInterval = '00 00:30:00';

    // 1. wanted_unfinished -> NOT completed; retries in 30m, notice says 未完成
    ctrl.recordDispatchedRun('tomoe2', 'WantedQuests', 'run_unfin', now: now);
    ctrl.reconcileWithRuns([
      {
        'id': 'run_unfin',
        'task': 'WantedQuests',
        'config': 'tomoe2',
        'status': 'finished',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'wanted_unfinished', 'task_completed': false},
      },
    ], now: now.add(const Duration(seconds: 5)));
    expect(cfg.nextRun, now.add(const Duration(minutes: 30)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('仍有未完成项'));

    // 2. wanted_quests_completed + task_completed=true -> completed; advances by 3h
    final later = now.add(const Duration(minutes: 31));
    ctrl.recordDispatchedRun('tomoe2', 'WantedQuests', 'run_done', now: later);
    ctrl.reconcileWithRuns([
      {
        'id': 'run_done',
        'task': 'WantedQuests',
        'config': 'tomoe2',
        'status': 'finished',
        'finished': later.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'wanted_quests_completed', 'task_completed': true, 'wq_panel_verified': true},
      },
    ], now: later.add(const Duration(seconds: 5)));
    expect(cfg.nextRun.isAfter(later.add(const Duration(hours: 2, minutes: 50))), isTrue);
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('已完成'));
    expect(isUnconfirmedOrFailureReason('wanted_unfinished'), isTrue);
    expect(isUnconfirmedOrFailureReason('wanted_quests_completed'), isFalse);
  });

  test('DailyTrifles partial progress or incomplete run retries in 30m instead of skipping to tomorrow 08:00', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 5, 8, 3, 27);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final cfg = ctrl.profiles['tomoe2']!.configFor('DailyTrifles', now: now);
    cfg.serverUpdate = '08:00:00';
    cfg.successInterval = '01 00:00:00';
    cfg.failureInterval = '00 00:30:00';

    // 1. reason=progress -> retries after 30 minutes (08:33:27), NOT tomorrow 08:00
    ctrl.recordDispatchedRun('tomoe2', 'DailyTrifles', 'dt_prog', now: now);
    ctrl.reconcileWithRuns([
      {
        'id': 'dt_prog',
        'task': 'DailyTrifles',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'progress', 'dt_done': 4},
      },
    ], now: now.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, now.add(const Duration(minutes: 30)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(isUnconfirmedOrFailureReason('progress'), isTrue);

    // 2. reason=daily_trifles_incomplete + task_completed=false -> retries after 30 minutes
    final retryAt = now.add(const Duration(minutes: 31));
    ctrl.recordDispatchedRun('tomoe2', 'DailyTrifles', 'dt_inc', now: retryAt);
    ctrl.reconcileWithRuns([
      {
        'id': 'dt_inc',
        'task': 'DailyTrifles',
        'config': 'tomoe2',
        'status': 'done',
        'finished': retryAt.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'daily_trifles_incomplete', 'task_completed': false, 'dt_failed_count': 1},
      },
    ], now: retryAt.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, retryAt.add(const Duration(minutes: 30)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('仍有未完成子项'));

    // 3. reason=daily_trifles_completed + task_completed=true -> advances to tomorrow 08:00:00
    final okAt = retryAt.add(const Duration(minutes: 31));
    ctrl.recordDispatchedRun('tomoe2', 'DailyTrifles', 'dt_ok', now: okAt);
    ctrl.reconcileWithRuns([
      {
        'id': 'dt_ok',
        'task': 'DailyTrifles',
        'config': 'tomoe2',
        'status': 'done',
        'finished': okAt.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'daily_trifles_completed', 'task_completed': true, 'dt_failed_count': 0},
      },
    ], now: okAt.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, DateTime(2026, 12, 6, 8, 0, 0));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('已完成'));
    expect(isUnconfirmedOrFailureReason('daily_trifles_completed'), isFalse);
  });

  test('CollectiveMissions time_budget_courtyard_return retries in 30m instead of tomorrow 08:00', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 5, 8, 19, 15);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final cfg = ctrl.profiles['tomoe2']!.configFor('CollectiveMissions', now: now);
    cfg.serverUpdate = '08:00:00';
    cfg.failureInterval = '00 00:30:00';

    ctrl.recordDispatchedRun('tomoe2', 'CollectiveMissions', 'cm_tb', now: now);
    ctrl.reconcileWithRuns([
      {
        'id': 'cm_tb',
        'task': 'CollectiveMissions',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'time_budget_courtyard_return'},
      },
    ], now: now.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, now.add(const Duration(minutes: 30)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
  });

  test('KekkaiActivation card_expired_uncollected retries in 10m and already_activated without duration retries in 30m', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 8, 12, 32, 0);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final cfg = ctrl.profiles['tomoe2']!.configFor('KekkaiActivation', now: now);
    cfg.successInterval = '01 00:00:00';
    cfg.failureInterval = '00 00:30:00';
    cfg.scheduleHint = '按结界卡剩余 22:31:49 自动排程';

    // 1. card_expired_uncollected with 10m retry backoff -> schedules +10m, NOT +24h
    ctrl.recordDispatchedRun('tomoe2', 'KekkaiActivation', 'ka_exp', now: now);
    ctrl.reconcileWithRuns([
      {
        'id': 'ka_exp',
        'task': 'KekkaiActivation',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {
          'reason': 'card_expired_uncollected',
          'next_run_source': 'card_expired_retry_10m',
          'next_run_seconds': 600,
          'recommended_next_run': now.add(const Duration(minutes: 10)).toIso8601String(),
        },
      },
    ], now: now.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, now.add(const Duration(minutes: 10)));
    expect(cfg.scheduleHint, '过期结界卡待收取 · 10分钟后重试');
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(isUnconfirmedOrFailureReason('card_expired_uncollected'), isTrue);

    // 2. already_activated WITHOUT remaining time -> retries in 30m instead of jumping +24h with stale hint
    final later = now.add(const Duration(minutes: 12));
    ctrl.recordDispatchedRun('tomoe2', 'KekkaiActivation', 'ka_nodur', now: later);
    ctrl.reconcileWithRuns([
      {
        'id': 'ka_nodur',
        'task': 'KekkaiActivation',
        'config': 'tomoe2',
        'status': 'done',
        'finished': later.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'already_activated'},
      },
    ], now: later.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, later.add(const Duration(minutes: 30)));
    expect(cfg.scheduleHint, '未读到结界卡剩余时长 · 稍后复查');
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));

    // 3. already_activated WITH valid remaining time (2h) -> schedules exact +2h and marks completed
    final okAt = later.add(const Duration(minutes: 31));
    ctrl.recordDispatchedRun('tomoe2', 'KekkaiActivation', 'ka_ok', now: okAt);
    ctrl.reconcileWithRuns([
      {
        'id': 'ka_ok',
        'task': 'KekkaiActivation',
        'config': 'tomoe2',
        'status': 'done',
        'finished': okAt.millisecondsSinceEpoch / 1000.0,
        'stats': {
          'reason': 'already_activated',
          'ka_card_res_time': '02:00:00',
          'ka_card_res_seconds': 7200,
          'recommended_next_run': okAt.add(const Duration(hours: 2)).toIso8601String(),
        },
      },
    ], now: okAt.add(const Duration(seconds: 2)));
    expect(cfg.nextRun, okAt.add(const Duration(hours: 2)));
    expect(cfg.scheduleHint, contains('02:00:00'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('已完成'));
  });

  test('Exploration scrolls_threshold yields to RealmRaid without showing completed', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 9, 12, 47, 0);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final expCfg = ctrl.profiles['tomoe2']!.configFor('Exploration', now: now);
    expCfg.enabled = true;
    expCfg.successInterval = '00 00:05:00';
    expCfg.failureInterval = '00 00:15:00';
    final rrCfg = ctrl.profiles['tomoe2']!.configFor('RealmRaid', now: now);
    rrCfg.enabled = true;
    rrCfg.nextRun = now.add(const Duration(hours: 1, minutes: 10));

    // 1. Exploration hits 25/30 -> NOT completed, deferred 30m, RealmRaid pulled to now.
    ctrl.recordDispatchedRun('tomoe2', 'Exploration', 'exp_yield_1', now: now);
    ctrl.reconcileWithRuns([
      {
        'id': 'exp_yield_1',
        'task': 'Exploration',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {
          'reason': 'exploration_scrolls_threshold',
          'task_completed': false,
          'exp_scrolls_current': 25,
          'exp_scrolls_total': 30,
          'trigger_task': 'RealmRaid',
          'next_run_source': 'exploration_scrolls_yield',
          'next_run_seconds': 1800,
          'recommended_next_run': now.add(const Duration(minutes: 30)).toIso8601String(),
        },
      },
    ], now: now.add(const Duration(seconds: 2)));
    expect(expCfg.nextRun, now.add(const Duration(minutes: 30)));
    expect(expCfg.scheduleHint, contains('25/30'));
    expect(rrCfg.nextRun, now);
    expect(rrCfg.scheduleHint, contains('优先清票'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('暂停让路'));
    expect(ctrl.lastDispatchNotice['tomoe2'], isNot(contains('已完成')));
    expect(isUnconfirmedOrFailureReason('exploration_scrolls_threshold'), isTrue);
    expect(terminalReasonLabel('exploration_scrolls_threshold'), contains('突破券'));

    // 2. After RealmRaid finishes and advances 2h, an older Exploration yield receipt must NOT re-trigger RealmRaid.
    final rrDoneAt = now.add(const Duration(minutes: 3));
    rrCfg.nextRun = rrDoneAt.add(const Duration(hours: 2));
    ctrl.syncFromRunReceipts([
      {
        'id': 'rr_done_1',
        'task': 'RealmRaid',
        'config': 'tomoe2',
        'status': 'done',
        'finished': rrDoneAt.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'battle_settled', 'task_completed': true},
      },
      {
        'id': 'exp_yield_1',
        'task': 'Exploration',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'exploration_scrolls_threshold', 'task_completed': false},
      },
      {
        'id': 'exp_yield_older',
        'task': 'Exploration',
        'config': 'tomoe2',
        'status': 'done',
        'finished': now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'exploration_scrolls_threshold', 'task_completed': false},
      },
    ], now: rrDoneAt.add(const Duration(seconds: 5)));
    expect(rrCfg.nextRun, rrDoneAt.add(const Duration(hours: 2)));

    // 3. Generic task_completed=false on non-benign reason shows 未完成, while DraftDuel not_open still completes cleanly.
    final t3 = now.add(const Duration(minutes: 35));
    ctrl.recordDispatchedRun('tomoe2', 'Exploration', 'exp_exhaust', now: t3);
    ctrl.reconcileWithRuns([
      {
        'id': 'exp_exhaust',
        'task': 'Exploration',
        'config': 'tomoe2',
        'status': 'done',
        'finished': t3.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'exploration_budget_exhausted', 'task_completed': false},
      },
    ], now: t3.add(const Duration(seconds: 2)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(expCfg.nextRun, t3.add(const Duration(minutes: 15)));

    final ddCfg = ctrl.profiles['tomoe2']!.configFor('DraftDuel', now: t3);
    ddCfg.successInterval = '00 02:00:00';
    ctrl.recordDispatchedRun('tomoe2', 'DraftDuel', 'dd_not_open', now: t3);
    ctrl.reconcileWithRuns([
      {
        'id': 'dd_not_open',
        'task': 'DraftDuel',
        'config': 'tomoe2',
        'status': 'done',
        'finished': t3.millisecondsSinceEpoch / 1000.0,
        'stats': {'reason': 'not_open', 'task_completed': false},
      },
    ], now: t3.add(const Duration(seconds: 2)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('已完成'));
  });

  test('Exploration budget_done or partial monster count never displays completed', () {
    final ctrl = OasxSchedulerController();
    final now = DateTime(2026, 12, 9, 13, 30, 0);
    ctrl.profiles['tomoe2'] = ScriptProfileSchedule.seed('tomoe2', now: now);
    final expCfg = ctrl.profiles['tomoe2']!.configFor('Exploration', now: now);
    expCfg.enabled = true;
    expCfg.successInterval = '01 00:00:00';
    expCfg.failureInterval = '00 00:15:00';

    // 1. Legacy run with exploration_budget_done + stale task_completed=true at 47/60 -> MUST be incomplete
    final budgetRun = {
      'id': '9a8f3fc2',
      'task': 'Exploration',
      'config': 'tomoe2',
      'status': 'finished',
      'finished': now.millisecondsSinceEpoch / 1000.0,
      'stats': {
        'reason': 'exploration_budget_done',
        'task_completed': true,
        'exp_battles_settled': 47,
        'exp_minions_target': 60,
      },
    };
    expect(isUnconfirmedOrFailureReason('exploration_budget_done'), isTrue);
    expect(isRunTaskCompleted(budgetRun), isFalse);
    ctrl.recordDispatchedRun('tomoe2', 'Exploration', '9a8f3fc2', now: now);
    ctrl.reconcileWithRuns([budgetRun], now: now.add(const Duration(seconds: 2)));
    expect(expCfg.nextRun, now.add(const Duration(minutes: 15)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('47/60'));
    expect(ctrl.lastDispatchNotice['tomoe2'], isNot(contains('已完成')));

    // 2. Partial exploration_limit_reached (18/60) -> MUST be incomplete
    final t2 = now.add(const Duration(minutes: 20));
    final partialRun = {
      'id': 'exp_short',
      'task': 'Exploration',
      'config': 'tomoe2',
      'status': 'finished',
      'finished': t2.millisecondsSinceEpoch / 1000.0,
      'stats': {
        'reason': 'exploration_limit_reached',
        'task_completed': true,
        'exp_battles_settled': 18,
        'exp_minions_target': 60,
      },
    };
    expect(isRunTaskCompleted(partialRun), isFalse);
    ctrl.recordDispatchedRun('tomoe2', 'Exploration', 'exp_short', now: t2);
    ctrl.reconcileWithRuns([partialRun], now: t2.add(const Duration(seconds: 2)));
    expect(expCfg.nextRun, t2.add(const Duration(minutes: 15)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('未完成'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('18/60'));

    // 3. Full 60/60 exploration_limit_reached -> completed
    final t3 = t2.add(const Duration(minutes: 30));
    final okRun = {
      'id': 'exp_full',
      'task': 'Exploration',
      'config': 'tomoe2',
      'status': 'finished',
      'finished': t3.millisecondsSinceEpoch / 1000.0,
      'stats': {
        'reason': 'exploration_limit_reached',
        'task_completed': true,
        'exp_battles_settled': 60,
        'exp_minions_target': 60,
      },
    };
    expect(isRunTaskCompleted(okRun), isTrue);
    ctrl.recordDispatchedRun('tomoe2', 'Exploration', 'exp_full', now: t3);
    ctrl.reconcileWithRuns([okRun], now: t3.add(const Duration(seconds: 2)));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('已完成'));
    expect(ctrl.lastDispatchNotice['tomoe2'], contains('60/60'));
    expect(expCfg.nextRun.isAfter(t3.add(const Duration(hours: 23))), isTrue);
  });
}

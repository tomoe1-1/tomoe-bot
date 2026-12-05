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
}

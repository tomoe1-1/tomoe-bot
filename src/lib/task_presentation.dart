// Generated from the existing OAS / tomoe-ai task-name and menu metadata; execution IDs stay unchanged.
const taskLabels = <String, Map<String, String>>{
  "KekkaiUtilize": {"name": "结界蹭卡", "group": "阴阳寮"},
  "SoulsTidy": {"name": "御魂整理", "group": "日常任务"},
  "WantedQuests": {"name": "悬赏封印", "group": "日常任务"},
  "MomentActivity": {"name": "围场赛事", "group": "限时活动"},
  "AbyssShadows": {"name": "狭间暗域", "group": "阴阳寮"},
  "ActivityShikigami": {"name": "当期爬塔", "group": "限时活动"},
  "AreaBoss": {"name": "地域鬼王", "group": "日常任务"},
  "AutoCheckinBigGod": {"name": "大神签到", "group": "日常任务"},
  "BondlingFairyland": {"name": "契灵之境", "group": "肝帝专属"},
  "Chess": {"name": "百鬼棋局", "group": "每周任务"},
  "CollectiveMissions": {"name": "集体任务", "group": "阴阳寮"},
  "DailyTrifles": {"name": "每日琐事", "group": "日常任务"},
  "Delegation": {"name": "式神委派", "group": "日常任务"},
  "DemonEncounter": {"name": "逢魔之时", "group": "日常任务"},
  "DemonRetreat": {"name": "首领退治", "group": "阴阳寮"},
  "Dokan": {"name": "道馆", "group": "阴阳寮"},
  "DraftDuel": {"name": "协同对弈", "group": "每周任务"},
  "Duel": {"name": "斗技", "group": "每周任务"},
  "DyeTrials": {"name": "灵染试炼", "group": "限时活动"},
  "EternitySea": {"name": "永生之海", "group": "御魂副本"},
  "EvoZone": {"name": "觉醒副本", "group": "肝帝专属"},
  "ExperienceYoukai": {"name": "经验妖怪", "group": "日常任务"},
  "Exploration": {"name": "探索", "group": "肝帝专属"},
  "FallenSun": {"name": "日轮之陨", "group": "御魂副本"},
  "FindJade": {"name": "寻找协作任务", "group": "肝帝专属"},
  "FloatParade": {"name": "花车巡游", "group": "限时活动"},
  "FrogBoss": {"name": "对弈竞猜", "group": "限时活动"},
  "GlobalGame": {"name": "全局配置", "group": "脚本"},
  "GoldYoukai": {"name": "金币妖怪", "group": "日常任务"},
  "GoryouRealm": {"name": "御灵之境", "group": "肝帝专属"},
  "GuguArtStudio": {"name": "呱呱画室", "group": "限时活动"},
  "GuildActivityMonitor": {"name": "寮活动监控", "group": "阴阳寮"},
  "GuildBanquet": {"name": "寮宴会", "group": "阴阳寮"},
  "HeroTest": {"name": "英杰试炼", "group": "肝帝专属"},
  "Hunt": {"name": "狩猎战", "group": "阴阳寮"},
  "Hyakkiyakou": {"name": "百鬼夜行", "group": "肝帝专属"},
  "KekkaiActivation": {"name": "结界挂卡", "group": "阴阳寮"},
  "KittyShop": {"name": "猫咪铺子", "group": "限时活动"},
  "LBS": {"name": "LBS鬼王", "group": "限时活动"},
  "MartialArts": {"name": "武道大会", "group": "限时活动"},
  "MemoryScrolls": {"name": "绘卷", "group": "肝帝专属"},
  "MetaDemon": {"name": "超鬼王", "group": "限时活动"},
  "Moonlight": {"name": "月华流光", "group": "限时活动"},
  "MysteryShop": {"name": "神秘商店", "group": "每周任务"},
  "Nian": {"name": "年兽", "group": "日常任务"},
  "Orochi": {"name": "八岐大蛇", "group": "御魂副本"},
  "OrochiMoans": {"name": "御魂悲鸣", "group": "其他"},
  "OtherWorldTwilight": {"name": "彼世逢魔", "group": "御魂副本"},
  "Pets": {"name": "小猫咪", "group": "日常任务"},
  "Quiz": {"name": "智力竞赛", "group": "限时活动"},
  "RealmRaid": {"name": "个人突破", "group": "阴阳寮"},
  "Restart": {"name": "重启", "group": "脚本"},
  "RyouToppa": {"name": "寮突破", "group": "阴阳寮"},
  "Script": {"name": "脚本设置", "group": "脚本"},
  "Secret": {"name": "秘闻副本", "group": "每周任务"},
  "SixRealms": {"name": "六道之门", "group": "御魂副本"},
  "Sougenbi": {"name": "业原火", "group": "御魂副本"},
  "Tako": {"name": "石距", "group": "日常任务"},
  "TalismanPass": {"name": "花合战", "group": "日常任务"},
  "TrueOrochi": {"name": "真八岐大蛇", "group": "每周任务"},
  "WeeklyPurchase": {"name": "每周购买", "group": "每周任务"},
  "WeeklyTrifles": {"name": "每周琐事", "group": "每周任务"},
};

String verdictLabel(String? verdict) => const {
      'READY': '就绪',
      'PARTIAL': '部分就绪',
      'NEEDS_WORK': '待完善',
      'THIN': '样本偏少',
      'NO_DATA': '无数据',
      'UNKNOWN': '未知',
    }[verdict] ?? (verdict?.isNotEmpty == true ? verdict! : '无数据');

String cfcGradeLabel(String? grade) => const {
      'OFFLINE_READY': '液态就绪',
      'OFFLINE_PARTIAL': '液态部分就绪',
      'HYBRID_ASSISTED': '混合带教',
      'TEACHER_VERIFIED': '带教验证',
      'FAILED': '未通过',
    }[grade] ?? (grade?.isNotEmpty == true ? grade! : '');

String cfcProvenanceLabel(String? provenance) => const {
      'real_log': '实机轨迹',
      'oas_teacher': '大模型带教蒸馏',
      'teacher_distilled': '大模型带教蒸馏',
    }[provenance] ?? (provenance?.isNotEmpty == true ? provenance! : '');

String terminalReasonLabel(String? reason) {
  final raw = (reason ?? '').trim();
  if (raw.isEmpty) return '';
  const map = {
    'activated': '结界卡已激活',
    'already_activated': '结界卡此前已激活',
    'activation_unconfirmed': '结界挂卡激活未确认（未见邀请确认状态）',
    'card_expired_uncollected': '旧结界卡已到期未收取（00:00:00），待收取后补挂',
    'no_card_available': '暂无可用结界卡',
    'no_cards': '暂无可用结界卡',
    'utilize_failed': '结界蹭卡未落地',
    'enter_not_landed': '未能进入目标结界',
    'battle_settled': '战斗胜利已结算',
    'area_boss_completed': '地域鬼王已击败并回庭院',
    'area_boss_already_done_returned': '地域鬼王今日此前已清',
    'wanted_quests_completed': '悬赏封印已全部完成',
    'wanted_unfinished': '悬赏封印仍有未完成项',
    'wanted_unrevealed_mystery': '仅剩未解锁神秘妖怪',
    'wanted_seal_not_found': '庭院未检测到悬赏封印入口',
    'wanted_budget_courtyard_return': '达到步数上限已安全回庭院（悬赏未全清）',
    'daily_trifles_completed': '每日琐事已全部完成',
    'daily_trifles_incomplete': '每日琐事仍有未完成子项',
    'weekly_purchase_completed': '每周购买已全部完成',
    'weekly_purchase_incomplete': '每周购买仍有未完成商店',
    'hung': '寄养状态已确认',
    'harvested': '结界经验已收获',
    'fed': '小猫咪已喂食',
    'tidied': '御魂已整理',
    'already_tidy': '御魂无需整理',
    'claimed': '奖励已领取',
    'dispatched': '式神委派已派发',
    'exchanged': '兑换已完成',
    'touch_fish_saved': '每周摸鱼已保存',
    'hyakkiyakou_round_done': '百鬼夜行本轮已结束',
    'already_done': '今日已完成，无需重复',
    'already_bought': '本周已购买/禁购守栏',
    'nothing_to_claim': '当前无可领取奖励',
    'nothing_to_do': '当前无待处理项',
    'courtyard_drained': '庭院日常项已清',
    'not_open': '当前时段/周期未开放',
    'kirin_already_defeated': '今日麒麟已被击杀',
    'no_actionable_target_left': '目标页无可打目标',
    'no_target': '当前无可打目标',
    'account_blocked': '账号条件未解锁/受限',
    'ticket_insufficient': '挑战券/门票不足',
    'ticket_exhausted': '挑战券/门票不足',
    'realm_raid_zero_tickets': '个人突破券已用尽（0/30）',
    'ryou_tickets_exhausted': '寮突破次数已用尽',
    'ryou_no_attackable_targets': '寮突破暂无可攻击目标',
    'exploration_scrolls_threshold': '突破券已达上限，暂停探索让路个人突破',
    'exploration_limit_reached': '探索小怪次数已达上限',
    'exploration_time_limit': '探索已达设定时限',
    'exploration_budget_done': '达到单轮动作步数上限（未打满目标）',
    'exploration_budget_exhausted': '探索步数耗尽（未发生战斗）',
    'exploration_chapter_not_found': '未找到目标探索章节',
    'exploration_chapter_mismatch': '探索入口章节不匹配',
    'exploration_invite_failed': '探索组队邀请失败',
    'exploration_member_wait_timeout': '探索队员等待超时',
    'exploration_exit_chapter_failed': '探索退出章节受阻（未打满目标）',
    'target_checked_returned': '目标页已巡检并回庭院',
    'progress': '局部进展',
    'time_budget_courtyard_return': '达到时间预算已安全回庭院',
    'courtyard_return_budget': '返庭院步数达到上限',
    'courtyard_return_incomplete': '尚未确认回到庭院',
    'budget_exhausted': '达到单轮动作上限',
    'abstain': '未知画面安全弃权',
    'user_stop': '已按人工指令停止',
    'user_stop_before_start': '启动前已按指令停止',
    'user_stop_before_runner': '初始化前已按指令停止',
    'user_stop_before_run': '执行前已按指令停止',
    'interrupted': '执行异常中断',
    'worker_exception': '执行器初始化/运行异常',
    'dependency_unavailable': '依赖服务或模拟器未就绪',
    'fatal': '执行异常中断',
    'circuit_breaker': '连续无变化触发熔断保护',
    'too_many_unsupported': '未知控件过多安全退出',
    'worker_timeout': '执行器超时退出',
    'game_exited': '游戏闪退/退回桌面，已停止点击并重新拉起',
  };
  return map[raw] ?? map[raw.toLowerCase()] ?? raw;
}

bool isUnconfirmedOrFailureReason(String? reason) {
  final low = (reason ?? '').trim().toLowerCase();
  if (low.isEmpty) return false;
  if (low == 'progress') return true;
  const bad = [
    'activation_unconfirmed',
    'card_expired_uncollected',
    'utilize_failed',
    'wanted_unfinished',
    'wanted_seal_not_found',
    'wanted_budget_courtyard_return',
    'exploration_scrolls_threshold',
    'exploration_budget_done',
    'exploration_budget_exhausted',
    'exploration_chapter_not_found',
    'exploration_chapter_mismatch',
    'exploration_invite_failed',
    'exploration_member_wait_timeout',
    'exploration_exit_chapter_failed',
    'time_budget_courtyard_return',
    'no_card_available',
    'no_cards',
    'enter_not_landed',
    'abstain',
    'budget_exhausted',
    'circuit_breaker',
    'too_many_unsupported',
    'fatal',
    'interrupted',
    'dependency_unavailable',
    'game_exited',
    'user_stop',
    'timeout',
    'exception',
    'error',
    'incomplete',
  ];
  return bad.any((k) => low.contains(k));
}

bool isExplorationTargetShort(Map stats, String? reason) {
  final target = (stats['exp_minions_target'] as num?)?.toInt();
  final settled = (stats['exp_battles_settled'] as num?)?.toInt();
  if (target == null || target <= 0 || settled == null) return false;
  final low = (reason ?? '').trim().toLowerCase();
  if (low == 'exploration_time_limit') return false;
  return settled < target;
}

bool isRunTaskCompleted(Map run) {
  final st = run['stats'] is Map ? run['stats'] as Map : const {};
  if (st['task_completed'] != true) return false;
  final rawReason = '${st['reason'] ?? run['reason'] ?? ''}'.trim();
  final lowReason = rawReason.toLowerCase();
  if (isUnconfirmedOrFailureReason(rawReason)) return false;
  final taskId = '${run['task'] ?? ''}'.trim();
  if (taskId == 'Exploration') {
    if (lowReason == 'battle_settled' || lowReason == 'no_actionable_target_left') {
      return false;
    }
    if (isExplorationTargetShort(st, rawReason)) {
      return false;
    }
  }
  return true;
}

String formatExplorationProgress(Map stats) {
  final settled = (stats['exp_battles_settled'] as num?)?.toInt();
  if (settled == null) return '';
  final target = (stats['exp_minions_target'] as num?)?.toInt();
  if (target != null && target > 0) {
    return '已打 $settled/$target 只';
  }
  return '已打 $settled 只';
}

String depthLabel(String? depth) {
  if (depth == null || depth.isEmpty) return '';
  return const {
        'courtyard_drained': '庭院已清',
        'already_done': '已达上限',
        'already_bought': '已购买',
        'hung': '已挂卡',
        'entered_battle': '可进战斗',
        'ticket_gated': '受券限制',
        'quota_or_ticket': '受次数/票限制',
        'account_blocked': '账号受限',
        'not_open': '未开放',
        'tidied': '已整理',
        'learned_candidate': '新学候选',
        'oas_teacher_ready': '大模型带教就绪',
        'excluded_by_policy': '按策略排除',
        'system_config': '系统配置',
      }[depth] ??
      depth;
}

String runStatusLabel(String? status) => const {
      'running': '运行中',
      'stopping': '停止中',
      'stopped': '已停止',
      'finished': '已结束',
      'done': '已结束',
      'error': '执行失败',
      'blocked': '已受阻',
      'budget_exhausted': '达到动作上限',
      'interrupted': '已中断',
      'archived': '历史归档',
    }[status] ?? (status?.isNotEmpty == true ? status! : '未知');

String deviceStateLabel(String? state) => const {
      'free': '空闲',
      'occupied': '占用中',
      'unknown': '状态未知',
    }[state] ?? (state?.isNotEmpty == true ? state! : '未知');

String hybridTierLabel(String? tier) => const {
      'local_liquid': '一层 · 本地液态小模型 (CfC)',
      'free_llm': '二层 · 免费大模型离散选择',
      'stop_wait_human': '三层 · 停下等待人工',
    }[tier] ?? (tier?.isNotEmpty == true ? tier! : '未知');

String policyClassLabel(String? cls) => const {
      'allow': '放行（安全动作）',
      'deny': '拦截（禁止自动触发）',
      'unknown': '未知（默认不放行）',
    }[cls] ?? (cls?.isNotEmpty == true ? cls! : '未知');

String policyReasonLabel(String? reason) => const {
      'payment': '充值/支付保护',
      'purchase': '购买/商城保护',
      'gacha': '抽卡/召唤保护',
      'currency_spend': '代币消耗保护',
      'irreversible': '分解/出售等不可逆保护',
      'confirm_payment': '支付确认保护',
      'empty_target': '空目标',
      'navigation': '页面导航',
      'claim': '安全领取',
      'pve_entry': 'PVE 副本入口',
      'pve_start': '进入战斗',
      'denied_by_action_policy': '安全策略拦截',
    }[reason] ?? (reason?.isNotEmpty == true ? reason! : '');

String discoveryStatusLabel(String? status) => const {
      'pending': '待确认',
      'confirmed': '已确认',
      'rejected': '已忽略',
      'observed': '已知观测',
    }[status] ?? (status?.isNotEmpty == true ? status! : '未知');

String ocrFusionModeLabel(String? mode) => const {
      'cv+ocr_agree': 'OpenCV + OCR 交叉印证',
      'cv+ocr_modal': 'OpenCV 遮罩 + OCR 弹窗识别',
      'ocr_modal_override': 'OCR 前景弹窗优先覆盖',
      'cv_primary_ocr_enriched': 'OpenCV 主判定 + OCR 补强',
      'cv_primary': 'OpenCV 模板主判定',
      'ocr_rescue': 'OCR 文本兜底识别',
      'cv_loading': '暗屏 / 过场加载检测',
      'cv_only': '仅 OpenCV 模板识别',
      'unknown': '未命中已知界面',
    }[mode] ?? (mode?.isNotEmpty == true ? mode! : '未知');

String screenPageLabel(String? page) {
  final raw = (page ?? '').trim();
  if (raw.isEmpty) return '未知页面';
  const map = {
    'page_main': '庭院主界面',
    'page_exploration': '探索大地图',
    'page_soul_zones': '御魂副本',
    'page_awake_zones': '觉醒副本',
    'page_orochi': '八岐大蛇',
    'page_battle_prepare': '战斗准备页',
    'page_battle': '战斗中',
    'page_battle_result': '战斗结算页',
    'page_reward': '奖励结算页',
    'page_guild': '阴阳寮',
    'page_daily': '日常界面',
    'page_courtyard_affairs': '庭院事务',
    'page_kekkai': '结界界面',
    'page_wanted_quests': '悬赏封印',
    'page_growth': '式神育成',
    'page_area_boss': '地域鬼王',
    'page_realm_raid': '结界突破',
    'page_chapter_select': '探索章节选择',
    'page_loading_or_transition': '加载 / 过场中',
    'dialog_exit_battle': '退出战斗确认弹窗',
    'dialog_exit_team': '退出组队确认弹窗',
    'dialog_foster_confirm': '结界寄养确认弹窗',
    'dialog_public_hosting': '公开寄养确认弹窗',
    'dialog_network_error': '网络异常弹窗',
    'unknown': '未知页面',
  };
  final cn = map[raw];
  return cn != null ? '$cn（$raw）' : raw;
}

String contribSyncStatusLabel(String? status) => const {
      'idle': '待同步',
      'up_to_date': '已是最新（无需上传）',
      'uploaded': '已同步至仓库',
      'exported_locally': '已导出本地脱敏包',
      'error': '上次同步异常',
    }[status] ?? (status?.isNotEmpty == true ? status! : '未知');

String formatPercent(dynamic value) {
  if (value is num && value.isFinite) {
    return '${(value * 100).toStringAsFixed(1)}%';
  }
  return '—';
}

Map<String, dynamic> normalizeTask(Map<String, dynamic> row) {
  final id = '${row['task'] ?? ''}', label = taskLabels[id];
  final supplied = row['name'] is String ? (row['name'] as String).trim() : '';
  final group = row['group'] is String ? (row['group'] as String).trim() : '';
  return {
    ...row,
    'name': supplied.isNotEmpty && supplied != 'null' && supplied != id
        ? supplied
        : (label?['name'] ?? id),
    'group': group.isNotEmpty && group != 'null'
        ? group
        : (label?['group'] ?? (row['depth'] == 'learned_candidate' ? '自动学习' : '其他')),
  };
}

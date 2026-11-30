import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'chat_content.dart';
import 'project_files_sidebar.dart';
import 'scene_sprite.dart';
import 'chat_reply.dart';

const sceneAccent = Color(0xFF91E6DF);

class SceneSidebar extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onSettings;
  final VoidCallback? onApiSettings;
  final VoidCallback onCheckBotUpdate;
  final List<Map<String, dynamic>> projectFolders;
  final ValueChanged<List<Map<String, dynamic>>>? onProjectFoldersChanged;
  final ValueChanged<String>? onInsertFileToChat;
  final String? workspaceRoot;
  const SceneSidebar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onSettings,
    this.onApiSettings,
    required this.onCheckBotUpdate,
    this.projectFolders = const [],
    this.onProjectFoldersChanged,
    this.onInsertFileToChat,
    this.workspaceRoot,
  });

  static const _icons = [
    Icons.forum_outlined,
    Icons.dashboard_outlined,
    Icons.receipt_long_outlined,
    Icons.account_tree_outlined,
    Icons.psychology_outlined,
  ];
  static const _labels = ['对话空间', '任务中心', '运行记录', '流程与定时', '自动学习'];
  static final _utilityButtonStyle = TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  Widget build(BuildContext context) => Container(
        width: 224,
        decoration: const BoxDecoration(
          color: Color(0xB3091017),
          border: Border(right: BorderSide(color: Color(0x18FFFFFF))),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Image.asset('assets/brand-mark.png', width: 30, height: 30, filterQuality: FilterQuality.high),
                  const SizedBox(width: 10),
                  const Text(
                    'TOMOE',
                    style: TextStyle(
                      fontSize: 21,
                      letterSpacing: 3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(left: 40, top: 4),
                child: Text(
                  '与你一起，探索未知',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white38,
                    letterSpacing: 1,
                  ),
                ),
              ),
              const SizedBox(height: 36),
              const Text(
                '工作空间',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 3,
                  color: Colors.white30,
                ),
              ),
              const SizedBox(height: 14),
              for (int i = 0; i < _labels.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: selected == i ? const Color(0x244F8D92) : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected == i ? const Color(0x447DD4D2) : Colors.transparent,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onSelect(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        child: Row(
                          children: [
                            Icon(
                              _icons[i],
                              size: 18,
                              color: selected == i ? sceneAccent : Colors.white54,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _labels[i],
                              style: TextStyle(
                                fontSize: 13,
                                color: selected == i ? Colors.white : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Container(height: 1, color: const Color(0x14FFFFFF)),
              const SizedBox(height: 12),
              Expanded(
                child: ProjectFilesSection(
                  folders: projectFolders,
                  onFoldersChanged: onProjectFoldersChanged ?? (_) {},
                  onInsertToChat: onInsertFileToChat ?? (_) {},
                  workspaceRoot: workspaceRoot,
                ),
              ),
              const SizedBox(height: 10),
              Container(height: 1, color: const Color(0x18FFFFFF)),
              const SizedBox(height: 12),
              if (onApiSettings != null)
                TextButton.icon(
                  onPressed: onApiSettings,
                  style: _utilityButtonStyle,
                  icon: const Icon(Icons.api, size: 17, color: sceneAccent),
                  label: const Text('自定义 API 接口'),
                ),
              TextButton.icon(
                onPressed: onSettings,
                style: _utilityButtonStyle,
                icon: const Icon(Icons.tune, size: 17),
                label: const Text('连接设置'),
              ),
              TextButton.icon(
                onPressed: onCheckBotUpdate,
                style: _utilityButtonStyle,
                icon: const Icon(Icons.system_update_alt_outlined, size: 17),
                label: const Text('检查 Bot 更新'),
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  Icon(Icons.shield_outlined, size: 12, color: Colors.white30),
                  SizedBox(width: 8),
                  Text(
                    '本地运行 · TOMOE',
                    style: TextStyle(fontSize: 10, color: Colors.white30),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class SceneGlass extends StatelessWidget {
  final Widget child;
  const SceneGlass({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 36,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x99597489), Color(0xBB182736)],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0x508BBDBE)),
              ),
              child: child,
            ),
          ),
        ),
      );
}

class SceneMascot extends StatefulWidget {
  final String selectedModel;
  final List<Map<String, dynamic>> models;
  final ValueChanged<String> onSelect;
  final bool enabled;
  const SceneMascot({
    super.key,
    required this.selectedModel,
    required this.models,
    required this.onSelect,
    this.enabled = true,
  });
  @override
  State<SceneMascot> createState() => _SceneMascotState();
}

class _SceneMascotState extends State<SceneMascot> with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  bool hovered = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      clock.stop();
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  List<String> _orderedModelIds() {
    final ids = widget.models
        .map((m) => '${m['id'] ?? ''}'.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    int rank(String id) {
      if (id == 'kilo-auto/free') return 0;
      if (isChinesePreferredModelId(id)) return 1;
      if (isVisionModelId(id) && !isReasoningProneModelId(id)) return 2;
      if (!isReasoningProneModelId(id)) return 3;
      return 4;
    }
    ids.sort((a, b) => rank(a).compareTo(rank(b)));
    return ids;
  }

  Widget _tag(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: .45)),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: color)),
      );

  Future<void> choose() async {
    if (!widget.enabled) return;
    final ids = _orderedModelIds();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF101D29),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text('选择对话模型（已按中文直出稳定性排序）', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                '纯文字中文对话推荐「中文优先」模型；发图识图可选带「视觉」标识的模型。',
                style: TextStyle(fontSize: 12, color: Colors.white54),
              ),
            ),
            if (ids.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('服务连接后会在这里显示可用模型'),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final id in ids)
                    ListTile(
                      title: Text(id, maxLines: 1, overflow: TextOverflow.ellipsis),
                      leading: Icon(
                        id == widget.selectedModel ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: sceneAccent,
                      ),
                      trailing: Wrap(
                        spacing: 6,
                        children: [
                          if (isChinesePreferredModelId(id)) _tag('中文优先', const Color(0xFF3DDC97)),
                          if (isVisionModelId(id)) _tag('视觉', sceneAccent),
                          if (isReasoningProneModelId(id)) _tag('易含英文思考', Colors.orangeAccent),
                        ],
                      ),
                      onTap: () => Navigator.pop(context, id),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
    if (mounted && chosen != null && widget.enabled) widget.onSelect(chosen);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => hovered = true),
        onExit: (_) => setState(() => hovered = false),
        child: Semantics(
          button: true,
          label: '角色气泡，选择对话模型',
          child: Tooltip(
            message: widget.selectedModel.isEmpty ? '选择对话模型' : widget.selectedModel,
            child: InkWell(
              onTap: widget.enabled ? choose : null,
              borderRadius: BorderRadius.circular(26),
              child: SizedBox(
                width: 150,
                height: 174,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xE51B303E),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: hovered ? sceneAccent : const Color(0x557DBCBF)),
                        ),
                        child: Text(
                          hovered ? '点我切换模型 ↗' : '我在，随时聊聊',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, color: Color(0xFFD8F4F1)),
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: clock,
                      builder: (_, child) {
                        final t = clock.value;
                        final reduced = MediaQuery.disableAnimationsOf(context);
                        final frame = reduced
                            ? 0
                            : hovered
                                ? 4 + ((t * 20).floor() % 4)
                                : t > .88
                                    ? ((t - .88) / .03).floor().clamp(0, 3)
                                    : 0;
                        return Transform.translate(
                          offset: Offset(0, reduced ? 0 : math.sin(t * math.pi * 2) * 2),
                          child: SizedBox(width: 132, height: 132, child: SceneSprite(frame: frame)),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class SceneMessage extends StatelessWidget {
  final String label, text, process, original, excerptLabel, technicalDetail, actionLabel, secondaryActionLabel;
  final bool user, runtime, failure;
  final VoidCallback? onRetryChinese, onAction, onSecondaryAction;
  const SceneMessage({
    super.key,
    required this.label,
    required this.text,
    this.process = '',
    this.original = '',
    this.excerptLabel = '',
    this.technicalDetail = '',
    this.actionLabel = '',
    this.secondaryActionLabel = '',
    this.user = false,
    this.runtime = false,
    this.failure = false,
    this.onRetryChinese,
    this.onAction,
    this.onSecondaryAction,
  });
  @override
  Widget build(BuildContext context) {
    final accent = failure
        ? const Color(0xFFF09B9B)
        : runtime
            ? const Color(0xFFE2C58D)
            : sceneAccent;
    final bubble = Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 680),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: BoxDecoration(
          color: user ? const Color(0xDB284B58) : const Color(0xED132232),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(user ? 20 : 5),
            bottomRight: Radius.circular(user ? 5 : 20),
          ),
          border: Border.all(color: accent.withValues(alpha: user ? .4 : .22)),
          boxShadow: const [BoxShadow(color: Color(0x16000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  user
                      ? Icons.person_outline
                      : runtime
                          ? Icons.bolt_outlined
                          : failure
                              ? Icons.error_outline
                              : Icons.auto_awesome,
                  size: 12,
                  color: accent,
                ),
                const SizedBox(width: 7),
                Flexible(child: Text(label, style: TextStyle(fontSize: 10, color: accent.withValues(alpha: .8)))),
              ],
            ),
            const SizedBox(height: 9),
            ChatReplyBody(
              answer: text,
              process: process,
              original: original,
              excerptLabel: excerptLabel,
              technicalDetail: technicalDetail,
              actionLabel: actionLabel,
              secondaryActionLabel: secondaryActionLabel,
              onRetryChinese: onRetryChinese,
              onAction: onAction,
              onSecondaryAction: onSecondaryAction,
            ),
          ],
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return bubble;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, (1 - value) * 12), child: child),
      ),
      child: bubble,
    );
  }
}

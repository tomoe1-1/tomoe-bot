import 'package:flutter/material.dart';
import 'theme.dart';
import 'tomoe_mascot.dart';

class StatusStrip extends StatefulWidget {
  final List<StatusChipData> items;
  const StatusStrip({super.key, required this.items});
  @override
  State<StatusStrip> createState() => _StatusStripState();
}

class StatusChipData {
  final String id;
  final String label;
  final String detail;
  final Color accent;
  final IconData icon;
  const StatusChipData({
    required this.id,
    required this.label,
    required this.detail,
    this.accent = kTomoeCyan,
    this.icon = Icons.info_outline,
  });
}

class _StatusStripState extends State<StatusStrip> {
  String? expanded;
  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    StatusChipData? open;
    for (final e in widget.items) {
      if (e.id == expanded) {
        open = e;
        break;
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in widget.items)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(
                        () => expanded = expanded == item.id ? null : item.id,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: item.accent.withValues(
                            alpha: expanded == item.id ? .20 : .08,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: item.accent.withValues(alpha: .4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(item.icon, size: 13, color: item.accent),
                            const SizedBox(width: 4),
                            Text(
                              item.label,
                              style: TextStyle(fontSize: 11, color: item.accent),
                            ),
                            Icon(
                              expanded == item.id
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 13,
                              color: item.accent.withValues(alpha: .7),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (open != null)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xF21A222C),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: open.accent.withValues(alpha: .35)),
              ),
              child: SelectableText(
                open.detail,
                style: const TextStyle(fontSize: 12, color: kTomoeMuted, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }
}

class ModelMascotBubble extends StatelessWidget {
  final String selectedModel;
  final List<Map<String, dynamic>> models;
  final ValueChanged<String> onSelect;
  final bool enabled;
  final int replayToken;
  const ModelMascotBubble({
    super.key,
    required this.selectedModel,
    required this.models,
    required this.onSelect,
    this.enabled = true,
    this.replayToken = 0,
  });

  String get _short {
    final id = selectedModel.isEmpty ? '点击切换模型' : selectedModel;
    if (id.length <= 22) return id;
    return '…${id.substring(id.length - 20)}';
  }

  Future<void> _open(BuildContext context) async {
    if (!enabled) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xF0101218),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 3,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '白嫖模型 · 点击切换',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (models.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    '暂无模型列表，请先启动对话服务 (22300)',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              else
                SizedBox(
                  height: 280,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: models.length,
                    itemBuilder: (_, i) {
                      final id = '${models[i]['id'] ?? ''}';
                      final low = id.toLowerCase();
                      final vl = low.contains('-vl') ||
                          low.contains('omni') ||
                          low.contains('vision');
                      final selected = id == selectedModel;
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          selected ? Icons.check_circle : Icons.circle_outlined,
                          color: selected ? kTomoeCyan : Colors.white38,
                          size: 20,
                        ),
                        title: Text(
                          id,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected ? kTomoeCyan : Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        trailing: vl
                            ? const Chip(
                                label: Text('VL'),
                                visualDensity: VisualDensity.compact,
                              )
                            : null,
                        onTap: () => Navigator.pop(ctx, id),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
    if (picked != null && picked.isNotEmpty) onSelect(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _open(context),
        borderRadius: BorderRadius.circular(18),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              constraints: const BoxConstraints(maxWidth: 200),
              margin: const EdgeInsets.only(bottom: 28, right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xF21A222C),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kTomoeCyan.withValues(alpha: .55)),
                boxShadow: [
                  BoxShadow(
                    color: kTomoeCyan.withValues(alpha: .18),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '切换模型',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w600,
                      color: kTomoeCyan.withValues(alpha: .95),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _short,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.white, height: 1.25),
                  ),
                ],
              ),
            ),
            TomoeMascot(size: 128, replayToken: replayToken),
          ],
        ),
      ),
    );
  }
}

/// Harness-like frosted glass pill for the composer.
class GlassComposer extends StatelessWidget {
  final Widget child;
  const GlassComposer({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        color: const Color(0xF214161C),
        border: Border.all(color: const Color(0x665EC8E8), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .55),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: const Color(0xFF5EC8E8).withValues(alpha: .12),
            blurRadius: 18,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 2), child: child),
          Container(
            height: 2,
            margin: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: const LinearGradient(
                colors: [Color(0x005EC8E8), Color(0xFF5EC8E8), Color(0x005EC8E8)],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'chat_content.dart';

class ChatReplyBody extends StatelessWidget {
  final String answer, process, original, excerptLabel, technicalDetail, actionLabel, secondaryActionLabel;
  final VoidCallback? onRetryChinese, onAction, onSecondaryAction;
  const ChatReplyBody({
    super.key,
    required this.answer,
    this.process = '',
    this.original = '',
    this.excerptLabel = '',
    this.technicalDetail = '',
    this.actionLabel = '',
    this.secondaryActionLabel = '',
    this.onRetryChinese,
    this.onAction,
    this.onSecondaryAction,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (excerptLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(excerptLabel, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            ),
          SelectableText(
            answer.isNotEmpty ? answer : noFinalAnswer,
            style: const TextStyle(color: Color(0xFFF1F5F6), height: 1.65, fontSize: 14),
          ),
          if ((onAction != null && actionLabel.isNotEmpty) ||
              (onSecondaryAction != null && secondaryActionLabel.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (onAction != null && actionLabel.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: onAction,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.task_alt, size: 15),
                      label: Text(actionLabel, style: const TextStyle(fontSize: 12)),
                    ),
                  if (onSecondaryAction != null && secondaryActionLabel.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: onSecondaryAction,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.dashboard_outlined, size: 14),
                      label: Text(secondaryActionLabel, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
          if (onRetryChinese != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton.icon(
                onPressed: onRetryChinese,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: const Color(0xFF91E6DF),
                ),
                icon: const Icon(Icons.translate, size: 14),
                label: const Text('换中文模型重答', style: TextStyle(fontSize: 12)),
              ),
            ),
          if (original.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                key: ValueKey('unconfirmed-original-${original.hashCode}'),
                initiallyExpanded: false,
                maintainState: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('查看原文', style: TextStyle(fontSize: 12, color: Colors.white60)),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      original,
                      style: const TextStyle(fontSize: 12, color: Colors.white54, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          if (process.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                key: ValueKey('returned-process-${process.hashCode}'),
                initiallyExpanded: false,
                maintainState: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('查看过程', style: TextStyle(fontSize: 12, color: Colors.white60)),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      process,
                      style: const TextStyle(fontSize: 12, color: Colors.white54, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          if (technicalDetail.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                key: ValueKey('runtime-detail-${technicalDetail.hashCode}'),
                initiallyExpanded: false,
                maintainState: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('查看技术详情', style: TextStyle(fontSize: 12, color: Colors.white60)),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      technicalDetail,
                      style: const TextStyle(fontFamily: 'Consolas', fontSize: 11, color: Colors.white54, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
}

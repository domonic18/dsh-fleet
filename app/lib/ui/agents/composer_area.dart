import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/composer.dart';
import 'attachment_chips.dart';
import 'capsules.dart';

/// 输入区：权限胶囊行 + 待发附件 + 输入框；与时间线同宽（720）居中
class ComposerArea extends StatelessWidget {
  const ComposerArea({
    required this.controller,
    required this.conversation,
    required this.agent,
    required this.running,
    required this.pending,
    required this.uploading,
    required this.onSend,
    required this.onCancel,
    required this.onModel,
    required this.onMode,
    required this.onRemovePending,
    required this.onAttach,
    super.key,
  });

  final TextEditingController controller;
  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool running;
  final List<AttachmentMeta> pending;
  final bool uploading;
  final VoidCallback onSend;
  final VoidCallback onCancel;
  final void Function(CatalogItem agent, Rect anchor) onModel;
  final void Function(CatalogItem agent, Rect anchor) onMode;
  final ValueChanged<AttachmentMeta> onRemovePending;
  final VoidCallback? onAttach;

  @override
  Widget build(BuildContext context) {
    final agent = this.agent;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (agent != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AgentCapsules(
                    conversation: conversation,
                    agent: agent,
                    running: running,
                    onModel: (anchor) => onModel(agent, anchor),
                    onMode: (anchor) => onMode(agent, anchor),
                    showModel: false,
                  ),
                ),
              ),
            if (pending.isNotEmpty || uploading)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: uploading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : AttachmentChips(pending, conversationId: conversation.id, onRemove: onRemovePending),
                ),
              ),
            PromptComposer(
              controller: controller,
              running: running,
              onSend: onSend,
              onAttach: onAttach,
              onCancel: onCancel,
              hint: '给 ${agent?.label ?? conversation.agentId} 发消息…',
            ),
          ],
        ),
      ),
    );
  }
}

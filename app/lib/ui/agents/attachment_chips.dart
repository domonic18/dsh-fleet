import 'package:material_ui/material_ui.dart';

import '../../client/attachment_api.dart';
import '../../client/dto.dart';
import '../common/format.dart';

class AttachmentChips extends StatelessWidget {
  const AttachmentChips(this.attachments, {required this.conversationId, this.onRemove, super.key});

  final List<AttachmentMeta> attachments;
  final String conversationId;
  final ValueChanged<AttachmentMeta>? onRemove;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final attachment in attachments)
          _AttachmentChip(
            attachment,
            conversationId: conversationId,
            onRemove: onRemove == null ? null : () => onRemove!(attachment),
          ),
      ],
    );
  }
}

class _AttachmentChip extends StatelessWidget {
  const _AttachmentChip(this.attachment, {required this.conversationId, this.onRemove});

  final AttachmentMeta attachment;
  final String conversationId;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final thumbnail = attachment.isImage;
    return Tooltip(
      message: '${attachment.name} · ${formatByteSize(attachment.size)}',
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (thumbnail)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.network(
                  attachmentUrl(conversationId, attachment.id),
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Icons.broken_image_outlined, size: 20),
                  ),
                ),
              )
            else ...[
              const Icon(Icons.insert_drive_file_outlined, size: 20),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(attachment.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 4),
              Text(formatByteSize(attachment.size), style: TextStyle(fontSize: 11, color: scheme.outline)),
            ],
            if (onRemove != null)
              IconButton(
                tooltip: '移除附件',
                icon: const Icon(Icons.close, size: 16),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                onPressed: onRemove,
              ),
          ],
        ),
      ),
    );
  }
}

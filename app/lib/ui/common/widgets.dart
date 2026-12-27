import 'dart:convert';

import 'package:material_ui/material_ui.dart';

(String, Color) statusPresentation(String status) => switch (status) {
  'running' => ('运行中', Colors.blue),
  'pending' => ('待处理', Colors.orange),
  'idle' => ('空闲', Colors.grey),
  'ready' => ('就绪', Colors.green),
  'done' || 'resolved' || 'answered' || 'ok' => ('完成', Colors.green),
  'failed' || 'error' => ('失败', Colors.red),
  'interrupted' => ('中断', Colors.grey),
  'cancelled' => ('已取消', Colors.grey),
  _ => (status, Colors.grey),
};

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = statusPresentation(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
      child: Text(label, style: TextStyle(color: color, fontSize: 12)),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (_, color) = statusPresentation(status);
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class JsonCard extends StatelessWidget {
  const JsonCard(this.data, {super.key});

  final Object? data;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SelectableText(
          const JsonEncoder.withIndent('  ').convert(data),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    );
  }
}

class BannerCard extends StatelessWidget {
  const BannerCard({required this.icon, required this.title, this.body, this.trailing, this.color, super.key});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;
    final body = this.body;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: tint),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
                ?trailing,
              ],
            ),
            if (body != null && body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(body, style: const TextStyle(fontSize: 13)),
              ),
          ],
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.grey)),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(this.text, {super.key, this.icon = Icons.inbox_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 8),
          Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline)),
        ],
      ),
    );
  }
}

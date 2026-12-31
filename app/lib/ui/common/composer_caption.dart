import 'package:material_ui/material_ui.dart';

/// 输入区下方的居中小字底注（「本机 · 机器人名」）
class ComposerCaption extends StatelessWidget {
  const ComposerCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

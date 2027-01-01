import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/session_selection.dart';
import 'session_title_strips.dart';
import 'title_bar.dart';
import 'title_bar_frame.dart';

class SessionTitleStrip extends ConsumerWidget {
  const SessionTitleStrip({required this.panelFits, super.key});

  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(effectiveSelectionProvider)) {
      ConversationSelection(:final conversationId) => ConversationStrip(
        conversationId: conversationId,
        panelFits: panelFits,
      ),
      DshSessionSelection(:final sessionId) => DshStrip(sessionId: sessionId, panelFits: panelFits),
      BotSelection(:final workspaceId) => StripFrame(
        actions: const [],
        tab: BotTab(workspaceId: workspaceId),
      ),
      NoSelection() => const StripFrame(actions: [], tab: SizedBox.shrink()),
    };
  }
}

class DevicesTitleStrip extends StatelessWidget {
  const DevicesTitleStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.centerLeft,
      child: SessionTitleTab(title: '设备'),
    );
  }
}

class SettingsTitleStrip extends StatelessWidget {
  const SettingsTitleStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.centerLeft,
      child: SessionTitleTab(title: '设置'),
    );
  }
}

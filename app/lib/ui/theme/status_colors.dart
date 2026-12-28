import 'package:material_ui/material_ui.dart';

/// 语义状态色（运行/待处理/成功/失败/弱化）；裸 MaterialApp 的测试环境走 fallback。
class AppStatusColors extends ThemeExtension<AppStatusColors> {
  const AppStatusColors({
    required this.running,
    required this.pending,
    required this.ok,
    required this.failed,
    required this.muted,
  });

  static const fallback = AppStatusColors(
    running: Color(0xFF64B5F6),
    pending: Color(0xFFFFB74D),
    ok: Color(0xFF81C784),
    failed: Color(0xFFE57373),
    muted: Color(0xFF9E9E9E),
  );

  final Color running;
  final Color pending;
  final Color ok;
  final Color failed;
  final Color muted;

  static AppStatusColors of(BuildContext context) =>
      Theme.of(context).extension<AppStatusColors>() ?? fallback;

  @override
  AppStatusColors copyWith({
    Color? running,
    Color? pending,
    Color? ok,
    Color? failed,
    Color? muted,
  }) => AppStatusColors(
    running: running ?? this.running,
    pending: pending ?? this.pending,
    ok: ok ?? this.ok,
    failed: failed ?? this.failed,
    muted: muted ?? this.muted,
  );

  @override
  AppStatusColors lerp(ThemeExtension<AppStatusColors>? other, double t) {
    if (other is! AppStatusColors) return this;
    return AppStatusColors(
      running: Color.lerp(running, other.running, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      failed: Color.lerp(failed, other.failed, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

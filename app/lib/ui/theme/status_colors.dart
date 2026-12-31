import 'package:material_ui/material_ui.dart';

/// 语义状态色（运行/待处理/成功/失败/弱化）+ git 变更五色；裸 MaterialApp 的测试环境走 fallback。
class AppStatusColors extends ThemeExtension<AppStatusColors> {
  const AppStatusColors({
    required this.running,
    required this.pending,
    required this.ok,
    required this.failed,
    required this.muted,
    this.gitModified = fallbackGitModified,
    this.gitAdded = fallbackGitAdded,
    this.gitDeleted = fallbackGitDeleted,
    this.gitRenamed = fallbackGitRenamed,
    this.gitConflict = fallbackGitConflict,
  });

  static const fallbackGitModified = Color(0xFFE2C08D);
  static const fallbackGitAdded = Color(0xFF73C991);
  static const fallbackGitDeleted = Color(0xFFF14C4C);
  static const fallbackGitRenamed = Color(0xFF4FC1FF);
  static const fallbackGitConflict = Color(0xFFE070C8);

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
  final Color gitModified;
  final Color gitAdded;
  final Color gitDeleted;
  final Color gitRenamed;
  final Color gitConflict;

  static AppStatusColors of(BuildContext context) =>
      Theme.of(context).extension<AppStatusColors>() ?? fallback;

  @override
  AppStatusColors copyWith({
    Color? running,
    Color? pending,
    Color? ok,
    Color? failed,
    Color? muted,
    Color? gitModified,
    Color? gitAdded,
    Color? gitDeleted,
    Color? gitRenamed,
    Color? gitConflict,
  }) => AppStatusColors(
    running: running ?? this.running,
    pending: pending ?? this.pending,
    ok: ok ?? this.ok,
    failed: failed ?? this.failed,
    muted: muted ?? this.muted,
    gitModified: gitModified ?? this.gitModified,
    gitAdded: gitAdded ?? this.gitAdded,
    gitDeleted: gitDeleted ?? this.gitDeleted,
    gitRenamed: gitRenamed ?? this.gitRenamed,
    gitConflict: gitConflict ?? this.gitConflict,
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
      gitModified: Color.lerp(gitModified, other.gitModified, t)!,
      gitAdded: Color.lerp(gitAdded, other.gitAdded, t)!,
      gitDeleted: Color.lerp(gitDeleted, other.gitDeleted, t)!,
      gitRenamed: Color.lerp(gitRenamed, other.gitRenamed, t)!,
      gitConflict: Color.lerp(gitConflict, other.gitConflict, t)!,
    );
  }
}

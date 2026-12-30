import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/preferences/github_token_controller.dart';
import '../../../../core/shared/local_content_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../application/github_rate_limit_check_controller.dart';
import '../../domain/github_rate_limit.dart';

class GitHubTokenCard extends ConsumerStatefulWidget {
  const GitHubTokenCard({super.key});

  @override
  ConsumerState<GitHubTokenCard> createState() => _GitHubTokenCardState();
}

class _GitHubTokenCardState extends ConsumerState<GitHubTokenCard> {
  // 仅承载输入框这类页面私有且短命的 UI 状态;配额等业务状态在 provider 中。
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokenState = ref.watch(githubTokenControllerProvider);
    final rateLimit = ref.watch(githubRateLimitCheckProvider);
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: l10n.tr('profile.token.title'),
            subtitle: l10n.tr('profile.token.subtitle'),
            trailing: _StatusPill(label: tokenState.hasToken ? tokenState.maskedToken : l10n.tr('profile.token.not_configured'), active: tokenState.hasToken),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _controller,
            obscureText: true,
            decoration: InputDecoration(labelText: l10n.tr('profile.token.hint'), hintText: l10n.tr('profile.token.hint_placeholder')),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(l10n.tr('profile.token.security_notice'), style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant, height: 1.4)),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined, size: 16), label: Text(l10n.tr('profile.token.save'))),
              const SizedBox(width: AppSpacing.sm),
              OutlinedButton.icon(onPressed: tokenState.hasToken ? _clear : null, icon: const Icon(Icons.delete_outline, size: 16), label: Text(l10n.tr('profile.token.clear'))),
              const SizedBox(width: AppSpacing.sm),
              OutlinedButton.icon(onPressed: rateLimit?.isLoading == true ? null : _checkQuota, icon: const Icon(Icons.speed_rounded, size: 16), label: Text(l10n.tr('profile.token.check_quota'))),
            ],
          ),
          if (rateLimit != null) ...[const SizedBox(height: AppSpacing.md), _RateLimitStatus(value: rateLimit)],
        ],
      ),
    );
  }

  /* 保存完成后清空输入；持久化失败保留输入供重试。 */
  Future<void> _save() async {
    try {
      await ref.read(githubTokenControllerProvider.notifier).setToken(_controller.text);
    } catch (_) {
      _showPersistenceFailure();
      return;
    }
    if (!mounted) {
      return;
    }
    // token 已变更,旧的配额结果不再可信。
    ref.read(githubRateLimitCheckProvider.notifier).reset();
    _controller.clear();
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.tr('profile.token.saved'))));
  }

  /* 清除失败保留已有状态，避免界面宣告未持久化的成功。 */
  Future<void> _clear() async {
    try {
      await ref.read(githubTokenControllerProvider.notifier).clear();
      // 清除凭据后同步清掉设备流登录缓存的 GitHub 身份,避免界面仍显示「已连接」。
      await ref.read(localContentControllerProvider.notifier).clearCachedUser();
    } catch (_) {
      _showPersistenceFailure();
      return;
    }
    if (!mounted) {
      return;
    }
    // 已清除 token,配额胶囊必须一起消失,避免展示上一个凭据的结果。
    ref.read(githubRateLimitCheckProvider.notifier).reset();
    _controller.clear();
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.tr('profile.token.cleared'))));
  }

  /* 使用通用失败文案，不展示可能含凭据的插件异常。 */
  void _showPersistenceFailure() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).tr('error_view.unknown'))));
    }
  }

  Future<void> _checkQuota() => ref.read(githubRateLimitCheckProvider.notifier).check();
}

class _RateLimitStatus extends StatelessWidget {
  const _RateLimitStatus({required this.value});

  final AsyncValue<GitHubRateLimitSnapshot> value;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return value.when(
      loading: () => Row(
        children: [
          SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary)),
          const SizedBox(width: AppSpacing.sm),
          Text(l10n.tr('profile.token.checking'), style: AppTypography.labelMedium.copyWith(color: colors.onSurfaceVariant)),
        ],
      ),
      error: (_, __) => Text(l10n.tr('profile.token.check_failed'), style: AppTypography.labelMedium.copyWith(color: AppColors.danger)),
      data: (snapshot) => Column(
        children: [
          _QuotaRow(label: l10n.tr('profile.token.rest_core'), bucket: snapshot.core),
          const SizedBox(height: AppSpacing.xs),
          _QuotaRow(label: l10n.tr('profile.token.search_api'), bucket: snapshot.search),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(l10n.tr('profile.token.check_time').replaceAll('{time}', _formatTime(snapshot.checkedAt)), style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

class _QuotaRow extends StatelessWidget {
  const _QuotaRow({required this.label, required this.bucket});

  final String label;
  final GitHubRateLimitBucket bucket;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ratio = bucket.limit == 0 ? 0.0 : bucket.remaining / bucket.limit;
    final accent = ratio > 0.35 ? AppColors.success : AppColors.warning;
    return Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(label, style: AppTypography.labelMedium.copyWith(color: colors.onSurfaceVariant)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(value: ratio.clamp(0, 1), minHeight: 7, color: accent, backgroundColor: colors.surfaceContainerHighest),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          '${bucket.remaining}/${bucket.limit}',
          style: AppTypography.labelMedium.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(_formatTime(bucket.resetAt), style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant)),
      ],
    );
  }
}

String _formatTime(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final color = active ? AppColors.success : (isLight ? AppColors.textMutedLight : AppColors.textMutedDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

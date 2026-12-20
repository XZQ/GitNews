import 'package:flutter/material.dart';

import '../../../../core/config/app_info_config.dart';
import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/section_header.dart';
import 'profile_atoms.dart';

/*
*「关于」卡片:展示应用版本、构建号与项目主页。
*
*版本与构建号读取 [AppInfoConfig],不再手写版本字面量。
*/
class ProfileAboutCard extends StatelessWidget {
  const ProfileAboutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: l10n.tr('profile.about.title'), subtitle: l10n.tr('profile.about.subtitle')),
          const SizedBox(height: AppSpacing.md),
          ProfileAboutRow(label: l10n.tr('profile.about.version'), value: AppInfoConfig.versionName),
          ProfileAboutRow(label: l10n.tr('profile.about.build'), value: AppInfoConfig.buildNumber),
          ProfileAboutRow(label: l10n.tr('profile.about.site'), value: AppInfoConfig.projectUrl),
        ],
      ),
    );
  }
}

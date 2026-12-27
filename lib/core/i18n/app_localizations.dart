import 'package:flutter/material.dart';

import 'strings_en_us.dart';
import 'strings_zh_cn.dart';

/*
*应用本地化字符串集合。
*
*已建成 zh-CN / en-US 双语表(strings_zh_cn.dart / strings_en_us.dart),
*两侧 key 集合保持对称。展示文案一律经 `tr(key)` 取词,不得在 widget
*里硬编码自然语言;新增文案时 zh/en 两侧同步添 key。
*
*回退链:当前 locale 表 → en-US 表 → key 本身;`of()` 在无 Localizations
*时回退 en-US。不引入 `intl` / `easy_localization` 等三方包,避免新增
*构建依赖;如未来需要复数/性别变体,再评估切到 `intl` + ARB。
*/
class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static AppLocalizations of(BuildContext context) {
    final instance = Localizations.of<AppLocalizations>(context, AppLocalizations);
    return instance ?? AppLocalizations(fallbackLocale);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  // 默认支持的 locale 列表。zh-CN 为主翻译,en-US 为兜底。
  static const supportedLocales = <Locale>[Locale('zh', 'CN'), Locale('en', 'US')];

  // 默认 locale:找不到匹配时回落到 en-US。
  static const fallbackLocale = Locale('en', 'US');

  static const Map<String, Map<String, String>> _localizedStrings = {'zh': stringsZhCN, 'en': stringsEnUS};

  String tr(String key) => trFor(locale.languageCode, key);

  /* 按 key 取词,两侧表均无定义时返回 [fallback](供带缓存或动态 ID 的领域实体使用)。 */
  String trOrFallback(String key, String fallback) {
    final map = _localizedStrings[locale.languageCode] ?? stringsEnUS;
    return map[key] ?? stringsEnUS[key] ?? fallback;
  }

  /* 无 BuildContext 的出口(系统通知等)按语言码取词,回退链与 [tr] 相同。 */
  static String trFor(String languageCode, String key) {
    final map = _localizedStrings[languageCode] ?? stringsEnUS;
    return map[key] ?? stringsEnUS[key] ?? key;
  }

  String get appName => tr('app.name');
  String get retry => tr('common.retry');
  String get empty => tr('common.empty');
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ['zh', 'en'].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) async => AppLocalizations(locale);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

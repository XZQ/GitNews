import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences/preferences_write.dart';
import '../di/providers.dart';

const String aiNewsRemindersEnabledPreferenceKey = 'ai_news_reminders_enabled';

class AiNewsReminderPreferences extends Notifier<bool> {
  @override
  bool build() {
    return ref.read(sharedPreferencesProvider).getBool(aiNewsRemindersEnabledPreferenceKey) ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await writePreference(ref.read(sharedPreferencesProvider).setBool(aiNewsRemindersEnabledPreferenceKey, enabled), op: 'ai_news_reminders');
  }
}

final aiNewsReminderPreferencesProvider = NotifierProvider<AiNewsReminderPreferences, bool>(AiNewsReminderPreferences.new);

import '../utils/app_logger.dart';

/*
*SharedPreferences 的写入失败只返回 false、不抛错。各处统一经此检查并留痕,
*避免设置在磁盘写满等情况下静默丢失。
*/
Future<bool> writePreference(Future<bool> write, {required String op}) async {
  final saved = await write;
  if (!saved) {
    AppLogger.warn('preferences.writeFailed', meta: {'op': op});
  }
  return saved;
}

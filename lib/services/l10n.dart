import 'local_storage.dart';

class L10n {
  L10n._();

  static const String _key = 'language';

  static String get language => LocalStorage.instance.getString(_key) ?? 'zh';

  static bool get isEnglish => language == 'en';

  static String t(String zh, String en) => isEnglish ? en : zh;
}

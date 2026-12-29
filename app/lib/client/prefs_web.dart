import 'package:web/web.dart' as web;

String? readPref(String key) => web.window.localStorage.getItem(key);

void writePref(String key, String value) => web.window.localStorage.setItem(key, value);

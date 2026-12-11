// 位置记录：把视频播放进度、文本阅读滚动位置存到本地。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 按文件路径保存一个数值（视频为秒，阅读为滚动偏移）
class PositionStore {
  PositionStore(this._prefs, this._key);

  final SharedPreferences _prefs;
  final String _key;

  /// 读取全部记录，数据损坏时返回空表
  Map<String, double> _load() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((key, value) => MapEntry(key, (value as num).toDouble()));
    } catch (_) {
      return {};
    }
  }

  /// 取某个文件的记录位置
  double? get(String path) => _load()[path];

  /// 保存位置；值不大于 0 时清除记录
  Future<void> save(String path, double value) async {
    final map = _load();
    if (value <= 0) {
      map.remove(path);
    } else {
      map[path] = value;
    }
    await _prefs.setString(_key, jsonEncode(map));
  }
}

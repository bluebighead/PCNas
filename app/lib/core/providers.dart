// 全局状态与依赖注入：会话管理、API 客户端、目录数据请求。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'models.dart';

/// SharedPreferences 单例，在 main() 中通过 override 注入
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('必须在 ProviderScope 中注入'),
);

/// 会话状态：服务器地址 + 登录令牌 + 服务器名称
class SessionState {
  const SessionState({this.baseUrl, this.token, this.serverName});

  final String? baseUrl;
  final String? token;
  final String? serverName;

  bool get isLoggedIn => baseUrl != null && token != null;
}

/// 会话控制器：负责登录、退出与本地持久化
class SessionNotifier extends Notifier<SessionState> {
  static const _kBaseUrl = 'server_url';
  static const _kToken = 'access_token';
  static const _kName = 'server_name';

  @override
  SessionState build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return SessionState(
      baseUrl: prefs.getString(_kBaseUrl),
      token: prefs.getString(_kToken),
      serverName: prefs.getString(_kName),
    );
  }

  /// 连接并登录：先 ping 确认地址，再用 PIN 换取令牌
  Future<void> login({required String baseUrl, required String pin}) async {
    final client = ApiClient(baseUrl: baseUrl);
    final info = await client.ping(); // 地址不通会在这里抛出异常
    final token = await client.login(pin);
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setString(_kBaseUrl, baseUrl);
    await prefs.setString(_kToken, token);
    await prefs.setString(_kName, info.name);
    state = SessionState(baseUrl: baseUrl, token: token, serverName: info.name);
  }

  /// 退出登录：清除令牌但保留服务器地址，方便下次快速重连
  Future<void> logout() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(_kToken);
    state = SessionState(baseUrl: state.baseUrl, serverName: state.serverName);
  }
}

final sessionProvider =
    NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

/// 已登录状态下的 API 客户端（会话变化时自动重建）
final apiClientProvider = Provider<ApiClient>((ref) {
  final session = ref.watch(sessionProvider);
  return ApiClient(baseUrl: session.baseUrl ?? '', token: session.token);
});

/// 磁盘分区列表请求
final drivesProvider = FutureProvider.autoDispose<List<DriveInfo>>((ref) {
  return ref.watch(apiClientProvider).getDrives();
});

/// 指定目录的内容请求（以路径为参数）
final listingProvider =
    FutureProvider.autoDispose.family<DirListing, String>((ref, path) {
  return ref.watch(apiClientProvider).listDir(path);
});

/// 收藏的文件夹路径（本地持久化）
class FavoritesNotifier extends Notifier<List<String>> {
  static const _key = 'favorite_paths';

  @override
  List<String> build() {
    return ref.watch(sharedPrefsProvider).getStringList(_key) ?? [];
  }

  /// 切换收藏状态
  Future<void> toggle(String path) async {
    final next = [...state];
    if (!next.remove(path)) {
      next.insert(0, path);
    }
    await ref.read(sharedPrefsProvider).setStringList(_key, next);
    state = next;
  }
}

final favoritesProvider =
    NotifierProvider<FavoritesNotifier, List<String>>(FavoritesNotifier.new);

/// 最近访问的文件夹路径（最多保留 10 个）
class RecentsNotifier extends Notifier<List<String>> {
  static const _key = 'recent_paths';
  static const _maxCount = 10;

  @override
  List<String> build() {
    return ref.watch(sharedPrefsProvider).getStringList(_key) ?? [];
  }

  /// 记录一次访问（去重并置顶）
  Future<void> add(String path) async {
    final next = [path, ...state.where((item) => item != path)];
    if (next.length > _maxCount) {
      next.removeRange(_maxCount, next.length);
    }
    await ref.read(sharedPrefsProvider).setStringList(_key, next);
    state = next;
  }

  /// 清空最近访问
  Future<void> clear() async {
    await ref.read(sharedPrefsProvider).remove(_key);
    state = [];
  }
}

final recentsProvider =
    NotifierProvider<RecentsNotifier, List<String>>(RecentsNotifier.new);

/// 回到主页信号：其他页面点主页按钮时通知文件浏览页重置到盘符列表
final goHomeProvider = StateProvider<int>((ref) => 0);

/// 自定义下载保存目录；null 表示系统默认 Download
class DownloadDirNotifier extends Notifier<String?> {
  static const _key = 'download_dir';

  @override
  String? build() {
    return ref.watch(sharedPrefsProvider).getString(_key);
  }

  /// 保存目录；传 null 恢复默认
  Future<void> setPath(String? path) async {
    final prefs = ref.read(sharedPrefsProvider);
    if (path == null || path.isEmpty) {
      await prefs.remove(_key);
      state = null;
    } else {
      await prefs.setString(_key, path);
      state = path;
    }
  }
}

final downloadDirProvider =
    NotifierProvider<DownloadDirNotifier, String?>(DownloadDirNotifier.new);

/// 主页是否展示"最近访问"
class ShowRecentsNotifier extends Notifier<bool> {
  static const _key = 'show_recents';

  @override
  bool build() {
    return ref.watch(sharedPrefsProvider).getBool(_key) ?? true;
  }

  Future<void> setValue(bool value) async {
    await ref.read(sharedPrefsProvider).setBool(_key, value);
    state = value;
  }
}

final showRecentsProvider =
    NotifierProvider<ShowRecentsNotifier, bool>(ShowRecentsNotifier.new);

// PC-NAS 手机客户端入口：初始化本地存储并启动应用。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/providers.dart';
import 'features/browser/browser_page.dart';
import 'features/connect/connect_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 预先加载本地存储，让会话状态可以同步读取
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: const PcNasApp(),
    ),
  );
}

/// 应用根组件：根据登录状态决定显示连接页还是文件浏览页
class PcNasApp extends ConsumerWidget {
  const PcNasApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return MaterialApp(
      title: 'PC-NAS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0FDC78),
      ),
      home: session.isLoggedIn ? const BrowserPage() : const ConnectPage(),
    );
  }
}

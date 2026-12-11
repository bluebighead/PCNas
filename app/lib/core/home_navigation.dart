// 主页导航：任意页面都可以一键回到 App 主页（盘符列表）。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// 回到主页：通知文件浏览页重置状态，并关闭所有上层页面。
void goHome(BuildContext context) {
  ProviderScope.containerOf(context, listen: false)
      .read(goHomeProvider.notifier)
      .state++;
  Navigator.of(context).popUntil((route) => route.isFirst);
}

// 冒烟测试：未登录时应显示连接页。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pcnas_app/core/providers.dart';
import 'package:pcnas_app/main.dart';

void main() {
  testWidgets('未登录时显示连接页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: const PcNasApp(),
      ),
    );

    expect(find.text('连接到 PC-NAS'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
  });
}

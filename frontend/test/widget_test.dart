import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bhasha_bridge/app.dart';
import 'package:bhasha_bridge/core/constants/app_strings.dart';

void main() {
  testWidgets('App starts on the splash screen and moves to account creation',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: BhashaBridgeApp()));
    expect(find.text(AppStrings.appName), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.createAccountTitle), findsOneWidget);
  });
}

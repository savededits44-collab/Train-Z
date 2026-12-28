import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/theme/app_theme.dart';
import 'package:trainuspro/widgets/app_widgets.dart';
import 'package:trainuspro/widgets/design_system.dart';

void main() {
  testWidgets('AppCachedAvatar renders fallback initial and Hero tag',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: Center(
            child: AppCachedAvatar(
              imageUrl: null,
              fallbackText: 'Rohan',
              radius: 28,
              heroTag: 'trainer-avatar-abc',
            ),
          ),
        ),
      ),
    );

    expect(find.text('R'), findsOneWidget);
    expect(find.byType(Hero), findsOneWidget);
    final hero = tester.widget<Hero>(find.byType(Hero));
    expect(hero.tag, 'trainer-avatar-abc');
  });

  testWidgets('TrainerListSkeleton works in dark mode with reduce motion',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              child: TrainerListSkeleton(count: 2),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(TrainerCardSkeleton), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppSuccessCheckmark settles immediately with reduce motion',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: AppSuccessCheckmark(triggerHaptic: false),
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shared form widgets adapt to dark mode cleanly', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const AppLogo(),
                AppTextField(
                  controller: controller,
                  label: 'Email',
                  icon: Icons.email_outlined,
                ),
                AppPrimaryButton(label: 'Continue', onTap: () {}),
                const OrDivider(),
                GoogleSignInButton(onTap: () {}),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppCachedAvatar and resolveAppImageProvider handle data:image URIs',
      (tester) async {
    const sampleDataUri =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

    expect(decodeDataImageBytes(sampleDataUri), isNotNull);
    expect(resolveAppImageProvider(sampleDataUri), isA<MemoryImage>());
    expect(resolveAppImageProvider('https://example.com/a.jpg'), isA<NetworkImage>());
    expect(resolveAppImageProvider('   '), isNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: Center(
            child: AppCachedAvatar(
              imageUrl: sampleDataUri,
              fallbackText: 'Ayan',
              radius: 28,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

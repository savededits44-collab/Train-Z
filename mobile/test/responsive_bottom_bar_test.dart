import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/client/presentation/widgets/client_bottom_nav.dart';
import 'package:trainuspro/widgets/app_widgets.dart';

void main() {
  group('ResponsiveBottomBar', () {
    for (final width in [320.0, 360.0, 412.0, 800.0]) {
      testWidgets(
        'keeps button cleanly above 48px nav bar without overflow at ${width.toInt()}px',
        (tester) async {
          const navBarHeight = 48.0;
          const screenHeight = 760.0;

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, screenHeight);
          tester.view.padding = const FakeViewPadding(bottom: navBarHeight);
          tester.view.viewPadding = const FakeViewPadding(bottom: navBarHeight);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.view.resetPadding();
            tester.view.resetViewPadding();
          });

          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: Scaffold(
                body: const Center(child: Text('Body')),
                bottomNavigationBar: ResponsiveBottomBar(
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {},
                      child: const Text(
                        'Confirm & Continue Booking',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final btnRect = tester.getRect(find.byType(ElevatedButton));
          final barRect = tester.getRect(find.byType(ResponsiveBottomBar));
          // Bar must hug its content height and never consume the screen body.
          expect(barRect.height, lessThan(180));
          // Button bottom edge must stay strictly above the 48px system nav bar.
          expect(btnRect.bottom, lessThanOrEqualTo(screenHeight - navBarHeight));
          // Button must not trim left or right edges.
          expect(btnRect.left, greaterThanOrEqualTo(0));
          expect(btnRect.right, lessThanOrEqualTo(width));
        },
      );
    }

    testWidgets('adds minimum breathing room when system nav inset is 0',
        (tester) async {
      const screenHeight = 760.0;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, screenHeight);
      tester.view.padding = FakeViewPadding.zero;
      tester.view.viewPadding = FakeViewPadding.zero;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
        tester.view.resetViewPadding();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: ResponsiveBottomBar(
              bottomMinPadding: 10,
              child: ElevatedButton(
                onPressed: () {},
                child: const Text('Save'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final btnRect = tester.getRect(find.byType(ElevatedButton));
      expect(screenHeight - btnRect.bottom, greaterThanOrEqualTo(10));
    });
  });

  group('ClientBottomNav responsiveness', () {
    for (var tab = 0; tab < 5; tab++) {
      testWidgets(
        'renders tab $tab with zero overflow on 320px screen at 1.3x text scale',
        (tester) async {
          const navBarHeight = 48.0;
          const screenHeight = 640.0;
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(320, screenHeight);
          tester.view.padding = const FakeViewPadding(bottom: navBarHeight);
          tester.view.viewPadding = const FakeViewPadding(bottom: navBarHeight);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.view.resetPadding();
            tester.view.resetViewPadding();
          });

          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: Scaffold(
                body: const SizedBox.shrink(),
                bottomNavigationBar: ClientBottomNav(
                  currentIndex: tab,
                  unreadMessageCount: 2,
                  onTap: (_) {},
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final barRect = tester.getRect(find.byType(ClientBottomNav));
          expect(barRect.right, lessThanOrEqualTo(320));
          expect(barRect.bottom, equals(screenHeight));
          // Regression guard: bottom nav must stay compact and never swallow Scaffold.body.
          expect(barRect.height, lessThan(160));

          // Active pill / button content stays strictly above the 48px system nav bar.
          final inkRect = tester.getRect(find.byType(InkWell).at(tab));
          expect(inkRect.bottom, lessThanOrEqualTo(screenHeight - navBarHeight));
        },
      );
    }
  });
}

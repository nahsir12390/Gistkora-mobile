import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/app/gistkora_app.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';

Future<ProviderContainer> launch(WidgetTester tester) async {
  final container = ProviderContainer(
    overrides: [sessionProvider.overrideWith((ref) async => null)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const GistKoraApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('preview deep links obey the build gate', (tester) async {
    final container = await launch(tester);
    container.read(routerProvider).go('/preview/person/tobi');
    await tester.pumpAndSettle();
    expect(
      find.text('Tobi A.'),
      previewEnabled ? findsOneWidget : findsNothing,
    );
    expect(
      find.text('Get started'),
      previewEnabled ? findsNothing : findsOneWidget,
    );
  });

  testWidgets('profile identity and owned actions differ', (tester) async {
    final container = await launch(tester);
    final router = container.read(routerProvider);
    router.go('/preview/profile');
    await tester.pumpAndSettle();
    expect(find.text('Amina Yusuf'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('Send connection request'), findsNothing);
    router.go('/preview/person/tobi');
    await tester.pumpAndSettle();
    expect(find.text('Tobi A.'), findsOneWidget);
    expect(find.text('Aisha Bello'), findsNothing);
    expect(find.byTooltip('Safety options'), findsOneWidget);
    expect(find.text('Send connection request'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);
  }, skip: !previewEnabled);

  testWidgets('trail opens Tobi and tab switching preserves the trail', (
    tester,
  ) async {
    final container = await launch(tester);
    container.read(routerProvider).go('/preview/trail');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    expect(find.text('Find people you click with'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Gist Trail'), findsOneWidget);
    final viewProfile = find.text('View Tobi’s profile');
    await tester.scrollUntilVisible(viewProfile, 180);
    await tester.tap(viewProfile);
    await tester.pumpAndSettle();
    expect(find.text('Tobi A.'), findsOneWidget);
    expect(find.text('Aisha Bello'), findsNothing);
  }, skip: !previewEnabled);

  testWidgets(
    'compact conversation keeps composer above keyboard without tabs',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final container = await launch(tester);
      container.read(routerProvider).go('/preview/chats');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aisha Bello'));
      await tester.pumpAndSettle();
      expect(find.text('Discover'), findsNothing);
      final composer = find.byKey(const Key('message-composer'));
      await tester.enterText(composer, 'Sample message');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(composer).dy, lessThanOrEqualTo(380));
      expect(find.byTooltip('Send message'), findsOneWidget);
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('Sample message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: !previewEnabled,
  );
}

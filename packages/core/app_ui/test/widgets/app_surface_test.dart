import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';

void main() {
  Widget host(Widget child, {ThemeData? theme}) {
    return MaterialApp(
      theme: theme ?? AppTheme.lightThemeFor(),
      home: Scaffold(body: child),
    );
  }

  testWidgets('page surface preserves its child', (tester) async {
    await tester.pumpWidget(
      host(const AppPageSurface(child: Center(child: Text('workspace')))),
    );

    expect(find.text('workspace'), findsOneWidget);
    expect(find.byType(Material), findsWidgets);
  });

  testWidgets(
    'the interface switch reframes contained empty states without lines',
    (tester) async {
      // 45 处空状态调用点必须跟着界面体系开关走，且旧画法不许被动过。
      Widget page(ThemeData? theme) => host(
        const SizedBox(
          width: 320,
          child: AppEmptyState(
            icon: Icons.inbox_rounded,
            title: 'No servers yet',
            message: 'Add a server to start a secure terminal session.',
            contained: true,
          ),
        ),
        theme: theme,
      );

      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-empty-state-shell')), findsNothing);
      final legacyBordered = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(AppEmptyState),
              matching: find.byType(Container),
            ),
          )
          .where(
            (box) =>
                box.decoration is BoxDecoration &&
                (box.decoration! as BoxDecoration).border != null,
          );
      expect(legacyBordered, isNotEmpty, reason: '旧画法必须还是带边框的盒子，开关没打开时不许变');

      await tester.pumpWidget(
        page(
          AppTheme.lightThemeFor().copyWith(
            extensions: const [AppUiStyleExtension(AppUiStyle.redesigned)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final shell = tester.widget<Container>(
        find.byKey(const ValueKey('app-empty-state-shell')),
      );
      final decoration = shell.decoration! as ShapeDecoration;
      expect(
        (decoration.shape as AppContinuousBorder).side,
        BorderSide.none,
        reason: '少线：空状态不再画边框，靠内容面与阴影分层',
      );
      expect(decoration.shadows, hasLength(1));
      expect(find.text('No servers yet'), findsOneWidget);
      expect(
        find.text('Add a server to start a secure terminal session.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('compact empty state keeps content and action visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 320,
          height: 480,
          child: AppEmptyState(
            icon: Icons.terminal_rounded,
            title: 'No servers yet',
            message: 'Add a server to start a secure terminal session.',
            compact: true,
            action: FilledButton(
              onPressed: () {},
              child: const Text('Add server'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('No servers yet'), findsOneWidget);
    expect(
      find.text('Add a server to start a secure terminal session.'),
      findsOneWidget,
    );
    expect(find.text('Add server'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('page header adapts to a narrow width', (tester) async {
    await tester.pumpWidget(
      host(
        const SizedBox(
          width: 340,
          child: AppPageHeader(
            title: 'Servers',
            subtitle: 'Three saved connections',
            icon: Icons.dns_rounded,
            trailing: IconButton(
              onPressed: null,
              icon: Icon(Icons.add_rounded),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Servers'), findsOneWidget);
    expect(find.text('Three saved connections'), findsOneWidget);
    expect(find.byIcon(Icons.dns_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('section card exposes a full expandable header target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var expanded = false;

      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 320,
              child: AppSectionCard(
                title: 'Advanced options',
                icon: Icons.tune_rounded,
                expanded: expanded,
                onHeaderTap: () => setState(() => expanded = !expanded),
                child: expanded ? const Text('Keep alive') : null,
              ),
            ),
          ),
        ),
      );
      final header = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Advanced options',
      );

      expect(find.text('Keep alive'), findsNothing);
      expect(
        tester.getSemantics(header),
        matchesSemantics(
          label: 'Advanced options',
          isButton: true,
          hasExpandedState: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(header);
      await tester.pumpAndSettle();

      expect(find.text('Keep alive'), findsOneWidget);
      expect(
        tester.getSemantics(header),
        matchesSemantics(
          label: 'Advanced options',
          isButton: true,
          hasExpandedState: true,
          isExpanded: true,
          hasTapAction: true,
        ),
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}

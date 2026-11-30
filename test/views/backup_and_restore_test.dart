import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';
import '../helpers/host_scaffold.dart';

const _existing = DAVProps(
  uri: 'https://dav.example.com/remote',
  user: 'alice',
  password: 'secret',
  fileName: 'custom.zip',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1200, 1400);
    container.listen(davSettingProvider, (_, _) {}, fireImmediately: true);
  });

  tearDown(() => container.dispose());

  Future<void> pumpForm(WidgetTester tester, Widget form) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) => HostScaffold(
              body: TextButton(
                onPressed: () =>
                    showFormSheet<void>(context: context, builder: (_) => form),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String title) => find.descendant(
    of: find.widgetWithText(FormRow, title),
    matching: find.byType(TextFormField),
  );

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
  }

  group('RestoreOptionsDialog', () {
    Future<RestoreOption?> openAndChoose(
      WidgetTester tester,
      String label,
    ) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      RestoreOption? chosen;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => HostScaffold(
                body: TextButton(
                  onPressed: () async {
                    chosen = await showDialog<RestoreOption>(
                      context: context,
                      builder: (_) => const RestoreOptionsDialog(),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      return chosen;
    }

    testWidgets('returns onlyProfiles for the config-only option', (
      tester,
    ) async {
      expect(
        await openAndChoose(tester, 'Restore profiles only'),
        RestoreOption.onlyProfiles,
      );
    });

    testWidgets('returns all for the full-data option', (tester) async {
      expect(
        await openAndChoose(tester, 'Restore all data'),
        RestoreOption.all,
      );
    });
  });

  group('DAVBackupPage', () {
    testWidgets('shows loading until backup history arrives', (tester) async {
      final result = Completer<List<String>>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(child: DAVBackupPage(load: () => result.future)),
        ),
      );
      expect(find.byType(ActivityIndicator), findsOneWidget);

      result.complete(['backup.zip']);
      await tester.pumpAndSettle();
      expect(find.text('backup.zip'), findsOneWidget);
    });

    testWidgets('backup history selects a file and displays its metadata', (
      tester,
    ) async {
      const name =
          'FlClash_android_1.2.3_20250102_010203_'
          '00000000-0000-4000-8000-000000000002.zip';
      String? selected;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => HostScaffold(
                body: TextButton(
                  onPressed: () async {
                    selected = await Navigator.of(context).push<String>(
                      PagedSheetRoute(
                        builder: (_) => DAVBackupPage(load: () async => [name]),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('android · 1.2.3'), findsOneWidget);
      await tester.tap(find.textContaining('android · 1.2.3'));
      await tester.pumpAndSettle();
      expect(selected, name);
    });

    testWidgets('empty backup history is visible', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(child: DAVBackupPage(load: () async => [])),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No data'), findsOneWidget);
    });

    testWidgets('backup history displays a listing failure', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: DAVBackupPage(
              load: () async => throw Exception('listing failed'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('listing failed'), findsOneWidget);
    });

    testWidgets('scrolls through a long backup history', (tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: DAVBackupPage(
              load: () async => [
                for (var index = 0; index < 80; index++) 'backup-$index.zip',
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('backup-79.zip'),
        400,
        scrollable: find.descendant(
          of: find.byType(PrismListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('backup-79.zip'), findsOneWidget);
    });
  });

  group('WebDAVForm', () {
    testWidgets('rejects an empty form and stores nothing', (tester) async {
      await pumpForm(tester, const WebDAVForm());

      await save(tester);

      expect(container.read(davSettingProvider), isNull);
      expect(find.byType(WebDAVForm), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ErrorBanner),
          matching: find.text('Please enter a valid WebDAV address'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('names the password toggle by what pressing it does', (
      tester,
    ) async {
      await pumpForm(tester, const WebDAVForm());

      final toggle = find.descendant(
        of: find.widgetWithText(FormRow, 'Password'),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(toggle).tooltip, 'Show password');

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<IconButton>(toggle).tooltip, 'Hide password');
    });

    testWidgets('rejects a malformed address', (tester) async {
      await pumpForm(tester, const WebDAVForm());

      await tester.enterText(field('Address'), 'not-a-url');
      await tester.enterText(field('Account'), 'alice');
      await tester.enterText(field('Password'), 'secret');
      await save(tester);

      expect(container.read(davSettingProvider), isNull);
      expect(find.byType(WebDAVForm), findsOneWidget);
    });

    testWidgets('stores a valid binding with the default file name', (
      tester,
    ) async {
      await pumpForm(tester, const WebDAVForm());

      await tester.enterText(
        field('Address'),
        'https://dav.example.com/remote',
      );
      await tester.enterText(field('Account'), 'alice');
      await tester.enterText(field('Password'), 'secret');
      await save(tester);

      final dav = container.read(davSettingProvider);
      expect(dav?.uri, 'https://dav.example.com/remote');
      expect(dav?.user, 'alice');
      expect(dav?.password, 'secret');
      expect(dav?.fileName, defaultDavFileName);
      expect(find.byType(WebDAVForm), findsNothing);
    });

    testWidgets('editing preserves the previously chosen file name', (
      tester,
    ) async {
      container.read(davSettingProvider.notifier).update((_) => _existing);
      await pumpForm(tester, const WebDAVForm(dav: _existing));

      await tester.enterText(field('Account'), 'bob');
      await save(tester);

      final dav = container.read(davSettingProvider);
      expect(dav?.user, 'bob');
      expect(dav?.fileName, 'custom.zip');
    });

    testWidgets('offers delete only when editing an existing binding', (
      tester,
    ) async {
      await pumpForm(tester, const WebDAVForm());
      expect(find.widgetWithText(FormRow, 'Delete'), findsNothing);
      Navigator.of(tester.element(find.byType(WebDAVForm))).pop();
      await tester.pumpAndSettle();

      await pumpForm(tester, const WebDAVForm(dav: _existing));
      expect(find.widgetWithText(FormRow, 'Delete'), findsOneWidget);
    });

    testWidgets('delete clears the stored binding', (tester) async {
      container.read(davSettingProvider.notifier).update((_) => _existing);
      await pumpForm(tester, const WebDAVForm(dav: _existing));

      await tester.tap(find.widgetWithText(FormRow, 'Delete'));
      await tester.pumpAndSettle();

      expect(container.read(davSettingProvider), isNull);
    });

    testWidgets('toggles password visibility', (tester) async {
      await pumpForm(tester, const WebDAVForm(dav: _existing));

      expect(find.byGlyph(AppGlyphs.eye), findsOneWidget);
      await tester.tap(find.byGlyph(AppGlyphs.eye));
      await tester.pumpAndSettle();
      expect(find.byGlyph(AppGlyphs.eyeOff), findsOneWidget);
    });
  });
}

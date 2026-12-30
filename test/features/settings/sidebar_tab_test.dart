import 'dart:convert';

import 'package:bilisail/app/router.dart';
import 'package:bilisail/core/storage/app_database.dart';
import 'package:bilisail/features/settings/application/settings_controller.dart';
import 'package:bilisail/features/settings/data/sqlite_settings_repository.dart';
import 'package:bilisail/features/settings/domain/app_settings.dart';
import 'package:bilisail/features/settings/presentation/sidebar_tab_settings.dart';
import 'package:bilisail/shared/ui/app_notice.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/material_tooltip_finder.dart';
import '../../support/memory_settings_repository.dart';

void main() {
  test(
    'legacy, malformed and duplicate sidebar data do not break settings',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = SqliteSettingsRepository(db);
      await db.writeSetting(
        'preferences.v1',
        jsonEncode({
          'schemaVersion': 103,
          'hiddenHomeTabs': ['home', 'featured'],
        }),
      );
      final legacy = await repo.load();
      expect(legacy.sidebarTabs, isEmpty);
      expect(legacy.hiddenHomeTabs, {HomeTab.home, HomeTab.featured});
      final tab = SidebarTab(
        id: 'a',
        name: ' 旅行 ',
        order: SidebarOrder.random,
        sources: const [
          SidebarSource(SidebarSourceKind.collection, '20', '旅行集', owner: '8'),
          SidebarSource(SidebarSourceKind.series, '20', '旅行系列', owner: '8'),
          SidebarSource(SidebarSourceKind.video, 'BV1234567890', '旅行视频'),
          SidebarSource(SidebarSourceKind.uploader, '7', '旅行家'),
        ],
      );
      await repo.save(
        legacy.copyWith(
          sidebarTabs: [
            tab,
            SidebarTab(id: 'b', name: '空标签'),
          ],
        ),
      );
      final loaded = await repo.load();
      expect(loaded.sidebarTabs.first.toJson(), tab.toJson());
      expect(loaded.sidebarTabs.last.sources, isEmpty);
      expect(loaded.sidebarTabs.first.name, '旅行');
      expect(loaded.hiddenHomeTabs, legacy.hiddenHomeTabs);
      expect(loaded.sidebarTabs.clear, throwsUnsupportedError);
      expect(loaded.sidebarTabs.first.sources.clear, throwsUnsupportedError);

      await db.writeSetting(
        'preferences.v1',
        jsonEncode({
          'sidebarTabs': [
            null,
            0,
            {},
            {'id': 'a', 'name': '  '},
            {'id': '?q=unsafe', 'name': 'bad'},
            {
              'id': 'a',
              'name': 'OK',
              'order': 'unknown',
              'sources': [
                null,
                7,
                {'kind': 'unknown', 'id': '123', 'title': '?'},
                {'kind': 'video', 'id': 'bad', 'title': '?'},
                {'kind': 'series', 'id': '2', 'title': '?', 'owner': false},
                tab.sources.first.toJson(),
                tab.sources.first.toJson(),
              ],
            },
            tab.toJson(),
          ],
        }),
      );
      final valid = (await repo.load()).sidebarTabs.single;
      expect(valid.name, 'OK');
      expect(valid.order, SidebarOrder.recommended);
      expect(valid.sources.single.toJson(), tab.sources.first.toJson());
    },
  );

  test('failed edits roll back and reset clears tabs', () async {
    final repo = MemorySettingsRepository();
    final container = ProviderContainer(
      overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await container.read(settingsControllerProvider.future);
    final controller = container.read(settingsControllerProvider.notifier);
    await controller.saveSidebarTab(SidebarTab(id: 'a', name: '原名'));
    repo.failWrites = true;
    await expectLater(
      controller.saveSidebarTab(SidebarTab(id: 'a', name: '新名')),
      throwsStateError,
    );
    expect(
      container
          .read(settingsControllerProvider)
          .requireValue
          .sidebarTabs
          .single
          .name,
      '原名',
    );
    repo.failWrites = false;
    await controller.resetToDefaults();
    expect(repo.value.sidebarTabs, isEmpty);
  });

  testWidgets(
    'sidebar creates an empty root, edits it, and removes it from settings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = MemorySettingsRepository();
      final router = createBiliRouter(
        initialLocation: '/settings?section=layout',
        playerBuilder: (_, _, _) => const SizedBox(),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(
            builder: AppNoticeHost.builder,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final newTab = find.byKey(const ValueKey('workspace-new-sidebar-tab'));
      await tap(newTab);
      final name = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(name, '旅行');
      await tap(find.text('创建'));
      final id = repo.value.sidebarTabs.single.id;
      expect(repo.value.sidebarTabs.single.sources, isEmpty);
      expect(find.text('「旅行」还没有内容'), findsOneWidget);
      await tap(find.text('配置标签页'));
      await tester.enterText(name, '旅行视频');
      await tap(find.text('按时间'));
      await tap(find.text('保存'));
      expect(repo.value.sidebarTabs.single.order, SidebarOrder.newest);
      expect(find.text('「旅行视频」还没有内容'), findsOneWidget);
      final settings = find.byKey(const ValueKey('workspace-nav-settings'));
      final custom = find.byKey(ValueKey('workspace-custom-$id'));
      await tap(settings);
      await tap(custom);
      expect(find.text('「旅行视频」还没有内容'), findsOneWidget);
      await tap(settings);
      expect(find.byType(SidebarTabSettings), findsOneWidget);
      await tap(findMaterialTooltip('删除标签页').first);
      await tap(find.text('删除'));
      expect(repo.value.sidebarTabs, isEmpty);
      expect(custom, findsNothing);
      expect(find.text('「旅行视频」还没有内容', skipOffstage: false), findsNothing);
    },
  );
}

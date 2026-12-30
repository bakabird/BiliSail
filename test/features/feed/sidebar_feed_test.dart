import 'dart:async';
import 'dart:math';

import 'package:bilisail/domain/app_failure.dart';
import 'package:bilisail/features/settings/application/settings_controller.dart';
import 'package:bilisail/features/settings/presentation/sidebar_tab_settings.dart';
import 'package:bilisail/features/feed/presentation/sidebar_feed.dart';
import 'package:bilisail/shared/ui/video_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_repository.dart';

import 'package:bilisail/domain/request_cancellation.dart';
import 'package:bilisail/domain/sidebar_tab.dart';
import 'package:bilisail/domain/user.dart';
import 'package:bilisail/domain/video.dart';
import 'package:bilisail/features/auth/application/auth_controller.dart';
import 'package:bilisail/features/feed/application/sidebar_feed_controller.dart';
import 'package:bilisail/features/feed/domain/sidebar_order.dart';
import 'package:bilisail/features/profile/application/profile_controller.dart';
import 'package:bilisail/features/profile/domain/profile_repository.dart';
import 'package:bilisail/features/settings/application/sidebar_source_lookup.dart';
import 'package:bilisail/features/video/application/video_controller.dart';
import 'package:bilisail/features/video/domain/video_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/dynamic_fakes.dart';

const _uploader = SidebarSource(SidebarSourceKind.uploader, '7', '旅行家');
const _series = SidebarSource(SidebarSourceKind.series, '8', '系列', owner: '7');
const _single = SidebarSource(SidebarSourceKind.video, 'BV1234567890', '单个视频');

VideoSummary _video(int i, {int views = 1, bool dated = true}) => VideoSummary(
  id: VideoId('BV123456789$i'),
  title: '视频$i',
  coverUrl: '',
  author: '旅行家',
  duration: const Duration(minutes: 1),
  playCount: views,
  publishedAt: dated ? DateTime.utc(2026, 1, 1 + i) : null,
);

class _Profiles implements ProfileRepository {
  @override
  Future<ProfileLiveRoom?> loadLiveRoom(
    UserId id, {
    required RequestCancellation cancellation,
  }) async => null;

  @override
  String accountScope = 'user:7';
  @override
  int sessionEpoch = 1;
  final calls = <(ProfileSection, int, ProfileCollectionId?)>[];
  bool failSeries = false;
  Completer<ProfilePage>? pending;
  RequestCancellation? lastRequest;

  @override
  Future<UserProfile> loadProfile(
    UserId id, {
    required RequestCancellation cancellation,
  }) async => UserProfile(id: id, name: '旅行家');

  @override
  Future<ProfilePage> loadEntries(
    UserId id,
    ProfileSection section, {
    required int page,
    String? cursor,
    String order = 'pubdate',
    String keyword = '',
    String? folderId,
    ProfileCollectionId? collection,
    required RequestCancellation cancellation,
  }) async {
    lastRequest = cancellation;
    calls.add((section, page, collection));
    if (pending case final waiting?) return waiting.future;
    if (section == ProfileSection.collections && collection == null) {
      return const ProfilePage(
        items: [
          ProfileEntry(
            id: '8',
            title: '系列',
            kind: ProfileEntryKind.collection,
            collection: ProfileCollectionId('8', isSeries: true),
          ),
        ],
        hasMore: false,
      );
    }
    if (failSeries && collection != null) {
      throw const AppFailure(AppFailureKind.network, 'offline');
    }
    return ProfilePage(
      items: [
        for (final i in collection != null ? [0, 3] : [0, page])
          ProfileEntry(
            id: '$i',
            title: '视频$i',
            kind: ProfileEntryKind.video,
            video: _video(i),
          ),
      ],
      hasMore: collection == null && page == 1,
    );
  }
}

class _Videos implements VideoRepository {
  int calls = 0;
  @override
  Future<VideoDetail> loadDetail(
    VideoId id, {
    required RequestCancellation cancellation,
  }) async {
    calls++;
    return VideoDetail(
      summary: _video(0),
      description: '',
      parts: const [],
      authorMid: '7',
      collection: const VideoCollection(id: '99', title: '合集', entries: []),
    );
  }
}

void main() {
  late DynamicAuthFake auth;
  late _Profiles profiles;
  late _Videos videos;
  late ProviderContainer container;
  setUp(() {
    auth = DynamicAuthFake();
    profiles = _Profiles();
    videos = _Videos();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profiles),
        videoRepositoryProvider.overrideWithValue(videos),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await auth.stream.close();
  });

  test(
    'ordering deduplicates BVIDs, uses freshness and views, and shuffles',
    () {
      final hot = _video(1, views: 500);
      final fresh = _video(3);
      final unknown = _video(7, dated: false);
      final items = [hot, fresh, unknown, _video(3)];
      expect(orderSidebarVideos(items, SidebarOrder.newest), [
        fresh,
        hot,
        unknown,
      ]);
      expect(orderSidebarVideos(items, SidebarOrder.recommended), [
        hot,
        fresh,
        unknown,
      ]);
      final draws = [
        for (var seed = 0; seed < 10; seed++)
          orderSidebarVideos(items, SidebarOrder.random, random: Random(seed)),
      ];
      expect(draws, everyElement(unorderedEquals([hot, fresh, unknown])));
      expect(draws.map((d) => d.first).toSet().length, greaterThan(1));
    },
  );

  test(
    'resolves typed ids, profile, collection, video and series links',
    () async {
      Future<SidebarSource> find(SidebarSourceKind kind, String input) async {
        final provider = sidebarLookupProvider((
          kind: kind,
          input: input,
          page: 1,
        ));
        final sub = container.listen(provider, (_, _) {});
        try {
          return (await container.read(provider.future)).items.single;
        } finally {
          sub.close();
        }
      }

      final uploader = await find(
        SidebarSourceKind.uploader,
        'https://space.bilibili.com/7',
      );
      expect(uploader.toJson(), _uploader.toJson());
      final collection = await find(SidebarSourceKind.collection, _single.id);
      expect((collection.id, collection.owner), ('99', '7'));
      expect(
        (await find(SidebarSourceKind.collection, '7')).toJson(),
        _series.toJson(),
      );
      final series = await find(
        SidebarSourceKind.collection,
        'https://space.bilibili.com/7/lists/8?type=series',
      );
      expect(series.key, _series.key);
      final video = await find(
        SidebarSourceKind.video,
        'https://www.bilibili.com/video/${_single.id}/?p=3',
      );
      expect(video.key, _single.key);
      await expectLater(
        find(
          SidebarSourceKind.video,
          'https://example.org/video/${_single.id}',
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(videos.calls, 2);
    },
  );

  test(
    'a failed source does not block the others or reload completed videos',
    () async {
      profiles.failSeries = true;
      final tab = SidebarTab(
        id: 'a',
        name: '混合',
        order: SidebarOrder.newest,
        sources: [_uploader, _series, _single, _single],
      );
      final provider = sidebarFeedProvider(tab);
      container.listen(provider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      final first = container.read(provider);
      expect(first.failed, [_series]);
      expect(first.items.map((v) => v.id), [_video(1).id, _video(0).id]);
      expect(first.hasMore, isTrue);
      profiles.failSeries = false;
      await container.read(provider.notifier).retry();
      expect(container.read(provider).failed, isEmpty);
      expect(
        profiles.calls.where((call) => call.$1 == ProfileSection.videos),
        hasLength(1),
      );
      await container.read(provider.notifier).more();
      final all = container.read(provider);
      expect(all.items.map((v) => v.id), [
        for (final i in [3, 2, 1, 0]) _video(i).id,
      ]);
      expect(all.failed, isEmpty);
      expect(all.hasMore, isFalse);
      expect(videos.calls, 1);
      expect(
        profiles.calls,
        contains((
          ProfileSection.collections,
          1,
          const ProfileCollectionId('8', isSeries: true),
        )),
      );
    },
  );

  test('random pagination preserves the visible prefix', () async {
    final tab = SidebarTab(
      id: 'a',
      name: '投稿',
      sources: [_uploader],
      order: SidebarOrder.random,
    );
    final provider = sidebarFeedProvider(tab);
    container.listen(provider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    final original = container.read(provider).items;
    await container.read(provider.notifier).more();
    expect(container.read(provider).items.take(original.length), original);
    expect(container.read(provider).items.last.id, _video(2).id);
  });

  test('a previous session cannot replace the new results', () async {
    final pending = profiles.pending = Completer<ProfilePage>();
    final tab = SidebarTab(id: 'a', name: '投稿', sources: [_uploader]);
    final provider = sidebarFeedProvider(tab);
    container.listen(provider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    final previous = profiles.lastRequest;
    profiles.pending = null;
    profiles.sessionEpoch++;
    profiles.accountScope = 'guest';
    await auth.signOut();
    await Future<void>.delayed(Duration.zero);
    expect(previous?.isCancelled, isTrue);
    pending.complete(const ProfilePage(items: [], hasMore: false));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(provider).items, hasLength(2));
  });

  testWidgets(
    'narrow editor adds all three kinds and removes one without affecting others',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = MemorySettingsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            profileRepositoryProvider.overrideWithValue(profiles),
            videoRepositoryProvider.overrideWithValue(videos),
            settingsRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final tabs = ref
                      .watch(settingsControllerProvider)
                      .value
                      ?.sidebarTabs;
                  if (tabs == null || tabs.isEmpty) {
                    return SidebarTabSettings(tabs ?? []);
                  }
                  return SidebarFeed(
                    tab: tabs.single,
                    onConfigure: () =>
                        showSidebarTabEditor(context, tabs.single),
                  );
                },
              ),
            ),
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

      await tap(find.text('新建标签页'));
      await tester.enterText(find.byType(TextField), '测试');
      for (final (kind, value) in [
        ('合集', '7'),
        ('UP 主', '7'),
        ('视频', _single.id),
      ]) {
        await tap(find.text('添加内容'));
        await tap(find.widgetWithText(ChoiceChip, kind));
        await tester.enterText(find.byType(TextField).last, value);
        await tap(find.text('查找内容'));
        await tap(find.text('添加'));
      }
      await tap(find.text('纯随机'));
      await tap(find.text('创建'));
      expect(repo.value.sidebarTabs.single.order, SidebarOrder.random);
      expect(repo.value.sidebarTabs.single.sources.map((s) => s.key), [
        _series.key,
        _uploader.key,
        _single.key,
      ]);
      expect(
        tester.widget<SliverVideoGrid>(find.byType(SliverVideoGrid)).items,
        hasLength(3),
      );
      await tap(find.byIcon(Icons.tune));
      await tap(find.byIcon(Icons.remove_circle_outline).last);
      await tap(find.text('保存'));
      expect(repo.value.sidebarTabs.single.sources.map((s) => s.key), [
        _series.key,
        _uploader.key,
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

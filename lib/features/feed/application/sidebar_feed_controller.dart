import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/app_failure.dart';
import '../../../domain/request_cancellation.dart';
import '../../../domain/sidebar_tab.dart';
import '../../../domain/user.dart';
import '../../../domain/video.dart';
import '../../auth/application/auth_controller.dart';
import '../../profile/application/profile_controller.dart';
import '../../profile/domain/profile_repository.dart';
import '../../video/application/video_controller.dart';
import '../domain/sidebar_order.dart';

final sidebarFeedProvider = NotifierProvider.autoDispose
    .family<SidebarFeedController, SidebarFeedState, SidebarTab>(
      SidebarFeedController.new,
    );

class SidebarFeedState {
  const SidebarFeedState({
    this.items = const [],
    this.failed = const [],
    this.loading = false,
    this.hasMore = false,
  });
  final List<VideoSummary> items;
  final List<SidebarSource> failed;
  final bool loading, hasMore;
}

class SidebarFeedController extends Notifier<SidebarFeedState> {
  SidebarFeedController(this.tab);
  final SidebarTab tab;
  RequestCancellation? _request;
  final _next = <SidebarSource, int>{};

  @override
  SidebarFeedState build() {
    ref.watch(authControllerProvider);
    ref.onDispose(() => _request?.cancel());
    _next.clear();
    final request = _request = RequestCancellation();
    Future.microtask(() async {
      if (!request.isCancelled) await refresh();
    });
    return const SidebarFeedState(loading: true);
  }

  Future<void> refresh() =>
      _load({for (final source in tab.sources) source: 1}, reset: true);

  Future<void> more() async {
    if (state.loading) return;
    final pages = Map.of(_next)
      ..removeWhere((s, _) => state.failed.contains(s));
    if (pages.isNotEmpty) await _load(pages);
  }

  Future<void> retry() async {
    if (state.loading) return;
    final failed = Map.of(_next)
      ..removeWhere((s, _) => !state.failed.contains(s));
    if (failed.isNotEmpty) await _load(failed);
  }

  Future<void> _load(
    Map<SidebarSource, int> pages, {
    bool reset = false,
  }) async {
    _request?.cancel();
    final request = _request = RequestCancellation();
    final profiles = ref.read(profileRepositoryProvider);
    final session = (profiles.accountScope, profiles.sessionEpoch);
    bool current() =>
        !request.isCancelled &&
        ref.mounted &&
        session == (profiles.accountScope, profiles.sessionEpoch);
    final stateBeforeLoad = state;
    final previous = stateBeforeLoad.items;
    state = SidebarFeedState(items: previous, loading: true);
    final pending = pages.entries.iterator;
    final incoming = <VideoSummary>[];
    final failed = [
      if (!reset)
        for (final source in stateBeforeLoad.failed)
          if (!pages.containsKey(source)) source,
    ];
    final next = <SidebarSource, int>{if (!reset) ..._next}
      ..removeWhere((s, _) => pages.containsKey(s));

    Future<void> worker() async {
      while (current() && pending.moveNext()) {
        final MapEntry(key: source, value: page) = pending.current;
        try {
          if (source.kind == SidebarSourceKind.video) {
            final detail = await ref
                .read(videoRepositoryProvider)
                .loadDetail(VideoId(source.id), cancellation: request);
            incoming.add(detail.summary);
          } else {
            final uploader = source.kind == SidebarSourceKind.uploader;
            final result = await profiles.loadEntries(
              UserId(source.owner ?? source.id),
              uploader ? ProfileSection.videos : ProfileSection.collections,
              collection: uploader
                  ? null
                  : ProfileCollectionId(
                      source.id,
                      isSeries: source.kind == SidebarSourceKind.series,
                    ),
              page: page,
              cancellation: request,
            );
            if (result.isHidden) {
              throw const AppFailure(AppFailureKind.permission, '内容不可见');
            }
            for (final entry in result.items) {
              if (entry.video case final video?) incoming.add(video);
            }
            if (result.hasMore) next[source] = page + 1;
          }
        } on AppFailure catch (failure) {
          if (failure.kind == AppFailureKind.cancelled && !current()) return;
          failed.add(source);
          next[source] = page;
        }
      }
    }

    await Future.wait(List.generate(min(4, pages.length), (_) => worker()));
    if (!current()) return;
    _next
      ..clear()
      ..addAll(next);
    final retain = !reset || failed.length == pages.length;
    // Pagination must not move a random item the user has already seen.
    final ordered = retain && tab.order == SidebarOrder.random
        ? _appendRandom(previous, incoming)
        : orderSidebarVideos([if (retain) ...previous, ...incoming], tab.order);
    state = SidebarFeedState(
      items: ordered,
      failed: List.unmodifiable(failed),
      hasMore: next.length > failed.length,
    );
  }

  List<VideoSummary> _appendRandom(
    List<VideoSummary> previous,
    List<VideoSummary> incoming,
  ) {
    final seen = previous.map((item) => item.id).toSet();
    return List.unmodifiable([
      ...previous,
      ...orderSidebarVideos(
        incoming.where((v) => !seen.contains(v.id)),
        SidebarOrder.random,
      ),
    ]);
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/app_failure.dart';
import '../../../domain/request_cancellation.dart';
import '../../../domain/sidebar_tab.dart';
import '../../../domain/user.dart';
import '../../../domain/video.dart';
import '../../../shared/application/bilibili_link_resolver.dart';
import '../../auth/application/auth_controller.dart';
import '../../profile/application/profile_controller.dart';
import '../../profile/domain/profile_repository.dart';
import '../../video/application/video_controller.dart';

typedef SidebarLookup = ({SidebarSourceKind kind, String input, int page});
typedef SidebarMatches = ({List<SidebarSource> items, bool hasMore});

final sidebarLookupProvider = FutureProvider.autoDispose
    .family<SidebarMatches, SidebarLookup>((ref, query) async {
      ref.watch(authControllerProvider);
      final profiles = ref.watch(profileRepositoryProvider);
      final session = (profiles.accountScope, profiles.sessionEpoch);
      final cancellation = RequestCancellation();
      ref.onDispose(cancellation.cancel);
      const invalid = AppFailure(AppFailureKind.protocol, '请检查输入的编号或哔哩哔哩链接');
      void checkSession() {
        if (cancellation.isCancelled ||
            session != (profiles.accountScope, profiles.sessionEpoch)) {
          throw const AppFailure(AppFailureKind.cancelled, '账号已切换，请重试');
        }
      }

      SidebarMatches single(SidebarSource source) {
        checkSession();
        if (!source.isValid) throw invalid;
        return (items: [source], hasMore: false);
      }

      final input = query.input.trim();
      final kind = query.kind;
      final uri = Uri.tryParse(input);
      if (kind == SidebarSourceKind.collection &&
          uri != null &&
          uri.host == 'space.bilibili.com' &&
          (uri.scheme == 'https' || uri.scheme == 'http')) {
        final match = RegExp(r'^/([1-9]\d*)/lists/([1-9]\d*)/?$')
            .firstMatch(uri.path);
        if (match != null) {
          final mid = match[1] ?? '';
          final id = match[2] ?? '';
          final series = uri.queryParameters['type'] == 'series';
          return single(
            SidebarSource(
              series ? SidebarSourceKind.series : kind,
              id,
              '${series ? "系列" : "合集"} $id',
              owner: mid,
            ),
          );
        }
      }
      String? mid = SidebarSource.numericId(input) ? input : null;
      VideoId? video = VideoId(input).isValid ? VideoId(input) : null;
      if (mid == null && video == null && uri != null) {
        final location = await ref
            .read(bilibiliLinkResolverProvider)
            .resolve(uri, cancellation);
        checkSession();
        final parts = location == null
            ? null
            : Uri.tryParse(location)?.pathSegments;
        if (parts case ['user', final id]) mid = id;
        if (parts case ['video', final id]) video = VideoId(id);
      }
      if (video != null &&
          video.isValid &&
          kind != SidebarSourceKind.uploader) {
        final detail = await ref
            .read(videoRepositoryProvider)
            .loadDetail(video, cancellation: cancellation);
        if (kind == SidebarSourceKind.video) {
          return single(SidebarSource(kind, video.value, detail.summary.title));
        }
        final collection = detail.collection;
        if (collection == null) {
          throw const AppFailure(AppFailureKind.notFound, '这个视频没有所属合集');
        }
        return single(
          SidebarSource(
            kind,
            collection.id,
            collection.title,
            owner: detail.authorMid ?? detail.summary.authorId?.value,
          ),
        );
      }
      if (mid == null ||
          !SidebarSource.numericId(mid) ||
          kind == SidebarSourceKind.video) {
        throw invalid;
      }
      if (kind == SidebarSourceKind.uploader) {
        final profile = await profiles.loadProfile(
          UserId(mid),
          cancellation: cancellation,
        );
        return single(SidebarSource(kind, mid, profile.name));
      }
      final page = await profiles.loadEntries(
        UserId(mid),
        ProfileSection.collections,
        page: query.page,
        cancellation: cancellation,
      );
      checkSession();
      final items = [
        for (final entry in page.items)
          if (entry.collection case final collection?)
            SidebarSource(
              collection.isSeries ? SidebarSourceKind.series : kind,
              collection.value,
              entry.title,
              owner: mid,
            ),
      ];
      return (
        items: items.where((item) => item.isValid).toList(),
        hasMore: page.hasMore,
      );
    }, retry: (_, _) => null);

import 'dart:math';

import '../../../domain/sidebar_tab.dart';
import '../../../domain/video.dart';

/// Each doubling of views is worth roughly one day of freshness. A logarithm
/// keeps a few very popular old videos from permanently owning the first row.
List<VideoSummary> orderSidebarVideos(
  Iterable<VideoSummary> videos,
  SidebarOrder order, {
  Random? random,
}) {
  final byId = <VideoId, VideoSummary>{};
  for (final video in videos) {
    if (video.id.isValid) byId.putIfAbsent(video.id, () => video);
  }
  final items = byId.values.toList();
  if (order == SidebarOrder.random) {
    items.shuffle(random);
  } else {
    double score(VideoSummary item) {
      final days =
          (item.publishedAt?.millisecondsSinceEpoch ?? 0) /
          Duration.millisecondsPerDay;
      final popularity = log(1 + max(0, item.playCount ?? 0)) / ln2;
      return order == SidebarOrder.newest ? days : days + popularity;
    }

    final scores = {for (final item in items) item.id: score(item)};
    items.sort((a, b) {
      final byTime = (scores[b.id] ?? 0).compareTo(scores[a.id] ?? 0);
      return byTime != 0 ? byTime : a.id.value.compareTo(b.id.value);
    });
  }
  return List.unmodifiable(items);
}

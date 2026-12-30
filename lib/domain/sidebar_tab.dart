import 'user.dart';
import 'video.dart';

enum SidebarOrder {
  recommended('推荐'),
  random('纯随机'),
  newest('按时间');

  const SidebarOrder(this.label);
  final String label;
}

enum SidebarSourceKind {
  collection('合集'),
  series('系列'),
  uploader('UP 主'),
  video('视频');

  const SidebarSourceKind(this.label);
  final String label;
}

/// Only public identifiers and a display label are kept, never a shared URL.
final class SidebarSource {
  const SidebarSource(this.kind, this.id, this.title, {this.owner});

  final SidebarSourceKind kind;
  final String id, title;
  final String? owner;

  (SidebarSourceKind, String) get key => (kind, id);

  static bool numericId(String? value) =>
      value != null && value.length <= 20 && UserId(value).isValid;

  bool get isValid =>
      title.trim().isNotEmpty &&
      title.length <= 512 &&
      switch (kind) {
        SidebarSourceKind.collection ||
        SidebarSourceKind.series => numericId(id) && numericId(owner),
        SidebarSourceKind.uploader => numericId(id) && owner == null,
        SidebarSourceKind.video => VideoId(id).isValid && owner == null,
      };

  Map<String, Object> toJson() => {
    'kind': kind.name,
    'id': id,
    'title': title,
    'owner': ?owner,
  };

  static SidebarSource? fromJson(Object? json) {
    if (json case {
      'kind': final String type,
      'id': final String id,
      'title': final String title,
    }) {
      final kind = SidebarSourceKind.values.asNameMap()[type];
      if (kind == null) return null;
      final owner = json['owner'];
      final source = SidebarSource(
        kind,
        id,
        title,
        owner: owner is String ? owner : null,
      );
      if (source.isValid) return source;
    }
    return null;
  }
}

final class SidebarTab {
  SidebarTab({
    required this.id,
    required String name,
    this.order = SidebarOrder.recommended,
    Iterable<SidebarSource> sources = const [],
  }) : name = name.trim(),
       sources = List.unmodifiable(
         {
           for (final source in sources)
             if (source.isValid) source.key: source,
         }.values,
       );

  final String id, name;
  final SidebarOrder order;
  final List<SidebarSource> sources;

  static const maxNameLength = 24;
  static bool validName(String name) =>
      name.trim().isNotEmpty &&
      name.runes.length <= maxNameLength &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(name);

  static List<SidebarTab> normalize(Iterable<SidebarTab> tabs) {
    final seen = <String>{};
    return List.unmodifiable(
      tabs.where(
        (tab) =>
            RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(tab.id) &&
            validName(tab.name) &&
            seen.add(tab.id),
      ),
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'order': order.name,
    'sources': [for (final source in sources) source.toJson()],
  };

  static List<SidebarTab> readList(Object? json) {
    if (json is! List) return const [];
    return normalize([
      for (final row in json.whereType<Map<String, Object?>>())
        if (row case {'id': final String id, 'name': final String name})
          SidebarTab(
            id: id,
            name: name,
            order:
                SidebarOrder.values.asNameMap()[row['order']] ??
                SidebarOrder.recommended,
            sources: [
              if (row['sources'] case final List entries)
                for (final entry in entries) ?SidebarSource.fromJson(entry),
            ],
          ),
    ]);
  }
}

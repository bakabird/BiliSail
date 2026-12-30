import 'package:flutter/widgets.dart';

import '../core/presentation/workspace_activity.dart';
import '../shared/ui/retained_page_layout.dart';

enum WorkspaceRootSection {
  feed('/'),
  featured('/featured'),
  account('/me'),
  messages('/messages'),
  downloads('/downloads'),
  settings('/settings'),
  custom('/custom');

  const WorkspaceRootSection(this.path);
  final String path;

  static WorkspaceRootSection fromLocation(Uri location) => values.firstWhere(
    (section) => section.path == location.path,
    orElse: () => feed,
  );
}

typedef WorkspaceRootBuilder = Widget Function(
  BuildContext context,
  Uri location,
);

/// Primary navigation changes selection while each visited root keeps its tree.
class WorkspaceRootPage extends StatefulWidget {
  const WorkspaceRootPage({
    super.key,
    required this.location,
    required this.feedBuilder,
    required this.featuredBuilder,
    required this.accountBuilder,
    required this.messagesBuilder,
    required this.downloadsBuilder,
    required this.settingsBuilder,
    this.customBuilder,
    this.customIds = const {},
  });

  final Uri location;
  final WorkspaceRootBuilder feedBuilder;
  final WorkspaceRootBuilder featuredBuilder;
  final WorkspaceRootBuilder accountBuilder;
  final WorkspaceRootBuilder messagesBuilder;
  final WorkspaceRootBuilder downloadsBuilder;
  final WorkspaceRootBuilder settingsBuilder;
  final WorkspaceRootBuilder? customBuilder;
  final Set<String> customIds;

  @override
  State<WorkspaceRootPage> createState() => _WorkspaceRootPageState();
}

typedef _RootKey = (WorkspaceRootSection, String?);

class _WorkspaceRootPageState extends State<WorkspaceRootPage> {
  final _storage = <_RootKey, PageStorageBucket>{};
  final _roots = <_RootKey, Widget>{};
  static const _customCacheLimit = 16;

  WorkspaceRootSection get _selected =>
      WorkspaceRootSection.fromLocation(widget.location);

  Widget _buildRoot(
    BuildContext context,
    WorkspaceRootSection section,
    Uri location,
  ) => switch (section) {
    WorkspaceRootSection.custom =>
      widget.customBuilder?.call(context, location) ?? const SizedBox.shrink(),
    WorkspaceRootSection.featured => widget.featuredBuilder(context, location),
    WorkspaceRootSection.feed => widget.feedBuilder(context, location),
    WorkspaceRootSection.account => widget.accountBuilder(context, location),
    WorkspaceRootSection.messages => widget.messagesBuilder(context, location),
    WorkspaceRootSection.downloads => widget.downloadsBuilder(
      context,
      location,
    ),
    WorkspaceRootSection.settings => widget.settingsBuilder(context, location),
  };

  Widget _retained({
    required Key key,
    required bool selected,
    required PageStorageBucket storage,
    required Widget child,
  }) => Offstage(
    key: key,
    offstage: !selected,
    child: ExcludeFocus(
      excluding: !selected,
      child: WorkspaceActivity(
        active: selected && WorkspaceActivity.isActive(context),
        previewing:
            selected &&
            WorkspaceActivity.isVisible(context) &&
            !WorkspaceActivity.isActive(context),
        child: RetainedPageLayout(
          visible: selected && WorkspaceActivity.isVisible(context),
          child: PageStorage(bucket: storage, child: child),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final location = widget.location;
    // Only the selected branch receives new route/configuration callbacks.
    // Other branches still react to inherited state and account providers, but
    // unrelated navigation does not rebuild all their feature trees.
    final custom = selected == WorkspaceRootSection.custom;
    final key = (selected, custom ? location.queryParameters['id'] : null);
    bool removed(_RootKey branch) =>
        branch.$1 == WorkspaceRootSection.custom &&
        !widget.customIds.contains(branch.$2);
    _roots.removeWhere((branch, _) => removed(branch));
    _storage.removeWhere((branch, _) => removed(branch));
    if (custom) {
      // Keep recent custom grids alive without evicting built-in branches.
      _roots.remove(key);
      final visited = _roots.keys.where(
        (k) => k.$1 == WorkspaceRootSection.custom,
      );
      if (visited.length >= _customCacheLimit) _roots.remove(visited.first);
    }
    _roots[key] = Builder(
      builder: (context) => _buildRoot(context, selected, location),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final MapEntry(key: name, value: root) in _roots.entries)
          _retained(
            key: ValueKey(
              'workspace-root-${name.$1.name}${name.$2 == null ? '' : '-${name.$2}'}',
            ),
            selected: key == name,
            storage: _storage.putIfAbsent(name, PageStorageBucket.new),
            child: root,
          ),
      ],
    );
  }
}

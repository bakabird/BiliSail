import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/sidebar_tab.dart';
import '../../../shared/ui/responsive_card_grid.dart';
import '../../../shared/ui/sliver_bottom_inset.dart';
import '../../../shared/ui/state_view.dart';
import '../../../shared/ui/video_grid.dart';
import '../../../shared/ui/workspace_link.dart';
import '../application/sidebar_feed_controller.dart';

class SidebarFeed extends ConsumerWidget {
  const SidebarFeed({super.key, required this.tab, required this.onConfigure});
  final SidebarTab tab;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tab.sources.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: StateView.empty(
            message: '「${tab.name}」还没有内容',
            icon: Icons.video_library_outlined,
            actionLabel: '配置标签页',
            onAction: onConfigure,
          ),
        ),
      );
    }
    final provider = sidebarFeedProvider(tab);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tab.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(tab.order.label),
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: state.loading ? null : controller.refresh,
              ),
              IconButton(
                tooltip: '配置标签页',
                icon: const Icon(Icons.tune),
                onPressed: onConfigure,
              ),
            ],
          ),
        ),
        if (state.loading) const LinearProgressIndicator(),
        Expanded(
          child: CustomScrollView(
            key: PageStorageKey('sidebar-feed-${tab.id}'),
            slivers: [
              if (state.failed.isNotEmpty)
                SliverToBoxAdapter(
                  child: ListTile(
                    title: Text(
                      '加载失败：${state.failed.map((s) => s.title).join("、")}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      onPressed: controller.retry,
                      child: const Text('重试'),
                    ),
                  ),
                ),
              if (state.items.isNotEmpty)
                SliverCardGridPadding(
                  sliver: SliverVideoGrid(
                    items: state.items,
                    onOpen: (id) =>
                        context.openWorkspaceLink('/video/${id.value}'),
                    onOpenUser: (id) =>
                        context.openWorkspaceLink('/user/${id.value}'),
                  ),
                )
              else if (!state.loading && state.failed.isEmpty)
                const SliverToBoxAdapter(
                  child: StateView.empty(message: '暂无可显示的视频'),
                ),
              if (state.hasMore)
                SliverToBoxAdapter(
                  child: Center(
                    child: TextButton(
                      onPressed: controller.more,
                      child: const Text('加载更多'),
                    ),
                  ),
                ),
              const SliverBottomInset(),
            ],
          ),
        ),
      ],
    );
  }
}

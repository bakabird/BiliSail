import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/app_failure.dart';
import '../../../domain/sidebar_tab.dart';
import '../../../shared/ui/app_dialog.dart';
import '../../../shared/ui/app_notice.dart';
import '../../../shared/ui/settings_group.dart';
import '../application/settings_controller.dart';
import '../application/sidebar_source_lookup.dart';

class SidebarTabSettings extends ConsumerWidget {
  const SidebarTabSettings(this.tabs, {super.key});
  final List<SidebarTab> tabs;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SidebarTab tab,
  ) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${tab.name}」？'),
        content: const Text('只移除这个标签页及其配置，不会删除原视频或合集。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    try {
      await ref
          .read(settingsControllerProvider.notifier)
          .deleteSidebarTab(tab.id);
    } catch (_) {
      if (context.mounted) showAppNotice(context, '删除失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsGroup('自定义标签页', [
    for (final tab in tabs)
      ListTile(
        key: ValueKey('edit-sidebar-${tab.id}'),
        contentPadding: EdgeInsets.zero,
        title: Text(tab.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${tab.sources.length} 个来源 · ${tab.order.label}'),
        onTap: () => showSidebarTabEditor(context, tab),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '打开标签页',
              onPressed: () => context.go('/custom?id=${tab.id}'),
              icon: const Icon(Icons.open_in_new),
            ),
            IconButton(
              tooltip: '删除标签页',
              onPressed: () => _delete(context, ref, tab),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.add),
      title: const Text('新建标签页'),
      subtitle: const Text('显示在左侧边栏。可以先创建，再添加合集、UP 主或视频。'),
      onTap: () => showSidebarTabEditor(context),
    ),
  ]);
}

Future<SidebarTab?> showSidebarTabEditor(
  BuildContext context, [
  SidebarTab? tab,
]) => showAppDialog<SidebarTab>(context: context, builder: (_) => _Editor(tab));

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.tab);
  final SidebarTab? tab;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final _name = TextEditingController(text: widget.tab?.name);
  late final _sources = <SidebarSource>[...?widget.tab?.sources];
  late SidebarOrder _order = widget.tab?.order ?? SidebarOrder.recommended;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (!SidebarTab.validName(name)) {
      setState(() => _error = '请输入 1 到 ${SidebarTab.maxNameLength} 个字符的名称');
      return;
    }
    final tabs =
        ref.read(settingsControllerProvider).value?.sidebarTabs ??
        const <SidebarTab>[];
    if (tabs.any((t) => t.name == name && t.id != widget.tab?.id)) {
      setState(() => _error = '已有同名标签页，请换个名称');
      return;
    }
    final tab = SidebarTab(
      id: widget.tab?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      order: _order,
      sources: _sources,
    );
    setState(() => _saving = true);
    try {
      await ref.read(settingsControllerProvider.notifier).saveSidebarTab(tab);
      if (mounted) Navigator.pop(context, tab);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '保存失败，请重试';
          _saving = false;
        });
      }
    }
  }

  Future<void> _add() async {
    final source = await showAppDialog<SidebarSource>(
      context: context,
      builder: (_) => _SourcePicker(_sources),
    );
    if (mounted && source != null) setState(() => _sources.add(source));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text(widget.tab == null ? '新建标签页' : '配置标签页'),
    content: SizedBox(
      width: 440,
      child: AbsorbPointer(
        absorbing: _saving,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.tab == null,
              decoration: InputDecoration(
                labelText: '标签页名称',
                hintText: '例如 旅行',
                errorText: _error,
              ),
              maxLength: SidebarTab.maxNameLength,
              onSubmitted: (_) => _save(),
            ),
            const Text('展示顺序'),
            Wrap(
              spacing: 8,
              children: [
                for (final order in SidebarOrder.values)
                  ChoiceChip(
                    label: Text(order.label),
                    selected: _order == order,
                    onSelected: (_) => setState(() => _order = order),
                  ),
              ],
            ),
            Text(switch (_order) {
              SidebarOrder.recommended => '综合发布时间和播放量，优先展示近期热门视频。',
              SidebarOrder.random => '每次刷新都会重新打乱顺序。',
              SidebarOrder.newest => '按视频发布时间从新到旧排列。',
            }, style: Theme.of(context).textTheme.bodySmall),
            const Divider(height: 28),
            Row(
              children: [
                Expanded(child: Text('内容来源 · ${_sources.length}')),
                TextButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  label: const Text('添加内容'),
                ),
              ],
            ),
            if (_sources.isEmpty) const Text('暂无内容，可以稍后添加。'),
            for (final source in _sources)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  source.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${source.kind.label} · ${source.id}'),
                trailing: IconButton(
                  tooltip: '移除来源',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() => _sources.remove(source)),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(widget.tab == null ? '创建' : '保存'),
      ),
    ],
  );
}

class _SourcePicker extends ConsumerStatefulWidget {
  const _SourcePicker(this.existing);
  final List<SidebarSource> existing;

  @override
  ConsumerState<_SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends ConsumerState<_SourcePicker> {
  final _input = TextEditingController();
  SidebarSourceKind _kind = SidebarSourceKind.collection;
  SidebarLookup? _query;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _lookup([int page = 1]) {
    final next = (kind: _kind, input: _input.text.trim(), page: page);
    if (next == _query) ref.invalidate(sidebarLookupProvider(next));
    setState(() => _query = next);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final result = query == null
        ? null
        : ref.watch(sidebarLookupProvider(query));
    return AlertDialog(
      title: const Text('添加内容'),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final kind in [
                  SidebarSourceKind.collection,
                  SidebarSourceKind.uploader,
                  SidebarSourceKind.video,
                ])
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() {
                      _kind = kind;
                      _query = null;
                    }),
                  ),
              ],
            ),
            TextField(
              controller: _input,
              autofocus: true,
              decoration: InputDecoration(
                labelText: _kind == SidebarSourceKind.video
                    ? 'BV 号或视频链接'
                    : 'UID 或空间链接',
                helperText: _kind == SidebarSourceKind.collection
                    ? '可查找 UP 主的合集与系列，也可粘贴合集或其中的视频链接。'
                    : null,
                helperMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: '查找',
                  icon: const Icon(Icons.search),
                  onPressed: _lookup,
                ),
              ),
              onChanged: (_) {
                if (_query != null) setState(() => _query = null);
              },
              onSubmitted: (_) => _lookup(),
            ),
            const SizedBox(height: 12),
            if (result != null && query != null)
              result.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    Text(error is AppFailure ? error.message : '查找失败，请重试'),
                data: (matches) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (matches.items.isEmpty) const Text('没有找到可添加的内容'),
                    for (final item in matches.items) _match(item),
                    if (query.page > 1 || matches.hasMore)
                      Wrap(
                        children: [
                          if (query.page > 1)
                            TextButton(
                              onPressed: () => _lookup(query.page - 1),
                              child: const Text('上一页'),
                            ),
                          if (matches.hasMore)
                            TextButton(
                              onPressed: () => _lookup(query.page + 1),
                              child: const Text('下一页'),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _lookup, child: const Text('查找内容')),
      ],
    );
  }

  Widget _match(SidebarSource item) {
    final added = widget.existing.any((s) => s.key == item.key);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text('${item.kind.label} · ${item.id}'),
      enabled: !added,
      trailing: Text(added ? '已添加' : '添加'),
      onTap: () => Navigator.pop(context, item),
    );
  }
}

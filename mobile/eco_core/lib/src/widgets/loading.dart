import 'dart:async';
import 'dart:math';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../theme/eco_theme.dart';
import 'eco_widgets.dart';

/// The shapes of a list of cards.
const ecoRows = SkeletonList(rows: 8, lines: 2, radius: 16, gap: 12, padding: EdgeInsets.fromLTRB(14, 20, 14, 0));

/// The shapes of a page about one thing.
const ecoPage = SkeletonPage(blocks: 3, lines: 4, padding: EdgeInsets.fromLTRB(14, 20, 14, 0));

/// The shapes of a page with figures: [tiles] small cards in two columns, then panels, then rows.
class EcoBoard extends StatelessWidget {
  const EcoBoard({super.key, this.tiles = 4, this.panels = 2, this.rows = 0, this.inList = false});

  final int tiles;
  final int panels;
  final int rows;

  /// Inside another list: takes only the height of its shapes.
  final bool inList;

  static Widget _box(double height) => Container(
        height: height,
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        alignment: Alignment.topLeft,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: const SkeletonBox(width: 120, height: 13),
      );

  @override
  Widget build(BuildContext context) {
    final tile = statHeight(context) - 12;
    final shapes = [
      Skeleton(
        child: Column(children: [
          for (var i = 0; i < tiles; i += 2) Row(children: [Expanded(child: _box(tile)), const SizedBox(width: 8), Expanded(child: _box(tile))]),
          for (var i = 0; i < panels; i++) _box(210),
        ]),
      ),
      if (rows > 0) SkeletonList(rows: rows, inList: true, picture: false, radius: 16, gap: 12, padding: const EdgeInsets.only(top: 6)),
    ];
    return inList ? Column(children: shapes) : ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: shapes);
  }
}

/// The shapes of a form.
class FormSkeleton extends StatelessWidget {
  const FormSkeleton({super.key, this.fields = 6});

  final int fields;

  @override
  Widget build(BuildContext context) => Skeleton(
        child: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
          for (var i = 0; i < fields; i++) const Padding(padding: EdgeInsets.only(bottom: 14), child: SkeletonBox(height: 50, radius: 12, color: Colors.white)),
        ]),
      );
}

/// Stands where a map will be.
class MapSkeleton extends StatelessWidget {
  const MapSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading the map',
        child: const ColoredBox(color: Color(0xFFE9EEF7), child: Center(child: Icon(Icons.map_outlined, size: 48, color: Color(0xFFB6C2D9)))),
      );
}

/// Loads something and shows it: its shapes while it loads, an error with a retry, and pull to refresh.
/// Once something is on the screen it stays there while it is loaded again, also when that fails. It is
/// loaded again quietly when another page or tab lay over it: something may have been added there, and when the
/// app comes back to the front after some minutes. Behind a tab beside it, or out of sight in a list, it stays
/// as it is.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.subject, this.isEmpty, this.empty, this.skeleton = ecoRows});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  /// What is shown, when that can change: the chosen day, month or person. Another one is loaded afresh.
  final Object? subject;
  final bool Function(T data)? isEmpty;
  final Widget? empty;

  /// Stands in for [builder] during the first load.
  final Widget skeleton;

  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  T? _data;
  Object? _error;

  /// Something is on the screen (its value may be null: "not checked in yet").
  bool _loaded = false;
  bool _loading = false;
  int _ticket = 0;

  /// Changes of [optimistic] still on their way, and whether the screen has to be compared with the server after them.
  int _changes = 0;
  bool _doubtful = false;

  /// The last load before another page or tab came over this one; null while this one is in front.
  int? _left;
  Timer? _back;

  /// How long the app can be out of sight before the page in front is loaded again.
  @visibleForTesting
  static Duration staysFresh = const Duration(minutes: 5);
  late final AppLifecycleListener _app;
  DateTime? _hidden;

  /// What is on the screen, null before the first answer.
  T? get data => _data;

  @override
  void initState() {
    super.initState();
    _app = AppLifecycleListener(onHide: () => _hidden = DateTime.now(), onShow: _inSight);
    _fetch();
  }

  void _inSight() {
    final since = _hidden;
    _hidden = null;
    // A page that is covered is loaded when it comes to the front.
    if (since != null && _left == null && !_loading && DateTime.now().difference(since) >= staysFresh) _fetch(quiet: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nothing moves on a page that is covered.
    if (!TickerMode.valuesOf(context).enabled) {
      _left ??= _ticket;
    } else if (_left != null) {
      final left = _left;
      _left = null;
      _back?.cancel();
      // Most pages reload by themselves at this moment, so once is enough.
      _back = Timer(const Duration(milliseconds: 300), () {
        if (left == _ticket && !_loading) _fetch(quiet: true);
      });
    }
  }

  @override
  void dispose() {
    _back?.cancel();
    _app.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Loader<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject == widget.subject) return;
    // The old day must not stand under the heading of the new one.
    _loaded = false;
    _data = null;
    _error = null;
    _fetch();
  }

  Future<void> reload() async {
    if (!_loaded && _error != null) setState(() => _error = null);
    await _fetch();
  }

  Future<void> _fetch({bool quiet = false}) async {
    final ticket = ++_ticket;
    _loading = true;
    try {
      final data = await widget.load();
      if (!mounted || ticket != _ticket) return;
      _loading = false;
      setState(() {
        _data = data;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted || ticket != _ticket) return;
      _loading = false;
      if (!_loaded) {
        setState(() => _error = e);
      } else if (!quiet && (e is! ApiException || e.status != 401)) {
        showSnack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
      }
    }
  }

  /// Puts [data] on the screen without asking the server.
  void show(T data) => setState(() => _data = data);

  /// Shows [change] at once while [work] is on its way to the server, and takes it back when that is refused.
  Future<bool> optimistic(T Function(T data) change, Future<void> Function() work) async {
    if (!_loaded) {
      final done = await runSubmit(context, work);
      if (mounted) await reload();
      return done;
    }
    final before = _data as T;
    // An answer on its way does not know the change.
    if (_loading) _doubtful = true;
    final ticket = ++_ticket;
    _loading = false;
    _changes++;
    show(change(before));
    final done = await runSubmit(context, work);
    _changes--;
    if (!mounted) return done;
    if (!done) {
      _doubtful = true;
      if (ticket == _ticket) show(before);
    }
    if (_doubtful && _changes == 0) {
      _doubtful = false;
      await _fetch();
    }
    return done;
  }

  Widget _content(BuildContext context) {
    if (!_loaded) return _error == null ? widget.skeleton : InTheMiddle(ErrorView(error: _error!, onRetry: reload));
    final data = _data as T;
    return widget.isEmpty?.call(data) ?? false ? InTheMiddle(widget.empty ?? const EmptyView(text: 'Nothing here yet')) : widget.builder(context, data, reload);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Around all of it: a page that looks the same while it loads then keeps its scroll position.
    return RefreshIndicator(onRefresh: reload, child: _content(context));
  }
}

/// A message in the middle of the room there is. It can be pulled to refresh, and scrolls where there is little room.
class InTheMiddle extends StatelessWidget {
  const InTheMiddle(this.child, {super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(constraints: BoxConstraints(minHeight: box.hasBoundedHeight ? box.maxHeight : 0), child: Center(child: child)),
        ),
      );
}

/// The rows of one tab over a list that is loaded once for all of them.
class TabRows extends StatelessWidget {
  const TabRows({super.key, required this.rows, required this.empty, required this.reload});

  final List<Widget> rows;
  final Widget empty;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: reload,
        child: rows.isEmpty
            ? InTheMiddle(empty)
            : ListView.builder(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(14, 14, 14, 90), itemCount: rows.length, itemBuilder: (_, i) => rows[i]),
      );
}

/// A long list that arrives page by page: the next page is fetched before the end of the last is reached.
class PagedList extends StatefulWidget {
  const PagedList({
    super.key,
    required this.load,
    required this.row,
    this.subject,
    this.keep,
    this.header,
    this.counted = false,
    this.empty = const EmptyView(text: 'Nothing here yet'),
    this.padding = const EdgeInsets.all(14),
    this.skeleton = ecoRows,
  });

  /// One page, counted from 1.
  final Future<Paged> Function(int page) load;
  final Widget Function(BuildContext context, Map<String, dynamic> row, Future<void> Function() reload) row;

  /// What the list is of: the search, the filters, the day. Another one starts a new list.
  final Object? subject;

  /// Leaves out rows the server cannot leave out. After four pages without one to show, the rest is
  /// fetched only when the person asks for it.
  final bool Function(Map<String, dynamic> row)? keep;

  /// Stands above the rows; gets what was loaded so far.
  final Widget? Function(Paged all)? header;

  /// Says under the last row how many there are.
  final bool counted;
  final Widget empty;
  final EdgeInsets padding;
  final Widget skeleton;

  @override
  State<PagedList> createState() => PagedListState();
}

class PagedListState extends State<PagedList> {
  final _loader = GlobalKey<LoaderState<Paged>>();
  bool _loadingMore = false;

  /// The next page did not come. It is asked for again only when the person wants it.
  bool _stuck = false;

  /// How many rows there were when the person last asked for more.
  int _asked = 0;

  /// Loads again all that is on the screen, so the person keeps their place in the list.
  Future<void> reload() async => await _loader.currentState?.reload();

  /// See [LoaderState.optimistic].
  Future<bool> optimistic(Paged Function(Paged all) change, Future<void> Function() work) async => await _loader.currentState?.optimistic(change, work) ?? false;

  static Paged _join(Paged a, Paged b) {
    // A row added at the top in the meantime pushes the last one onto the next page: it is not shown twice.
    final seen = {for (final r in a.items) r['id']};
    final items = [...a.items, for (final r in b.items) if (r['id'] == null || seen.add(r['id'])) r];
    // An empty page, or the same one again, is the end, whatever the server counts.
    final end = b.items.isEmpty || b.page <= a.page;
    return Paged(items: items, page: max(a.page, b.page), limit: b.limit, total: end ? items.length : b.total, extra: a.extra);
  }

  Future<Paged> _load() async {
    _stuck = false;
    final pages = _loader.currentState?.data?.page ?? 1;
    return (await Future.wait([for (var p = 1; p <= pages; p++) widget.load(p)])).reduce(_join);
  }

  /// [asked] by the person, with the button under the last row.
  Future<void> _loadMore({bool asked = false}) async {
    final had = _loader.currentState?.data;
    if (!mounted || _loadingMore || (_stuck && !asked) || had == null || !had.hasMore) return;
    _loadingMore = true;
    if (asked) {
      setState(() {
        _stuck = false;
        _asked = had.items.length;
      });
    }
    Paged? next;
    try {
      next = await widget.load(had.page + 1);
    } catch (_) {}
    _loadingMore = false;
    if (!mounted) return;
    final loader = _loader.currentState;
    // Refreshed in the meantime, or another list: this page belongs to the old one.
    if (loader == null || !identical(loader.data, had)) return setState(() {});
    if (next == null) return setState(() => _stuck = true);
    loader.show(_join(had, next));
  }

  /// The last four pages had no row to show.
  bool _dry(Paged all) {
    final from = max(_asked, all.items.length - 4 * all.limit);
    return widget.keep != null && all.items.length - from >= 4 * all.limit && !all.items.skip(from).any(widget.keep!);
  }

  Widget _end(Paged all, int shown) {
    if (all.hasMore && !_loadingMore && (_stuck || _dry(all))) {
      return Column(children: [
        if (shown == 0 && !_stuck) Padding(padding: const EdgeInsets.only(top: 24), child: widget.empty),
        TextButton.icon(
          onPressed: () => _loadMore(asked: true),
          icon: Icon(_stuck ? Icons.refresh : Icons.expand_more, size: 18),
          label: Text(_stuck ? 'Could not load more. Try again' : 'Look further back'),
        ),
      ]);
    }
    if (all.hasMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
      return const SkeletonList(rows: 2, inList: true, radius: 16, gap: 12, padding: EdgeInsets.symmetric(vertical: 6));
    }
    if (shown == 0) return Padding(padding: const EdgeInsets.only(top: 24), child: widget.empty);
    if (!widget.counted) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.all(12), child: Text('$shown in all', textAlign: TextAlign.center, style: const TextStyle(color: EcoColors.muted, fontSize: 12)));
  }

  @override
  Widget build(BuildContext context) => Loader<Paged>(
        key: _loader,
        subject: widget.subject,
        load: _load,
        skeleton: widget.skeleton,
        builder: (context, all, reload) {
          final rows = widget.keep == null ? all.items : all.items.where(widget.keep!).toList();
          final header = widget.header?.call(all);
          if (rows.isEmpty && !all.hasMore && header == null) return InTheMiddle(widget.empty);
          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: widget.padding,
            itemCount: rows.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) return header ?? const SizedBox.shrink();
              return i > rows.length ? _end(all, rows.length) : widget.row(context, rows[i - 1], reload);
            },
          );
        },
      );
}

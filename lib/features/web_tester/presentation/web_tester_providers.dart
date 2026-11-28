import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/repeater_client.dart';
import '../data/web_capture_controller.dart';
import '../data/web_repository.dart';
import '../domain/http_models.dart';
import '../domain/request_draft.dart';

/// Long-lived capture controller shared by the browser, interceptor and repeater.
final webCaptureProvider = Provider<WebCaptureController>((ref) {
  final c = WebCaptureController(
    ref.watch(webRepositoryProvider),
    onDataChanged: () => ref.read(webDataVersionProvider.notifier).bump(),
  );
  ref.listen(effectiveSettingsProvider, (_, s) {
    c.settings = s;
    c.pushConfig();
  }, fireImmediately: true);
  // Restore the open (active/paused) session after an app restart.
  ref.read(webRepositoryProvider).openSession().then(c.setSession);
  ref.onDispose(c.dispose);
  return c;
});

final repeaterClientProvider = Provider((ref) => RepeaterClient());

final webSessionsProvider = FutureProvider<List<WebSession>>((ref) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).sessions();
});

class HistoryFilterController extends Notifier<HistoryFilter> {
  @override
  HistoryFilter build() => const HistoryFilter();
  void set(HistoryFilter f) => state = f;
}

final historyFilterProvider = NotifierProvider<HistoryFilterController, HistoryFilter>(HistoryFilterController.new);

final historyProvider = FutureProvider<List<Exchange>>((ref) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).history(ref.watch(historyFilterProvider));
});

final historyHostsProvider = FutureProvider<List<String>>((ref) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).hosts(sessionId: ref.watch(historyFilterProvider).sessionId);
});

final exchangeProvider = FutureProvider.family<Exchange?, int>((ref, id) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).exchange(id);
});

final collectionsProvider = FutureProvider<List<RequestCollection>>((ref) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).collections();
});

final savedRequestsProvider = FutureProvider.family<List<SavedRequest>, int?>((ref, collectionId) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).savedRequests(collectionId: collectionId);
});

// ---- repeater tabs -------------------------------------------------------------------

class RepeaterTab {
  RepeaterTab({
    required this.id,
    required this.title,
    required this.original,
    required this.draft,
    this.parentRequestId,
    this.originalUrl,
  });
  final int id;
  String title;

  /// The request as captured/loaded. Never modified; shown next to the edited draft.
  final RequestDraft original;
  RequestDraft draft;
  final int? parentRequestId;

  /// Origin the credentials in [original] belong to (for cross-origin stripping).
  final String? originalUrl;

  /// DB request ids of replays sent from this tab (newest last).
  final List<int> sentRequestIds = [];
}

class RepeaterController extends Notifier<List<RepeaterTab>> {
  int _seq = 0;
  int selected = 0;

  @override
  List<RepeaterTab> build() => [];

  int open(RequestDraft draft, {String? title, int? parentRequestId, String? originalUrl}) {
    final t = RepeaterTab(
      id: ++_seq,
      title: title ?? '${draft.method} ${Uri.tryParse(draft.url)?.path ?? ''}',
      original: draft,
      draft: draft,
      parentRequestId: parentRequestId,
      originalUrl: originalUrl ?? draft.url,
    );
    state = [...state, t];
    selected = state.length - 1;
    return t.id;
  }

  void duplicate(RepeaterTab t) {
    final c = RepeaterTab(
      id: ++_seq,
      title: '${t.title} (کپی)',
      original: t.original,
      draft: t.draft,
      parentRequestId: t.parentRequestId,
      originalUrl: t.originalUrl,
    );
    state = [...state, c];
    selected = state.length - 1;
  }

  void close(RepeaterTab t) {
    state = state.where((x) => x.id != t.id).toList();
    if (selected >= state.length) selected = state.isEmpty ? 0 : state.length - 1;
  }

  void touch() => state = [...state];
}

final repeaterProvider = NotifierProvider<RepeaterController, List<RepeaterTab>>(RepeaterController.new);

/// Selected Web Tester sub-tab (so "send to repeater" can switch tabs).
class WebTabController extends Notifier<int> {
  @override
  int build() => 0;
  void go(int i) => state = i;
}

final webTabProvider = NotifierProvider<WebTabController, int>(WebTabController.new);

class WebTabs {
  WebTabs._();
  static const browser = 0, history = 1, interceptor = 2, repeater = 3, sessions = 4, collections = 5;
}

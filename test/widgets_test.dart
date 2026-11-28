import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_mapper_pro/core/theme/app_theme.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/request_draft.dart';
import 'package:network_mapper_pro/features/web_tester/presentation/compare_screen.dart';
import 'package:network_mapper_pro/features/web_tester/presentation/widgets/request_editor.dart';
import 'package:network_mapper_pro/features/web_tester/presentation/widgets/response_viewer.dart';

Widget host(Widget child) => MaterialApp(
  theme: AppTheme.dark(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  testWidgets('RequestEditor shows a change warning and deletes headers', (tester) async {
    const original = RequestDraft(
      method: 'GET',
      url: 'https://ex.com/a?x=1',
      headers: [HttpHeader('Accept', '*/*'), HttpHeader('X-A', '1')],
    );
    var current = original;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, set) =>
            host(RequestEditor(draft: current, original: original, onChanged: (d) => set(() => current = d))),
      ),
    );
    expect(find.textContaining('تفاوت دارد'), findsNothing);
    expect(find.text('X-A'), findsOneWidget);
    await tester.tap(find.byTooltip('حذف').last);
    await tester.pumpAndSettle();
    expect(current.headers.length, 1);
    expect(find.textContaining('تفاوت دارد'), findsOneWidget);
    // query parameter is listed
    expect(find.text('x'), findsOneWidget);
  });

  testWidgets('ResponseViewer renders JSON tree and escaped HTML as text', (tester) async {
    await tester.pumpWidget(
      host(
        const ResponseViewer(
          response: ResponseView(
            statusCode: 200,
            contentType: 'application/json',
            headers: [HttpHeader('content-type', 'application/json')],
            body: '{"name":"demo","n":1}',
          ),
        ),
      ),
    );
    expect(find.text('200'), findsOneWidget);
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"demo"', findRichText: true), findsOneWidget);

    await tester.pumpWidget(
      host(
        const ResponseViewer(
          response: ResponseView(statusCode: 200, contentType: 'text/html', body: '<script>alert(1)</script>'),
        ),
      ),
    );
    await tester.tap(find.text('HTML'));
    await tester.pumpAndSettle();
    expect(find.textContaining('<script>alert(1)</script>', findRichText: true), findsOneWidget);
  });

  testWidgets('CompareScreen highlights status differences', (tester) async {
    final a = WebResponseRecord(requestId: 1, statusCode: 200, body: 'a\nb', receivedAt: DateTime(2026));
    final b = WebResponseRecord(requestId: 2, statusCode: 404, body: 'a\nc', receivedAt: DateTime(2026));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: CompareScreen(a: a, b: b),
      ),
    );
    expect(find.text('404'), findsOneWidget);
    expect(find.textContaining('+c'), findsOneWidget);
    expect(find.textContaining('-b'), findsOneWidget);
  });
}

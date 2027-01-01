import 'package:flightsim_aide/domain/models/library/checklist_download.dart';
import 'package:flightsim_aide/ui/get_checklists/widgets/get_checklists_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Browser implements BrowserHandle {
  var pages = 1;

  @override
  Future<bool> back() async {
    if (pages == 0) return false;
    pages--;
    return true;
  }

  @override
  Future<void> reload() async {}
}

void main() {
  final browser = _Browser();
  late ValueChanged<ChecklistDownload> download;
  ChecklistDownload? got;
  var closed = false;

  Future<void> open(WidgetTester tester) async {
    browser.pages = 1;
    got = null;
    closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              got = await Navigator.of(context).push<ChecklistDownload>(
                MaterialPageRoute(
                  builder: (_) => GetChecklistsScreen(
                    browser:
                        ({
                          required onReady,
                          required onProgress,
                          required onDownload,
                        }) {
                          onReady(browser);
                          download = onDownload;
                          return const Text('the site');
                        },
                  ),
                ),
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a download closes the page and is handed back', (tester) async {
    await open(tester);
    final wanted = ChecklistDownload(url: Uri.parse('https://example.com/f'));

    download(wanted);
    download(wanted);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(got, wanted);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('the device\'s back goes back a page, then leaves', (
    tester,
  ) async {
    await open(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closed, isFalse);
    expect(find.text('the site'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(closed, isTrue);
    expect(got, isNull);
  });
}

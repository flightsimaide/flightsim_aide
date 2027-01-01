import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../domain/models/library/checklist_download.dart';

/// The x-plane.org XChecklist downloads.
final Uri checklistSite = Uri.parse(
  'https://forums.x-plane.org/files/category/183-xchecklist-checklists/',
);

/// What the page needs of the browser inside it.
abstract class BrowserHandle {
  /// Goes back a page; false when there is none.
  Future<bool> back();

  /// Loads the page again.
  Future<void> reload();
}

/// Builds the browser. It reports how much of a page has loaded, from 0 to 1,
/// and a download; [onReady] hands over its handle.
typedef BrowserBuilder = Widget Function({
  required ValueChanged<BrowserHandle> onReady,
  required ValueChanged<double> onProgress,
  required ValueChanged<ChecklistDownload> onDownload,
});

/// A browser for getting checklists. It closes with the first download and
/// gives it to whoever opened the page.
class GetChecklistsScreen extends StatefulWidget {
  /// Creates the page; [browser] is replaced in tests.
  const GetChecklistsScreen({this.browser = _webView, super.key});

  /// What shows the site.
  final BrowserBuilder browser;

  @override
  State<GetChecklistsScreen> createState() => _GetChecklistsScreenState();
}

class _GetChecklistsScreenState extends State<GetChecklistsScreen> {
  BrowserHandle? _browser;
  var _progress = 0.0;
  var _done = false;

  void _close([ChecklistDownload? download]) {
    // A site may ask for the same download twice.
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(download);
  }

  Future<void> _back() async {
    if (await _browser?.back() ?? false) return;
    _close();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    // The device's back button goes back a page before it leaves.
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: _close,
        ),
        title: const Text('Get checklists'),
        actions: [
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => _browser?.back(),
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () => _browser?.reload(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_progress < 1) LinearProgressIndicator(value: _progress),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Download a checklist and the app takes it from there. '
                'The site checks your browser first, which can take a moment.',
              ),
            ),
            Expanded(
              child: widget.browser(
                onReady: (handle) => _browser = handle,
                onProgress: (value) {
                  if (mounted) setState(() => _progress = value);
                },
                onDownload: _close,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _WebViewHandle implements BrowserHandle {
  _WebViewHandle(this._controller);

  final InAppWebViewController _controller;

  @override
  Future<bool> back() async {
    if (!await _controller.canGoBack()) return false;
    await _controller.goBack();
    return true;
  }

  @override
  Future<void> reload() => _controller.reload();
}

Widget _webView({
  required ValueChanged<BrowserHandle> onReady,
  required ValueChanged<double> onProgress,
  required ValueChanged<ChecklistDownload> onDownload,
}) => InAppWebView(
  initialUrlRequest: URLRequest(url: WebUri.uri(checklistSite)),
  initialSettings: InAppWebViewSettings(useOnDownloadStart: true),
  onWebViewCreated: (controller) => onReady(_WebViewHandle(controller)),
  onProgressChanged: (_, percent) => onProgress(percent / 100),
  onDownloadStarting: (controller, request) async {
    final title = await controller.getTitle();
    onDownload(
      ChecklistDownload(
        url: request.url.uriValue,
        userAgent: request.userAgent ?? '',
        suggestedName: request.suggestedFilename ?? '',
        pageTitle: title ?? '',
      ),
    );
    // The app fetches the file itself; the browser saves nothing.
    return DownloadStartResponse(
      handled: true,
      action: DownloadStartResponseAction.CANCEL,
    );
  },
);

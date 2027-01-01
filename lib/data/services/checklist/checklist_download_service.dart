import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';

/// A downloaded file; [name] is empty when the site gave none.
typedef DownloadedFile = ({String name, Uint8List bytes});

/// Fetches a file the in-app browser was asked to download.
abstract class ChecklistDownloadService {
  /// The file at [url], asked for as the browser would.
  Future<Result<DownloadedFile>> fetch(Uri url, {String userAgent = ''});
}

// As for a picked file.
const _maxBytes = 20 * 1024 * 1024;
const _timeout = Duration(seconds: 30);

/// The `Cookie` header the in-app browser would send to [url].
Future<String> _browserCookies(Uri url) async {
  final cookies = await CookieManager.instance().getCookies(
    url: WebUri.uri(url),
  );
  return cookies.map((c) => '${c.name}=${c.value}').join('; ');
}

/// The file name in a `Content-Disposition` header, or empty.
String _nameIn(String header) {
  final encoded = RegExp(
    r"filename\*\s*=\s*UTF-8''([^;]+)",
    caseSensitive: false,
  ).firstMatch(header);
  if (encoded != null) {
    try {
      return Uri.decodeComponent(encoded.group(1)!.trim());
    } on ArgumentError {
      // A badly encoded name: try the plain one.
    }
  }
  final plain = RegExp(
    r'filename\s*=\s*(?:"([^"]*)"|([^;]+))',
    caseSensitive: false,
  ).firstMatch(header);
  return (plain?.group(1) ?? plain?.group(2) ?? '').trim();
}

/// [ChecklistDownloadService] over HTTP with the browser's cookies, so that a
/// download that needs a login works. The app never sees the password.
class HttpChecklistDownloadService implements ChecklistDownloadService {
  /// Creates the service; [client] and [cookies] are for tests.
  HttpChecklistDownloadService({
    this._client = http.Client.new,
    this._cookies = _browserCookies,
  });

  final http.Client Function() _client;
  final Future<String> Function(Uri) _cookies;

  @override
  Future<Result<DownloadedFile>> fetch(Uri url, {String userAgent = ''}) async {
    if (!url.isScheme('http') && !url.isScheme('https')) {
      return Error(SourceReadFailure('The app cannot read this download'));
    }
    final client = _client();
    try {
      final cookie = await _cookies(url);
      final request = http.Request('GET', url);
      if (cookie.isNotEmpty) request.headers['cookie'] = cookie;
      if (userAgent.isNotEmpty) request.headers['user-agent'] = userAgent;
      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode != 200) {
        return Error(
          SourceReadFailure('The site answered HTTP ${response.statusCode}'),
        );
      }
      final type = response.headers['content-type'] ?? '';
      if (type.toLowerCase().startsWith('text/html')) {
        return Error(
          SourceReadFailure(
            'The site sent a web page, not a file. Log in, then download again',
          ),
        );
      }
      final tooLarge = SourceReadFailure('The file is too large');
      if ((response.contentLength ?? 0) > _maxBytes) return Error(tooLarge);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(_timeout)) {
        bytes.add(chunk);
        if (bytes.length > _maxBytes) return Error(tooLarge);
      }
      return Ok((
        name: _nameIn(response.headers['content-disposition'] ?? ''),
        bytes: bytes.takeBytes(),
      ));
    } on Object catch (e) {
      return Error(SourceReadFailure('The download failed: $e'));
    } finally {
      client.close();
    }
  }
}

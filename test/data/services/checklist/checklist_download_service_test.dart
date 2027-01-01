import 'package:flightsim_aide/data/services/checklist/checklist_download_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final url = Uri.parse('https://example.com/files/1');

  HttpChecklistDownloadService service(
    http.Response Function(http.Request) answer,
  ) => HttpChecklistDownloadService(
    client: () => MockClient((request) async => answer(request)),
    cookies: (_) async => 'session=1',
  );

  test(
    'asks with the browser\'s cookies and name, and takes the file name',
    () async {
      late http.Request asked;
      final result = await service((request) {
        asked = request;
        return http.Response(
          'sw_checklist:A',
          200,
          headers: {
            'content-type': 'text/plain',
            'content-disposition': 'attachment; filename="clist.txt"',
          },
        );
      }).fetch(url, userAgent: 'Browser');

      expect(asked.headers['cookie'], 'session=1');
      expect(asked.headers['user-agent'], 'Browser');
      expect(result.valueOrNull?.name, 'clist.txt');
      expect(result.valueOrNull?.bytes, 'sw_checklist:A'.codeUnits);
    },
  );

  test('an encoded file name is decoded', () async {
    final result = await service(
      (_) => http.Response(
        'x',
        200,
        headers: {
          'content-disposition': "attachment; filename*=UTF-8''a%20b.txt",
        },
      ),
    ).fetch(url);
    expect(result.valueOrNull?.name, 'a b.txt');
  });

  test('a web page, an error status and another scheme are refused', () async {
    final page = await service(
      (_) => http.Response(
        '<html>',
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ),
    ).fetch(url);
    expect(page.errorOrNull?.message, contains('Log in'));

    final denied = await service((_) => http.Response('', 403)).fetch(url);
    expect(denied.errorOrNull?.message, 'The site answered HTTP 403');

    final blob = await service((_) => http.Response('', 200))
        .fetch(Uri.parse('blob:https://example.com/1'));
    expect(blob.isOk, isFalse);
  });
}

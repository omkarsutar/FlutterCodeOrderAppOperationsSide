import 'dart:io';

Future<void> main() async {
  final root = Directory('build/web').absolute;

  final server = await HttpServer.bind(InternetAddress.anyIPv4, 5500);

  print('Serving web app on port 5500');

  await for (final request in server) {
    final segments = request.uri.pathSegments;

    if (segments.any((s) => s == '..' || s.contains('\\'))) {
      request.response.statusCode = 403;
      await request.response.close();
      continue;
    }

    final path = segments.isEmpty || request.uri.path == '/'
        ? 'index.html'
        : segments.join('/');

    final file = File('${root.path}/$path');

    if (await file.exists()) {
      final ext = path.split('.').last.toLowerCase();
      final types = {
        'html': 'text/html',
        'js': 'application/javascript',
        'json': 'application/json',
        'wasm': 'application/wasm',
        'css': 'text/css',
        'svg': 'image/svg+xml',
        'png': 'image/png',
        'ttf': 'font/ttf',
        'woff2': 'font/woff2',
      };

      if (types[ext] != null) {
        request.response.headers.contentType = ContentType.parse(types[ext]!);
      }

      await request.response.addStream(file.openRead());
    } else {
      request.response.statusCode = 404;
    }

    await request.response.close();
  }
}

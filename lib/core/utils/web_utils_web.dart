// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

String getHref() => html.window.location.href;
String getHash() => html.window.location.hash;

void replaceState(dynamic data, String title, String url) {
  html.window.history.replaceState(data, title, url);
}

MemoryInfo? getMemoryInfo() {
  try {
    // ignore: undefined_prefixed_name
    final memory = (html.window.performance as dynamic).memory;
    if (memory != null) {
      return MemoryInfo(
        memory.usedJSHeapSize.toDouble(),
        memory.jsHeapSizeLimit.toDouble(),
      );
    }
  } catch (e) {
    // Silent fail if performance.memory is not supported
  }
  return null;
}

class MemoryInfo {
  final double usedJSHeapSize;
  final double jsHeapSizeLimit;
  MemoryInfo(this.usedJSHeapSize, this.jsHeapSizeLimit);
}

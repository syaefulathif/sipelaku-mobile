// Tampilan simulator untuk Android/iOS
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class SimView {
  SimView(String html, String Function(String) onMessage) {
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFEEF4FB));
    _c.addJavaScriptChannel(
      'Sipelaku',
      onMessageReceived: (m) => _c.loadHtmlString(onMessage(m.message)),
    );
    _c.loadHtmlString(html);
  }

  late final WebViewController _c;

  Widget build() => WebViewWidget(controller: _c);

  void dispose() {}
}

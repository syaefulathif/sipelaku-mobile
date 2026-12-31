// Tampilan simulator untuk web (Chrome): iframe + postMessage
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

int _nomor = 0;

// Di browser, data lokal dipakai bersama semua akun. Supabase jadi sumber utama.
const _awal = "<body><script>window.Sipelaku={postMessage:m=>parent.postMessage(m,location.origin==='null'?'*':location.origin)};"
    "try{localStorage.removeItem('sp4_15d');localStorage.removeItem('sp5')}catch(e){}</script>";

class SimView {
  SimView(String html, String Function(String) onMessage) : _jenis = 'sipelaku-${_nomor++}' {
    _frame = web.HTMLIFrameElement();
    _frame.style.border = '0';
    _frame.style.width = '100%';
    _frame.style.height = '100%';
    ui_web.platformViewRegistry.registerViewFactory(_jenis, (int id) => _frame);

    _pendengar = ((web.MessageEvent e) {
      if (e.origin != web.window.location.origin) return;
      final data = e.data;
      if (data.isA<JSString>()) _muat(onMessage((data as JSString).toDart));
    }).toJS;
    web.window.addEventListener('message', _pendengar);
    _muat(html);
  }

  final String _jenis;
  late final web.HTMLIFrameElement _frame;
  late final JSFunction _pendengar;

  void _muat(String html) => _frame.setAttribute('srcdoc', html.replaceFirst('<body>', _awal));

  Widget build() => HtmlElementView(viewType: _jenis);

  void dispose() => web.window.removeEventListener('message', _pendengar);
}

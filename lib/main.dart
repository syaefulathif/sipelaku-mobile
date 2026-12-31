// SIPELAKU – aplikasi Flutter Web
// Seluruh isi sipelaku_code.txt dipertahankan langsung di dalam file ini.
// HTML/CSS/JavaScript dijalankan melalui iframe srcdoc agar tampilan dan
// seluruh interaksi prototipe tetap identik ketika dibuka di Flutter Chrome.
//
// Target: Flutter Web (Chrome).

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SipelakuApp());
}

class SipelakuApp extends StatelessWidget {
  const SipelakuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SIPELAKU',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFEEF4FB),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1668C7)),
        useMaterial3: true,
      ),
      home: const AuthGateScreen(),
    );
  }
}

class AuthGateScreen extends StatefulWidget {
  const AuthGateScreen({super.key});

  @override
  State<AuthGateScreen> createState() => _AuthGateScreenState();
}

class _AuthGateScreenState extends State<AuthGateScreen> {
  final String supabaseUrl = 'https://zmdwphkudnyrgftlfmly.supabase.co';
  final String supabaseKey = 'sb_publishable_F7xce4URvDCXY3CADzi0tw_JrLtAEUv';

  Map<String, dynamic>? currentUser;
  WebViewController? webController;

  bool isRegisterMode = false;
  bool isSubmitting = false;
  String? errorMsg;

  final nameCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();

  Map<String, String> get _headers => {
        'apikey': supabaseKey,
        'Authorization': 'Bearer $supabaseKey',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  Future<void> _submitAuth() async {
    final email = emailCtrl.text.trim().toLowerCase();
    final password = passCtrl.text;
    final name = nameCtrl.text.trim();

    if (email.isEmpty || password.length < 6 || (isRegisterMode && name.isEmpty)) {
      setState(() => errorMsg = 'Lengkapi semua kolom (kata sandi minimal 6 karakter).');
      return;
    }

    setState(() {
      isSubmitting = true;
      errorMsg = null;
    });

    try {
      Map<String, dynamic>? user;

      if (isRegisterMode) {
        final checkRes = await http.get(
          Uri.parse('$supabaseUrl/rest/v1/users?email=eq.$email&select=id'),
          headers: _headers,
        );
        final existing = json.decode(checkRes.body) as List;
        if (existing.isNotEmpty) {
          setState(() {
            errorMsg = 'Email sudah terdaftar. Silakan masuk.';
            isSubmitting = false;
          });
          return;
        }

        final regRes = await http.post(
          Uri.parse('$supabaseUrl/rest/v1/users'),
          headers: _headers,
          body: json.encode({
            'name': name,
            'email': email,
            'password': password,
          }),
        );

        if (regRes.statusCode == 201 || regRes.statusCode == 200) {
          final createdList = json.decode(regRes.body) as List;
          user = createdList.first as Map<String, dynamic>;
        } else {
          setState(() {
            errorMsg = 'Gagal mendaftar: ${regRes.body}';
            isSubmitting = false;
          });
          return;
        }
      } else {
        final loginRes = await http.get(
          Uri.parse('$supabaseUrl/rest/v1/users?email=eq.$email&password=eq.$password&select=id,name,email'),
          headers: _headers,
        );
        final list = json.decode(loginRes.body) as List;
        if (list.isEmpty) {
          setState(() {
            errorMsg = 'Email atau kata sandi salah.';
            isSubmitting = false;
          });
          return;
        }
        user = list.first as Map<String, dynamic>;
      }

      // 1. Ambil progres tersimpan milik user ini dari Supabase
      Map<String, dynamic> savedAttempts = {};
      try {
        final progRes = await http.get(
          Uri.parse(
            '$supabaseUrl/rest/v1/user_attempts?user_id=eq.${user['id']}&select=id,mode,score,answers_detail&order=id.desc',
          ),
          headers: _headers,
        );
        if (progRes.statusCode == 200) {
          final rows = json.decode(progRes.body) as List;
          for (final row in rows) {
            final modeName = (row['mode'] ?? 'Latihan').toString();
            // Ambil record paling baru untuk setiap mode (Latihan / Ujian)
            if (!savedAttempts.containsKey(modeName)) {
              savedAttempts[modeName] = {
                'attempt_id': row['id'],
                'score': row['score'],
                'answers_detail': row['answers_detail'],
              };
            }
          }
        }
      } catch (_) {}

      // 2. Suntikkan data user & progres tersimpan ke dalam WebView
      final userJson = json.encode({'id': user['id'], 'name': user['name'], 'email': user['email']});
      final savedJson = json.encode(savedAttempts);
      final userScript =
          '<script>window.SIPELAKU_USER = $userJson; window.SUPA_URL = "$supabaseUrl"; window.SUPA_KEY = "$supabaseKey"; window.SIPELAKU_SAVED = $savedJson;</script>';
      final injectedHtml = _sipelakuHtml.replaceFirst('<body>', '<body>$userScript');

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFFEEF4FB));

      controller.addJavaScriptChannel(
        'Sipelaku',
        onMessageReceived: (message) {
          final data = json.decode(message.message) as Map<String, dynamic>;
          String aman(Object? v) => json.encode(v).replaceAll('<', r'\u003c');
          final ulangScript =
              '<script>window.SIPELAKU_USER = $userJson; window.SUPA_URL = "$supabaseUrl"; window.SUPA_KEY = "$supabaseKey"; window.SIPELAKU_SAVED = ${aman(data['saved'])}; window.SIPELAKU_BOOT = ${aman(data['boot'])}; window.SIPELAKU_IDS = ${aman(data['ids'])};</script>';
          controller.loadHtmlString(_sipelakuHtml.replaceFirst('<body>', '<body>$ulangScript'));
        },
      );
      controller.loadHtmlString(injectedHtml);

      setState(() {
        currentUser = user;
        webController = controller;
        isSubmitting = false;
      });
    } catch (e) {
      setState(() {
        errorMsg = 'Gagal terhubung ke Supabase. Periksa koneksi internet Anda.';
        isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (currentUser != null && webController != null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Container(
                color: const Color(0xFF14233A),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.account_circle, color: Colors.white, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        currentUser!['name'].toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.amberAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 28),
                      ),
                      onPressed: () => setState(() {
                        currentUser = null;
                        webController = null;
                      }),
                      child: const Text('Keluar', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: WebViewWidget(controller: webController!),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1668C7),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SIPELAKU', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
                      SizedBox(height: 4),
                      Text('Simulator Latihan Akuntansi · VeloWorks Garage', style: TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFCFDCEC)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isRegisterMode ? 'Daftar Akun Siswa Baru' : 'Masuk ke Akun Anda',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF14233A)),
                      ),
                      const SizedBox(height: 12),
                      if (isRegisterMode) ...[
                        TextField(
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: 'Nama Lengkap',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: 'Email',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: passCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: 'Kata Sandi (minimal 6 karakter)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      if (errorMsg != null) ...[
                        const SizedBox(height: 10),
                        Text(errorMsg!, style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
                      ],
                      const SizedBox(height: 14),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1668C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
),
onPressed: isSubmitting ? null : _submitAuth,
child: Text(
isSubmitting ? 'Memproses...' : (isRegisterMode ? 'Daftar & Masuk' : 'Masuk'),
style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
),
),
const SizedBox(height: 8),
TextButton(
onPressed: () => setState(() {
isRegisterMode = !isRegisterMode;
errorMsg = null;
}),
child: Text(
isRegisterMode ? 'Sudah punya akun? Masuk di sini' : 'Belum punya akun? Daftar sekarang',
style: const TextStyle(color: Color(0xFF1668C7)),
),
),
],
),
),
],
),
),
),
),
);
}
}

// Seluruh sumber HTML, CSS, JavaScript, data skenario, dan logika SIPELAKU:
const String _sipelakuHtml = r'''
<!doctype html><html lang="id"><head><meta charset="utf-8"><title>SIPELAKU – Prototipe</title>
<meta name="claude:search" content="Prototipe simulator latihan akuntansi SIPELAKU. Pengguna menjurnal transaksi bengkel sepeda, memilih aktivitas kas, lalu melihat neraca saldo. Tampilan biru bergaya aplikasi ponsel.">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<style>
:root{--bg:#eef4fb;--c:#fff;--t:#14233a;--m:#5b6b82;--p:#1668c7;--l:#cfdcec;--ok:#137a45;--no:#b3261e;color-scheme:light;box-sizing:border-box;padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}
@media(prefers-color-scheme:dark){:root:not([data-theme="light"]){--bg:#0e1622;--c:#182335;--t:#e8eef7;--m:#9fb0c8;--p:#2f7fd8;--l:#2d3d57;--ok:#5fd095;--no:#ff8a80;color-scheme:dark}}
:root[data-theme="dark"]{--bg:#0e1622;--c:#182335;--t:#e8eef7;--m:#9fb0c8;--p:#2f7fd8;--l:#2d3d57;--ok:#5fd095;--no:#ff8a80;color-scheme:dark}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--t);font:16px/1.45 system-ui,sans-serif}
main{max-width:480px;margin:auto;padding:12px}h1{font-size:1.25rem;margin:0}
header{background:var(--p);color:#fff;padding:16px;border-radius:16px}
.k{background:var(--c);border:1px solid var(--l);border-radius:14px;padding:12px;margin-top:10px}
button,select,input{font:inherit;color:var(--t);background:var(--c);border:1px solid var(--l);border-radius:10px;padding:10px;width:100%}
button{cursor:pointer}.u{background:var(--p);color:#fff;border-color:var(--p);font-weight:600}button:disabled{opacity:.45}
.r{display:flex;gap:6px;margin-top:8px}label{display:block;margin-top:10px;color:var(--m)}small{color:var(--m)}
.ok{color:var(--ok)}.no{color:var(--no)}table{width:100%;border-collapse:collapse;font-size:.85rem}td,th{padding:6px 2px;border-bottom:1px solid var(--l);text-align:left}td+td,th+th{text-align:right}
@media print{.hal{break-after:page}button{display:none}}</style></head><body><main id="m"></main><script>const SAVED=window.SIPELAKU_SAVED||{};
const AWAL=window.SIPELAKU_BOOT||Object.values(SAVED).map(x=>x&&x.answers_detail).filter(Boolean).sort((a,b)=>(b.t||0)-(a.t||0))[0]||null;
let P15=true;try{P15=localStorage.sipP!='31'}catch(e){}
const NT=P15?38:36,KEY=P15?'sp4_15d':'sp5';
const D={"skenario": "jasa-01", "nama": "Bengkel Sepeda VeloWorks Garage", "periode": "2027-01", "akun": [{"kode": "101", "nama": "Kas", "saldoNormal": "D"}, {"kode": "111", "nama": "Bank Artha Nusa", "saldoNormal": "D"}, {"kode": "112", "nama": "Bank Mitra Karya", "saldoNormal": "D"}, {"kode": "113", "nama": "Bank Samudra Raya", "saldoNormal": "D"}, {"kode": "102", "nama": "Piutang Usaha", "saldoNormal": "D"}, {"kode": "103", "nama": "Perlengkapan Bengkel", "saldoNormal": "D"}, {"kode": "104", "nama": "Perlengkapan Kantor", "saldoNormal": "D"}, {"kode": "105", "nama": "Sewa Dibayar di Muka", "saldoNormal": "D"}, {"kode": "106", "nama": "Asuransi Dibayar di Muka", "saldoNormal": "D"}, {"kode": "121", "nama": "Peralatan Bengkel", "saldoNormal": "D"}, {"kode": "122", "nama": "Akum. Penyusutan Peralatan", "saldoNormal": "K"}, {"kode": "123", "nama": "Kendaraan", "saldoNormal": "D"}, {"kode": "124", "nama": "Akum. Penyusutan Kendaraan", "saldoNormal": "K"}, {"kode": "201", "nama": "Utang Usaha", "saldoNormal": "K"}, {"kode": "202", "nama": "Utang Gaji", "saldoNormal": "K"}, {"kode": "203", "nama": "Utang Bunga", "saldoNormal": "K"}, {"kode": "204", "nama": "Utang Bank Jangka Pendek", "saldoNormal": "K"}, {"kode": "211", "nama": "Utang Bank Jangka Panjang", "saldoNormal": "K"}, {"kode": "301", "nama": "Modal Raka", "saldoNormal": "K"}, {"kode": "302", "nama": "Prive Raka", "saldoNormal": "D"}, {"kode": "303", "nama": "Ikhtisar Laba Rugi", "saldoNormal": "K"}, {"kode": "401", "nama": "Pendapatan Jasa Servis", "saldoNormal": "K"}, {"kode": "402", "nama": "Pendapatan Sewa Sepeda", "saldoNormal": "K"}, {"kode": "501", "nama": "Beban Gaji", "saldoNormal": "D"}, {"kode": "502", "nama": "Beban Sewa", "saldoNormal": "D"}, {"kode": "503", "nama": "Beban Listrik, Air, Internet", "saldoNormal": "D"}, {"kode": "504", "nama": "Beban Iklan", "saldoNormal": "D"}, {"kode": "505", "nama": "Beban Perlengkapan Bengkel", "saldoNormal": "D"}, {"kode": "506", "nama": "Beban Perlengkapan Kantor", "saldoNormal": "D"}, {"kode": "507", "nama": "Beban Asuransi", "saldoNormal": "D"}, {"kode": "508", "nama": "Beban Penyusutan Peralatan", "saldoNormal": "D"}, {"kode": "511", "nama": "Beban Penyusutan Kendaraan", "saldoNormal": "D"}, {"kode": "509", "nama": "Beban Pemeliharaan", "saldoNormal": "D"}, {"kode": "510", "nama": "Beban Bunga", "saldoNormal": "D"}], "soal": [{"id": 1, "tanggal": "2027-01-05", "transaksi": "Pak Raka menyetor uang tunai sebagai modal awal bengkel sepeda sebesar Rp60.000.000", "bantuan": "Uang usaha bertambah dan hak pemilik atas usaha ikut bertambah.", "kunci": {"debit": "101", "kredit": "301", "jumlah": 60000000, "aktivitasKas": "Pendanaan"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-001", "pihak": "Pak Raka (pemilik)", "ket": "Setoran modal awal"}}, {"id": 2, "tanggal": "2027-01-05", "transaksi": "Membayar sewa ruko untuk 12 bulan sebesar Rp12.000.000", "bantuan": "Sewa dibayar untuk masa depan, jadi belum menjadi beban. Catat sebagai hak yang masih akan dinikmati.", "kunci": {"debit": "105", "kredit": "101", "jumlah": 12000000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-001", "pihak": "Ibu Lestari (pemilik ruko)", "ket": "Sewa ruko 12 bulan"}}, {"id": 3, "tanggal": "2027-01-05", "transaksi": "Meminjam dari Bank Sejahtera, jangka waktu 6 bulan, bunga 12% per tahun sebesar Rp9.000.000", "bantuan": "Kas masuk, tetapi harus dikembalikan. Ini bukan pendapatan.", "kunci": {"debit": "101", "kredit": "204", "jumlah": 9000000, "aktivitasKas": "Pendanaan"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-002", "pihak": "Bank Sejahtera", "ket": "Pinjaman 6 bulan, bunga 12% per tahun"}}, {"id": 4, "tanggal": "2027-01-05", "transaksi": "Meminjam dari Bank Harapan Dana, jangka waktu 24 bulan, bunga 12% per tahun sebesar Rp15.000.000", "bantuan": "Pinjaman lebih dari 12 bulan termasuk kewajiban jangka panjang.", "kunci": {"debit": "101", "kredit": "211", "jumlah": 15000000, "aktivitasKas": "Pendanaan"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-003", "pihak": "Bank Harapan Dana", "ket": "Pinjaman 24 bulan, bunga 12% per tahun"}}, {"id": 5, "tanggal": "2027-01-05", "transaksi": "Membeli peralatan bengkel secara tunai sebesar Rp18.000.000", "bantuan": "Peralatan dipakai bertahun-tahun, jadi merupakan aset tetap. Kas berkurang.", "kunci": {"debit": "121", "kredit": "101", "jumlah": 18000000, "aktivitasKas": "Investasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-002", "pihak": "Toko Teknik Mandiri", "ket": "Peralatan bengkel"}}, {"id": 6, "tanggal": "2027-01-05", "transaksi": "Membeli sepeda motor operasional secara tunai sebesar Rp21.600.000", "bantuan": "Motor dipakai jangka panjang untuk usaha. Satu aset bertambah, aset lain berkurang.", "kunci": {"debit": "123", "kredit": "101", "jumlah": 21600000, "aktivitasKas": "Investasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-003", "pihak": "Dealer Motor Jaya", "ket": "Satu unit sepeda motor operasional"}}, {"id": 7, "tanggal": "2027-01-05", "transaksi": "Membeli perlengkapan bengkel secara kredit sebesar Rp4.500.000", "bantuan": "Barang habis pakai dicatat sebagai aset dulu. Belum dibayar, jadi timbul kewajiban.", "kunci": {"debit": "103", "kredit": "201", "jumlah": 4500000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Pembelian", "no": "FB-001", "pihak": "CV Roda Prima", "ket": "Perlengkapan bengkel, tempo 30 hari"}}, {"id": 8, "tanggal": "2027-01-05", "transaksi": "Membeli perlengkapan kantor secara tunai sebesar Rp900.000", "bantuan": "Perlengkapan kantor berbeda akun dengan perlengkapan bengkel. Dibayar tunai.", "kunci": {"debit": "104", "kredit": "101", "jumlah": 900000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-004", "pihak": "Toko ATK Sentosa", "ket": "Perlengkapan kantor"}}, {"id": 9, "tanggal": "2027-01-06", "transaksi": "Membayar premi asuransi untuk 12 bulan sebesar Rp2.400.000", "bantuan": "Premi mencakup 12 bulan ke depan, jadi dicatat sebagai pembayaran di muka.", "kunci": {"debit": "106", "kredit": "101", "jumlah": 2400000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-005", "pihak": "Asuransi Aman", "ket": "Premi asuransi 12 bulan"}}, {"id": 10, "tanggal": "2027-01-07", "transaksi": "Membayar iklan pembukaan usaha sebesar Rp750.000", "bantuan": "Manfaat iklan pembukaan habis pada periode ini, jadi diakui sebagai beban.", "kunci": {"debit": "504", "kredit": "101", "jumlah": 750000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-006", "pihak": "Percetakan Kreasi", "ket": "Iklan pembukaan"}}, {"id": 11, "tanggal": "2027-01-08", "transaksi": "Menerima tunai atas jasa servis sepeda sebesar Rp2.350.000", "bantuan": "Jasa sudah diberikan dan uang diterima. Pendapatan jenis apa?", "kunci": {"debit": "101", "kredit": "401", "jumlah": 2350000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-004", "pihak": "Pelanggan umum", "ket": "Jasa servis sepeda"}}, {"id": 12, "tanggal": "2027-01-11", "transaksi": "Menyelesaikan servis untuk klub sepeda, dibayar kemudian sebesar Rp3.200.000", "bantuan": "Dasar akrual: pendapatan diakui saat jasa selesai, walau belum dibayar.", "kunci": {"debit": "102", "kredit": "401", "jumlah": 3200000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Penjualan", "no": "FP-001", "pihak": "Klub Sepeda Nusa", "ket": "Jasa servis, tempo 30 hari"}}, {"id": 13, "tanggal": "2027-01-11", "transaksi": "Menerima tunai penyewaan sepeda sebesar Rp800.000", "bantuan": "Penyewaan sepeda dicatat terpisah dari jasa servis.", "kunci": {"debit": "101", "kredit": "402", "jumlah": 800000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-005", "pihak": "Penyewa umum", "ket": "Sewa sepeda"}}, {"id": 14, "tanggal": "2027-01-11", "transaksi": "Membayar sebagian utang perlengkapan kepada pemasok sebesar Rp2.000.000", "bantuan": "Membayar utang mengurangi kewajiban, bukan menambah beban.", "kunci": {"debit": "201", "kredit": "101", "jumlah": 2000000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-007", "pihak": "CV Roda Prima", "ket": "Pembayaran sebagian tagihan perlengkapan"}}, {"id": 15, "tanggal": "2027-01-12", "transaksi": "Menerima tunai atas jasa servis sebesar Rp4.150.000", "bantuan": "Jasa servis dibayar tunai. Aset dan pendapatan bertambah.", "kunci": {"debit": "101", "kredit": "401", "jumlah": 4150000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-006", "pihak": "Pelanggan umum", "ket": "Jasa servis sepeda"}}, {"id": 16, "tanggal": "2027-01-13", "transaksi": "Membayar gaji karyawan untuk dua minggu pertama sebesar Rp3.000.000", "bantuan": "Gaji untuk pekerjaan yang sudah dilakukan merupakan beban.", "kunci": {"debit": "501", "kredit": "101", "jumlah": 3000000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-008", "pihak": "Karyawan bengkel", "ket": "Gaji dua minggu pertama"}}, {"id": 17, "tanggal": "2027-01-14", "transaksi": "Menerima pelunasan sebagian piutang klub sepeda sebesar Rp2.000.000", "bantuan": "Pendapatan sudah diakui saat jasa selesai. Sekarang hanya piutang yang berubah menjadi kas.", "kunci": {"debit": "101", "kredit": "102", "jumlah": 2000000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-007", "pihak": "Klub Sepeda Nusa", "ket": "Pembayaran sebagian tagihan servis"}}, {"id": 18, "tanggal": "2027-01-15", "transaksi": "Pak Raka mengambil uang untuk keperluan pribadi sebesar Rp1.500.000", "bantuan": "Pengambilan pribadi pemilik bukan beban usaha.", "kunci": {"debit": "302", "kredit": "101", "jumlah": 1500000, "aktivitasKas": "Pendanaan"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-009", "pihak": "Pak Raka (pemilik)", "ket": "Pengambilan untuk keperluan pribadi"}}, {"id": 19, "tanggal": "2027-01-18", "transaksi": "Servis sepeda untuk sekolah, pembayaran menyusul sebesar Rp2.750.000", "bantuan": "Jasa sudah selesai tetapi uang belum diterima. Apa hak usaha yang timbul?", "kunci": {"debit": "102", "kredit": "401", "jumlah": 2750000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Penjualan", "no": "FP-002", "pihak": "SMA Harapan", "ket": "Jasa servis, tempo 30 hari"}}, {"id": 20, "tanggal": "2027-01-18", "transaksi": "Menerima tunai penyewaan sepeda sebesar Rp1.100.000", "bantuan": "Uang sewa diterima langsung. Gunakan akun pendapatan sewa.", "kunci": {"debit": "101", "kredit": "402", "jumlah": 1100000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-008", "pihak": "Penyewa umum", "ket": "Sewa sepeda"}}, {"id": 21, "tanggal": "2027-01-18", "transaksi": "Membeli perlengkapan bengkel secara kredit sebesar Rp1.800.000", "bantuan": "Perlengkapan bertambah tanpa mengurangi kas.", "kunci": {"debit": "103", "kredit": "201", "jumlah": 1800000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Pembelian", "no": "FB-002", "pihak": "CV Roda Prima", "ket": "Perlengkapan bengkel, tempo 30 hari"}}, {"id": 22, "tanggal": "2027-01-19", "transaksi": "Menerima tunai atas jasa servis sebesar Rp3.900.000", "bantuan": "Jasa dibayar tunai. Jenis pendapatannya servis.", "kunci": {"debit": "101", "kredit": "401", "jumlah": 3900000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-009", "pihak": "Pelanggan umum", "ket": "Jasa servis sepeda"}}, {"id": 23, "tanggal": "2027-01-20", "transaksi": "Membayar biaya perbaikan sepeda motor operasional sebesar Rp350.000", "bantuan": "Perbaikan rutin menjaga motor tetap berfungsi, tidak menambah nilai aset.", "kunci": {"debit": "509", "kredit": "101", "jumlah": 350000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-010", "pihak": "Bengkel Motor Bima", "ket": "Perbaikan motor operasional"}}, {"id": 24, "tanggal": "2027-01-21", "transaksi": "Menambah peralatan bengkel secara kredit sebesar Rp3.600.000", "bantuan": "Aset tetap bertambah, pembayarannya belum dilakukan.", "kunci": {"debit": "121", "kredit": "201", "jumlah": 3600000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Pembelian", "no": "FB-003", "pihak": "Toko Teknik Mandiri", "ket": "Peralatan bengkel, tempo 30 hari"}}, {"id": 25, "tanggal": "2027-01-22", "transaksi": "Menerima tunai atas jasa servis sebesar Rp4.600.000", "bantuan": "Kas bertambah karena jasa yang diberikan.", "kunci": {"debit": "101", "kredit": "401", "jumlah": 4600000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-010", "pihak": "Pelanggan umum", "ket": "Jasa servis sepeda"}}, {"id": 26, "tanggal": "2027-01-25", "transaksi": "Menerima pelunasan sisa piutang klub sepeda sebesar Rp1.200.000", "bantuan": "Ini pelunasan tagihan lama, bukan pendapatan baru.", "kunci": {"debit": "101", "kredit": "102", "jumlah": 1200000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-011", "pihak": "Klub Sepeda Nusa", "ket": "Pelunasan sisa tagihan servis"}}, {"id": 27, "tanggal": "2027-01-25", "transaksi": "Membayar utang pembelian perlengkapan kepada pemasok sebesar Rp2.500.000", "bantuan": "Kewajiban kepada pemasok dan kas sama-sama berkurang.", "kunci": {"debit": "201", "kredit": "101", "jumlah": 2500000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-011", "pihak": "CV Roda Prima", "ket": "Pembayaran tagihan perlengkapan"}}, {"id": 28, "tanggal": "2027-01-25", "transaksi": "Pemilik menyerahkan peralatan bengkel pribadi sebagai tambahan modal sebesar Rp6.000.000", "bantuan": "Tidak ada uang keluar atau masuk. Aset usaha bertambah, begitu juga hak pemilik.", "kunci": {"debit": "121", "kredit": "301", "jumlah": 6000000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-001", "pihak": "Pak Raka (pemilik)", "ket": "Berita acara penyerahan peralatan pribadi sebagai modal"}}, {"id": 29, "tanggal": "2027-01-26", "transaksi": "Pemilik mengambil perlengkapan bengkel untuk keperluan pribadi sebesar Rp300.000", "bantuan": "Pengambilan barang untuk pribadi bukan beban usaha. Gunakan prive.", "kunci": {"debit": "302", "kredit": "103", "jumlah": 300000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-002", "pihak": "Pak Raka (pemilik)", "ket": "Memo pengambilan perlengkapan untuk pribadi"}}, {"id": 30, "tanggal": "2027-01-26", "transaksi": "Membayar tagihan listrik, air, dan internet sebesar Rp850.000", "bantuan": "Tagihan pemakaian bulan berjalan merupakan beban.", "kunci": {"debit": "503", "kredit": "101", "jumlah": 850000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-012", "pihak": "PLN, PDAM, dan penyedia internet", "ket": "Listrik, air, internet bulan Januari"}}, {"id": 31, "tanggal": "2027-01-27", "transaksi": "Membayar gaji karyawan untuk dua minggu berikutnya sebesar Rp3.000.000", "bantuan": "Pola yang sama dengan pembayaran gaji sebelumnya.", "kunci": {"debit": "501", "kredit": "101", "jumlah": 3000000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-013", "pihak": "Karyawan bengkel", "ket": "Gaji dua minggu berikutnya"}}, {"id": 32, "tanggal": "2027-01-29", "transaksi": "Servis armada sepeda hotel, pembayaran menyusul sebesar Rp1.900.000", "bantuan": "Armada sudah diservis, pembayaran menyusul. Akui pendapatan sekarang.", "kunci": {"debit": "102", "kredit": "401", "jumlah": 1900000, "aktivitasKas": null}, "bukti": {"jenis": "Faktur Penjualan", "no": "FP-003", "pihak": "Hotel Cendana", "ket": "Jasa servis armada, tempo 30 hari"}}, {"id": 33, "tanggal": "2027-01-29", "transaksi": "Menerima tunai penyewaan sepeda sebesar Rp950.000", "bantuan": "Uang sewa sepeda diterima tunai.", "kunci": {"debit": "101", "kredit": "402", "jumlah": 950000, "aktivitasKas": "Operasi"}, "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-012", "pihak": "Penyewa umum", "ket": "Sewa sepeda"}}, {"id": 34, "tanggal": "2027-01-29", "transaksi": "Menyetor kas ke rekening Bank Artha Nusa sebesar Rp15.000.000", "bantuan": "Uang pindah dari kas tunai ke rekening bank; total kas tidak berubah.", "kunci": {"debit": "111", "kredit": "101", "jumlah": 15000000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-014", "pihak": "Bank Artha Nusa", "ket": "Setoran tunai ke rekening"}}, {"id": 35, "tanggal": "2027-01-29", "transaksi": "Menyetor kas ke rekening Bank Mitra Karya sebesar Rp8.000.000", "bantuan": "Uang pindah dari kas tunai ke rekening bank; total kas tidak berubah.", "kunci": {"debit": "112", "kredit": "101", "jumlah": 8000000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-015", "pihak": "Bank Mitra Karya", "ket": "Setoran tunai ke rekening"}}, {"id": 36, "tanggal": "2027-01-29", "transaksi": "Menyetor kas ke rekening Bank Samudra Raya sebesar Rp5.000.000", "bantuan": "Uang pindah dari kas tunai ke rekening bank; total kas tidak berubah.", "kunci": {"debit": "113", "kredit": "101", "jumlah": 5000000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-016", "pihak": "Bank Samudra Raya", "ket": "Setoran tunai ke rekening"}}, {"id": "P1", "tanggal": "2027-01-29", "transaksi": "Sisa perlengkapan bengkel pada akhir bulan Rp2.300.000", "bantuan": "Yang menjadi beban adalah jumlah terpakai: total pembelian dikurangi sisa.", "kunci": {"debit": "505", "kredit": "103", "jumlah": 3700000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-003", "pihak": "Bagian akuntansi", "ket": "Sisa perlengkapan bengkel pada akhir bulan Rp2.300.000"}}, {"id": "P2", "tanggal": "2027-01-29", "transaksi": "Sisa perlengkapan kantor pada akhir bulan Rp550.000", "bantuan": "Hitung yang terpakai, yaitu pembelian dikurangi sisa di akhir bulan.", "kunci": {"debit": "506", "kredit": "104", "jumlah": 350000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-004", "pihak": "Bagian akuntansi", "ket": "Sisa perlengkapan kantor pada akhir bulan Rp550.000"}}, {"id": "P3", "tanggal": "2027-01-29", "transaksi": "Sewa ruko Rp12.000.000 dibayar untuk 12 bulan. Catat sewa yang terpakai bulan Januari", "bantuan": "Bagi sewa yang dibayar di muka dengan 12. Aset berkurang, beban bertambah.", "kunci": {"debit": "502", "kredit": "105", "jumlah": 1000000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-005", "pihak": "Bagian akuntansi", "ket": "Sewa ruko Rp12.000.000 dibayar untuk 12 bulan. Catat sewa yang terpakai bulan Januari"}}, {"id": "P4", "tanggal": "2027-01-29", "transaksi": "Premi asuransi Rp2.400.000 untuk 12 bulan. Catat yang terpakai bulan Januari", "bantuan": "Satu bulan perlindungan sudah dinikmati. Bagi premi dengan 12.", "kunci": {"debit": "507", "kredit": "106", "jumlah": 200000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-006", "pihak": "Bagian akuntansi", "ket": "Premi asuransi Rp2.400.000 untuk 12 bulan. Catat yang terpakai bulan Januari"}}, {"id": "P5", "tanggal": "2027-01-29", "transaksi": "Penyusutan peralatan awal Rp18.000.000, umur 60 bulan. Tambahan Rp3.600.000 tanggal 21 mulai disusutkan bulan depan", "bantuan": "Bagi harga perolehan dengan umur manfaat dalam bulan. Aset tetap tidak dikurangi langsung; gunakan akun akumulasi.", "kunci": {"debit": "508", "kredit": "122", "jumlah": 300000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-007", "pihak": "Bagian akuntansi", "ket": "Penyusutan peralatan awal Rp18.000.000, umur 60 bulan. Tambahan Rp3.600.000 tanggal 21 mulai disusutkan bulan depan"}}, {"id": "P6", "tanggal": "2027-01-29", "transaksi": "Penyusutan motor Rp21.600.000, umur 48 bulan", "bantuan": "Harga motor dibagi 48 bulan, lalu catat pada akumulasi penyusutan kendaraan.", "kunci": {"debit": "511", "kredit": "124", "jumlah": 450000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-008", "pihak": "Bagian akuntansi", "ket": "Penyusutan motor Rp21.600.000, umur 48 bulan"}}, {"id": "P7", "tanggal": "2027-01-29", "transaksi": "Gaji 28-29 Januari sebesar Rp900.000 belum dibayar", "bantuan": "Karyawan sudah bekerja tetapi belum dibayar. Timbul beban dan kewajiban.", "kunci": {"debit": "501", "kredit": "202", "jumlah": 900000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-009", "pihak": "Bagian akuntansi", "ket": "Gaji 28-29 Januari sebesar Rp900.000 belum dibayar"}}, {"id": "P8", "tanggal": "2027-01-29", "transaksi": "Catat bunga bulan Januari atas dua pinjaman bank total Rp24.000.000, bunga 12% per tahun", "bantuan": "Bunga = pokok x 12% x 1/12. Belum dibayar, jadi masih terutang.", "kunci": {"debit": "510", "kredit": "203", "jumlah": 240000, "aktivitasKas": null}, "bukti": {"jenis": "Bukti Memorial", "no": "BM-010", "pihak": "Bagian akuntansi", "ket": "Catat bunga bulan Januari atas dua pinjaman bank total Rp24.000.000, bunga 12% per tahun"}}], "penutup": [{"ref": "C1", "debit": "401", "kredit": "303", "jumlah": 22850000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-011", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Pendapatan Jasa Servis"}}, {"ref": "C1", "debit": "402", "kredit": "303", "jumlah": 2850000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-012", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Pendapatan Sewa Sepeda"}}, {"ref": "C2", "debit": "303", "kredit": "501", "jumlah": 6900000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-013", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Gaji"}}, {"ref": "C2", "debit": "303", "kredit": "502", "jumlah": 1000000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-014", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Sewa"}}, {"ref": "C2", "debit": "303", "kredit": "503", "jumlah": 850000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-015", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Listrik, Air, Internet"}}, {"ref": "C2", "debit": "303", "kredit": "504", "jumlah": 750000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-016", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Iklan"}}, {"ref": "C2", "debit": "303", "kredit": "505", "jumlah": 3700000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-017", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Perlengkapan Bengkel"}}, {"ref": "C2", "debit": "303", "kredit": "506", "jumlah": 350000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-018", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Perlengkapan Kantor"}}, {"ref": "C2", "debit": "303", "kredit": "507", "jumlah": 200000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-019", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Asuransi"}}, {"ref": "C2", "debit": "303", "kredit": "508", "jumlah": 300000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-020", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Penyusutan Peralatan"}}, {"ref": "C2", "debit": "303", "kredit": "511", "jumlah": 450000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-021", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Penyusutan Kendaraan"}}, {"ref": "C2", "debit": "303", "kredit": "509", "jumlah": 350000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-022", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Pemeliharaan"}}, {"ref": "C2", "debit": "303", "kredit": "510", "jumlah": 240000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-023", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Beban Bunga"}}, {"ref": "C3", "debit": "303", "kredit": "301", "jumlah": 10610000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-024", "pihak": "Bagian akuntansi", "ket": "Pindahkan saldo Ikhtisar Laba Rugi ke modal"}}, {"ref": "C4", "debit": "301", "kredit": "302", "jumlah": 1800000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-025", "pihak": "Bagian akuntansi", "ket": "Tutup saldo akun Prive Raka"}}]};
if(P15)Object.assign(D,{"akun": [{"kode": "101", "nama": "Kas"}, {"kode": "102", "nama": "Bank Artha Nusa"}, {"kode": "103", "nama": "Bank Mitra Karya"}, {"kode": "104", "nama": "Bank Samudra Raya"}, {"kode": "111", "nama": "Piutang Usaha"}, {"kode": "112", "nama": "Perlengkapan Bengkel"}, {"kode": "113", "nama": "Sewa Dibayar di Muka"}, {"kode": "114", "nama": "Asuransi Dibayar di Muka"}, {"kode": "115", "nama": "Uang Muka Pembelian"}, {"kode": "121", "nama": "Peralatan Bengkel"}, {"kode": "122", "nama": "Akumulasi Penyusutan Peralatan Bengkel"}, {"kode": "123", "nama": "Sepeda Sewaan"}, {"kode": "124", "nama": "Akumulasi Penyusutan Sepeda Sewaan"}, {"kode": "125", "nama": "Kendaraan"}, {"kode": "126", "nama": "Akumulasi Penyusutan Kendaraan"}, {"kode": "201", "nama": "Utang Usaha"}, {"kode": "202", "nama": "Utang Gaji"}, {"kode": "203", "nama": "Utang Bunga"}, {"kode": "204", "nama": "Utang Uang Jaminan"}, {"kode": "205", "nama": "Pendapatan Diterima di Muka (Uang Muka Pelanggan)"}, {"kode": "206", "nama": "Utang Bank Jangka Pendek"}, {"kode": "211", "nama": "Utang Pembiayaan Kendaraan"}, {"kode": "212", "nama": "Utang Bank Jangka Panjang"}, {"kode": "301", "nama": "Modal Pemilik"}, {"kode": "302", "nama": "Prive Pemilik"}, {"kode": "303", "nama": "Ikhtisar Laba Rugi"}, {"kode": "401", "nama": "Pendapatan Jasa Servis"}, {"kode": "402", "nama": "Pendapatan Sewa Sepeda"}, {"kode": "501", "nama": "Beban Gaji"}, {"kode": "502", "nama": "Beban Sewa"}, {"kode": "503", "nama": "Beban Perlengkapan"}, {"kode": "504", "nama": "Beban Penyusutan Peralatan Bengkel"}, {"kode": "505", "nama": "Beban Penyusutan Sepeda Sewaan"}, {"kode": "506", "nama": "Beban Penyusutan Kendaraan"}, {"kode": "507", "nama": "Beban Asuransi"}, {"kode": "508", "nama": "Beban Transportasi"}, {"kode": "509", "nama": "Beban Iklan"}, {"kode": "510", "nama": "Beban Perizinan"}, {"kode": "511", "nama": "Beban Bea Meterai"}, {"kode": "512", "nama": "Beban Bunga"}], "soal": [{"id": "T1", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-001", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menerima setoran modal awal dari Bapak Raka (pemilik) senilai Rp350.000.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "301", "jumlah": 350000000, "aktivitasKas": "Pendanaan"}}, {"id": "T2", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Memorial", "no": "BM-001", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menerima peralatan bengkel milik pribadi sebagai tambahan modal dari Bapak Raka (pemilik) senilai Rp6.000.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "121", "kredit": "301", "jumlah": 6000000, "aktivitasKas": null}}, {"id": "T3", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-001", "pihak": "Bank Mitra Karya", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening operasional ke Bank Mitra Karya senilai Rp300.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "101", "jumlah": 300000000, "aktivitasKas": null}}, {"id": "T4", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-002", "pihak": "Bank Artha Nusa", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening penerimaan pelanggan ke Bank Artha Nusa senilai Rp20.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "101", "jumlah": 20000000, "aktivitasKas": null}}, {"id": "T5", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-003", "pihak": "Bank Samudra Raya", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening pajak ke Bank Samudra Raya senilai Rp10.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Samudra Raya."}, "kunci": {"debit": "104", "kredit": "101", "jumlah": 10000000, "aktivitasKas": null}}, {"id": "T6", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-002", "pihak": "Bank Mitra Karya", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menarik uang dari rekening untuk menambah kas kecil usaha dari Bank Mitra Karya senilai Rp5.000.000. Dananya dipindahkan dari rekening Bank Mitra Karya ke uang kas (tunai)."}, "kunci": {"debit": "101", "kredit": "103", "jumlah": 5000000, "aktivitasKas": null}}, {"id": "T7", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-003", "pihak": "Bank Mitra Karya", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menerima pencairan pinjaman bertenor 5 bulan, bunga 12% per tahun, dari Bank Mitra Karya senilai Rp9.000.000. Uang ditransfer masuk ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "206", "jumlah": 9000000, "aktivitasKas": "Pendanaan"}}, {"id": "T8", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-004", "pihak": "Bank Mitra Karya", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage menerima pencairan pinjaman bertenor 24 bulan, bunga 12% per tahun, dari Bank Mitra Karya senilai Rp15.000.000. Uang ditransfer masuk ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "212", "jumlah": 15000000, "aktivitasKas": "Pendanaan"}}, {"id": "T9", "tanggal": "2027-01-04", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-004", "pihak": "Kantor Pos", "ket": "Pada Senin, 4 Januari 2027, VeloWorks Garage membeli bea meterai untuk perjanjian pinjaman dari Kantor Pos senilai Rp10.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "511", "kredit": "101", "jumlah": 10000, "aktivitasKas": "Operasi"}}, {"id": "T10", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-005", "pihak": "Ibu Lestari (pemilik ruko)", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage membayar sewa ruko untuk 12 bulan kepada Ibu Lestari (pemilik ruko) senilai Rp24.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "113", "kredit": "103", "jumlah": 24000000, "aktivitasKas": "Operasi"}}, {"id": "T11", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-006", "pihak": "PT Asuransi Aman", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage membayar premi asuransi usaha untuk 12 bulan kepada PT Asuransi Aman senilai Rp2.400.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "114", "kredit": "103", "jumlah": 2400000, "aktivitasKas": "Operasi"}}, {"id": "T12", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-007", "pihak": "Biro Jasa Perizinan", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage membayar biaya pengurusan perizinan usaha kepada Biro Jasa Perizinan senilai Rp500.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "510", "kredit": "101", "jumlah": 500000, "aktivitasKas": "Operasi"}}, {"id": "T13", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-008", "pihak": "Toko Teknik Mandiri", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage membeli peralatan bengkel dari Toko Teknik Mandiri senilai Rp18.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "121", "kredit": "103", "jumlah": 18000000, "aktivitasKas": "Investasi"}}, {"id": "T14", "tanggal": "2027-01-06", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-001", "pihak": "Toko Teknik Mandiri", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membeli tambahan peralatan bengkel dari Toko Teknik Mandiri senilai Rp3.600.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "121", "kredit": "201", "jumlah": 3600000, "aktivitasKas": null}}, {"id": "T15", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-009", "pihak": "Dealer Motor Jaya", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membayar uang muka (DP) pembelian satu sepeda motor operasional kepada Dealer Motor Jaya senilai Rp6.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "115", "kredit": "103", "jumlah": 6000000, "aktivitasKas": "Investasi"}}, {"id": "T16", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-010", "pihak": "CV Sepeda Makmur", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membeli 20 unit sepeda untuk disewakan dari CV Sepeda Makmur senilai Rp30.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "123", "kredit": "103", "jumlah": 30000000, "aktivitasKas": "Investasi"}}, {"id": "T17", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-011", "pihak": "CV Roda Prima", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membeli perlengkapan bengkel dari CV Roda Prima senilai Rp2.500.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "112", "kredit": "103", "jumlah": 2500000, "aktivitasKas": "Operasi"}}, {"id": "T18", "tanggal": "2027-01-07", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-002", "pihak": "CV Roda Prima", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membeli perlengkapan bengkel dari CV Roda Prima senilai Rp4.500.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "112", "kredit": "201", "jumlah": 4500000, "aktivitasKas": null}}, {"id": "T19", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-012", "pihak": "Percetakan Kreasi", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membayar pemasangan iklan pembukaan usaha kepada Percetakan Kreasi senilai Rp750.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "509", "kredit": "101", "jumlah": 750000, "aktivitasKas": "Operasi"}}, {"id": "T20", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-005", "pihak": "Bapak Andi", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage menjual jasa servis sepeda kepada Bapak Andi senilai Rp1.850.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "401", "jumlah": 1850000, "aktivitasKas": "Operasi"}}, {"id": "T21", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-006", "pihak": "Ibu Sari", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage menjual jasa servis sepeda (dibayar dengan QRIS) kepada Ibu Sari senilai Rp950.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "401", "jumlah": 950000, "aktivitasKas": "Operasi"}}, {"id": "T22", "tanggal": "2027-01-07", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-001", "pihak": "Klub Sepeda Nusa", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage menjual jasa servis armada sepeda kepada Klub Sepeda Nusa senilai Rp3.200.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 3200000, "aktivitasKas": null}}, {"id": "T23", "tanggal": "2027-01-08", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-003", "pihak": "Dealer Motor Jaya", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menerima sepeda motor operasional dan memperhitungkan uang muka yang telah dibayar dari Dealer Motor Jaya senilai Rp6.000.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "125", "kredit": "115", "jumlah": 6000000, "aktivitasKas": null}}, {"id": "T24", "tanggal": "2027-01-08", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-004", "pihak": "PT Kredit Motor Sejahtera", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage mencatat sisa harga sepeda motor yang dibiayai dengan angsuran 24 bulan kepada PT Kredit Motor Sejahtera senilai Rp15.600.000. Diangsur 24 bulan; belum ada uang keluar."}, "kunci": {"debit": "125", "kredit": "211", "jumlah": 15600000, "aktivitasKas": null}}, {"id": "T25", "tanggal": "2027-01-08", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-005", "pihak": "CV Roda Prima", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage mengembalikan perlengkapan bengkel yang rusak (nota retur) kepada CV Roda Prima senilai Rp300.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "201", "kredit": "112", "jumlah": 300000, "aktivitasKas": null}}, {"id": "T26", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-007", "pihak": "Bapak Dimas", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menjual jasa sewa sepeda kepada Bapak Dimas senilai Rp900.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "402", "jumlah": 900000, "aktivitasKas": "Operasi"}}, {"id": "T27", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-008", "pihak": "PT Maju Jaya", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menerima uang muka (DP) kontrak servis yang belum dikerjakan dari PT Maju Jaya senilai Rp1.500.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "205", "jumlah": 1500000, "aktivitasKas": "Operasi"}}, {"id": "T28", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-009", "pihak": "Bapak Dimas", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menerima uang jaminan sewa sepeda dari Bapak Dimas senilai Rp500.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "204", "jumlah": 500000, "aktivitasKas": "Operasi"}}, {"id": "T29", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-013", "pihak": "Bapak Dimas", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage mengembalikan sebagian uang jaminan sewa kepada Bapak Dimas senilai Rp200.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "204", "kredit": "101", "jumlah": 200000, "aktivitasKas": "Operasi"}}, {"id": "T30", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-014", "pihak": "Jasa Angkut Berkah", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage membayar ongkos angkut sepeda kepada Jasa Angkut Berkah senilai Rp150.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "508", "kredit": "101", "jumlah": 150000, "aktivitasKas": "Operasi"}}, {"id": "T31", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-010", "pihak": "Ibu Ratna", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menjual jasa servis sepeda kepada Ibu Ratna senilai Rp1.400.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "401", "jumlah": 1400000, "aktivitasKas": "Operasi"}}, {"id": "T32", "tanggal": "2027-01-11", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-002", "pihak": "Dinas Pemuda dan Olahraga", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menjual jasa servis sepeda instansi kepada Dinas Pemuda dan Olahraga senilai Rp1.800.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 1800000, "aktivitasKas": null}}, {"id": "T33", "tanggal": "2027-01-12", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-006", "pihak": "CV Roda Prima", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage membeli tambahan perlengkapan bengkel dari CV Roda Prima senilai Rp1.200.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "112", "kredit": "201", "jumlah": 1200000, "aktivitasKas": null}}, {"id": "T34", "tanggal": "2027-01-12", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-003", "pihak": "Hotel Cendana", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage menjual jasa sewa 10 sepeda untuk acara kepada Hotel Cendana senilai Rp1.500.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "402", "jumlah": 1500000, "aktivitasKas": null}}, {"id": "T35", "tanggal": "2027-01-13", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-015", "pihak": "karyawan bengkel", "ket": "Pada Rabu, 13 Januari 2027, VeloWorks Garage membayar gaji dua minggu pertama kepada karyawan bengkel senilai Rp6.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "501", "kredit": "103", "jumlah": 6000000, "aktivitasKas": "Operasi"}}, {"id": "T36", "tanggal": "2027-01-13", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-016", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Rabu, 13 Januari 2027, VeloWorks Garage mengambil uang untuk keperluan pribadi pemilik, diserahkan kepada Bapak Raka (pemilik) senilai Rp1.500.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "302", "kredit": "101", "jumlah": 1500000, "aktivitasKas": "Pendanaan"}}, {"id": "T37", "tanggal": "2027-01-14", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-011", "pihak": "Dinas Pemuda dan Olahraga", "ket": "Pada Kamis, 14 Januari 2027, VeloWorks Garage menerima pelunasan piutang jasa servis dari Dinas Pemuda dan Olahraga senilai Rp1.800.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "111", "jumlah": 1800000, "aktivitasKas": "Operasi"}}, {"id": "T38", "tanggal": "2027-01-15", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-017", "pihak": "CV Roda Prima", "ket": "Pada Jumat, 15 Januari 2027, VeloWorks Garage membayar sebagian utang perlengkapan kepada CV Roda Prima senilai Rp1.200.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "201", "kredit": "101", "jumlah": 1200000, "aktivitasKas": "Operasi"}}, {"id": "P1", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-002", "pihak": "Bagian akuntansi", "ket": "Hasil hitung fisik pada 15 Januari 2027 menunjukkan perlengkapan bengkel tersisa Rp3.160.000 di gudang. Catat perlengkapan yang sudah terpakai selama 1\u201315 Januari."}, "kunci": {"debit": "503", "kredit": "112", "jumlah": 4740000, "aktivitasKas": null}}, {"id": "P2", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp24.000.000 x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-003", "pihak": "Bagian akuntansi", "ket": "Sewa ruko yang dibayar kepada Ibu Lestari sudah dinikmati selama 1\u201315 Januari. Bagian yang terpakai Rp1.000.000. Catat penyesuaiannya."}, "kunci": {"debit": "502", "kredit": "113", "jumlah": 1000000, "aktivitasKas": null}}, {"id": "P3", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp2.400.000 x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-004", "pihak": "Bagian akuntansi", "ket": "Perlindungan asuransi dari PT Asuransi Aman sudah berjalan 1\u201315 Januari, senilai Rp100.000. Catat penyesuaiannya."}, "kunci": {"debit": "507", "kredit": "114", "jumlah": 100000, "aktivitasKas": null}}, {"id": "P4", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-005", "pihak": "Bagian akuntansi", "ket": "Peralatan bengkel sudah dipakai 1\u201315 Januari. Penyusutannya Rp230.000. Catat penyusutan peralatan bengkel."}, "kunci": {"debit": "504", "kredit": "122", "jumlah": 230000, "aktivitasKas": null}}, {"id": "P5", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-006", "pihak": "Bagian akuntansi", "ket": "Sepeda sewaan sudah dipakai 1\u201315 Januari. Penyusutannya Rp312.500. Catat penyusutan sepeda sewaan."}, "kunci": {"debit": "505", "kredit": "124", "jumlah": 312500, "aktivitasKas": null}}, {"id": "P6", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-007", "pihak": "Bagian akuntansi", "ket": "Sepeda motor sudah dipakai 1\u201315 Januari. Penyusutannya Rp180.000. Catat penyusutan sepeda motor."}, "kunci": {"debit": "506", "kredit": "126", "jumlah": 180000, "aktivitasKas": null}}, {"id": "P7", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-008", "pihak": "Bagian akuntansi", "ket": "Karyawan bengkel sudah bekerja pada 14\u201315 Januari, tetapi gajinya sebesar Rp900.000 belum dibayar sampai 15 Januari. Catat kewajibannya."}, "kunci": {"debit": "501", "kredit": "202", "jumlah": 900000, "aktivitasKas": null}}, {"id": "P8", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp24.000.000 x 12% x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-009", "pihak": "Bagian akuntansi", "ket": "Per 15 Januari, bunga atas dua pinjaman dari Bank Mitra Karya (Rp9.000.000 dan Rp15.000.000) yang belum dibayar sebesar Rp120.000. Catat bunga terutang."}, "kunci": {"debit": "512", "kredit": "203", "jumlah": 120000, "aktivitasKas": null}}, {"id": "P9", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-010", "pihak": "Klub Sepeda Nusa", "ket": "Pada 15 Januari, VeloWorks selesai menyervis sepeda Klub Sepeda Nusa senilai Rp600.000, tetapi faktur belum dibuat. Catat pendapatannya."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 600000, "aktivitasKas": null}}], "penutup": [{"debit": "401", "kredit": "303", "jumlah": 9800000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-011", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Pendapatan Jasa Servis ke Ikhtisar Laba Rugi."}}, {"debit": "402", "kredit": "303", "jumlah": 2400000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-012", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Pendapatan Sewa Sepeda ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "501", "jumlah": 6900000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-013", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Gaji ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "502", "jumlah": 1000000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-014", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Sewa ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "503", "jumlah": 4740000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-015", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Perlengkapan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "504", "jumlah": 230000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-016", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Peralatan Bengkel ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "505", "jumlah": 312500, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-017", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Sepeda Sewaan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "506", "jumlah": 180000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-018", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Kendaraan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "507", "jumlah": 100000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-019", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Asuransi ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "508", "jumlah": 150000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-020", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Transportasi ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "509", "jumlah": 750000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-021", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Iklan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "510", "jumlah": 500000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-022", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Perizinan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "511", "jumlah": 10000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-023", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Bea Meterai ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "512", "jumlah": 120000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-024", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Bunga ke Ikhtisar Laba Rugi."}}, {"debit": "301", "kredit": "303", "jumlah": 2792500, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-025", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, pindahkan saldo Ikhtisar Laba Rugi (rugi) ke Modal Pemilik."}}, {"debit": "301", "kredit": "302", "jumlah": 1500000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-026", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo Prive Pemilik ke Modal Pemilik."}}]});
let UJ=false;try{UJ=P15&&(AWAL||JSON.parse(localStorage[KEY])).mode=='Ujian'}catch(e){}
if(UJ)Object.assign(D,{"akun": [{"kode": "101", "nama": "Kas"}, {"kode": "102", "nama": "Bank Artha Nusa"}, {"kode": "103", "nama": "Bank Mitra Karya"}, {"kode": "104", "nama": "Bank Samudra Raya"}, {"kode": "111", "nama": "Piutang Usaha"}, {"kode": "112", "nama": "Perlengkapan Bengkel"}, {"kode": "113", "nama": "Sewa Dibayar di Muka"}, {"kode": "114", "nama": "Asuransi Dibayar di Muka"}, {"kode": "115", "nama": "Uang Muka Pembelian"}, {"kode": "121", "nama": "Peralatan Bengkel"}, {"kode": "122", "nama": "Akumulasi Penyusutan Peralatan Bengkel"}, {"kode": "123", "nama": "Sepeda Sewaan"}, {"kode": "124", "nama": "Akumulasi Penyusutan Sepeda Sewaan"}, {"kode": "125", "nama": "Kendaraan"}, {"kode": "126", "nama": "Akumulasi Penyusutan Kendaraan"}, {"kode": "201", "nama": "Utang Usaha"}, {"kode": "202", "nama": "Utang Gaji"}, {"kode": "203", "nama": "Utang Bunga"}, {"kode": "204", "nama": "Utang Uang Jaminan"}, {"kode": "205", "nama": "Pendapatan Diterima di Muka (Uang Muka Pelanggan)"}, {"kode": "206", "nama": "Utang Bank Jangka Pendek"}, {"kode": "211", "nama": "Utang Pembiayaan Kendaraan"}, {"kode": "212", "nama": "Utang Bank Jangka Panjang"}, {"kode": "301", "nama": "Modal Pemilik"}, {"kode": "302", "nama": "Prive Pemilik"}, {"kode": "303", "nama": "Ikhtisar Laba Rugi"}, {"kode": "401", "nama": "Pendapatan Jasa Servis"}, {"kode": "402", "nama": "Pendapatan Sewa Sepeda"}, {"kode": "501", "nama": "Beban Gaji"}, {"kode": "502", "nama": "Beban Sewa"}, {"kode": "503", "nama": "Beban Perlengkapan"}, {"kode": "504", "nama": "Beban Penyusutan Peralatan Bengkel"}, {"kode": "505", "nama": "Beban Penyusutan Sepeda Sewaan"}, {"kode": "506", "nama": "Beban Penyusutan Kendaraan"}, {"kode": "507", "nama": "Beban Asuransi"}, {"kode": "508", "nama": "Beban Transportasi"}, {"kode": "509", "nama": "Beban Iklan"}, {"kode": "510", "nama": "Beban Perizinan"}, {"kode": "511", "nama": "Beban Bea Meterai"}, {"kode": "512", "nama": "Beban Bunga"}], "soal": [{"id": "T1", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-001", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menerima setoran modal awal dari Bapak Raka (pemilik) senilai Rp420.000.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "301", "jumlah": 420000000, "aktivitasKas": "Pendanaan"}}, {"id": "T2", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Memorial", "no": "BM-001", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menerima peralatan bengkel milik pribadi sebagai tambahan modal dari Bapak Raka (pemilik) senilai Rp7.200.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "121", "kredit": "301", "jumlah": 7200000, "aktivitasKas": null}}, {"id": "T3", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-001", "pihak": "Bank Mitra Karya", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening operasional ke Bank Mitra Karya senilai Rp360.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "101", "jumlah": 360000000, "aktivitasKas": null}}, {"id": "T4", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-002", "pihak": "Bank Artha Nusa", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening penerimaan pelanggan ke Bank Artha Nusa senilai Rp24.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "101", "jumlah": 24000000, "aktivitasKas": null}}, {"id": "T5", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-003", "pihak": "Bank Samudra Raya", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menyetor uang kas untuk membuka rekening pajak ke Bank Samudra Raya senilai Rp12.000.000. Dananya dipindahkan dari uang kas (tunai) ke rekening Bank Samudra Raya."}, "kunci": {"debit": "104", "kredit": "101", "jumlah": 12000000, "aktivitasKas": null}}, {"id": "T6", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-002", "pihak": "Bank Mitra Karya", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menarik uang dari rekening untuk menambah kas kecil usaha dari Bank Mitra Karya senilai Rp6.000.000. Dananya dipindahkan dari rekening Bank Mitra Karya ke uang kas (tunai)."}, "kunci": {"debit": "101", "kredit": "103", "jumlah": 6000000, "aktivitasKas": null}}, {"id": "T7", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-003", "pihak": "Bank Mitra Karya", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menerima pencairan pinjaman bertenor 5 bulan, bunga 12% per tahun, dari Bank Mitra Karya senilai Rp10.800.000. Uang ditransfer masuk ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "206", "jumlah": 10800000, "aktivitasKas": "Pendanaan"}}, {"id": "T8", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-004", "pihak": "Bank Mitra Karya", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage menerima pencairan pinjaman bertenor 24 bulan, bunga 12% per tahun, dari Bank Mitra Karya senilai Rp18.000.000. Uang ditransfer masuk ke rekening Bank Mitra Karya."}, "kunci": {"debit": "103", "kredit": "212", "jumlah": 18000000, "aktivitasKas": "Pendanaan"}}, {"id": "T9", "tanggal": "2027-01-05", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-004", "pihak": "Kantor Pos", "ket": "Pada Selasa, 5 Januari 2027, VeloWorks Garage membeli bea meterai untuk perjanjian pinjaman dari Kantor Pos senilai Rp10.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "511", "kredit": "101", "jumlah": 10000, "aktivitasKas": "Operasi"}}, {"id": "T10", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-005", "pihak": "Toko Teknik Mandiri", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membeli peralatan bengkel dari Toko Teknik Mandiri senilai Rp21.600.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "121", "kredit": "103", "jumlah": 21600000, "aktivitasKas": "Investasi"}}, {"id": "T11", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-006", "pihak": "Biro Jasa Perizinan", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membayar biaya pengurusan perizinan usaha kepada Biro Jasa Perizinan senilai Rp450.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "510", "kredit": "101", "jumlah": 450000, "aktivitasKas": "Operasi"}}, {"id": "T12", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-007", "pihak": "PT Asuransi Aman", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membayar premi asuransi usaha untuk 12 bulan kepada PT Asuransi Aman senilai Rp2.880.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "114", "kredit": "103", "jumlah": 2880000, "aktivitasKas": "Operasi"}}, {"id": "T13", "tanggal": "2027-01-06", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-008", "pihak": "Ibu Lestari (pemilik ruko)", "ket": "Pada Rabu, 6 Januari 2027, VeloWorks Garage membayar sewa ruko untuk 12 bulan kepada Ibu Lestari (pemilik ruko) senilai Rp28.800.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "113", "kredit": "103", "jumlah": 28800000, "aktivitasKas": "Operasi"}}, {"id": "T14", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-009", "pihak": "CV Roda Prima", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membeli perlengkapan bengkel dari CV Roda Prima senilai Rp3.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "112", "kredit": "103", "jumlah": 3000000, "aktivitasKas": "Operasi"}}, {"id": "T15", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-010", "pihak": "CV Sepeda Makmur", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membeli 20 unit sepeda untuk disewakan dari CV Sepeda Makmur senilai Rp36.000.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "123", "kredit": "103", "jumlah": 36000000, "aktivitasKas": "Investasi"}}, {"id": "T16", "tanggal": "2027-01-07", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-011", "pihak": "Dealer Motor Jaya", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membayar uang muka (DP) pembelian satu sepeda motor operasional kepada Dealer Motor Jaya senilai Rp7.200.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "115", "kredit": "103", "jumlah": 7200000, "aktivitasKas": "Investasi"}}, {"id": "T17", "tanggal": "2027-01-07", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-001", "pihak": "Toko Teknik Mandiri", "ket": "Pada Kamis, 7 Januari 2027, VeloWorks Garage membeli tambahan peralatan bengkel dari Toko Teknik Mandiri senilai Rp4.320.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "121", "kredit": "201", "jumlah": 4320000, "aktivitasKas": null}}, {"id": "T18", "tanggal": "2027-01-08", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-001", "pihak": "Komunitas Gowes Priangan", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menjual jasa servis armada sepeda kepada Komunitas Gowes Priangan senilai Rp3.840.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 3840000, "aktivitasKas": null}}, {"id": "T19", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-005", "pihak": "Ibu Maya", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menjual jasa servis sepeda (dibayar dengan QRIS) kepada Ibu Maya senilai Rp855.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "401", "jumlah": 855000, "aktivitasKas": "Operasi"}}, {"id": "T20", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-006", "pihak": "Bapak Yusuf", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage menjual jasa servis sepeda kepada Bapak Yusuf senilai Rp1.665.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "401", "jumlah": 1665000, "aktivitasKas": "Operasi"}}, {"id": "T21", "tanggal": "2027-01-08", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-012", "pihak": "Percetakan Kreasi", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage membayar pemasangan iklan pembukaan usaha kepada Percetakan Kreasi senilai Rp675.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "509", "kredit": "101", "jumlah": 675000, "aktivitasKas": "Operasi"}}, {"id": "T22", "tanggal": "2027-01-08", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-002", "pihak": "CV Roda Prima", "ket": "Pada Jumat, 8 Januari 2027, VeloWorks Garage membeli perlengkapan bengkel dari CV Roda Prima senilai Rp5.400.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "112", "kredit": "201", "jumlah": 5400000, "aktivitasKas": null}}, {"id": "T23", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-007", "pihak": "Bapak Fajar", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menerima uang jaminan sewa sepeda dari Bapak Fajar senilai Rp450.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "204", "jumlah": 450000, "aktivitasKas": "Operasi"}}, {"id": "T24", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-008", "pihak": "PT Cipta Karsa", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menerima uang muka (DP) kontrak servis yang belum dikerjakan dari PT Cipta Karsa senilai Rp1.350.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "205", "jumlah": 1350000, "aktivitasKas": "Operasi"}}, {"id": "T25", "tanggal": "2027-01-11", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-009", "pihak": "Bapak Fajar", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menjual jasa sewa sepeda kepada Bapak Fajar senilai Rp810.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "402", "jumlah": 810000, "aktivitasKas": "Operasi"}}, {"id": "T26", "tanggal": "2027-01-11", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-003", "pihak": "CV Roda Prima", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage mengembalikan perlengkapan bengkel yang rusak (nota retur) kepada CV Roda Prima senilai Rp270.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "201", "kredit": "112", "jumlah": 270000, "aktivitasKas": null}}, {"id": "T27", "tanggal": "2027-01-11", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-004", "pihak": "PT Kredit Motor Sejahtera", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage mencatat sisa harga sepeda motor yang dibiayai dengan angsuran 24 bulan kepada PT Kredit Motor Sejahtera senilai Rp18.720.000. Diangsur 24 bulan; belum ada uang keluar."}, "kunci": {"debit": "125", "kredit": "211", "jumlah": 18720000, "aktivitasKas": null}}, {"id": "T28", "tanggal": "2027-01-11", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-005", "pihak": "Dealer Motor Jaya", "ket": "Pada Senin, 11 Januari 2027, VeloWorks Garage menerima sepeda motor operasional dan memperhitungkan uang muka yang telah dibayar dari Dealer Motor Jaya senilai Rp7.200.000. Transaksi ini tidak menimbulkan penerimaan atau pengeluaran uang."}, "kunci": {"debit": "125", "kredit": "115", "jumlah": 7200000, "aktivitasKas": null}}, {"id": "T29", "tanggal": "2027-01-12", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-002", "pihak": "Dinas Pariwisata", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage menjual jasa servis sepeda instansi kepada Dinas Pariwisata senilai Rp1.620.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 1620000, "aktivitasKas": null}}, {"id": "T30", "tanggal": "2027-01-12", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-010", "pihak": "Ibu Wulan", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage menjual jasa servis sepeda kepada Ibu Wulan senilai Rp1.260.000. Uang diterima tunai dan masuk Kas."}, "kunci": {"debit": "101", "kredit": "401", "jumlah": 1260000, "aktivitasKas": "Operasi"}}, {"id": "T31", "tanggal": "2027-01-12", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-013", "pihak": "Jasa Angkut Berkah", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage membayar ongkos angkut sepeda kepada Jasa Angkut Berkah senilai Rp135.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "508", "kredit": "101", "jumlah": 135000, "aktivitasKas": "Operasi"}}, {"id": "T32", "tanggal": "2027-01-12", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-014", "pihak": "Bapak Fajar", "ket": "Pada Selasa, 12 Januari 2027, VeloWorks Garage mengembalikan sebagian uang jaminan sewa kepada Bapak Fajar senilai Rp180.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "204", "kredit": "101", "jumlah": 180000, "aktivitasKas": "Operasi"}}, {"id": "T33", "tanggal": "2027-01-13", "bukti": {"jenis": "Faktur Penjualan", "no": "FP-003", "pihak": "Hotel Melati", "ket": "Pada Rabu, 13 Januari 2027, VeloWorks Garage menjual jasa sewa 10 sepeda untuk acara kepada Hotel Melati senilai Rp1.350.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "111", "kredit": "402", "jumlah": 1350000, "aktivitasKas": null}}, {"id": "T34", "tanggal": "2027-01-13", "bukti": {"jenis": "Faktur Pembelian", "no": "FB-006", "pihak": "CV Roda Prima", "ket": "Pada Rabu, 13 Januari 2027, VeloWorks Garage membeli tambahan perlengkapan bengkel dari CV Roda Prima senilai Rp1.080.000. Dilakukan secara kredit; faktur jatuh tempo 30 hari."}, "kunci": {"debit": "112", "kredit": "201", "jumlah": 1080000, "aktivitasKas": null}}, {"id": "T35", "tanggal": "2027-01-14", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-015", "pihak": "Bapak Raka (pemilik)", "ket": "Pada Kamis, 14 Januari 2027, VeloWorks Garage mengambil uang untuk keperluan pribadi pemilik, diserahkan kepada Bapak Raka (pemilik) senilai Rp1.350.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "302", "kredit": "101", "jumlah": 1350000, "aktivitasKas": "Pendanaan"}}, {"id": "T36", "tanggal": "2027-01-14", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-016", "pihak": "karyawan bengkel", "ket": "Pada Kamis, 14 Januari 2027, VeloWorks Garage membayar gaji dua minggu pertama kepada karyawan bengkel senilai Rp7.200.000. Dibayar melalui transfer dari rekening Bank Mitra Karya."}, "kunci": {"debit": "501", "kredit": "103", "jumlah": 7200000, "aktivitasKas": "Operasi"}}, {"id": "T37", "tanggal": "2027-01-15", "bukti": {"jenis": "Bukti Kas Masuk", "no": "BKM-011", "pihak": "Dinas Pariwisata", "ket": "Pada Jumat, 15 Januari 2027, VeloWorks Garage menerima pelunasan piutang jasa servis dari Dinas Pariwisata senilai Rp1.620.000. Uang ditransfer masuk ke rekening Bank Artha Nusa."}, "kunci": {"debit": "102", "kredit": "111", "jumlah": 1620000, "aktivitasKas": "Operasi"}}, {"id": "T38", "tanggal": "2027-01-15", "bukti": {"jenis": "Bukti Kas Keluar", "no": "BKK-017", "pihak": "CV Roda Prima", "ket": "Pada Jumat, 15 Januari 2027, VeloWorks Garage membayar sebagian utang perlengkapan kepada CV Roda Prima senilai Rp1.080.000. Dibayar tunai dari Kas."}, "kunci": {"debit": "201", "kredit": "101", "jumlah": 1080000, "aktivitasKas": "Operasi"}}, {"id": "P1", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-002", "pihak": "Bagian akuntansi", "ket": "Hasil hitung fisik pada 15 Januari 2027 menunjukkan perlengkapan bengkel tersisa Rp3.684.000 di gudang. Catat perlengkapan yang sudah terpakai selama 1\u201315 Januari."}, "kunci": {"debit": "503", "kredit": "112", "jumlah": 5526000, "aktivitasKas": null}}, {"id": "P2", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp24.000.000 x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-003", "pihak": "Bagian akuntansi", "ket": "Sewa ruko yang dibayar kepada Ibu Lestari sudah dinikmati selama 1\u201315 Januari. Bagian yang terpakai Rp1.200.000. Catat penyesuaiannya."}, "kunci": {"debit": "502", "kredit": "113", "jumlah": 1200000, "aktivitasKas": null}}, {"id": "P3", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp2.400.000 x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-004", "pihak": "Bagian akuntansi", "ket": "Perlindungan asuransi dari PT Asuransi Aman sudah berjalan 1\u201315 Januari, senilai Rp120.000. Catat penyesuaiannya."}, "kunci": {"debit": "507", "kredit": "114", "jumlah": 120000, "aktivitasKas": null}}, {"id": "P4", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-005", "pihak": "Bagian akuntansi", "ket": "Peralatan bengkel sudah dipakai 1\u201315 Januari. Penyusutannya Rp276.000. Catat penyusutan peralatan bengkel."}, "kunci": {"debit": "504", "kredit": "122", "jumlah": 276000, "aktivitasKas": null}}, {"id": "P5", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-006", "pihak": "Bagian akuntansi", "ket": "Sepeda sewaan sudah dipakai 1\u201315 Januari. Penyusutannya Rp375.000. Catat penyusutan sepeda sewaan."}, "kunci": {"debit": "505", "kredit": "124", "jumlah": 375000, "aktivitasKas": null}}, {"id": "P6", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-007", "pihak": "Bagian akuntansi", "ket": "Sepeda motor sudah dipakai 1\u201315 Januari. Penyusutannya Rp216.000. Catat penyusutan sepeda motor."}, "kunci": {"debit": "506", "kredit": "126", "jumlah": 216000, "aktivitasKas": null}}, {"id": "P7", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-008", "pihak": "Bagian akuntansi", "ket": "Karyawan bengkel sudah bekerja pada 14\u201315 Januari, tetapi gajinya sebesar Rp810.000 belum dibayar sampai 15 Januari. Catat kewajibannya."}, "kunci": {"debit": "501", "kredit": "202", "jumlah": 810000, "aktivitasKas": null}}, {"id": "P8", "tanggal": "2027-01-15", "bantuan": "Rumus: Rp24.000.000 x 12% x 15/360.", "bukti": {"jenis": "Bukti Memorial", "no": "BM-009", "pihak": "Bagian akuntansi", "ket": "Per 15 Januari, bunga atas dua pinjaman dari Bank Mitra Karya (Rp10.800.000 dan Rp18.000.000) yang belum dibayar sebesar Rp144.000. Catat bunga terutang."}, "kunci": {"debit": "512", "kredit": "203", "jumlah": 144000, "aktivitasKas": null}}, {"id": "P9", "tanggal": "2027-01-15", "bantuan": "", "bukti": {"jenis": "Bukti Memorial", "no": "BM-010", "pihak": "Komunitas Gowes Priangan", "ket": "Pada 15 Januari, VeloWorks selesai menyervis sepeda Komunitas Gowes Priangan senilai Rp540.000, tetapi faktur belum dibuat. Catat pendapatannya."}, "kunci": {"debit": "111", "kredit": "401", "jumlah": 540000, "aktivitasKas": null}}], "penutup": [{"debit": "401", "kredit": "303", "jumlah": 9780000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-011", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Pendapatan Jasa Servis ke Ikhtisar Laba Rugi."}}, {"debit": "402", "kredit": "303", "jumlah": 2160000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-012", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Pendapatan Sewa Sepeda ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "501", "jumlah": 8010000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-013", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Gaji ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "502", "jumlah": 1200000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-014", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Sewa ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "503", "jumlah": 5526000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-015", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Perlengkapan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "504", "jumlah": 276000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-016", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Peralatan Bengkel ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "505", "jumlah": 375000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-017", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Sepeda Sewaan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "506", "jumlah": 216000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-018", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Penyusutan Kendaraan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "507", "jumlah": 120000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-019", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Asuransi ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "508", "jumlah": 135000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-020", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Transportasi ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "509", "jumlah": 675000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-021", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Iklan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "510", "jumlah": 450000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-022", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Perizinan ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "511", "jumlah": 10000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-023", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Bea Meterai ke Ikhtisar Laba Rugi."}}, {"debit": "303", "kredit": "512", "jumlah": 144000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-024", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo akun Beban Bunga ke Ikhtisar Laba Rugi."}}, {"debit": "301", "kredit": "303", "jumlah": 5197000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-025", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, pindahkan saldo Ikhtisar Laba Rugi (rugi) ke Modal Pemilik."}}, {"debit": "301", "kredit": "302", "jumlah": 1350000, "aktivitasKas": null, "bukti": {"jenis": "Bukti Memorial", "no": "BM-026", "pihak": "Bagian akuntansi", "ket": "Pada 15 Januari 2027, tutup saldo Prive Pemilik ke Modal Pemilik."}}]});
function ganti(x){try{localStorage.sipP=x}catch(e){}muatUlang()}
let M={mode:'Latihan',J:{},L:[],C:{},done:false},pg='home',cur,f={},msg='',bantu=false;
try{M=JSON.parse(localStorage[KEY])||M}catch(e){}
let save=()=>{try{localStorage[KEY]=JSON.stringify(M)}catch(e){}};
const rp=n=>(n=n||0)<0?'(Rp'+(-n).toLocaleString('id-ID')+')':'Rp'+n.toLocaleString('id-ID'),nm=c=>D.akun.find(a=>a.kode==c)?.nama||'';
const G={trx:D.soal.slice(0,NT).map(s=>({...s,id:'T'+s.id})),adj:D.soal.slice(NT),tutup:D.penutup.map((c,i)=>({id:'C'+(i+1),tanggal:'2027-01-31',bukti:c.bukti,kunci:c}))},ALL=[...G.trx,...G.adj,...G.tutup];
const judul={trx:'Jurnal transaksi',adj:'Jurnal penyesuaian',tutup:'Jurnal penutup'};
const cnt=g=>G[g].filter(s=>M.J[s.id]).length,full=g=>cnt(g)==G[g].length,grp=s=>Object.keys(G).find(g=>G[g].some(x=>x.id==s.id));
var beda=s=>{const j=M.J[s.id]||{},k=s.kunci;return[['bukti','nomor bukti',s.bukti.no],['debit','akun debit',k.debit],['kredit','akun kredit',k.kredit],['jumlah','jumlah',k.jumlah],['kas','aktivitas kas',k.aktivitasKas||null]].filter(x=>(j[x[0]]??null)!==x[2]).map(x=>x[1])};
const b=(t,on,c='',dis)=>`<button class="${c}" onclick="${on}" ${dis?'disabled':''}>${t}</button>`,row=x=>`<div class="r">${x}</div>`,card=x=>{const m=/^<b>([^<']*)<\/b>/.exec(x);return m?`<details class="k" ${O[m[1]]?'open':''} ontoggle="O['${m[1]}']=this.open"><summary>${m[0]}</summary>${x.slice(m[0].length)}</details>`:`<div class="k">${x}</div>`};
const tbl=(h,r)=>`<table><tr>${h.map(x=>`<th>${x}</th>`).join('')}</tr>${r.map(a=>`<tr>${a.map(x=>`<td>${x}</td>`).join('')}</tr>`).join('')}</table>`;
function go(p,id){pg=p;msg='';bantu=false;if(p=='in'){cur=ALL.find(s=>s.id==id);f={...M.J[id]}}draw();scrollTo(0,0)}
const isK=c=>(P15?['101','102','103','104']:['101','111','112','113']).includes(c);
const kas=()=>isK(f.debit)!=isK(f.kredit);
const ok=()=>f.bukti&&f.debit&&f.kredit&&f.debit!=f.kredit&&f.jumlah>0&&(!kas()||f.kas)&&!M.done;
var set=function(k,v,r){f[k]=v;msg='';if(r)draw();else{const e=document.getElementById('s');if(e)e.disabled=!ok()}}
var simpan=function(){if(!kas())f.kas=null;const lama=M.J[cur.id],ubah=lama&&['bukti','debit','kredit','jumlah','kas'].some(k=>lama[k]!==f[k]);
if(ubah)M.L.push({id:cur.id,no:cur.bukti.no,dari:`${nm(lama.debit)} / ${nm(lama.kredit)} ${rp(lama.jumlah)} ${lama.kas||''}`,ke:`${nm(f.debit)} / ${nm(f.kredit)} ${rp(f.jumlah)} ${f.kas||''}`});
M.J[cur.id]={...f};save();const s=beda(cur);msg=M.mode=='Ujian'?'<p>Tersimpan.</p>':s.length?`<p class="no">Tersimpan, tetapi periksa: ${s.join(', ')}.</p>`:'<p class="ok">✓ Benar.</p>';draw()}
// Latihan dan Ujian punya lembar jawaban masing-masing
let PINDAH=false;
async function mode(x){
if(PINDAH||x==M.mode)return;PINDAH=true;document.body.style.pointerEvents='none';
const semua=window.SIPELAKU_SAVED=window.SIPELAKU_SAVED||{};
semua[M.mode]={answers_detail:M};
await pushProgressToCloud(true);
M=Object.assign({mode:x,J:{},L:[],C:{},N:{},E:[],done:false},semua[x]&&semua[x].answers_detail,{mode:x});
try{localStorage[KEY]=JSON.stringify(M)}catch(e){}
await muatUlang()}
function ulang(){if(M.mode=='Ujian')return;M={mode:M.mode,J:{},L:[],C:{},N:{},E:[],done:false};save();go('home')}
const saldo=(groups,a)=>groups.flatMap(g=>G[g]).reduce((t,s)=>{const j=M.J[s.id];if(j){if(j.debit==a)t+=j.jumlah;if(j.kredit==a)t-=j.jumlah}return t},0);
const opt=(k,l)=>`<label>${l}<select onchange="set('${k}',this.value,1)"><option value="">Pilih akun</option>${D.akun.map(a=>`<option value="${a.kode}" ${f[k]==a.kode?'selected':''}>${a.kode} ${a.nama}</option>`).join('')}</select></label>`;
const T0=(t,h,r)=>({t,h,r});
const CT=[T0('1. Umum dan kebijakan',['Uraian','Isi'],[['Bentuk usaha',['Perseorangan','Persekutuan','Perseroan']],['Standar akuntansi',['SAK EMKM','SAK EP','SAK Indonesia']],['Dasar pencatatan',['Akrual','Kas','Kas modifikasian']],['Metode penyusutan',['Garis lurus','Saldo menurun','Unit produksi']]]),
T0('2. Kas dan bank',['Akun','Saldo akhir'],[['Kas tunai',8200000],['Bank Artha Nusa',15000000],['Bank Mitra Karya',8000000],['Bank Samudra Raya',5000000]]),
T0('3. Piutang usaha',['Debitur','Saldo awal','Penambahan','Pembayaran','Saldo akhir','Sejak','Jangka waktu','Umur'],[['Klub Sepeda Nusa',0,3200000,3200000,0,'9 Jan','30 hari','Lunas'],['SMA Harapan',0,2750000,0,2750000,'16 Jan','30 hari','15 hari'],['Hotel Cendana',0,1900000,0,1900000,'29 Jan','30 hari','2 hari']]),
T0('4. Utang usaha',['Kreditur','Saldo awal','Penambahan','Pembayaran','Saldo akhir','Sejak','Jangka waktu','Umur'],[['CV Roda Prima',0,6300000,4500000,1800000,'18 Jan','30 hari','13 hari'],['Toko Teknik Mandiri',0,3600000,0,3600000,'21 Jan','30 hari','10 hari']]),
T0('5. Dibayar di muka',['Akun','Saldo awal','Pembayaran','Beban','Saldo akhir'],[['Sewa',0,12000000,1000000,11000000],['Asuransi',0,2400000,200000,2200000]]),
T0('6. Perlengkapan',['Jenis','Saldo awal','Pembelian','Dipakai','Saldo akhir'],[['Bengkel',0,6300000,4000000,2300000],['Kantor',0,900000,350000,550000]]),
T0('7. Aset tetap dan penyusutan',['Aset','Harga perolehan','Akumulasi awal','Penyusutan','Akumulasi akhir','Nilai buku'],[['Peralatan',27600000,0,300000,300000,27300000],['Motor',21600000,0,450000,450000,21150000]]),
T0('8. Utang gaji dan bunga',['Akun','Saldo awal','Penambahan','Pembayaran','Saldo akhir'],[['Utang gaji',0,900000,0,900000],['Utang bunga',0,240000,0,240000]]),
T0('9. Utang bank',['Kreditur','Saldo awal','Penerimaan','Pembayaran','Saldo akhir','Sejak','Jangka waktu','Bunga per tahun'],[['Bank Sejahtera (jangka pendek)',0,9000000,0,9000000,'3 Jan','6 bulan','12%'],['Bank Harapan Dana (jangka panjang)',0,15000000,0,15000000,'3 Jan','24 bulan','12%']]),
T0('10. Ekuitas',['Uraian','Jumlah'],[['Setoran modal',66000000],['Laba bersih',10610000],['Prive',1800000],['Modal akhir',74810000]]),
T0('11. Pendapatan',['Jenis','Jumlah'],[['Jasa servis',22850000],['Sewa sepeda',2850000]]),
T0('12. Beban',['Jenis','Jumlah'],[['Gaji',6900000],['Sewa',1000000],['Listrik, air, internet',850000],['Iklan',750000],['Perlengkapan bengkel',3700000],['Perlengkapan kantor',350000],['Asuransi',200000],['Penyusutan',750000],['Pemeliharaan',350000],['Bunga',240000]])];
const X={'Sejak':['3 Jan','9 Jan','16 Jan','18 Jan','21 Jan','29 Jan'],'Jangka waktu':['30 hari','60 hari','6 bulan','12 bulan','24 bulan'],'Umur':['Lunas','2 hari','10 hari','13 hari','15 hari'],'Bunga per tahun':['6%','10%','12%']};
const CELLS=CT.flatMap((t,a)=>t.r.flatMap((r,i)=>r.slice(1).map((v,j)=>{const h=t.h[j+1];let k,o;if(Array.isArray(v)){k=v[0];o=[...v].sort()}else if(typeof v=='string'){k=v;o=X[h]}else{k=v;const pool=[...new Set(t.r.flatMap(q=>q.slice(1).filter(n=>typeof n=='number')))].filter(n=>n!=v);o=[...new Set([v,pool[(i+j)%pool.length],pool[(i+j+2)%pool.length],v?v*2:100000])].filter(n=>n!=null).sort((p,q)=>p-q)}return{id:a+'_'+i+'_'+j,a,i,j,k,o}})));
const mv=(a,d,p)=>[...G.trx,...G.adj].reduce((t,s)=>{const j=M.J[s.id];return j&&(!p||s.bukti.pihak==p)&&j[d?'debit':'kredit']==a?t+j.jumlah:t},0),bal=a=>mv(a,1)-mv(a,0);
var dariJurnal=function(c){const t=CT[c.a],r=t.r[c.i],j=c.j,i=c.i;
const hutang=(a,p)=>[0,mv(a,0,p),mv(a,1,p),mv(a,0,p)-mv(a,1,p)][j];
if(c.a==1)return bal(['101','111','112','113'][i]);
if(c.a==2)return[0,mv('102',1,r[0]),mv('102',0,r[0]),mv('102',1,r[0])-mv('102',0,r[0])][j];
if(c.a==3)return hutang('201',r[0]);
if(c.a==4||c.a==5){const a=(c.a==4?['105','106']:['103','104'])[i];return[0,mv(a,1),mv(a,0),bal(a)][j]}
if(c.a==6){const h=bal(['121','123'][i]),k=-bal(['122','124','126'][i]);return[h,0,k,k,h-k][j]}
if(c.a==7)return hutang(['202','203'][i]);
if(c.a==8)return hutang(['204','211'][i]);
const pd=-bal('401')-bal('402'),bb=['501','502','503','504','505','506','507','508','509','510'];
if(c.a==9){const s=-bal('301'),l=pd-bb.reduce((n,a)=>n+bal(a),0),p=bal('302');return[s,l,p,s+l-p][i]}
if(c.a==10)return-bal(['401','402'][i]);
return bal(bb[i])}
var kunci=c=>M.mode=='Ujian'&&typeof c.k=='number'?dariJurnal(c):c.k,opsi=c=>{const v=kunci(c);return[...new Set([...c.o,v,...(M.C[c.id]!=null?[M.C[c.id]]:[])])].sort((p,q)=>typeof p=='number'?p-q:String(p).localeCompare(q))};
const calkOk=()=>CELLS.every(c=>M.C[c.id]!=null),calkBenar=()=>CELLS.filter(c=>M.C[c.id]===kunci(c)).length,calkPoin=()=>Math.round(calkBenar()/CELLS.length*100);
const sh=v=>typeof v=='number'?rp(v):v;
function pilih(id,x){const c=CELLS.find(c=>c.id==id);if(x=='')delete M.C[id];else M.C[id]=opsi(c)[x];save();draw()}
let calk=()=>'<h1>Catatan atas Laporan Keuangan</h1><small>Lengkapi dengan memilih. Saldo per 31 Januari.</small>'+CT.map((t,a)=>card(`<b>${t.t}</b>`+t.r.map((r,i)=>`<p style="margin:10px 0 0"><b>${r[0]}</b></p>`+CELLS.filter(c=>c.a==a&&c.i==i).map(c=>{const v=M.C[c.id],tanda=v==null||(M.mode=='Ujian'&&!M.done)?'':v===kunci(c)?' <span class="ok">✓</span>':' <span class="no">✗</span>';return`<label>${t.h[c.j+1]}${tanda}<select ${M.done?'disabled':''} onchange="pilih('${c.id}',this.value)"><option value="">Pilih</option>${opsi(c).map((o,x)=>`<option value="${x}" ${v===o?'selected':''}>${sh(o)}</option>`).join('')}</select></label>`}).join('')).join(''))).join('');
function hasil(){const u=['trx','adj'],v=a=>saldo(u,a),sum=a=>a.reduce((t,x)=>t+v(x),0),codes=p=>D.akun.filter(a=>a.kode[0]==p&&a.kode!='303').map(a=>a.kode);
const pend=-sum(codes('4')),beb=sum(codes('5')),laba=pend-beb,prive=v('302'),setor=-v('301'),modal=setor+laba-prive;
const ak=k=>[...G.trx,...G.adj].reduce((t,s)=>{const j=M.J[s.id];return j&&j.kas==k?t+(isK(j.debit)?j.jumlah:-j.jumlah):t},0);
const aset=codes('1'),lia=codes('2'),ta=sum(aset),tl=-sum(lia),lines=(c,sg)=>c.filter(x=>v(x)).map(x=>[nm(x),rp(sg*v(x))]);
const T=(t,r)=>card(`<b>${t}</b>`+tbl(['Uraian','Rp'],r));
return T('Laba Rugi',[...lines(codes('4'),-1),['<b>Total pendapatan</b>',rp(pend)],...lines(codes('5'),1),['<b>Total beban</b>',rp(beb)],['<b>Laba bersih</b>',rp(laba)]])+T('Perubahan Ekuitas',[['Modal awal',rp(0)],['Setoran',rp(setor)],['Laba',rp(laba)],['Prive',rp(-prive)],['<b>Modal akhir</b>',rp(modal)]])+T('Posisi Keuangan',[...lines(aset,1),['<b>Total aset</b>',rp(ta)],['<i>Liabilitas jangka pendek</i>',''],...lines(lia.filter(c=>c!='211'&&c!='212'),-1),['<i>Liabilitas jangka panjang</i>',''],...lines(lia.filter(c=>c=='211'),-1),['<b>Total liabilitas</b>',rp(tl)],['Modal',rp(modal)],['<b>Liabilitas + ekuitas</b>',rp(tl+modal)]])+T('Arus Kas',[['Operasi',rp(ak('Operasi'))],['Investasi',rp(ak('Investasi'))],['Pendanaan',rp(ak('Pendanaan'))],['<b>Kas akhir</b>',rp(ak('Operasi')+ak('Investasi')+ak('Pendanaan'))]])}
var draw=function(){const back=b('← Menu',"go('home')");let h='';
if(pg=='home'){const t=full('trx'),a=t&&full('adj'),c=a&&full('tutup');
h=`<header><h1>SIPELAKU</h1>${D.nama}</header>`+card(row(['Latihan','Ujian'].map(x=>b(x,`mode('${x}')`,M.mode==x?'u':'')).join(''))+`<small>${msg}</small>`+row(b(`Jurnal transaksi (${cnt('trx')}/${NT})`,"go('list','trx')",'u')))+card((t?'':'<small>🔒 Terbuka setelah 34 transaksi dijurnal.</small>')+row(b('Buku besar',"go('bb')",'',!t)+b('Neraca saldo',"go('ns')",'',!t))+row(b(`Penyesuaian (${cnt('adj')}/8)`,"go('list','adj')",'',!t))+row(b(`Jurnal penutup (${cnt('tutup')}/14)`,"go('list','tutup')",'',!a))+row(b('Laporan keuangan & CALK',"go('hasil')",'u',!c)))+row(b('🏆 Skor & Peringkat',"go('skor')")+(M.mode=='Ujian'?'':b('Ulangi','ulang()')))}
if(pg=='list'){const g=cur;h=back+`<h1>${judul[g]}</h1>`+G[g].map(s=>card(`<small>${s.bukti.jenis} · ${s.tanggal.slice(8)} Jan ${M.J[s.id]?'· <span class="ok">sudah dijurnal</span>':''}</small><br>${s.bukti.no} · ${s.bukti.pihak}`+row(b('Buka bukti',`go('in','${s.id}')`)))).join('')}
if(pg=='in'){const s=cur,x=s.bukti,g=grp(s),i=G[g].findIndex(y=>y.id==s.id),nx=G[g][i+1],tx=g=='trx';
h=b('← Daftar',`go('list','${g}')`)+`<div class="k" style="border:2px dashed var(--p)"><b>${x.jenis.toUpperCase()}</b><br><small>${D.nama}</small>${tbl(['No.',x.no],[['Tanggal',s.tanggal.split('-').reverse().join('-')],['Pihak',x.pihak],['Keterangan',x.ket],...(tx?[['Jumlah',rp(s.kunci.jumlah)]]:[])])}<small>Disiapkan: ______ · Disetujui: ______</small></div>`+card(`<label>No. bukti<input value="${(f.bukti||'').replace(/"/g,'&quot;')}" oninput="set('bukti',this.value.trim().toUpperCase())"></label>${opt('debit','Debit')}${opt('kredit','Kredit')}<label>Jumlah (Rp)<input inputmode="numeric" value="${f.jumlah?f.jumlah.toLocaleString('id-ID'):''}" oninput="const v=+this.value.replace(/\\D/g,'');this.value=v?v.toLocaleString('id-ID'):'';set('jumlah',v)"></label>${kas()?'<label>Aktivitas kas</label>'+row(['Operasi','Investasi','Pendanaan'].map(a=>b(a,`set('kas','${a}',1)`,f.kas==a?'u':'')).join('')):''}${msg}`+row((M.mode=='Latihan'&&s.bantuan?b('💡 Bantuan','bantu=!bantu;draw()'):'')+`<button id="s" class="u" onclick="simpan()" ${ok()?'':'disabled'}>Simpan</button>`)+(bantu?`<p>${s.bantuan}</p>`:'')+(nx?row(b('Berikutnya ›',`go('in','${nx.id}')`)):''))}
if(pg=='bb'){h=back+'<h1>Buku besar</h1><small>Ketuk baris untuk merevisi. Revisi tercatat di log.</small>'+D.akun.map(a=>{let t=0;const r=ALL.filter(s=>{const j=M.J[s.id];return j&&(j.debit==a.kode||j.kredit==a.kode)}).map(s=>{const j=M.J[s.id],d=j.debit==a.kode;t+=d?j.jumlah:-j.jumlah;return[`<a href="#" onclick="go('in','${s.id}');return false">${j.bukti}</a>`,d?rp(j.jumlah):'',d?'':rp(j.jumlah),rp(Math.abs(t))+(t<0?' K':' D')]});return r.length?card(`<b>${a.kode} ${a.nama}</b>`+tbl(['Bukti','Debit','Kredit','Saldo'],r)):''}).join('')}
if(pg=='ns'){let td=0,tk=0;const r=D.akun.map(a=>{const v=saldo(Object.keys(G),a.kode);if(!v)return null;v>0?td+=v:tk-=v;return[a.nama,v>0?rp(v):'',v<0?rp(-v):'']}).filter(Boolean);h=back+card('<b>Neraca saldo</b>'+tbl(['Akun','Debit','Kredit'],[...r,['<b>Total</b>',rp(td),rp(tk)]]))}
if(pg=='hasil'){h=back+hasil()+calk()+(M.mode=='Ujian'&&!M.done?card(b('Selesai ujian','M.done=true;save();draw()','u',!calkOk())+'<small>Aktif setelah semua CALK diisi.</small>'):'')}
if(pg=='skor'){if(M.mode=='Ujian'&&!M.done)h=back+card('🔒 Skor dibuka setelah ujian selesai.');else{const benar=ALL.filter(s=>M.J[s.id]&&!beda(s).length).length,pot=M.L.length*2,v=Math.max(0,benar*10-pot+calkPoin());
h=back+`<header><h1>${v} poin</h1>${v>=580?'🥇 Akuntan Ahli':v>=420?'🥈 Akuntan Muda':v>=200?'🥉 Staf Akuntansi':'🌱 Pemula'}</header>`+card('<b>Kertas kerja penilaian</b>'+tbl(['Komponen','Poin'],[[`Jurnal benar ${benar} × 10`,benar*10],[`Koreksi ${M.L.length} × 2`,-pot],[`CALK benar ${calkBenar()} dari ${CELLS.length}`,calkPoin()],['<b>Total</b>',v]]))+card('<b>Peringkat (data contoh)</b>'+tbl(['Nama','Poin'],[['Sinta (contoh)',590],['Bagas (contoh)',430],['Anda',v]].sort((a,c)=>c[1]-a[1])))+card('<b>Log koreksi</b>'+(M.L.map((l,i)=>`<p><small>${i+1}. ${l.no}<br>${l.dari} → ${l.ke}</small></p>`).join('')||'<p>Belum ada.</p>'))+(M.done?ALL.filter(s=>beda(s).length).map(s=>card(`${s.bukti.no}<br><span class="no">Salah: ${beda(s).join(', ')}</span><br>Seharusnya: ${nm(s.kunci.debit)} / ${nm(s.kunci.kredit)} ${rp(s.kunci.jumlah)} ${s.kunci.aktivitasKas||''}<br><small>${s.bantuan||''}</small>`)).join(''):'')}}
document.getElementById('m').innerHTML=h}
const g0=go;go=(p,id)=>{if(p=='list'){pg=p;cur=id;msg='';draw();scrollTo(0,0)}else g0(p,id)};

M.N=M.N||{};let P='',locked=false,tab='calk';
CT[11].r=[['Gaji',6900000],['Sewa',1000000],['Listrik, air, internet',850000],['Iklan',750000],['Perlengkapan bengkel',3700000],['Perlengkapan kantor',350000],['Asuransi',200000],['Penyusutan peralatan',300000],['Penyusutan kendaraan',450000],['Pemeliharaan',350000],['Bunga',240000]];
const BB=['501','502','503','504','505','506','507','508','511','509','510'];
var isAuto=(a,i,j)=>a==1||([2,3,4,5,7,8].includes(a)&&CT[a].h[j+1]=='Saldo akhir')||(a==6&&j>2)||(a==9&&i==3);
CELLS.length=0;CT.forEach((t,a)=>t.r.forEach((r,i)=>r.slice(1).forEach((v,j)=>{if(isAuto(a,i,j))return;const c={a,i,j,id:a+'_'+i+'_'+j};if(Array.isArray(v)){c.k=v[0];c.o=[...v]}else if(typeof v=='string'){c.k=v;c.o=X[t.h[j+1]]}else{c.k=v;c.o=[...new Set([v,v?v*2:100000,v?v/2:500000,a==11?CT[11].r[(i+3)%11][1]:1000000])]}CELLS.push(c)})));
const dj0=dariJurnal;dariJurnal=c=>{if(c.a==11)return bal(BB[c.i]);if(c.a==9&&c.i==1)return-bal('401')-bal('402')-BB.reduce((n,a)=>n+bal(a),0);return dj0(c)};
const val=(a,i,j)=>M.C[a+'_'+i+'_'+j]??null;
function auto(a,i,j){if(a==1)return bal(['101','111','112','113'][i]);let v;if(a==6){v=j==3?[val(a,i,1),val(a,i,2)]:[val(a,i,0),val(a,i,1),val(a,i,2)];return v.includes(null)?null:j==3?v[0]+v[1]:v[0]-v[1]-v[2]}v=a==9?[0,1,2].map(x=>val(a,x,0)):[0,1,2].map(x=>val(a,i,x));return v.includes(null)?null:a==9?v[0]+v[1]-v[2]:v[0]+v[1]-v[2]}
const tgl=s=>+s.tanggal.slice(8)+' Jan',pop=h=>{P=h;draw()},tutupP=()=>{P='';draw()};
const bukti=id=>{const s=ALL.find(x=>x.id==id);pop(`<b>${s.bukti.jenis} ${s.bukti.no}</b><p>${tgl(s)} · ${s.bukti.pihak}<br>${s.bukti.ket}<br><b>${rp(s.kunci.jumlah)}</b></p>`)};
const link=s=>`<a href="#" onclick="bukti('${s.id}');return false">${s.bukti.no}</a>`;
function kurang(g){pop('<b>Belum dijurnal</b>'+G[g].filter(s=>!M.J[s.id]).map(s=>row(b(`${s.bukti.no} · ${tgl(s)}`,`P='';go('in','${s.id}')`))).join(''))}
const INFO=[['Jurnal transaksi','Catat setiap bukti transaksi ke jurnal.'],['Buku besar & neraca saldo','Periksa mutasi dan saldo tiap akun.'],['Jurnal penyesuaian','Akui beban dan kewajiban yang sudah terjadi.'],['Jurnal penutup','Tutup pendapatan, beban, dan prive, lalu pindahkan laba ke modal.'],['Laporan & CALK','Empat laporan dibuat otomatis. Anda melengkapi CALK.'],['Laporan final & skor','Lihat laporan lengkap dan nilai.']];
go=(p,id,rev)=>{pg=p;msg='';bantu=false;P='';if(p=='list')cur=id;if(p=='in'){cur=ALL.find(s=>s.id==id);f={...M.J[id]};locked=!!M.J[id]&&!rev}draw();scrollTo(0,0)};
set=(k,v)=>{f[k]=v;msg='';draw()};
simpan=()=>{if(locked||M.done)return;if(!kas())f.kas=null;const e=[['bukti','nomor bukti'],['debit','debit'],['kredit','kredit'],['jumlah','jumlah']].filter(x=>!f[x[0]]).map(x=>x[1]);if(kas()&&!f.kas)e.push('aktivitas kas');if(f.debit&&f.debit==f.kredit)e.push('akun debit dan kredit tidak boleh sama');if(e.length){pop('⚠️ Lengkapi: '+e.join(', '));return}
const l=M.J[cur.id];if(l&&['bukti','debit','kredit','jumlah','kas'].some(k=>l[k]!==f[k]))M.L.push({no:cur.bukti.no,dari:`${nm(l.debit)} / ${nm(l.kredit)} ${rp(l.jumlah)}`,ke:`${nm(f.debit)} / ${nm(f.kredit)} ${rp(f.jumlah)}`});
M.J[cur.id]={...f};save();locked=true;const k=cur.kunci,s=beda(cur);msg=M.mode=='Ujian'?'<p>✓ Tersimpan.</p>':s.length?`<p class="no">Salah: ${s.join(', ')}.<br>Kunci: ${cur.bukti.no}, Debit ${nm(k.debit)}, Kredit ${nm(k.kredit)}, ${rp(k.jumlah)} ${k.aktivitasKas||''}</p>`:'<p class="ok">✓ Benar dan tersimpan.</p>';
const m=D.akun.filter(a=>a.kode[0]=='1'&&!['122','124','126'].includes(a.kode)&&saldo(Object.keys(G),a.kode)<0);if(m.length)msg+=`<p class="no">⚠️ Saldo aset minus: ${m.map(a=>a.nama)}. Periksa urutan atau posisi jurnal.</p>`;draw()};
function bbHtml(link1){return D.akun.map(a=>{let t=0,d=0,k=0;const r=ALL.filter(s=>{const j=M.J[s.id];return j&&(j.debit==a.kode||j.kredit==a.kode)}).map(s=>{const j=M.J[s.id],x=j.debit==a.kode;x?d+=j.jumlah:k+=j.jumlah;t=d-k;return[link1?`<a href="#" onclick="go('in','${s.id}',1);return false">${j.bukti}</a>`:j.bukti,x?rp(j.jumlah):'',x?'':rp(j.jumlah),rp(Math.abs(t))+(t<0?' K':' D')]});return r.length?card(`<b>${a.kode} ${a.nama}</b>`+tbl(['Bukti','Debit','Kredit','Saldo'],[...r,['<b>Total</b>',rp(d),rp(k),rp(Math.abs(t))+(t<0?' K':' D')]])):''}).join('')}
function nsHtml(){let d=0,k=0;const r=D.akun.map(a=>{const v=saldo(Object.keys(G),a.kode);if(!v)return null;v>0?d+=v:k-=v;return[a.nama,v>0?rp(v):'',v<0?rp(-v):'']}).filter(Boolean);return card('<b>Neraca saldo</b>'+tbl(['Akun','Debit','Kredit'],[...r,['<b>Total</b>',rp(d),rp(k)]]))}
function bantuTbl(){const T=(a,t,extra)=>card(`<b>${t}</b>`+CT[a].r.map((r,i)=>`<p><b>${r[0]}</b></p>`+tbl(['Uraian','Nilai'],[...CT[a].h.slice(1).map((h,j)=>{const c={a,i,j},v=r[j+1];if(typeof v=='string')return[h,v];if(a==6)return[h,rp([bal(['121','123'][i]),0,-bal(['122','124','126'][i]),-bal(['122','124','126'][i]),bal(['121','123'][i])+bal(['122','124','126'][i])][j])];return[h,rp(dariJurnal(c))]}),...(extra?[['Masa ekonomis',extra[i]]]:[])])).join(''));return T(2,'Mutasi & umur piutang')+T(3,'Mutasi & umur utang')+T(4,'Dibayar di muka')+T(6,'Aset tetap & penyusutan',['60 bulan','48 bulan'])}
calk=ro=>'<h1>Catatan atas Laporan Keuangan</h1>'+CT.map((t,a)=>card(`<b>${t.t}</b>`+t.r.map((r,i)=>`<p><b>${r[0]}</b></p>`+r.slice(1).map((_,j)=>{const h=t.h[j+1];if(isAuto(a,i,j)){const v=auto(a,i,j);return`<div>${h}: <b>${v==null?'(otomatis)':rp(v)}</b></div>`}const c=CELLS.find(c=>c.id==a+'_'+i+'_'+j),v=M.C[c.id];if(ro)return`<div>${h}: ${sh(v??'-')}</div>`;const o=opsi(c);return`<label>${h}${v==null||M.mode=='Ujian'?'':v===kunci(c)?' <span class="ok">✓</span>':` <span class="no">✗ kunci: ${sh(kunci(c))}</span>`}<select onchange="pilih('${c.id}',this.value)"><option value="">Pilih</option>${o.map((x,n)=>`<option value="${n}" ${v===x?'selected':''}>${sh(x)}</option>`).join('')}</select></label>`}).join('')).join('')+(ro?(M.N[a]?`<p>Catatan: ${M.N[a].replace(/</g,'&lt;')}</p>`:''):`<label>Catatan tambahan (opsional)<textarea rows="2" style="width:100%" oninput="M.N[${a}]=this.value;save()">${(M.N[a]||'').replace(/</g,'&lt;')}</textarea></label>`))).join('');
function selesaiCalk(){const e=CELLS.filter(c=>M.C[c.id]==null);if(e.length)return pop(`⚠️ ${e.length} isian CALK belum diisi, di bagian: ${[...new Set(e.map(c=>CT[c.a].t))].join('; ')}`);if(M.mode=='Ujian')M.done=true;M.F=1;save();go('final')}
draw=()=>{const back=`<div style="position:sticky;top:env(safe-area-inset-top,0px);z-index:5;background:var(--bg);padding:6px 0">${b('← Menu',"go('home')",'u')}</div>`;let h='';const t=full('trx'),a=t&&full('adj'),c=a&&full('tutup'),ok=(x,l)=>(x?'✅ Selesai · ':'')+l;
if(pg=='home'){h=`<header><h1>SIPELAKU</h1>${D.nama}</header>`+card('<b>Alur proses</b><br><small>Ketuk tahap untuk penjelasan.</small>'+INFO.map((x,i)=>(i?'<div style="text-align:center">↓</div>':'')+b(`${i+1}. ${x[0]}`,`pop('<b>${x[0]}</b><p>${x[1]}</p>')`)).join(''))+card(row(['Latihan','Ujian'].map(x=>b(x,`mode('${x}')`,M.mode==x?'u':'')).join(''))+`<small>${msg}</small>`+row(b(ok(t,`Jurnal transaksi (${cnt('trx')}/${G.trx.length})`),"go('list','trx')",'u'))+row(b('Buku besar',"go('bb')",'',!t)+b('Neraca saldo',"go('ns')",'',!t))+row(b(ok(a,'Penyesuaian'),"go('list','adj')",'',!t))+row(b(ok(c,'Jurnal penutup'),"go('list','tutup')",'',!a))+row(b(ok(M.F,'Laporan & CALK'),"go('hasil')",'',!c))+row(b('Laporan final',"go('final')",'',!M.F))+row(b('🏆 Skor & Peringkat',"go('skor')")+(M.mode=='Ujian'?'':b('Ulangi',"M.F=0;M.N={};ulang()"))))}
if(pg=='list'){const g=cur;h=back+`<h1>${judul[g]}</h1><p>${cnt(g)} dari ${G[g].length} sudah dijurnal</p>`+G[g].map(s=>card(`<small>${s.bukti.jenis} · ${tgl(s)} ${M.J[s.id]?'<span class="ok">✅ Selesai</span>':''}</small><br>${s.bukti.no} · ${s.bukti.pihak}`+row(b('Buka bukti',`go('in','${s.id}')`)))).join('')}
if(pg=='in'){const s=cur,x=s.bukti,g=grp(s),i=G[g].findIndex(y=>y.id==s.id),nx=G[g][i+1],n=cnt(g),k=s.kunci;let ctx='';
if(g=='trx'){const r=G.trx.slice(0,i).filter(y=>y.bukti.pihak==x.pihak&&['102','201','204','211'].some(z=>[y.kunci.debit,y.kunci.kredit].includes(z)));if(r.length)ctx=card('Transaksi terkait: '+r.map(link).join(', '))}
if(g=='adj'){const ac={P1:['103'],P2:['104'],P3:['105'],P4:['106'],P5:['121'],P6:['123'],P7:['501'],P8:['204','211']}[s.id]||[];ctx=card('<b>Transaksi yang disesuaikan</b>'+tbl(['Bukti','Uraian','Rp'],G.trx.filter(y=>ac.includes(y.kunci.debit)||ac.includes(y.kunci.kredit)).map(y=>[link(y),y.bukti.ket,rp(y.kunci.jumlah)])))}
if(g=='tutup')ctx=card('<b>Saldo akun terkait</b>'+tbl(['Akun','Saldo'],D.akun.filter(q=>/^(30|4|5)/.test(q.kode)).map(q=>{const v=saldo(Object.keys(G),q.kode);return[q.nama,rp(Math.abs(v))+(v<0?' K':' D')]})));
const nos=G[g].map(y=>y.bukti.no).sort(),dis=locked||M.done;
h=back+`<p>Sudah dijurnal <b>${n}</b> dari ${G[g].length} · sisa <b>${G[g].length-n}</b></p><div class="k" style="border:2px dashed var(--p)"><b>${x.jenis.toUpperCase()}</b>${tbl(['No.',x.no],[['Tanggal',tgl(s)],['Pihak',x.pihak],['Keterangan',x.ket],...(g=='trx'?[['Jumlah',rp(k.jumlah)]]:[])])}</div>${ctx}<fieldset ${dis?'disabled':''} style="border:0;padding:0;margin:0;opacity:${dis?.4:1}"><div class="k"><label>No. bukti<select onchange="set('bukti',this.value)"><option value="">Pilih</option>${nos.map(z=>`<option ${f.bukti==z?'selected':''}>${z}</option>`).join('')}</select></label>${opt('debit','Debit')}${opt('kredit','Kredit')}<label>Jumlah (Rp)<input inputmode="numeric" value="${f.jumlah?f.jumlah.toLocaleString('id-ID'):''}" onchange="set('jumlah',+this.value.replace(/\\D/g,''))"></label>${kas()?'<label>Aktivitas kas</label>'+row(['Operasi','Investasi','Pendanaan'].map(q=>b(q,`set('kas','${q}')`,f.kas==q?'u':'')).join('')):''}`+row((M.mode=='Latihan'&&s.bantuan?b('💡 Bantuan','bantu=!bantu;draw()'):'')+b('Simpan','simpan()','u'))+(bantu?`<p>${s.bantuan}</p>`:'')+`</div></fieldset>${msg}`+(nx?row(b('Berikutnya ›',`go('in','${nx.id}')`,'u')):'')+(n<G[g].length?row(b(`⚠️ ${G[g].length-n} belum dijurnal`,`kurang('${g}')`)):row(b({trx:'Lanjut ke Buku Besar',adj:'Lanjut ke Jurnal Penutup',tutup:'Lanjut ke Laporan & CALK'}[g],{trx:"go('bb')",adj:"go('list','tutup')",tutup:"go('hasil')"}[g],'u')))}
if(pg=='bb')h=back+'<h1>Buku besar</h1><small>Ketuk nomor bukti untuk merevisi.</small>'+bbHtml(1)+(full('adj')?'':row(b('Lanjut ke Penyesuaian',"go('list','adj')",'u')));
if(pg=='ns')h=back+nsHtml();
if(pg=='hasil')h=back+card('Lengkapi CALK dengan melihat <b>buku besar</b> dan <b>neraca saldo</b>.'+row([['calk','CALK'],['lap','Laporan'],['bb','Buku besar'],['ns','Neraca saldo'],['tb','Tabel bantu']].map(x=>b(x[1],`tab='${x[0]}';draw()`,tab==x[0]?'u':'')).join('')))+(tab=='calk'?calk()+row(b('Selesai & lihat laporan final','selesaiCalk()','u')):tab=='lap'?hasil():tab=='bb'?bbHtml():tab=='ns'?nsHtml():bantuTbl());
if(pg=='final')h=back+`<div class="k hal" style="text-align:center;padding:60px 12px"><h1>LAPORAN KEUANGAN</h1><p>${D.nama}<br>Untuk bulan yang berakhir 31 Januari 2027</p></div>`+`<div class="k hal"><b>Daftar Isi</b>${tbl(['Bagian','Urutan'],['Laporan Laba Rugi','Laporan Perubahan Ekuitas','Laporan Posisi Keuangan','Laporan Arus Kas','Catatan atas Laporan Keuangan'].map((x,i)=>[x,i+1]))}</div>`+hasil()+calk(1);
if(pg=='skor'){if(M.mode=='Ujian'&&!M.done)h=back+card('🔒 Skor dibuka setelah ujian selesai.');else{const n=ALL.filter(s=>M.J[s.id]&&!beda(s).length).length,v=Math.max(0,n*10-M.L.length*2+calkPoin());h=back+`<header><h1>${v} poin</h1></header>`+card(tbl(['Komponen','Poin'],[[`Jurnal benar ${n} × 10`,n*10],[`Koreksi ${M.L.length} × 2`,-M.L.length*2],['CALK',calkPoin()]]))+card('<b>Peringkat (data contoh)</b>'+tbl(['Nama','Poin'],[['Sinta (contoh)',590],['Bagas (contoh)',430],['Anda',v]].sort((x,y)=>y[1]-x[1])))+card('<b>Log koreksi</b>'+M.L.map(l=>`<p><small>${l.no}: ${l.dari} → ${l.ke}</small></p>`).join(''))+(M.done?ALL.filter(s=>beda(s).length).map(s=>card(`${s.bukti.no}: <span class="no">${beda(s).join(', ')}</span><br>Seharusnya ${nm(s.kunci.debit)} / ${nm(s.kunci.kredit)} ${rp(s.kunci.jumlah)}`)).join(''):'')}}
if(P)h+=`<div style="position:fixed;inset:0;background:#0008;z-index:20;overflow:auto;padding:60px 16px"><div class="k" style="max-width:440px;margin:auto">${P}${row(b('Tutup','tutupP()','u'))}</div></div>`;
document.getElementById('m').innerHTML=h};


M.E=M.E||[];const O={};let sec=null,open_='';
const b0=beda;beda=s=>{const r=b0(s);if(M.J[s.id]&&M.J[s.id].tgl!==s.tanggal)r.push('tanggal');return r};
const exam=()=>M.mode=='Ujian',fold=(t,x)=>`<details class="k" ${O[t]?'open':''} ontoggle="O['${t}']=this.open"><summary><b>${t}</b></summary>${x}</details>`;
const UN={1:'Aset',2:'Liabilitas',3:'Ekuitas',4:'Pendapatan',5:'Beban'},JN={BKM:'Bukti kas masuk',BKK:'Bukti kas keluar',FP:'Faktur penjualan',FB:'Faktur pembelian',BM:'Bukti memorial'};
function pick(k,v){f[k]=v;open_='';msg='';draw()}
const dd=(k,label,shown,body)=>`<label>${label}</label><details ${open_==k?'open':''}><summary style="border:1px solid var(--l);border-radius:10px;padding:10px" onclick="open_='${k}'">${shown||'Pilih'}</summary>${body}</details>`;
const sub_=(t,x)=>`<details><summary style="padding:8px">${t}</summary>${x}</details>`,op=(k,v,l)=>b(l,`pick('${k}',${typeof v=='string'?`'${v}'`:v})`,f[k]===v?'u':'');
const akunDd=k=>dd(k,k=='debit'?'Debit':'Kredit',f[k]&&nm(f[k]),Object.keys(UN).map(u=>sub_(UN[u],D.akun.filter(a=>a.kode[0]==u).map(a=>op(k,a.kode,a.kode+' '+a.nama)).join(''))).join(''));
const nominal=s=>{const v=s.kunci.jumlah,i=ALL.indexOf(s);return[...new Set([v,v*2,v>100000?v/2:v*5,ALL[(i+3)%34].kunci.jumlah,v+250000])].sort((x,y)=>x-y)};
var ketJelas=s=>{const x=s.bukti;if(grp(s)!='trx')return x.ket;if(x.ket.startsWith('Setoran tunai'))return`Kas tunai usaha disetor ke rekening usaha di ${x.pihak}.`;return{BKM:`Uang tunai diterima dari ${x.pihak} untuk: ${x.ket}.`,BKK:`Uang tunai dibayarkan kepada ${x.pihak} untuk: ${x.ket}.`,FP:`Tagihan kepada ${x.pihak}, belum dibayar: ${x.ket}.`,FB:`Pembelian dari ${x.pihak}, belum dibayar: ${x.ket}.`}[x.no.split('-')[0]]||x.ket};
simpan=()=>{if(locked)return;if(!kas())f.kas=null;const e=[['tgl','tanggal'],['bukti','nomor bukti'],['debit','debit'],['kredit','kredit'],['jumlah','jumlah']].filter(x=>!f[x[0]]).map(x=>x[1]);if(kas()&&!f.kas)e.push('aktivitas kas');if(f.debit&&f.debit==f.kredit)e.push('debit dan kredit tidak boleh sama');if(e.length)return pop('⚠️ Lengkapi: '+e.join(', '));
const l=M.J[cur.id];if(l&&JSON.stringify(l)!=JSON.stringify(f))M.L.push({no:cur.bukti.no,dari:`${nm(l.debit)} / ${nm(l.kredit)} ${rp(l.jumlah)}`,ke:`${nm(f.debit)} / ${nm(f.kredit)} ${rp(f.jumlah)}`});
M.J[cur.id]={...f};const s=beda(cur);if(s.length)M.E.push({id:cur.id,salah:s.join(', ')});save();locked=true;msg=exam()?'<p>✓ Tersimpan.</p>':s.length?`<p class="no">Salah: ${s.join(', ')}. Kunci: ${tgl(cur)}, ${nm(cur.kunci.debit)} / ${nm(cur.kunci.kredit)}, ${rp(cur.kunci.jumlah)} ${cur.kunci.aktivitasKas||''}</p>`:'<p class="ok">✓ Benar.</p>';draw()};
const g1=go;go=(p,id,rev)=>{open_='';sec=null;g1(p,id,exam()&&!M.done?0:rev)};
function revisi(){locked=false;msg='';draw()}
selesaiCalk=()=>{const e=CELLS.filter(c=>M.C[c.id]==null);if(e.length)return pop(`⚠️ ${e.length} isian CALK kosong: ${[...new Set(e.map(c=>CT[c.a].t))].join('; ')}`);if(exam()&&!M.done){M.S={n:ALL.filter(s=>M.J[s.id]&&!beda(s).length).length,l:M.L.length,c:calkPoin()};M.done=true}M.F=1;save();go('final')};
function ctx(s){const g=grp(s);let r=[],t='';if(g=='trx'){const i=G.trx.indexOf(s);r=G.trx.slice(0,i).filter(y=>y.bukti.pihak==s.bukti.pihak&&['102','201','204','211'].some(z=>[y.kunci.debit,y.kunci.kredit].includes(z)));t='Transaksi terkait'}
else if(g=='adj'){const a={P1:['103'],P2:['104'],P3:['105'],P4:['106'],P5:['121'],P6:['123'],P7:['501'],P8:['204','211']}[s.id];r=G.trx.filter(y=>a.includes(y.kunci.debit)||a.includes(y.kunci.kredit));t='Transaksi yang disesuaikan'}
else{const c=s.kunci,a=['303','302'].includes(c.debit)&&c.kredit=='301'?c.debit:c.kredit=='302'?'302':c.kredit=='303'?c.debit:c.kredit,v=saldo(Object.keys(G).filter(x=>x!='tutup').concat(a=='303'?['tutup']:[]),a);
const rc=[...G.trx,...G.adj,...(a=='303'?G.tutup:[])].filter(y=>{const j=M.J[y.id];return j&&(j.debit==a||j.kredit==a)});return card(`Total ${nm(a)}: <b>${rp(Math.abs(v))}</b>`+row(b('Lihat rincian',`rinci('${rc.map(y=>y.id)}')`)))}
if(!r.length)return'';const tot=r.reduce((n,y)=>n+y.kunci.jumlah,0);return card(`${t} (${r.length}), total <b>${rp(tot)}</b>`+row(b('Lihat rincian',`rinci('${r.map(y=>y.id)}')`)))}
function rinci(ids){pop(tbl(['Bukti','Uraian','Rp'],ids.split(',').map(i=>{const y=ALL.find(q=>q.id==i);return[y.bukti.no,y.bukti.ket,rp(M.J[i]&&grp(y)!='trx'?M.J[i].jumlah:y.kunci.jumlah)]})))}
const logHtml=()=>exam()&&!M.done?card('Log dibuka setelah ujian selesai.'):(exam()?card('Revisi setelah ujian <b>tidak menambah poin</b>. Untuk menambah poin, mainkan skenario lain. Skenario yang sama hanya dapat dinilai sekali.'):'')+(M.E.map((e,n)=>{const s=ALL.find(q=>q.id==e.id),ok=!beda(s).length;return card(`${n+1}. ${s.bukti.no}: <span class="no">${e.salah}</span> ${ok?'<span class="ok">✅ diperbaiki</span>':row(b('Perbaiki',`go('in','${e.id}',1)`,'u'))}`)}).join('')||card('Belum ada kesalahan.'));
const mutasi=()=>Object.keys(UN).map(u=>fold('Mutasi '+UN[u],D.akun.filter(a=>a.kode[0]==u).map(a=>{const d=mv(a.kode,1),k=mv(a.kode,0),n=['1','5'].includes(u)&&!['122','124','126'].includes(a.kode)&&a.kode!='302'||a.kode=='302';return d||k?`<p><b>${a.nama}</b></p>`+tbl(['Saldo awal','Tambah','Kurang/pakai','Akhir'],[[rp(0),rp(n?d:k),rp(n?k:d),rp(n?d-k:k-d)]]):''}).join(''))).join('');
const calkTbl=()=>CT.map((t,a)=>`<b>${a?'':''}${t.t}</b>`+t.r.map((r,i)=>tbl([r[0],''],r.slice(1).map((_,j)=>{const v=isAuto(a,i,j)?auto(a,i,j):val(a,i,j);return[t.h[j+1],v==null?'-':sh(v)]}))).join('')+(M.N[a]?`<p>Catatan: ${M.N[a].replace(/</g,'&lt;')}</p>`:'')).map((x,a)=>fold('CALK '+CT[a].t,x)).join('');
const d0=draw;draw=()=>{const back=(x='')=>`<div style="position:sticky;top:env(safe-area-inset-top,0px);z-index:5;background:var(--bg);padding:6px 0">${b('← Menu',"go('home')",'u')}${x}</div>`;let h;const t=full('trx'),a=t&&full('adj'),c=a&&full('tutup'),salah_=g=>M.mode!='Ujian'||M.done?g.some(k=>G[k].some(s=>M.J[s.id]&&beda(s).length)):false,ok=(x,l,g)=>{const e=g&&salah_(g);return`<span title="${e?'Ada kesalahan belum diperbaiki':x?'Sudah selesai':'Masih harus dikerjakan'}" style="color:${e?'#d33':x?'#1a9c50':'#d9a400'};font-weight:700">${e?'✖':x?'✔':'◔'}</span> ${l}`};
if(pg=='home')h=`<header><h1>SIPELAKU</h1>${D.nama}</header>`+card('<b>Periode skenario (mulai 1 Januari 2027)</b>'+[['15 hari','1–15 Jan'],['31 hari','1–31 Jan'],['3 bulan · 90 hari','1 Jan–31 Mar'],['6 bulan · 181 hari','1 Jan–30 Jun'],['1 tahun · 365 hari','1 Jan–31 Des']].map((p,i)=>row(b(`${p[0]} (${p[1]})${i==0?'':''}`,i==0?`ganti('15')`:'',i==0?'u':'',i>0))).join(''))
+(P15?fold('Profil entitas & kebijakan',PROFIL):'')+'<small><span style="color:#1a9c50">✔</span> selesai · <span style="color:#d9a400">◔</span> masih dikerjakan · <span style="color:#d33">✖</span> ada kesalahan</small>'+card(row(['Latihan','Ujian'].map(x=>b(x,`mode('${x}')`,M.mode==x?'u':'')).join(''))+`<small>${msg}</small>`+row(b(ok(t,`Jurnal (${cnt('trx')}/${G.trx.length})`,['trx']),"go('list','trx')",'u'))+row(b(ok(t,'Buku besar'),"go('bb')",'',!t)+b(ok(t,'Neraca saldo'),"go('ns')",'',!t))+row(b(ok(a,'Penyesuaian',['adj']),"go('list','adj')",'',!t)+b(ok(c,'Penutup',['tutup']),"go('list','tutup')",'',!a))+row(b(ok(M.F,'Laporan & CALK'),"go('hasil')",'',!c)+b('Laporan final',"go('final')",'',!M.F))+row(b(`Log kesalahan${exam()&&!M.done?'':' ('+M.E.length+')'}`,"go('log')")+b('🏆 Skor',"go('skor')"))+(M.mode=='Ujian'?'':row(b('Reset',"M.F=0;M.N={};M.E=[];M.S=null;ulang()"))));
else if(pg=='list'){const g=cur;h=back()+`<h1>${judul[g]}</h1><p>${cnt(g)} dari ${G[g].length}</p>`+Object.keys(JN).map(p=>{const r=G[g].filter(s=>s.bukti.no.split('-')[0]==p);return r.length?fold(`${JN[p]} (${r.length})`,r.map(s=>row(b(`${s.bukti.no} · ${tgl(s)} ${M.J[s.id]?'✅':''}`,`go('in','${s.id}')`))).join('')):''}).join('')}
else if(pg=='in'){const s=cur,x=s.bukti,g=grp(s),i=G[g].indexOf(s),pv=G[g][i-1],nx=G[g][i+1],n=cnt(g),wrong=M.J[s.id]&&beda(s).length;
const nos=Object.keys(JN).map(p=>{const r=G[g].map(y=>y.bukti.no).filter(z=>z.split('-')[0]==p).sort();return r.length?sub_(JN[p],r.map(z=>op('bukti',z,z)).join('')):''}).join('');
const cal=`<div style="display:grid;grid-template-columns:repeat(7,1fr);gap:2px">${['Sn','Sl','Rb','Km','Jm','Sb','Mg'].map(z=>`<small>${z}</small>`).join('')}${'<span></span>'.repeat(4)}${Array.from({length:31},(_,d)=>op('tgl','2027-01-'+String(d+1).padStart(2,'0'),d+1)).join('')}</div>`;
h=back()+`<small>Dijurnal ${n}/${G[g].length}, sisa ${G[g].length-n}</small><div class="k" style="border:2px dashed var(--p)"><b>${x.jenis} ${x.no}</b><br><small>${tgl(s)} 2027 · ${x.pihak}</small><br>${ketJelas(s)}${g=='trx'?`<br><b>${rp(s.kunci.jumlah)}</b>`:''}</div>${ctx(s)}<fieldset ${locked?'disabled':''} style="border:0;padding:0;margin:0;opacity:${locked?.45:1};${locked?'pointer-events:none':''}"><div class="k">${dd('tgl','Tanggal (Januari 2027)',f.tgl&&+f.tgl.slice(8)+' Januari 2027',cal)}${dd('bukti','No. bukti',f.bukti,nos)}${akunDd('debit')}${akunDd('kredit')}${dd('jumlah','Jumlah',f.jumlah&&rp(f.jumlah),nominal(s).map(v=>op('jumlah',v,rp(v))).join(''))}${kas()?'<label>Aktivitas kas</label>'+row(['Operasi','Investasi','Pendanaan'].map(q=>op('kas',q,q)).join('')):''}</div></fieldset>`+row((!exam()&&s.bantuan?b('💡','pop(cur.bantuan)'):'')+(locked&&wrong&&!exam()?b('Revisi','revisi()','u'):b('Simpan','simpan()','u',locked)))+msg+row((pv?b('‹ Kembali',`go('in','${pv.id}')`,'u'):'')+(nx?b('Berikutnya ›',`go('in','${nx.id}')`,'u'):''))+row(n<G[g].length?b(`⚠️ ${G[g].length-n} belum`,`kurang('${g}')`):b('Lanjut ›',{trx:"go('bb')",adj:"go('list','tutup')",tutup:"go('hasil')"}[g],'u'))+(exam()?'':b('Log',"go('log')"))}
else if(pg=='log')h=back()+'<h1>Log kesalahan</h1>'+logHtml();
else if(pg=='hasil')h=back(row([['calk','CALK'],['lap','Laporan'],['bb','Buku besar'],['ns','Neraca'],['tb','Bantu']].map(x=>b(x[1],`tab='${x[0]}';draw()`,tab==x[0]?'u':'')).join('')))+(tab=='calk'?'<small>Lihat buku besar dan neraca saldo sebagai dasar.</small>'+calk()+row(b('Selesai & lihat laporan final','selesaiCalk()','u')):tab=='lap'?hasil():tab=='bb'?bbHtml():tab=='ns'?nsHtml():bantuTbl()+mutasi());
else if(pg=='final'){const nmL=['Laba Rugi','Perubahan Ekuitas','Posisi Keuangan','Arus Kas','Catatan atas Laporan Keuangan'];if(sec==null)h=back()+`<div class="k" style="text-align:center"><h1>LAPORAN KEUANGAN</h1>${D.nama}<br>Bulan yang berakhir 31 Januari 2027</div>`+card('Daftar Isi'+nmL.map((x,i)=>row(b(`${i+1}. ${x}`,`sec=${i};draw()`))).join(''));
else{for(const z of nmL)O[z]=true;O['Posisi Keuangan']=true;const parts=hasil().split(/(?=<details)/);h=back(b('← Daftar Isi','sec=null;draw()'))+(sec<4?parts[sec]:calkTbl())}}
else return d0();
if(P)h+=`<div style="position:fixed;inset:0;background:#0008;z-index:20;overflow:auto;padding:60px 16px"><div class="k" style="max-width:440px;margin:auto">${P}${row(b('← Kembali','tutupP()','u'))}</div></div>`;
document.getElementById('m').innerHTML=h};
const sk=draw;draw=()=>{if(pg=='skor'&&M.S){const S=M.S,v=Math.max(0,S.n*10-S.l*2+S.c);document.getElementById('m').innerHTML=b('← Menu',"go('home')",'u')+`<header><h1>${v} poin</h1>Nilai ujian (terkunci)</header>`+card(tbl(['Komponen','Poin'],[[`Jurnal benar ${S.n} × 10`,S.n*10],[`Koreksi ${S.l} × 2`,-S.l*2],['CALK',S.c]]))+row(b('Lihat log kesalahan',"go('log')"))}else sk()};
draw();

const HR={2:4,3:4,4:5,9:11,10:11,16:18,17:18,23:25,24:25,30:29,31:29};
ALL.forEach(s=>{const d=+s.tanggal.slice(8);if(!P15&&HR[d])s.tanggal='2027-01-'+String(HR[d]).padStart(2,'0')});
const SJ={'3 Jan':'4 Jan','9 Jan':'11 Jan','16 Jan':'18 Jan'};X['Sejak']=['4 Jan','11 Jan','18 Jan','21 Jan','29 Jan'];X['Umur'].push('13 hari');X['Umur']=[...new Set(X['Umur'])];
CT.forEach(t=>t.r.forEach(r=>r.forEach((v,j)=>{if(SJ[v])r[j]=SJ[v];if(r[0]=='SMA Harapan'&&v=='15 hari')r[j]='13 hari'})));CELLS.forEach(c=>{if(SJ[c.k])c.k=SJ[c.k];if(c.k=='15 hari')c.k='13 hari'});
const acak=(a,seed)=>{const h=v=>[...(seed+'|'+v)].reduce((n,c)=>(n*31+c.charCodeAt(0))%100003,7);return[...a].sort((x,y)=>h(x)-h(y))};
const os0=opsi;opsi=c=>{const u=x=>x=='Lunas'?0:typeof x=='number'?x:parseFloat(x)*(/bulan/.test(x)?30:1);return c.a==0?[...c.o]:os0(c).sort((p,q)=>u(p)-u(q))};
const grid=(n,x)=>`<div style="display:grid;grid-template-columns:repeat(${n},1fr);gap:6px;margin-top:6px">${x}</div>`;
let grp_='',eq='',dirty=false;
pick=(k,v)=>{const g=G[grp(cur)],i=g.indexOf(cur);const warn=!dirty&&!exam()&&i>0&&!M.J[g[i-1].id];f[k]=v;dirty=true;open_='';eq='';msg='';warn?pop('⚠️ Transaksi sebelumnya ('+g[i-1].bukti.no+') belum dijurnal.'):draw()};
function buka(k){open_=open_==k?'':k;eq='';grp_='';draw()}
function batal(){f={...M.J[cur.id]};dirty=false;open_='';locked=!!M.J[cur.id];draw()}
const s1=simpan;simpan=()=>{s1();if(locked){dirty=false;msg=msg.replace(/<p class="ok">.*?<\/p>/,'<p class="ok">✓ Benar dan tersimpan.</p>');draw()}};
revisi=()=>{locked=false;dirty=true;msg='';draw()};
const sc={},key=()=>pg+(pg=='in'?cur.id:pg=='list'?cur:pg=='hasil'?tab:pg=='final'?sec:'');
const g2=go;go=(p,id,rev)=>{sc[key()]=scrollY;g2(p,id,rev);dirty=false;eq='';grp_='';draw();scrollTo(0,sc[key()]||0)};
function ke(t){if(t=='ns')O['Neraca saldo']=true;sc[key()]=scrollY;tab=t;draw();scrollTo(0,sc[key()]||0)}
function bagian(i){sc[key()]=scrollY;sec=i;draw();scrollTo(0,sc[key()]||0)}
const SD=v=>rp(Math.abs(v))+(v<0?' (K)':' (D)');
const net=(list,a)=>list.reduce((n,y)=>n+(y.kunci.debit==a?y.kunci.jumlah:0)-(y.kunci.kredit==a?y.kunci.jumlah:0),0);
rinci=ids=>pop('<style>.kiri td,.kiri th{text-align:left!important}</style><div class="kiri">'+tbl(['Bukti','Uraian','Rp'],ids.split(',').map(i=>{const y=ALL.find(q=>q.id==i);return[y.bukti.no,y.bukti.ket,rp(M.J[i]&&grp(y)!='trx'?M.J[i].jumlah:y.kunci.jumlah)]}))+'</div>');
const det=(judul_,isi,r)=>card(`Transaksi terkait<br><small>${judul_}</small> ${isi}`+(r.length?row(b('Lihat rincian',`rinci('${r.map(y=>y.id)}')`)):''));
ctx=s=>{const g=grp(s),k=s.kunci;if(g=='trx'){const a=['102','201','204','211'].find(z=>k.debit==z||k.kredit==z),i=G.trx.indexOf(s);if(!a)return'';const r=G.trx.slice(0,i).filter(y=>y.bukti.pihak==s.bukti.pihak&&(y.kunci.debit==a||y.kunci.kredit==a));return r.length?det('Saldo '+nm(a),`<b>${SD(net(r,a))}</b>`,r):''}
if(g=='adj'){const A={P1:['103'],P2:['104'],P3:['105'],P4:['106'],P5:['121'],P6:['123'],P7:['501'],P8:['204','211']}[s.id],r=G.trx.filter(y=>A.some(a=>y.kunci.debit==a||y.kunci.kredit==a));return det('Saldo '+A.map(nm).join(' + '),`<b>${SD(A.reduce((n,a)=>n+net(r,a),0))}</b>`,r)}
const a=k.kredit=='301'?k.debit:k.kredit=='302'?'302':k.kredit=='303'?k.debit:k.kredit,v=saldo(a=='303'?Object.keys(G):['trx','adj'],a),r=ALL.filter(y=>(a=='303'||grp(y)!='tutup')&&M.J[y.id]&&(M.J[y.id].debit==a||M.J[y.id].kredit==a));return det('Total '+nm(a),`<b>${SD(v)}</b>`,r)};
const AK={'Aset':a=>a.kode[0]=='1','Liabilitas':a=>a.kode[0]=='2','Modal':a=>a.kode=='301','Prive':a=>a.kode=='302','Pendapatan':a=>a.kode[0]=='4','Beban':a=>a.kode[0]=='5'};
function eqs(x){eq=x;draw()}
const na=c=>c+' '+nm(c);
const baris=x=>`<div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px;margin-top:6px">${x}</div>`,kecil=(l,on)=>`<button style="width:auto;flex:1" onclick="${on}">${l}</button>`,tanda=x=>`<b>${x}</b>`;
function maju(id,g){if(P15&&exam()&&!M.done&&!M.J[cur.id])return pop('⚠️ Soal ujian ini belum disimpan.');id?go('in',id):go('list',g)}
function akunPanel(k){if(exam())return grid(2,D.akun.map(a=>op(k,a.kode,a.kode+' '+a.nama)).join(''));const t=x=>kecil(x,`eqs('${x}')`),judul_=`<small>Pilih akun ${k}</small>`;
if(!eq)return judul_+baris(t('Aset')+tanda('=')+t('Liabilitas')+tanda('+')+t('Ekuitas'))+(grp(cur)=='tutup'?row(op(k,'303',na('303'))):'');
if(eq=='Ekuitas')return judul_+row(b('&lt; Ekuitas',"eqs('')"))+baris(t('Modal')+tanda('−')+t('Prive')+tanda('+')+t('Pendapatan')+tanda('−')+t('Beban'));
return judul_+row(b('‹ '+eq,`eqs('${['Aset','Liabilitas'].includes(eq)?'':'Ekuitas'}')`))+grid(2,D.akun.filter(AK[eq]).map(a=>op(k,a.kode,a.kode+' '+a.nama)).join(''))}
function hasilJurnal(){const j=M.J[cur.id];if(!j||dirty)return'';const sum=p=>D.akun.filter(a=>p.includes(a.kode[0])).reduce((n,a)=>n+ALL.slice(0,ALL.findIndex(y=>y.id==cur.id)+1).reduce((t,y)=>{const q=M.J[y.id];return q?t+(q.debit==a.kode?q.jumlah:0)-(q.kredit==a.kode?q.jumlah:0):t},0),0);
const e=(a,b_,c,cls)=>`<tr class="${cls}"><td>${a}</td><td>=</td><td>${b_}</td><td>+</td><td>${c}</td></tr>`;
return card(`<table class="eq">${e('Aset','Liabilitas','Ekuitas','')}${e(rp(sum('1')),rp(-sum('2')||0),rp(-sum('345')||0),'b')}</table>`)+card(`<table class="jr"><tr><th>Akun</th><th>Debit</th><th>Kredit</th></tr><tr><td>${na(j.debit)}</td><td>${rp(j.jumlah)}</td><td></td></tr><tr><td>${na(j.kredit)}</td><td></td><td>${rp(j.jumlah)}</td></tr></table>`)}
const kepala=(j,p)=>`<div style="text-align:center;border-bottom:3px double var(--t);padding-bottom:6px"><b>${D.nama.toUpperCase()}</b><br><b>${j}</b><br><small>${p}<br>(Disajikan dalam Rupiah)</small></div>`;
const ln=(l,v,t,ind)=>`<div style="display:flex;justify-content:space-between;gap:8px;padding:3px 0 3px ${ind?14:0}px;${t?'font-weight:700;border-top:1px solid var(--l)':''}"><span>${l}</span><span style="text-align:right">${v===''?'':typeof v=='number'?rp(v):v}</span></div>`;
const NL=['Laporan Laba Rugi','Laporan Perubahan Ekuitas','Laporan Posisi Keuangan','Laporan Arus Kas','Catatan atas Laporan Keuangan'],PB='Untuk bulan yang berakhir pada 31 Januari 2027';
function lap(i){const v=a=>saldo(['trx','adj'],a),c=p=>D.akun.filter(a=>a.kode[0]==p&&a.kode!='303').map(a=>a.kode),sum=x=>x.reduce((n,a)=>n+v(a),0),list=(x,s)=>x.filter(a=>v(a)).map(a=>ln(nm(a),s*v(a),0,1)).join('');
const pd=-sum(c('4')),bb=sum(c('5')),laba=pd-bb,modal=-v('301')+laba-v('302');let h='';
if(i==0)h=ln('<b>PENDAPATAN</b>','')+list(c('4'),-1)+ln('Total Pendapatan',pd,1)+ln('<b>BEBAN</b>','')+list(c('5'),1)+ln('Total Beban',bb,1)+ln('LABA BERSIH',laba,1);
if(i==1)h=ln('Modal awal',0)+ln('Setoran modal pemilik',-v('301'),0,1)+ln('Laba bersih',laba,0,1)+ln('Prive',-v('302'),0,1)+ln('MODAL AKHIR',modal,1);
if(i==2){const s=c('2').filter(a=>a!='211'&&a!='212'),l=-sum(c('2'));h=ln('<b>ASET</b>','')+list(c('1'),1)+ln('TOTAL ASET',sum(c('1')),1)+ln('<b>LIABILITAS JANGKA PENDEK</b>','')+list(s,-1)+ln('Total Liabilitas Jangka Pendek',-sum(s),1)+ln('<b>LIABILITAS JANGKA PANJANG</b>','')+list(['211','212'],-1)+ln('Total Liabilitas',l,1)+ln('<b>EKUITAS</b>','')+ln('Modal akhir',modal,0,1)+ln('TOTAL LIABILITAS DAN EKUITAS',l+modal,1)}
if(i==3){let kas_=0;h=['Operasi','Investasi','Pendanaan'].map(k=>{const m={};[...G.trx,...G.adj].forEach(s=>{const j=M.J[s.id];if(!j||j.kas!=k)return;const masuk=isK(j.debit),l=(masuk?'Penerimaan: ':'Pembayaran: ')+nm(masuk?j.kredit:j.debit);m[l]=(m[l]||0)+(masuk?j.jumlah:-j.jumlah)});const t=Object.values(m).reduce((a,x)=>a+x,0);kas_+=t;return ln(`<b>ARUS KAS DARI AKTIVITAS ${k.toUpperCase()}</b>`,'')+Object.entries(m).map(([l,x])=>ln(l,x,0,1)).join('')+ln('Arus kas neto aktivitas '+k.toLowerCase(),t,1)}).join('')+ln('Kenaikan kas neto',kas_,1)+ln('Kas dan bank awal periode',0)+ln('KAS DAN BANK AKHIR PERIODE',kas_,1)}
if(i==4)h=CT.map((t,a)=>{const one=t.h.length==2;return`<p><b>${t.t}</b></p>`+t.r.map((r,n)=>{const g=j=>{const x=isAuto(a,n,j)?auto(a,n,j):val(a,n,j);return x==null?'-':sh(x)};return one?ln(r[0],g(0),a==9&&n==3):tbl([r[0],''],t.h.slice(1).map((q,j)=>/akhir|buku/i.test(q)?[`<b>${q}</b>`,`<b>${g(j)}</b>`]:[q,g(j)]))}).join('')+(one&&a==1?ln('Total Kas dan Bank',sum(['101','111','112','113']),1):'')+(M.N[a]?`<p>Catatan: ${M.N[a].replace(/</g,'&lt;')}</p>`:'')}).join('');
return`<div class="k">${kepala(NL[i].toUpperCase(),i==2?'Per 31 Januari 2027':PB)}${h}</div>`}
hasil=()=>[0,1,2,3].map(lap).join('');
const d3=draw;draw=()=>{const back=(x='')=>b('← Menu',"go('home')",'u')+x;let h;
if(pg=='list'){const g=cur;h=`<div style="position:sticky;top:0;background:var(--bg);padding:6px 0">${back()}</div><h1>${judul[g]}</h1><p>${cnt(g)} dari ${G[g].length}</p>`+G[g].map(s=>card(`<small>${tgl(s)} ${M.J[s.id]?'✅':''}</small><br>${g=='trx'?ketJelas(s):s.bukti.ket}`+row(b(s.bukti.no+' ›',`go('in','${s.id}')`,'u')))).join('')}
else if(pg=='in'){const s=cur,x=s.bukti,g=grp(s),i=G[g].indexOf(s),pv=G[g][i-1],nx=G[g][i+1],n=cnt(g),salah=M.J[s.id]?beda(s):[],merah=(l,nama)=>!exam()&&!locked&&salah.includes(nama)?`<span class="no"><b>${l} ✗</b></span>`:l;
const P_=['BKM','BKK','FP','FB','BM'].filter(p=>G[g].some(y=>y.bukti.no.split('-')[0]==p)),gp=P_.length==1?P_[0]:grp_,nos=!gp?grid(2,P_.map(p=>`<div style="${p=='BM'?'grid-column:1/-1':''}">${b(JN[p],`grp_='${p}';draw()`)}</div>`).join('')):(P_.length>1?row(b('&lt; Kategori Bukti Transaksi',"grp_='';draw()")):'')+`<div class="no8">`+G[g].map(y=>y.bukti.no).filter(z=>z.split('-')[0]==gp).sort().map(z=>op('bukti',z,z.replace('-','<br>'))).join('')+'</div>';
const v=s.kunci.jumlah,pil=acak([v,...acak([...new Set([v*2,v>100000?v/2:v*5,v+250000,v*10,ALL[(i+5)%34].kunci.jumlah])].filter(z=>z!=v),s.id).slice(0,3)],s.id+'j');
const fld=(k,l,nama,isi,panel)=>`<label>${merah(l,nama)}</label>`+(open_==k?panel:b(isi||'Pilih',`buka('${k}')`));
const cal=grid(7,['Sn','Sl','Rb','Km','Jm','Sb','Mg'].map(z=>`<small>${z}</small>`).join('')+'<span></span>'.repeat(4)+Array.from({length:31},(_,d)=>op('tgl','2027-01-'+String(d+1).padStart(2,'0'),d+1)).join(''));
const sisi=k=>`<div style="opacity:${open_&&['debit','kredit'].includes(open_)&&open_!=k?.35:1}"><label>${merah(k=='debit'?'Debit':'Kredit','akun '+k)}</label>${(open_==k?'':b(f[k]?na(f[k]):'Pilih',`buka('${k}')`,'',['debit','kredit'].includes(open_)))}</div>`;
const atas=b('← Menu',"go('home')",'u')+(P15?`<button style="width:auto;margin-left:6px" onclick="pop(PROFIL)">Kebijakan</button>`:'')+`<small> ${n}/${G[g].length} dijurnal, sisa ${G[g].length-n}</small><div class="k" style="border:2px dashed var(--p)"><b>${x.jenis} ${x.no}</b><br><small>${tgl(s)} 2027 · ${x.pihak}</small><br>${ketJelas(s).replace('28-31','28-29')}${g=='trx'?`<br><b>${rp(v)}</b>`:''}</div>`;
h=`<div style="position:sticky;top:env(safe-area-inset-top,0px);z-index:5;background:var(--bg);max-height:60vh;overflow:auto;padding-bottom:4px">${atas}${ctx(s)}</div>`+(locked&&!dirty&&!(P15&&exam())?'':`<fieldset ${locked?'disabled':''} style="border:0;padding:0;margin:0;opacity:${locked?.5:1}"><div class="k">${fld('tgl','Tanggal','tanggal',f.tgl&&+f.tgl.slice(8)+' Januari 2027',cal)}${fld('bukti','No. bukti','nomor bukti',f.bukti,nos)}${grid(2,sisi('debit')+sisi('kredit'))}${['debit','kredit'].includes(open_)?akunPanel(open_):''}${fld('jumlah','Jumlah','jumlah',f.jumlah&&rp(f.jumlah),grid(2,pil.map(z=>op('jumlah',z,rp(z))).join('')))}${kas()?`<label>${merah('Aktivitas kas','aktivitas kas')}</label>`+grid(3,['Operasi','Investasi','Pendanaan'].map(q=>op('kas',q,q)).join('')):''}</div></fieldset>`)+msg+hasilJurnal()+(locked&&salah.length&&!exam()?row(b('Revisi','revisi()','u')):'')+(n==G[g].length&&!dirty?row(b('Lanjut ›',{trx:"go('bb')",adj:"go('list','tutup')",tutup:"go('hasil')"}[g],'u')):'')+row(dirty?b('Batal','batal()')+b('Simpan','simpan()','u'):b('‹ Kembali',pv?`go('in','${pv.id}')`:`go('list','${g}')`,'u')+b('Berikutnya ›',`maju('${nx?nx.id:''}','${g}')`,'u'))}
else if(pg=='hasil')h=`<div style="position:sticky;top:0;z-index:5;background:var(--bg);padding:6px 0">${back(row(b('CALK',"ke('calk')",tab=='calk'?'u':''))+grid(3,[['bb','Buku besar'],['ns','Neraca saldo'],['tb','Bantuan']].map(x=>b(x[1],`ke('${x[0]}')`,tab==x[0]?'u':'')).join('')))}</div>`+(tab=='calk'?calk()+row(b('Selesai & lihat laporan final','selesaiCalk()','u')):tab=='bb'?bbHtml():tab=='ns'?nsHtml():bantuTbl()+mutasi());
else if(pg=='final')h=sec==null?back()+`<div class="k" style="text-align:center"><h1>LAPORAN KEUANGAN</h1><b>${D.nama.toUpperCase()}</b><br>${PB}</div><div class="k"><b>DAFTAR ISI</b>${NL.map((x,i)=>row(b(`${i+1}. ${x}`,`bagian(${i})`))).join('')}</div>`:`<div style="position:sticky;top:env(safe-area-inset-top,0px);z-index:5;background:var(--bg);padding:6px 0">${b('← Menu',"go('home')",'u')}${grid(3,['Laba Rugi','Ekuitas','Posisi Keuangan','Arus Kas','CALK'].map((x,i)=>b(x,`bagian(${i})`,sec==i?'u':'')).join('')+b('Daftar Isi','bagian(null)'))}</div>`+lap(sec);
else return d3();
if(P)h+=`<div style="position:fixed;inset:0;background:#0008;z-index:20;overflow:auto;padding:60px 16px"><div class="k" style="max-width:440px;margin:auto">${P}${row(b('← Kembali','tutupP()','u'))}</div></div>`;
document.getElementById('m').innerHTML=h};
document.head.insertAdjacentHTML('beforeend','<style>.no8{display:grid;grid-template-columns:repeat(6,1fr);gap:3px;margin-top:6px}.no8 button{padding:6px 0;font-size:11px;line-height:1.2;border-radius:6px}.eq td,.eq td+td{text-align:center;border:0}.eq .b{font-weight:700;font-size:.8rem}.jr td+td,.jr th+th{text-align:left;padding-left:8px;white-space:nowrap}</style>');
draw();

if(P15){ketJelas=s=>s.bukti.ket;
const c0=ctx;ctx=s=>{if(grp(s)!='adj'){if(grp(s)!='trx')return c0(s);const a=s.kunci.kredit=='102'?'102':s.kunci.debit=='201'?'201':null;if(!a)return'';const r=G.trx.slice(0,G.trx.indexOf(s)).filter(y=>y.bukti.pihak==s.bukti.pihak&&(y.kunci.debit==a||y.kunci.kredit==a));return r.length?det('Saldo '+nm(a),`<b>${SD(net(r,a))}</b>`,r):''}const k=s.kunci,r=G.trx.filter(y=>[y.kunci.debit,y.kunci.kredit].some(a=>a==k.debit||a==k.kredit));return r.length?det('Akun yang disesuaikan',`<b>${nm(k.debit)} / ${nm(k.kredit)}</b>`,r):''};
const T_=['trx','adj'].flatMap(g=>G[g]),mvk=(a,d)=>T_.reduce((t,s)=>t+(s.kunci[d?'debit':'kredit']==a?s.kunci.jumlah:0),0),dn=a=>(a[0]=='1'&&!['122','124','126'].includes(a))||a=='302'||a[0]=='5';
const MT=[],PT=['111','201','211'],hr=s=>+s.tanggal.slice(8),H8=['Saldo awal','Penambahan','Pengurangan','Saldo akhir','Sejak','Jangka waktu','Umur'];
const pihak=a=>[...new Set(T_.filter(s=>s.kunci.debit==a||s.kunci.kredit==a).map(s=>s.bukti.pihak))];
function rinci_(a,p,src){const n=dn(a),f=d=>src(a,d,p),x=f(n),y=f(!n),mula=T_.filter(s=>s.bukti.pihak==p&&s.kunci[n?'debit':'kredit']==a).map(hr),h=mula.length?Math.min(...mula):1;
return[0,x,y,x-y,h+' Jan',a=='211'?'24 bulan':p=='Pelanggan belum ditagih'?'Belum ditagih':'30 hari',x-y?(15-h)+' hari':'Lunas']}
const keyMv=(a,d,p)=>T_.reduce((t,s)=>t+(s.bukti.pihak==p&&s.kunci[d?'debit':'kredit']==a?s.kunci.jumlah:0),0);
CT.length=0;MT.push({});CT.push(T0('Profil entitas dan kebijakan akuntansi',['Uraian','Isi'],[['Bentuk usaha',['Perseorangan','Persekutuan','Perseroan']],['Bidang usaha',['Jasa servis dan sewa sepeda','Perdagangan sepeda','Manufaktur sepeda']],['Kepatuhan standar',['SAK EMKM','SAK EP','SAK Indonesia']],['Dasar pengukuran',['Biaya historis','Nilai wajar','Nilai realisasi']],['Dasar pencatatan',['Akrual','Kas','Kas modifikasian']],['Metode penyusutan',['Garis lurus','Saldo menurun','Unit produksi']],['Pengakuan pendapatan',['Saat jasa diberikan','Saat uang diterima','Saat akhir tahun']]]));
[['1','Aset'],['2','Liabilitas'],['3','Ekuitas']].forEach(([p,t])=>{const l=D.akun.filter(a=>a.kode[0]==p&&a.kode!='303'&&!PT.includes(a.kode)&&(mvk(a.kode,1)||mvk(a.kode,0))),mut=p<'4';MT.push({k:l.map(a=>a.kode)});CT.push(T0(t,mut?['Akun',...H8.slice(0,4)]:['Uraian','Jumlah'],l.map(a=>{const x=mvk(a.kode,1),y=mvk(a.kode,0),n=dn(a.kode);return mut?[a.nama,0,n?x:y,n?y:x,n?x-y:y-x]:[a.nama,Math.abs(x-y)]})))});
[['111','Piutang usaha per pelanggan','Debitur'],['201','Utang usaha per pemasok','Kreditur'],['211','Utang pembiayaan kendaraan','Kreditur']].forEach(([a,t,w])=>{const l=pihak(a);MT.push({a,p:l});CT.push(T0(t,[w,...H8],l.map(p=>[p,...rinci_(a,p,keyMv)])))});
isAuto=(a,i,j)=>CT[a].h.length>2&&j==3;
auto=(a,i)=>{const v=[0,1,2].map(j=>val(a,i,j));return v.includes(null)?null:v[0]+v[1]-v[2]};
dariJurnal=c=>{const m=MT[c.a];if(m.a)return rinci_(m.a,m.p[c.i],mv)[c.j];const k=m.k[c.i],n=dn(k);return CT[c.a].h.length>2?[0,mv(k,n),mv(k,!n)][c.j]:Math.abs(bal(k))};
X['Sejak']=[...new Set(CT.filter(t=>t.h.length==8).flatMap(t=>t.r.map(r=>r[5])))];X['Jangka waktu']=['30 hari','24 bulan','Belum ditagih','12 bulan'];X['Umur']=[...new Set(['Lunas',...CT.filter(t=>t.h.length==8).flatMap(t=>t.r.map(r=>r[7])),'30 hari'])];
CELLS.length=0;CT.forEach((t,a)=>t.r.forEach((r,i)=>r.slice(1).forEach((v,j)=>{if(isAuto(a,i,j))return;if(Array.isArray(v)){CELLS.push({a,i,j,id:a+'_'+i+'_'+j,k:v[0],o:[...v]});return}const txt=typeof v=='string';CELLS.push({a,i,j,id:a+'_'+i+'_'+j,k:v,o:txt?[...new Set([v,...X[t.h[j+1]]])]:[...new Set([v,v?v*2:100000,v?v/2:500000,v+250000])]})})));
const kotak=(t,isi)=>card(`<b>${t}</b>`+isi),dua=(n,r)=>`<p><b>${n}</b></p>`+tbl(['Uraian','Nilai'],r);
bantuTbl=()=>{const aset=[['121',60,'122'],['123',48,'124'],['125',60,'126']].map(([a,u,c])=>{const h=bal(a),s=h/u/2;return{a,u,h,s,k:-bal(c)}}),ak=aset.reduce((t,x)=>t+x.k,0);
return kotak('Jadwal penyusutan 15 hari',aset.map(x=>dua(nm(x.a),[['Harga perolehan',rp(x.h)],['Masa ekonomis',x.u+' bulan'],['Beban: harga / umur x 15/30',rp(x.s)],['Akumulasi',rp(x.k)],['Nilai buku',rp(x.h-x.k)]])).join('')+dua('Total',[['Beban sebelum pembulatan',rp(aset.reduce((t,x)=>t+x.s,0))],['Akumulasi menurut jurnal Anda',rp(ak)],['Nilai buku menurut jurnal',rp(aset.reduce((t,x)=>t+x.h,0)-ak)]]))
+kotak('Aset dibayar di muka',['113','114'].map(a=>dua(nm(a),[['Saldo awal',rp(0)],['Pembayaran (12 bulan)',rp(mv(a,1))],['Terpakai 15 hari',rp(mv(a,0))],['Saldo akhir',rp(bal(a))]])).join(''))
+['111','201','211'].map(a=>kotak(a=='111'?'Mutasi dan umur piutang':a=='201'?'Mutasi dan umur utang usaha':'Utang pembiayaan kendaraan',pihak(a).map(p=>dua(p,rinci_(a,p,mv).map((v,j)=>[H8[j],typeof v=='number'?rp(v):v]))).join(''))).join('')};
ALL.length;
G.tutup.forEach(s=>s.tanggal='2027-01-15');
var PROFIL=`<p><b>Profil.</b> VeloWorks Garage adalah usaha perseorangan milik Bapak Raka di bidang jasa servis dan sewa sepeda, mulai beroperasi 4 Januari 2027. Periode latihan 1–15 Januari 2027.</p><p><b>Akuntansi.</b> SAK EMKM, dasar akrual, biaya historis, penyusutan garis lurus. Konvensi 1 bulan = 30 hari dan 1 tahun = 360 hari. Usaha bukan PKP.</p><p><b>Kas dan bank.</b> Transaksi sampai Rp2.000.000 memakai kas tunai, di atasnya memakai bank. Pelanggan korporat, pemerintah, dan QRIS selalu lewat bank. Pengecualian: setoran modal awal pemilik.</p><p><b>Fungsi rekening.</b> Bank Artha Nusa: penerimaan dari pelanggan. Bank Mitra Karya: setoran tunai, pembayaran pemasok dan sewa, gaji, penerimaan serta pelunasan pinjaman. Bank Samudra Raya: pembayaran pajak (bea meterai dibeli tunai).</p><p><b>Piutang dan utang usaha.</b> Jatuh tempo 30 hari sejak faktur.</p><p><b>Pinjaman.</b> Dari Bank Mitra Karya. Tenor 5 bulan: pokok dan bunga dibayar saat jatuh tempo. Tenor 24 bulan: diangsur bulanan. Keduanya didebet dari rekening Bank Mitra Karya. Motor diangsur 24 bulan kepada PT Kredit Motor Sejahtera.</p>`;
if(UJ)PROFIL=PROFIL.replace('mulai beroperasi 4 Januari','mulai beroperasi 5 Januari');
const s10=simpan;simpan=()=>{s10();if(exam()&&!M.done&&locked){const g=G[grp(cur)],nx=g[g.indexOf(cur)+1];if(nx)go('in',nx.id)}};
const h10=hasilJurnal;hasilJurnal=()=>exam()?'':h10();
const c9=ctx;ctx=s=>{const g=grp(s),k=s.kunci;if(g=='tutup'&&[k.debit,k.kredit].includes('303')&&[k.debit,k.kredit].includes('301')){const j=M.J[s.id],v=saldo(Object.keys(G),'303')-(j?(j.debit=='303'?j.jumlah:0)-(j.kredit=='303'?j.jumlah:0):0);return det('Saldo Ikhtisar Laba Rugi',`<b>${SD(v)}</b>`,G.tutup.filter(y=>M.J[y.id]&&[M.J[y.id].debit,M.J[y.id].kredit].includes('303')))}
if(g=='adj'&&!exam()){const A_=[k.debit,k.kredit];return card('Saldo akun terkait'+A_.map(a=>`<br>${a} ${nm(a)}: <b>${SD(saldo(['trx'],a))}</b>`).join(''))}return c9(s)};
const c11=ctx;ctx=s=>exam()&&grp(s)=='adj'?'':c11(s);
const l9=lap;lap=i=>{if(i!=4)return l9(i);const cari=(a,n)=>{const r=CT[a].r.findIndex(x=>x[0]==n),j=CT[a].h.length==2?0:3,v=isAuto(a,r,j)?auto(a,r):val(a,r,j);return v};
const sec_=t=>`<p><b>${t}</b></p>`,akh=n=>{for(let a=1;a<CT.length;a++){const r=CT[a].r.findIndex(x=>x[0]==n);if(r>=0&&CT[a].h.length==5)return auto(a,r)??0}return 0};
const daftar=(t,ns,tot)=>sec_(t)+ns.map(n=>ln(n,akh(n),0,1)).join('')+(tot?ln('Jumlah '+t.toLowerCase(),ns.reduce((s,n)=>s+akh(n),0),1):'');
const isi=(n)=>cari(0,n)??'-';
const pihak_=a=>{const t=CT.find((x,i)=>MT[i].a==a);if(!t)return'';const ix=CT.indexOf(t);let tot=0;const h=t.r.map((r,i)=>{const s=auto(ix,i)??0;tot+=s;return s?ln(r[0],s,0,1)+`<small style="padding-left:14px">Sejak ${val(ix,i,4)??'-'} · tempo ${val(ix,i,5)??'-'} · umur ${val(ix,i,6)??'-'}</small>`:''}).join('');return sec_(t.t)+h+ln('Jumlah',tot,1)};
const nama=c=>nm(c);const AT=[['121','122','504',60],['123','124','505',48],['125','126','506',60]].map(([a,c,e,u])=>({a,u,h:akh(nm(a)),k:akh(nm(c)),b:saldo(['trx','adj'],e)}));
return`<div class="k">${kepala('CATATAN ATAS LAPORAN KEUANGAN','Untuk periode 15 hari yang berakhir 15 Januari 2027')}`
+sec_('1. Umum dan kebijakan akuntansi')+`<p>VeloWorks Garage adalah usaha ${isi('Bentuk usaha').toLowerCase()} di bidang ${isi('Bidang usaha').toLowerCase()}. Laporan keuangan telah disusun sesuai dengan ${isi('Kepatuhan standar')}. Dasar pencatatan ${isi('Dasar pencatatan').toLowerCase()} dengan ${isi('Dasar pengukuran').toLowerCase()}. Aset tetap disusutkan dengan metode ${isi('Metode penyusutan').toLowerCase()}. Pendapatan diakui ${isi('Pengakuan pendapatan').toLowerCase()}; beban diakui saat terjadi.</p>`
+sec_('2. Rincian pos laporan posisi keuangan')+daftar('Kas dan bank',['101','102','103','104'].map(nama),1)+pihak_('111')+daftar('Perlengkapan dan dibayar di muka',['112','113','114'].map(nama),1)
+sec_('Aset tetap dan penyusutan')+AT.map(x=>`<p><b>${nm(x.a)}</b></p>`+ln('Harga perolehan',x.h,0,1)+ln('Umur ekonomis',x.u+' bulan',0,1)+ln('Beban penyusutan (15 hari)',x.b,0,1)+ln('Akumulasi penyusutan',-x.k,0,1)+ln('Nilai buku',x.h-x.k,1,1)).join('')+ln('Jumlah harga perolehan',AT.reduce((t,x)=>t+x.h,0),1)+ln('Jumlah akumulasi penyusutan',-AT.reduce((t,x)=>t+x.k,0),1)+ln('Nilai buku aset tetap',AT.reduce((t,x)=>t+x.h-x.k,0),1)+pihak_('201')+pihak_('211')+daftar('Liabilitas lainnya',['202','203','204','205','206','212'].map(nama),1)
+sec_('Ekuitas')+(()=>{const mo=-saldo(['trx','adj'],'301'),pr=saldo(['trx','adj'],'302'),lb=-D.akun.filter(a=>a.kode>='4').reduce((s,a)=>s+saldo(['trx','adj'],a.kode),0);return ln('Modal awal',0,0,1)+ln('Setoran modal',mo,0,1)+ln('Laba (rugi) bersih',lb,0,1)+ln('Prive',-pr,0,1)+ln('Modal akhir',mo+lb-pr,1)})()+(Object.values(M.N).filter(x=>x).map(x=>`<p>Catatan: ${x.replace(/</g,'&lt;')}</p>`).join(''))+'</div>'};
const d9=draw;draw=()=>{d9();const e=document.getElementById('m');e.innerHTML=e.innerHTML.replace(/31 Januari/g,'15 Januari').replace(/Untuk bulan yang berakhir pada/g,'Untuk periode 15 hari yang berakhir pada').replace(/Bulan yang berakhir/g,'Periode 15 hari yang berakhir')};}
// Sinkronisasi Progres Jawaban (answers_detail), Skor, & Peringkat Nyata ke Supabase
let REAL_LEADERS = [];
let ATTEMPT_IDS = {};
let SAVE_TIMER = null;
let ANTRIAN = Promise.resolve(); // kirim satu per satu agar baris tidak ganda

function hitungSkorSekarang() {
  const benar = ALL.filter(s => M.J[s.id] && !beda(s).length).length;
  return Math.max(0, benar * 10 - M.L.length * 2 + calkPoin());
}

// 1. Pulihkan progres dari Supabase saat aplikasi baru dibuka setelah login
(function restoreFromCloud() {
  const savedMap = window.SIPELAKU_SAVED || {};
  Object.keys(savedMap).forEach(mKey => {
    if (savedMap[mKey] && savedMap[mKey].attempt_id) {
      ATTEMPT_IDS[mKey] = savedMap[mKey].attempt_id;
    }
  });

  if (window.SIPELAKU_IDS) Object.assign(ATTEMPT_IDS, window.SIPELAKU_IDS);
  if (AWAL) {
    M = Object.assign({ mode: 'Latihan', J: {}, L: [], C: {}, N: {}, E: [], done: false }, AWAL);
    try { localStorage[KEY] = JSON.stringify(M); } catch (e) {}
  }
})();

// Muat ulang lewat Flutter (location.reload() membuat layar kosong di WebView)
async function muatUlang() {
  await pushProgressToCloud(true);
  if (window.Sipelaku) {
    window.Sipelaku.postMessage(JSON.stringify({ boot: M, ids: ATTEMPT_IDS, saved: window.SIPELAKU_SAVED || {} }));
  } else {
    location.reload();
  }
}

// 2. Fungsi kirim progres + skor ke tabel user_attempts (INSERT jika baru, UPDATE jika sudah ada)
async function pushProgressToCloud(immediate = false) {
  const userId = window.SIPELAKU_USER ? window.SIPELAKU_USER.id : null;
  const supaUrl = window.SUPA_URL;
  const supaKey = window.SUPA_KEY;
  if (!userId || !supaUrl || !supaKey) return;

  const runSync = async () => {
    M.t = Date.now();
    const modeNow = M.mode || 'Latihan';
    const scoreVal = hitungSkorSekarang();
    const hdr = {
      'apikey': supaKey,
      'Authorization': 'Bearer ' + supaKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation'
    };

    const payload = {
      user_id: userId,
      simulation_period_id: 1,
      mode: modeNow,
      score: scoreVal,
      answers_detail: M
    };

    try {
      const existingId = ATTEMPT_IDS[modeNow];
      if (existingId) {
        await fetch(supaUrl + '/rest/v1/user_attempts?id=eq.' + existingId, {
          method: 'PATCH',
          headers: hdr,
          body: JSON.stringify({
            score: scoreVal,
            answers_detail: M
          })
        });
      } else {
        const res = await fetch(supaUrl + '/rest/v1/user_attempts', {
          method: 'POST',
          headers: hdr,
          body: JSON.stringify(payload)
        });
        if (res.ok) {
          const created = await res.json();
          if (Array.isArray(created) && created.length > 0) {
            ATTEMPT_IDS[modeNow] = created[0].id;
          }
        }
      }
    } catch (e) {}
  };

  if (immediate) {
    clearTimeout(SAVE_TIMER);
    await (ANTRIAN = ANTRIAN.then(runSync));
  } else {
    clearTimeout(SAVE_TIMER);
    SAVE_TIMER = setTimeout(() => { ANTRIAN = ANTRIAN.then(runSync); }, 400);
  }
}

// 3. Kaitkan fungsi save() lokal agar otomatis menyinkronkan ke Supabase
const originalSave = save;
save = () => {
  originalSave();
  pushProgressToCloud(false);
};

// 4. Sinkronisasi Peringkat Pengguna di Halaman Skor
async function syncScoreAndLeaderboard(scoreVal) {
  const userName = window.SIPELAKU_USER ? window.SIPELAKU_USER.name : 'Anda';
  const userId = window.SIPELAKU_USER ? window.SIPELAKU_USER.id : null;
  const supaUrl = window.SUPA_URL;
  const supaKey = window.SUPA_KEY;

  const renderTable = (list) => {
    const box = document.getElementById('real-leaderboard-box');
    if (!box) return;
    const rows = list.map((u, idx) => [
      (idx + 1) + '. ' + (u.id === userId ? '<b>' + u.name + ' (Anda)</b>' : u.name),
      Math.round(u.best_score) + ' poin'
    ]);
    box.innerHTML = '<b>🏆 Peringkat Pengguna (Live Cloud)</b>' +
      (rows.length ? tbl(['Nama', 'Skor Tertinggi'], rows) : '<p><small>Belum ada data.</small></p>');
  };

  renderTable(REAL_LEADERS.length ? REAL_LEADERS : [{ id: userId, name: userName, best_score: scoreVal }]);

  if (!userId || !supaUrl || !supaKey) return;

  await pushProgressToCloud(true);

  const hdr = {
    'apikey': supaKey,
    'Authorization': 'Bearer ' + supaKey,
    'Content-Type': 'application/json'
  };

  try {
    const res = await fetch(supaUrl + '/rest/v1/user_attempts?select=user_id,score,users(name)&order=score.desc&limit=50', { headers: hdr });
    if (res.ok) {
      const raw = await res.json();
      const mapMax = {};
      raw.forEach(item => {
        const uid = item.user_id;
        const uname = item.users ? item.users.name : 'User #' + uid;
        if (!mapMax[uid] || item.score > mapMax[uid].best_score) {
          mapMax[uid] = { id: uid, name: uname, best_score: item.score };
        }
      });
      REAL_LEADERS = Object.values(mapMax).sort((a, b) => b.best_score - a.best_score);
      renderTable(REAL_LEADERS);
    }
  } catch (e) {}
}

const dFinal = draw;
draw = () => {
  dFinal();
  if (pg === 'skor') {
    const v = hitungSkorSekarang();
    const cards = document.querySelectorAll('#m .k');
    cards.forEach(c => {
      if (c.innerHTML.includes('Peringkat (data contoh)')) {
        c.id = 'real-leaderboard-box';
      }
    });
    syncScoreAndLeaderboard(v);
  }
};
draw();
</script></body></html>''';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'firebase_config.dart';
import 'pdf_service.dart';

const teal = Color(0xFF7B1230); // عنابي (لون الشعار)
const orange = Color(0xFFD4A017); // ذهبي
const purple = Color(0xFF5E0B22);
const pink = Color(0xFFC2185B);
const green = Color(0xFF1B9E5A);

const types = {'paid': 'دفع المبلغ', 'owed_by': 'عليه دين', 'owed_to': 'له دين'};
String typeName(String t) => types[t] ?? t;
Color typeColor(String t) => t == 'paid' ? green : (t == 'owed_by' ? pink : orange);

/// عملة -> نوع -> مجموع
Map<String, Map<String, double>> sums(List<Rec> l) {
  final m = <String, Map<String, double>>{};
  for (final r in l) {
    final t = m.putIfAbsent(r.currency, () => {});
    t[r.type] = (t[r.type] ?? 0) + r.amount;
  }
  return m;
}

const currencies = {'YER': 'ريال يمني', 'SAR': 'ريال سعودي', 'USD': 'دولار'};
String currencyName(String c) => currencies[c] ?? c;
final dateFmt = DateFormat('yyyy-MM-dd');
final numFmt = NumberFormat('#,##0.##');

class Rec {
  final String id, name, phone, currency, details, type;
  final double amount;
  final DateTime date;
  final bool pending;
  Rec(this.id, this.name, this.phone, this.currency, this.details, this.amount,
      this.date, this.type, this.pending);
  factory Rec.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return Rec(
        d.id,
        m['name'] ?? '',
        m['phone'] ?? '',
        m['currency'] ?? 'YER',
        m['details'] ?? '',
        (m['amount'] ?? 0).toDouble(),
        (m['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
        m['type'] ?? 'paid',
        d.metadata.hasPendingWrites);
  }
  Map<String, dynamic> toMap() => {
        'name': name,
        'phone': phone,
        'currency': currency,
        'details': details,
        'amount': amount,
        'date': Timestamp.fromDate(date),
        'type': type,
      };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: firebaseOptions);
  await FirebaseAuth.instance.setLanguageCode('ar');
  FirebaseFirestore.instance.settings =
      const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);
  runApp(const TravilaApp());
}

class TravilaApp extends StatelessWidget {
  const TravilaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ترافيلا',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
              seedColor: teal, secondary: orange, tertiary: purple),
          scaffoldBackgroundColor: const Color(0xFFFFF8F0),
          appBarTheme: const AppBarTheme(
              backgroundColor: teal, foregroundColor: Colors.white),
          floatingActionButtonTheme: const FloatingActionButtonThemeData(
              backgroundColor: orange, foregroundColor: Colors.white),
          inputDecorationTheme: InputDecorationTheme(
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
        ),
        home: const AuthGate(),
      );
}

Future<void> sendPdf(Rec r) async {
  final bytes = await PdfService.receipt(r);
  final dir = await getTemporaryDirectory();
  final safe = r.name.replaceAll(RegExp(r'[^\w\u0600-\u06FF]+'), '_');
  final f = File('${dir.path}/Travila_$safe.pdf');
  await f.writeAsBytes(bytes);
  await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')],
      text: 'ترافيلا للسياحة والسفريات - سند ${r.name}');
}

Future<void> openWhatsApp(Rec r) async {
  var n = r.phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('00')) n = n.substring(2);
  if (n.length == 9 && n.startsWith('7')) n = '967$n';
  await launchUrl(Uri.parse('https://wa.me/$n'),
      mode: LaunchMode.externalApplication);
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));


// ---------------- Gate + Email verification ----------------
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.userChanges(),
        builder: (c, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          final u = FirebaseAuth.instance.currentUser;
          if (u == null) return const AuthPage();
          if (!u.emailVerified) {
            return VerifyPage(user: u, onVerified: () => setState(() {}));
          }
          return HomePage(user: u);
        },
      );
}

class VerifyPage extends StatefulWidget {
  final User user;
  final VoidCallback onVerified;
  const VerifyPage({super.key, required this.user, required this.onVerified});
  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 4), (_) => check(silent: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> check({bool silent = false}) async {
    try {
      await FirebaseAuth.instance.currentUser?.reload();
      final u = FirebaseAuth.instance.currentUser;
      if (u != null && u.emailVerified) {
        await u.getIdToken(true);
        timer?.cancel();
        widget.onVerified();
      } else if (!silent && mounted) {
        toast(context, 'لم يتم التفعيل بعد، افتح الرابط في بريدك أولاً');
      }
    } catch (_) {
      if (!silent && mounted) toast(context, 'تحقق من اتصال الإنترنت');
    }
  }

  Future<void> resend() async {
    try {
      await FirebaseAuth.instance.currentUser?.sendEmailVerification();
      if (mounted) toast(context, 'تم إرسال رابط التفعيل مرة أخرى');
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        toast(context, e.code == 'too-many-requests'
            ? 'حاول مرة أخرى بعد قليل'
            : 'تعذر الإرسال، تحقق من الإنترنت');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [teal, purple, pink])),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset('assets/logo.png', width: 180),
                    const SizedBox(height: 12),
                    const Icon(Icons.mark_email_unread, size: 48, color: orange),
                    const SizedBox(height: 8),
                    const Text('فعّل بريدك الإلكتروني',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: teal)),
                    const SizedBox(height: 8),
                    Text(
                        'أرسلنا رابط التفعيل إلى\n${widget.user.email}\nافتح بريدك واضغط على الرابط (وتفقد البريد المزعج Spam).',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: teal, padding: const EdgeInsets.all(14)),
                          onPressed: () => check(),
                          child: const Text('لقد فعّلت البريد')),
                    ),
                    TextButton(onPressed: resend, child: const Text('إعادة إرسال الرابط')),
                    TextButton(
                        onPressed: () => FirebaseAuth.instance.signOut(),
                        child: const Text('تسجيل الخروج / تغيير الإيميل')),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

// ---------------- Auth ----------------
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final email = TextEditingController(), pass = TextEditingController();
  bool register = false, busy = false;

  Future<void> submit() async {
    setState(() => busy = true);
    try {
      final a = FirebaseAuth.instance;
      if (register) {
        final cred = await a.createUserWithEmailAndPassword(
            email: email.text.trim(), password: pass.text);
        try {
          await cred.user?.sendEmailVerification();
        } catch (_) {}
      } else {
        await a.signInWithEmailAndPassword(
            email: email.text.trim(), password: pass.text);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        toast(context, e.code == 'network-request-failed'
            ? 'يلزم اتصال بالإنترنت لتسجيل الدخول أول مرة'
            : 'خطأ: ${e.message ?? e.code}');
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [teal, purple, pink])),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset('assets/logo.png', width: 220),
                    const SizedBox(height: 20),
                    TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email))),
                    const SizedBox(height: 12),
                    TextField(
                        controller: pass,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'كلمة المرور', prefixIcon: Icon(Icons.lock))),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: orange, padding: const EdgeInsets.all(14)),
                        onPressed: busy ? null : submit,
                        child: busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(register ? 'إنشاء حساب' : 'تسجيل الدخول'),
                      ),
                    ),
                    TextButton(
                        onPressed: () => setState(() => register = !register),
                        child: Text(register ? 'لدي حساب' : 'إنشاء حساب جديد')),
                    if (!register)
                      TextButton(
                          onPressed: () async {
                            if (email.text.trim().isEmpty) return toast(context, 'اكتب الإيميل أولاً');
                            await FirebaseAuth.instance.sendPasswordResetEmail(email: email.text.trim());
                            if (mounted) toast(context, 'تم إرسال رابط استعادة كلمة المرور');
                          },
                          child: const Text('نسيت كلمة المرور؟')),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

// ---------------- Home ----------------
class HomePage extends StatefulWidget {
  final User user;
  const HomePage({super.key, required this.user});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  late final CollectionReference<Map<String, dynamic>> col = FirebaseFirestore
      .instance
      .collection('users')
      .doc(widget.user.uid)
      .collection('records');

  Future<void> exportFile(List<Rec> list) async {
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/travila_backup_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.json');
    await f.writeAsString(jsonEncode([
      for (final r in list)
        {...r.toMap(), 'date': r.date.toIso8601String(), 'id': r.id}
    ]));
    await Share.shareXFiles([XFile(f.path)], text: 'نسخة احتياطية - ترافيلا');
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: col.orderBy('date', descending: true).snapshots(includeMetadataChanges: true),
        builder: (c, s) {
          final list = s.data?.docs.map(Rec.fromDoc).toList() ?? [];
          final syncing = s.data?.metadata.hasPendingWrites ?? false;
          return Scaffold(
            appBar: AppBar(
              title: const Text('ترافيلا للسياحة والسفريات'),
              actions: [
                Icon(syncing ? Icons.cloud_upload : Icons.cloud_done,
                    color: syncing ? Colors.amber : Colors.white),
                IconButton(
                    tooltip: 'حفظ نسخة في الهاتف',
                    icon: const Icon(Icons.save_alt),
                    onPressed: () => exportFile(list)),
                IconButton(
                    tooltip: 'خروج',
                    icon: const Icon(Icons.logout),
                    onPressed: () => FirebaseAuth.instance.signOut()),
              ],
            ),
            drawer: Drawer(
              child: ListView(padding: EdgeInsets.zero, children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(16, 40, 16, 12),
                  child: Column(children: [
                    Image.asset('assets/logo.png', width: 200),
                    const SizedBox(height: 6),
                    Text(widget.user.email ?? '', style: const TextStyle(color: teal, fontWeight: FontWeight.bold)),
                  ]),
                ),
                const Divider(height: 1),
                ListTile(leading: const Icon(Icons.save_alt, color: teal), title: const Text('حفظ نسخة في الهاتف'), onTap: () { Navigator.pop(context); exportFile(list); }),
                ListTile(leading: const Icon(Icons.logout, color: pink), title: const Text('تسجيل الخروج'), onTap: () => FirebaseAuth.instance.signOut()),
                const ListTile(leading: Icon(Icons.phone, color: orange), title: Text('772866289')),
              ]),
            ),
            body: tab == 0 ? RecordsTab(list: list, col: col) : ReportsTab(list: list),
            floatingActionButton: tab == 0
                ? FloatingActionButton.extended(
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة'),
                    onPressed: () => showForm(context, col, null))
                : null,
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.people), label: 'السجلات'),
                NavigationDestination(icon: Icon(Icons.bar_chart), label: 'التقارير'),
              ],
            ),
          );
        },
      );
}

// ---------------- Records ----------------
class RecordsTab extends StatefulWidget {
  final List<Rec> list;
  final CollectionReference<Map<String, dynamic>> col;
  const RecordsTab({super.key, required this.list, required this.col});
  @override
  State<RecordsTab> createState() => _RecordsTabState();
}

class _RecordsTabState extends State<RecordsTab> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final items = widget.list
        .where((r) => r.name.contains(q) || r.phone.contains(q))
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
            onChanged: (v) => setState(() => q = v),
            decoration: const InputDecoration(
                hintText: 'بحث بالاسم أو الرقم', prefixIcon: Icon(Icons.search), filled: true, fillColor: Colors.white)),
      ),
      Expanded(
        child: items.isEmpty
            ? const Center(child: Text('لا توجد سجلات'))
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: items.length,
                itemBuilder: (c, i) {
                  final r = items[i];
                  final col = typeColor(r.type);
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: col, width: 1.5)),
                    child: ListTile(
                      onTap: () => showForm(context, widget.col, r),
                      leading: CircleAvatar(
                          backgroundColor: col,
                          child: Text(r.name.isEmpty ? '?' : r.name[0],
                              style: const TextStyle(color: Colors.white))),
                      title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${r.phone}\n${dateFmt.format(r.date)}  •  ${typeName(r.type)}'),
                      isThreeLine: true,
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('${numFmt.format(r.amount)} ${currencyName(r.currency)}',
                            style: TextStyle(color: col, fontWeight: FontWeight.bold)),
                        if (r.pending) const Icon(Icons.sync, size: 16, color: Colors.grey),
                      ]),
                      onLongPress: () => rowMenu(context, r),
                    ),
                  );
                }),
      ),
    ]);
  }

  void rowMenu(BuildContext context, Rec r) => showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.print, color: teal),
                  title: const Text('طباعة PDF'),
                  onTap: () async {
                    Navigator.pop(context);
                    PdfService.print(await PdfService.receipt(r));
                  }),
              ListTile(
                  leading: const Icon(Icons.send, color: green),
                  title: const Text('إرسال PDF للزبون (واتساب وغيره)'),
                  onTap: () {
                    Navigator.pop(context);
                    sendPdf(r);
                  }),
              ListTile(
                  leading: const Icon(Icons.chat, color: green),
                  title: const Text('فتح محادثة واتساب مع الزبون'),
                  onTap: () {
                    Navigator.pop(context);
                    openWhatsApp(r);
                  }),
              ListTile(
                  leading: const Icon(Icons.save_alt, color: purple),
                  title: const Text('حفظ PDF في الهاتف'),
                  onTap: () async {
                    Navigator.pop(context);
                    PdfService.share(await PdfService.receipt(r), '${r.name}.pdf');
                  }),
              ListTile(
                  leading: const Icon(Icons.delete, color: pink),
                  title: const Text('حذف'),
                  onTap: () {
                    Navigator.pop(context);
                    widget.col.doc(r.id).delete(); // بدون await ليعمل أوفلاين
                  }),
            ]),
          ));
}

Future<void> showForm(BuildContext context,
    CollectionReference<Map<String, dynamic>> col, Rec? r) async {
  final name = TextEditingController(text: r?.name);
  final phone = TextEditingController(text: r?.phone);
  final amount = TextEditingController(text: r == null ? '' : r.amount.toString());
  final details = TextEditingController(text: r?.details);
  var cur = r?.currency ?? 'YER';
  var type = r?.type ?? 'paid';
  var date = r?.date ?? DateTime.now();
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(r == null ? 'إضافة سجل' : 'تعديل السجل',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: purple)),
            const SizedBox(height: 12),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
            const SizedBox(height: 10),
            TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'رقم الهاتف')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  flex: 2,
                  child: TextField(
                      controller: amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'المبلغ المدفوع'))),
              const SizedBox(width: 10),
              Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                      value: cur,
                      decoration: const InputDecoration(labelText: 'العملة'),
                      items: [
                        for (final e in currencies.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value))
                      ],
                      onChanged: (v) => set(() => cur = v!))),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final e in types.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: type == e.key,
                  selectedColor: typeColor(e.key).withOpacity(0.25),
                  onSelected: (_) => set(() => type = e.key),
                )
            ]),
            const SizedBox(height: 10),
            TextField(
                controller: details,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'التفاصيل')),
            ListTile(
              leading: const Icon(Icons.calendar_today, color: orange),
              title: Text('التاريخ: ${dateFmt.format(date)}'),
              onTap: () async {
                final d = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(2015),
                    lastDate: DateTime(2100));
                if (d != null) set(() => date = d);
              },
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: teal, padding: const EdgeInsets.all(14)),
                icon: const Icon(Icons.check),
                label: const Text('حفظ'),
                onPressed: () {
                  if (name.text.trim().isEmpty) return toast(ctx, 'الاسم مطلوب');
                  final rec = Rec(r?.id ?? '', name.text.trim(), phone.text.trim(), cur,
                      details.text.trim(), double.tryParse(amount.text.trim()) ?? 0, date, type, false);
                  // بدون await: الكتابة تُحفظ محلياً فوراً وتُرفع للسحابة عند توفر الإنترنت
                  if (r == null) {
                    col.add(rec.toMap());
                  } else {
                    col.doc(r.id).set(rec.toMap());
                  }
                  Navigator.pop(ctx);
                },
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

// ---------------- Reports ----------------
class ReportsTab extends StatefulWidget {
  final List<Rec> list;
  const ReportsTab({super.key, required this.list});
  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  bool monthly = true;
  int year = DateTime.now().year, month = DateTime.now().month;
  @override
  Widget build(BuildContext context) {
    final items = widget.list
        .where((r) => r.date.year == year && (!monthly || r.date.month == month))
        .toList();
    final totals = sums(items);
    final title = monthly ? 'تقرير شهر $month / $year' : 'التقرير السنوي $year';
    return ListView(padding: const EdgeInsets.all(14), children: [
      SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('شهري')),
            ButtonSegment(value: false, label: Text('سنوي')),
          ],
          selected: {monthly},
          onSelectionChanged: (v) => setState(() => monthly = v.first)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
            child: DropdownButtonFormField<int>(
                value: year,
                decoration: const InputDecoration(labelText: 'السنة'),
                items: [for (var y = 2020; y <= DateTime.now().year + 1; y++) DropdownMenuItem(value: y, child: Text('$y'))],
                onChanged: (v) => setState(() => year = v!))),
        if (monthly) ...[
          const SizedBox(width: 10),
          Expanded(
              child: DropdownButtonFormField<int>(
                  value: month,
                  decoration: const InputDecoration(labelText: 'الشهر'),
                  items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text('$m'))],
                  onChanged: (v) => setState(() => month = v!))),
        ],
      ]),
      const SizedBox(height: 14),
      Card(
        color: purple,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('عدد السجلات: ${items.length}', style: const TextStyle(color: Colors.white70)),
            const Divider(color: Colors.white54),
            if (totals.isEmpty) const Text('لا توجد بيانات', style: TextStyle(color: Colors.white)),
            for (final e in totals.entries) ...[
              Text(currencyName(e.key), style: const TextStyle(color: Colors.amber, fontSize: 16, fontWeight: FontWeight.bold)),
              for (final t in e.value.entries)
                Text('${typeName(t.key)}: ${numFmt.format(t.value)}', style: const TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 6),
            ],
          ]),
        ),
      ),
      Row(children: [
        Expanded(
            child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: teal),
                icon: const Icon(Icons.print),
                label: const Text('طباعة'),
                onPressed: items.isEmpty ? null : () async => PdfService.print(await PdfService.report(title, items)))),
        const SizedBox(width: 10),
        Expanded(
            child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: orange),
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('حفظ PDF'),
                onPressed: items.isEmpty ? null : () async => PdfService.share(await PdfService.report(title, items), 'travila_report.pdf'))),
      ]),
    ]);
  }
}

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart' as intl;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RadioMaintenanceApp());
}

class RadioMaintenanceApp extends StatelessWidget {
  const RadioMaintenanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مركز صيانة القبضات اللاسلكية',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        fontFamily: 'sans-serif',
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: MaintenanceHomeScreen(),
      ),
    );
  }
}

class DBHelper {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  static Future<Database> _initDB() async {
    String path = p.join(await getDatabasesPath(), 'radio_maintenance.db');
    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE repairs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            serial_number TEXT,
            device_type TEXT,
            fault_type TEXT,
            inspections TEXT,
            replaced_parts TEXT,
            cost REAL,
            technician_name TEXT,
            dept_head_name TEXT,
            status TEXT,
            date TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT
          )
        ''');
        await db.insert('settings', {'key': 'dept_head', 'value': ''},
            conflictAlgorithm: ConflictAlgorithm.ignore);
        await db.insert('settings', {'key': 'default_tech', 'value': ''},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      },
    );
  }
}

class MaintenanceHomeScreen extends StatefulWidget {
  const MaintenanceHomeScreen({super.key});

  @override
  State<MaintenanceHomeScreen> createState() => _MaintenanceHomeScreenState();
}

class _MaintenanceHomeScreenState extends State<MaintenanceHomeScreen> {
  List<Map<String, dynamic>> _repairs = [];
  String _searchQuery = '';
  String _defaultDeptHead = '';
  String _defaultTech = '';

  @override
  void initState() {
    super.initState();
    _refreshData();
  }

  Future<void> _refreshData() async {
    final db = await DBHelper.database;
    final list = await db.query('repairs', orderBy: 'id DESC');
    final settings = await db.query('settings');

    String head = '';
    String tech = '';
    for (var s in settings) {
      if (s['key'] == 'dept_head') head = s['value'].toString();
      if (s['key'] == 'default_tech') tech = s['value'].toString();
    }

    setState(() {
      _repairs = list;
      _defaultDeptHead = head;
      _defaultTech = tech;
    });
  }
  Future<String?> _scanBarcode() async {
    String? scannedCode;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('مسح السيريال بالكاميرا'),
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
            ),
            body: MobileScanner(
              onDetect: (capture) {
                final List<Barcode> barcodes = capture.barcodes;
                if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
                  scannedCode = barcodes.first.rawValue!;
                  Navigator.pop(ctx);
                }
              },
            ),
          ),
        ),
      ),
    );
    return scannedCode;
  }

  Future<void> _exportToExcelCSV({Map<String, dynamic>? singleRecord}) async {
    final dir = await getTemporaryDirectory();
    final dateStr = intl.DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final fileName = singleRecord != null
        ? 'repair_${singleRecord['serial_number']}_$dateStr.csv'
        : 'all_repairs_report_$dateStr.csv';
    final file = File('${dir.path}/$fileName');

    StringBuffer csv = StringBuffer();
    csv.write('\uFEFF');

    csv.writeln('تقرير صيانة القبضات اللاسلكية وملحقاتها');
    csv.writeln(
        'تاريخ استخراج التقرير:,${intl.DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}');
    csv.writeln('');
    csv.writeln(
        'رقم البطاقة,الرقم التسلسلي (Serial),نوع الجهاز / الملحق,نوع العطل,الفحوصات المجراة,القطع الموضوعة,الكلفة,الحالة,اسم الفني,تاريخ الصيانة');

    final recordsToExport = singleRecord != null ? [singleRecord] : _repairs;
    double totalCost = 0.0;

    for (var r in recordsToExport) {
      double cost = (r['cost'] as num).toDouble();
      totalCost += cost;
      csv.writeln(
          '${r['id']},"${r['serial_number']}","${r['device_type']}","${r['fault_type']}","${r['inspections']}","${r['replaced_parts']}",${cost.toStringAsFixed(2)},"${r['status']}","${r['technician_name']}","${r['date']}"');
    }

    csv.writeln('');
    csv.writeln(',,,,,إجمالي الكلفة:,${totalCost.toStringAsFixed(2)}');
    csv.writeln('');

    String headName = singleRecord != null &&
            (singleRecord['dept_head_name'] ?? '').toString().isNotEmpty
        ? singleRecord['dept_head_name']
        : (_defaultDeptHead.isNotEmpty
            ? _defaultDeptHead
            : '....................');

    String techName = singleRecord != null &&
            (singleRecord['technician_name'] ?? '').toString().isNotEmpty
        ? singleRecord['technician_name']
        : (_defaultTech.isNotEmpty ? _defaultTech : '....................');

    csv.writeln('اسم الفني المنفذ:,"$techName",,,,اسم رئيس القسم:,"$headName"');
    csv.writeln(
        'التوقيع: ...................., ,,,,التوقيع والختم: ....................');

    await file.writeAsString(csv.toString());
    await Share.shareXFiles([XFile(file.path)],
        text: 'تقرير صيانة القبضات اللاسلكية (Excel)');
  }

  void _showSettingsDialog() {
    final headCtrl = TextEditingController(text: _defaultDeptHead);
    final techCtrl = TextEditingController(text: _defaultTech);

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إعدادات المركز الافتراضية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: headCtrl,
                decoration: const InputDecoration(
                    labelText: 'اسم رئيس القسم (يظهر أسفل التقرير)'),
              ),
              TextField(
                controller: techCtrl,
                decoration: const InputDecoration(
                    labelText: 'اسم الفني الافتراضي'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                final db = await DBHelper.database;
                await db.insert('settings',
                    {'key': 'dept_head', 'value': headCtrl.text},
                    conflictAlgorithm: ConflictAlgorithm.replace);
                await db.insert('settings',
                    {'key': 'default_tech', 'value': techCtrl.text},
                    conflictAlgorithm: ConflictAlgorithm.replace);
                if (mounted) Navigator.pop(ctx);
                _refreshData();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
  void _showRepairDialog([Map<String, dynamic>? repair]) {
    final serialCtrl =
        TextEditingController(text: repair?['serial_number'] ?? '');
    final deviceCtrl =
        TextEditingController(text: repair?['device_type'] ?? 'قبضة لاسلكية');
    final faultCtrl = TextEditingController(text: repair?['fault_type'] ?? '');
    final inspectCtrl =
        TextEditingController(text: repair?['inspections'] ?? '');
    final partsCtrl =
        TextEditingController(text: repair?['replaced_parts'] ?? '');
    final costCtrl = TextEditingController(
        text: repair != null ? repair['cost'].toString() : '');
    final techCtrl = TextEditingController(
        text: repair?['technician_name'] ?? _defaultTech);
    final headCtrl = TextEditingController(
        text: repair?['dept_head_name'] ?? _defaultDeptHead);
    String status = repair?['status'] ?? 'قيد الصيانة';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
                repair == null ? 'بطاقة صيانة جديدة' : 'تعديل بطاقة الصيانة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: serialCtrl,
                          decoration: const InputDecoration(
                              labelText: 'الرقم التسلسلي (Serial)'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.qr_code_scanner,
                            color: Colors.indigo, size: 32),
                        tooltip: 'مسح بالكاميرا',
                        onPressed: () async {
                          final code = await _scanBarcode();
                          if (code != null) {
                            setDialogState(() => serialCtrl.text = code);
                          }
                        },
                      ),
                    ],
                  ),
                  TextField(
                    controller: deviceCtrl,
                    decoration: const InputDecoration(
                        labelText: 'نوع الجهاز / الملحق (قبضة، بطارية، شاحن...)'),
                  ),
                  TextField(
                    controller: faultCtrl,
                    decoration: const InputDecoration(labelText: 'نوع العطل'),
                  ),
                  TextField(
                    controller: inspectCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'الفحوصات المجراة'),
                  ),
                  TextField(
                    controller: partsCtrl,
                    decoration:
                        const InputDecoration(labelText: 'القطع الموضوعة'),
                  ),
                  TextField(
                    controller: costCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'الكلفة'),
                  ),
                  DropdownButtonFormField<String>(
                    value: status,
                    items: const [
                      DropdownMenuItem(
                          value: 'قيد الصيانة', child: Text('قيد الصيانة')),
                      DropdownMenuItem(
                          value: 'جاهز للتسليم', child: Text('جاهز للتسليم')),
                      DropdownMenuItem(
                          value: 'تم التسليم', child: Text('تم التسليم')),
                      DropdownMenuItem(
                          value: 'لا يصلح', child: Text('لا يصلح')),
                    ],
                    onChanged: (val) =>
                        setDialogState(() => status = val ?? 'قيد الصيانة'),
                    decoration: const InputDecoration(labelText: 'حالة الجهاز'),
                  ),
                  TextField(
                    controller: techCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الفني'),
                  ),
                  TextField(
                    controller: headCtrl,
                    decoration:
                        const InputDecoration(labelText: 'اسم رئيس القسم'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () async {
                  if (serialCtrl.text.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('يرجى إدخال أو مسح الرقم التسلسلي!')),
                    );
                    return;
                  }
                  final db = await DBHelper.database;
                  final data = {
                    'serial_number': serialCtrl.text,
                    'device_type': deviceCtrl.text,
                    'fault_type': faultCtrl.text,
                    'inspections': inspectCtrl.text,
                    'replaced_parts': partsCtrl.text,
                    'cost': double.tryParse(costCtrl.text) ?? 0.0,
                    'technician_name': techCtrl.text,
                    'dept_head_name': headCtrl.text,
                    'status': status,
                    'date': repair != null
                        ? repair['date']
                        : intl.DateFormat('yyyy-MM-dd HH:mm')
                            .format(DateTime.now()),
                  };
                  if (repair == null) {
                    await db.insert('repairs', data);
                  } else {
                    await db.update('repairs', data,
                        where: 'id = ?', whereArgs: [repair['id']]);
                  }
                  if (mounted) Navigator.pop(ctx);
                  _refreshData();
                },
                child: const Text('حفظ البطاقة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _repairs.where((r) {
      final q = _searchQuery.toLowerCase();
      return r['serial_number'].toString().toLowerCase().contains(q) ||
          r['device_type'].toString().toLowerCase().contains(q) ||
          r['fault_type'].toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('مركز صيانة القبضات اللاسلكية'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.table_view),
            tooltip: 'تصدير الكل إلى Excel',
            onPressed: () => _exportToExcelCSV(),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'اسم رئيس القسم والفني',
            onPressed: _showSettingsDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: TextEditingController.fromValue(
                      TextEditingValue(
                        text: _searchQuery,
                        selection: TextSelection.collapsed(
                            offset: _searchQuery.length),
                      ),
                    ),
                    decoration: const InputDecoration(
                      labelText: 'بحث بالسيريال أو النوع أو العطل...',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  icon: const Icon(Icons.qr_code_scanner),
                  tooltip: 'بحث بالباركود',
                  onPressed: () async {
                    final code = await _scanBarcode();
                    if (code != null) {
                      setState(() => _searchQuery = code);
                    }
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('لا توجد بطاقات صيانة مسجلة'))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final r = filtered[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: ExpansionTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.indigo.shade50,
                            child: const Icon(Icons.settings_input_antenna,
                                color: Colors.indigo),
                          ),
                          title: Text(
                            '${r['device_type']} | S/N: ${r['serial_number']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          subtitle: Text(
                            'العطل: ${r['fault_type']}  •  الحالة: ${r['status']}\nالكلفة: ${r['cost']}  |  📅 ${r['date']}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('🔍 الفحوصات المجراة: ${r['inspections']}'),
                                  Text('🔧 القطع الموضوعة: ${r['replaced_parts']}'),
                                  Text('👨‍🔧 الفني: ${r['technician_name']}'),
                                  Text(
                                      '👔 رئيس القسم: ${(r['dept_head_name'] ?? '').toString().isNotEmpty ? r['dept_head_name'] : _defaultDeptHead}'),
                                  const Divider(),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      TextButton.icon(
                                        icon: const Icon(Icons.share,
                                            color: Colors.green),
                                        label: const Text('تصدير Excel'),
                                        onPressed: () =>
                                            _exportToExcelCSV(singleRecord: r),
                                      ),
                                      TextButton.icon(
                                        icon: const Icon(Icons.edit,
                                            color: Colors.blue),
                                        label: const Text('تعديل'),
                                        onPressed: () => _showRepairDialog(r),
                                      ),
                                      TextButton.icon(
                                        icon: const Icon(Icons.delete,
                                            color: Colors.red),
                                        label: const Text('حذف'),
                                        onPressed: () async {
                                          final db = await DBHelper.database;
                                          await db.delete('repairs',
                                              where: 'id = ?',
                                              whereArgs: [r['id']]);
                                          _refreshData();
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showRepairDialog(),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('بطاقة صيانة'),
      ),
    );
  }
}

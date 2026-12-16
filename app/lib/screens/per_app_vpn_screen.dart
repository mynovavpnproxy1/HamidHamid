import 'dart:typed_data';

import 'package:flutter/material.dart';

class InstalledAppItem {
  const InstalledAppItem({
    required this.name,
    required this.packageName,
    this.iconBytes,
  });

  final String name;
  final String packageName;
  final Uint8List? iconBytes;
}

class PerAppVpnScreen extends StatefulWidget {
  const PerAppVpnScreen({
    super.key,
    required this.apps,
    required this.initialSelectedPackages,
  });

  final List<InstalledAppItem> apps;
  final Set<String> initialSelectedPackages;

  @override
  State<PerAppVpnScreen> createState() => _PerAppVpnScreenState();
}

class _PerAppVpnScreenState extends State<PerAppVpnScreen> {
  late Set<String> _selected;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = Set<String>.from(widget.initialSelectedPackages);
  }

  List<InstalledAppItem> get _filteredApps {
    if (_query.trim().isEmpty) return widget.apps;
    final q = _query.toLowerCase();
    return widget.apps
        .where(
          (app) =>
              app.name.toLowerCase().contains(q) ||
              app.packageName.toLowerCase().contains(q),
        )
        .toList();
  }

  void _toggleApp(String packageName, bool? checked) {
    setState(() {
      if (checked == true) {
        _selected.add(packageName);
      } else {
        _selected.remove(packageName);
      }
    });
  }

  void _saveAndClose() {
    Navigator.of(context).pop<List<String>>(_selected.toList());
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredApps;

    return Scaffold(
      backgroundColor: const Color(0xFF091321),
      appBar: AppBar(
        backgroundColor: const Color(0xFF091321),
        title: const Text('انتخاب برنامه‌های VPN'),
        actions: [
          TextButton(
            onPressed: () {
              setState(() {
                if (_selected.length == widget.apps.length) {
                  _selected.clear();
                } else {
                  _selected = widget.apps.map((e) => e.packageName).toSet();
                }
              });
            },
            child: Text(
              _selected.length == widget.apps.length ? 'لغو همه' : 'همه',
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'جستجوی برنامه...',
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search, color: Colors.white54),
                filled: true,
                fillColor: const Color(0xFF101A2B),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, index) {
                final app = items[index];
                final isChecked = _selected.contains(app.packageName);
                return CheckboxListTile(
                  value: isChecked,
                  onChanged: (val) => _toggleApp(app.packageName, val),
                  activeColor: const Color(0xFF3B82F6),
                  secondary: app.iconBytes != null
                      ? Image.memory(
                          app.iconBytes!,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                        )
                      : const Icon(Icons.android, color: Colors.white70),
                  title: Text(
                    app.name,
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    app.packageName,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _saveAndClose,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text('ذخیره (${_selected.length} برنامه)'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

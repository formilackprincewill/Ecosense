// lib/screens/data_export_screen.dart
import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DataExportScreen extends StatefulWidget {
  const DataExportScreen({super.key});

  @override
  State<DataExportScreen> createState() => _DataExportScreenState();
}

class _DataExportScreenState extends State<DataExportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _supabase = Supabase.instance.client;

  String _exportFormat = 'csv';
  DateTime? _startDate;
  DateTime? _endDate;
  final TextEditingController _limitController = TextEditingController();

  bool _isExporting = false;
  String? _statusMessage;
  bool _isError = false;
  static const int _maxLimit = 10000;

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  void _onReset() {
    setState(() {
      _exportFormat = 'csv';
      _startDate = null;
      _endDate = null;
      _limitController.clear();
      _statusMessage = null;
      _isError = false;
    });
  }

  Future<void> _selectDate(BuildContext context, bool isStartDate) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: (isStartDate ? _startDate : _endDate) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() {
        if (isStartDate) {
          _startDate = picked;
        } else {
          _endDate = picked;
        }
      });
    }
  }

  Future<void> _handleExportExecution() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_startDate != null &&
        _endDate != null &&
        _endDate!.isBefore(_startDate!)) {
      setState(() {
        _statusMessage = 'End date must be on or after the start date.';
        _isError = true;
      });
      return;
    }

    setState(() {
      _isExporting = true;
      _statusMessage = 'Querying environmental records...';
      _isError = false;
    });

    try {
      // Properly initialize and chain BOTH optional date bounds on one query
      dynamic query = _supabase.from('data_points').select();

      if (_startDate != null) {
        query = query.gte(
          'timestamp',
          _startDate!.toUtc().toIso8601String(),
        );
      }
      if (_endDate != null) {
        final endWindow = DateTime(
          _endDate!.year,
          _endDate!.month,
          _endDate!.day,
          23,
          59,
          59,
        );
        query = query.lte(
          'timestamp',
          endWindow.toUtc().toIso8601String(),
        );
      }

      int parsedLimit = _maxLimit;
      if (_limitController.text.trim().isNotEmpty) {
        parsedLimit = int.parse(_limitController.text.trim());
      }

      final List<dynamic> data = await query
          .order('timestamp', ascending: false)
          .limit(parsedLimit);

      if (data.isEmpty) {
        throw Exception(
          'No environmental recordings found matching those filter conditions.',
        );
      }

      if (!mounted) return;
      setState(() {
        _statusMessage = 'Formatting ${data.length} records...';
      });

      final String formattedPayload;
      final String fileExtension;

      if (_exportFormat == 'json') {
        formattedPayload = const JsonEncoder.withIndent('  ').convert(data);
        fileExtension = 'json';
      } else {
        final firstRow = Map<String, dynamic>.from(data.first as Map);
        final headers = firstRow.keys.toList();
        final List<List<dynamic>> csvRows = [
          headers,
          ...data.map((row) {
            final map = Map<String, dynamic>.from(row as Map);
            return headers.map((h) => map[h]).toList();
          }),
        ];
        formattedPayload = const CsvEncoder().convert(csvRows);
        fileExtension = 'csv';
      }

      final dateStamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final tempDirectory = await getTemporaryDirectory();
      final targetPath =
          '${tempDirectory.path}/ecosense_export_$dateStamp.$fileExtension';
      final fileNode = File(targetPath);
      await fileNode.writeAsString(formattedPayload);

      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _statusMessage =
            'Exported ${data.length} records to $fileExtension! Opening share sheet.';
        _isError = false;
      });

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(targetPath)],
          text: 'EcoSense Environmental Data Export (${data.length} records)',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _statusMessage = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateDisplayFormat = DateFormat('yyyy-MM-dd');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Export System Metrics'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Export Environmental Data',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Download crowdsourced environmental datasets as CSV or JSON for research and analysis.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),

              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      color: colors.primary,
                      child: Text(
                        'Export Parameters',
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          DropdownButtonFormField<String>(
                            initialValue: _exportFormat,
                            decoration: const InputDecoration(
                              labelText: 'Export Format',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'csv',
                                child: Text('CSV (Spreadsheet)'),
                              ),
                              DropdownMenuItem(
                                value: 'json',
                                child: Text('JSON (Structured)'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _exportFormat = val);
                              }
                            },
                          ),
                          const SizedBox(height: 16),

                          ListTile(
                            shape: RoundedRectangleBorder(
                              side: BorderSide(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: const Icon(Icons.calendar_today_outlined),
                            title: Text(
                              _startDate == null
                                  ? 'Start Date (Optional)'
                                  : 'From: ${dateDisplayFormat.format(_startDate!)}',
                            ),
                            trailing: _startDate != null
                                ? IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () =>
                                        setState(() => _startDate = null),
                                  )
                                : null,
                            onTap: () => _selectDate(context, true),
                          ),
                          const SizedBox(height: 12),

                          ListTile(
                            shape: RoundedRectangleBorder(
                              side: BorderSide(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: const Icon(Icons.event_outlined),
                            title: Text(
                              _endDate == null
                                  ? 'End Date (Optional)'
                                  : 'To: ${dateDisplayFormat.format(_endDate!)}',
                            ),
                            trailing: _endDate != null
                                ? IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () =>
                                        setState(() => _endDate = null),
                                  )
                                : null,
                            onTap: () => _selectDate(context, false),
                          ),
                          const SizedBox(height: 16),

                          TextFormField(
                            controller: _limitController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Max Records (Optional)',
                              hintText: 'Up to $_maxLimit records',
                              helperText: 'Leave blank to export up to $_maxLimit records.',
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) return null;
                              final parsed = int.tryParse(val.trim());
                              if (parsed == null) {
                                return 'Please enter a valid whole number';
                              }
                              if (parsed < 1) {
                                return 'Limit must be at least 1';
                              }
                              if (parsed > _maxLimit) {
                                return 'Maximum allowed limit is $_maxLimit';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isExporting ? null : _onReset,
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _isExporting ? null : _handleExportExecution,
                      icon: _isExporting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.file_download_rounded),
                      label: Text(_isExporting ? 'Exporting...' : 'Export Data'),
                    ),
                  ),
                ],
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _isError
                        ? colors.errorContainer
                        : Colors.green.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _isError
                          ? colors.onErrorContainer
                          : Colors.green.shade800,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

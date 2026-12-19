import 'package:flutter/material.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../models/app_user.dart';
import '../utils/format.dart';

/// The main details of an activity: date, RMU, crew and activity code.
/// With no [activity] it creates a new one; otherwise it edits that one.
/// Pops with the new or changed activity, or null if cancelled.
class ActivityDetailsPage extends StatefulWidget {
  const ActivityDetailsPage({super.key, required this.user, this.activity});

  final AppUser user;
  final Activity? activity;

  @override
  State<ActivityDetailsPage> createState() => _ActivityDetailsPageState();
}

class _ActivityDetailsPageState extends State<ActivityDetailsPage> {
  final _form = GlobalKey<FormState>();
  late final Activity? _old = widget.activity;
  late DateTime _date = _old?.date ?? malaysiaToday();
  late Rmu? _rmu = rmuByCode(_old?.rmuCode);
  late CodedItem? _activityCode =
      itemByCode(activityCodes, _old?.activityCode);
  late final _crew =
      TextEditingController(text: _old?.crewName ?? widget.user.name);

  bool get _isNew => _old == null;

  bool get _changed => _isNew
      ? true
      : _date != _old!.date ||
          _rmu?.code != _old.rmuCode ||
          _crew.text.trim() != _old.crewName ||
          _activityCode?.code != _old.activityCode;

  @override
  void dispose() {
    _crew.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = malaysiaToday();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: DateTime(today.year - 1, today.month, today.day),
      // Work is reported on or after the day it is done, never before.
      lastDate: today,
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final now = DateTime.now();
    final crew = _crew.text.trim();
    final result = _isNew
        ? Activity(
            id: newId(),
            userId: widget.user.id,
            createdAt: now,
            updatedAt: now,
            date: _date,
            rmuCode: _rmu!.code,
            rmuName: _rmu!.name,
            division: _rmu!.division,
            package: _rmu!.package,
            crewName: crew,
            activityCode: _activityCode!.code,
            activityDescription: _activityCode!.description,
          )
        : _old!.copyWith(
            updatedAt: now,
            date: _date,
            rmu: _rmu,
            crewName: crew,
            activity: _activityCode,
          );
    Navigator.pop(context, result);
  }

  Future<bool> _confirmDiscard() async {
    if (!_changed) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: Text(_isNew
            ? 'The new activity has not been created yet.'
            : 'Your changes to the details are not saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  Widget _readOnlyField(String label, String value) => InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          filled: true,
        ),
        child: Text(value.isEmpty ? '-' : value),
      );

  @override
  Widget build(BuildContext context) {
    // If the code lists changed since the activity was made, its old RMU or
    // activity is no longer in the list; say so instead of losing it.
    final lostRmu = !_isNew && _rmu == null && _old!.rmuCode.isNotEmpty;
    final lostActivity =
        !_isNew && _activityCode == null && _old!.activityCode.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New activity' : 'Edit details'),
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Reported at (work date)',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.calendar_today),
                    ),
                    child: Text(
                        '${formatDay(_date)}   ·   Week ${isoWeek(_date)}'),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<Rmu>(
                  initialValue: _rmu,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'RMU *',
                    border: const OutlineInputBorder(),
                    helperText: lostRmu
                        ? 'Was ${_old.rmuName} (${_old.rmuCode}), no '
                            'longer in the list. Choose again.'
                        : null,
                  ),
                  items: [
                    for (final rmu in rmus)
                      DropdownMenuItem(value: rmu, child: Text(rmu.label)),
                  ],
                  validator: (v) => v == null ? 'Choose the RMU' : null,
                  onChanged: (rmu) => setState(() => _rmu = rmu),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _readOnlyField('Code', _rmu?.code ?? '')),
                    const SizedBox(width: 12),
                    Expanded(
                        child:
                            _readOnlyField('Division', _rmu?.division ?? '')),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _crew,
                  decoration: const InputDecoration(
                    labelText: 'Crew name *',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                  maxLength: 100,
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return 'Enter the crew name';
                    // It becomes part of the reference number.
                    if (t.contains('/')) return 'Can\'t contain /';
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<CodedItem>(
                  initialValue: _activityCode,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Activity *',
                    border: const OutlineInputBorder(),
                    helperText: lostActivity
                        ? 'Was ${_old.activityLabel}, no longer in the '
                            'list. Choose again.'
                        : null,
                  ),
                  items: [
                    for (final item in activityCodes)
                      DropdownMenuItem(
                        value: item,
                        child: Text(item.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  validator: (v) => v == null ? 'Choose the activity' : null,
                  onChanged: (item) => setState(() => _activityCode = item),
                ),
                const SizedBox(height: 16),
                Text(
                  'SN and the full reference number are given by the server '
                  'when the report is sent.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _save,
                  icon: Icon(_isNew ? Icons.add : Icons.check),
                  label: Text(_isNew ? 'Create activity' : 'Save details'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

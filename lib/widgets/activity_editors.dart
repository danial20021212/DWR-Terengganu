import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/reference_data.dart';
import '../models/activity.dart';
import '../utils/format.dart';

/// What a row editor returns: the saved row, or a request to delete it.
/// Null from the editor means it was closed without changes.
class RowEdit<T> {
  const RowEdit.saved(T this.row) : deleted = false;
  const RowEdit.deleted()
      : row = null,
        deleted = true;

  final T? row;
  final bool deleted;
}

Future<RowEdit<T>?> _showEditor<T>(BuildContext context, Widget editor) {
  return showModalBottomSheet<RowEdit<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => Padding(
      // Keep the form above the keyboard.
      padding:
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: editor,
    ),
  );
}

/// [startActivity]: the activity a new row starts with (the last row's).
Future<RowEdit<AccomplishmentRow>?> showAccomplishmentEditor(
        BuildContext context,
        {AccomplishmentRow? row,
        String? startActivity}) =>
    _showEditor(context,
        _AccomplishmentEditor(row: row, startActivity: startActivity));

Future<RowEdit<ResourceRow>?> showResourceEditor(
        BuildContext context, ResourceKind kind,
        {ResourceRow? row}) =>
    _showEditor(context, _ResourceEditor(kind: kind, row: row));

// ===================== Shared bits =====================

final _decimal = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

/// Reads a number typed as 2.5 or 2,5. Null when empty.
double? _parse(String text) {
  final t = text.trim().replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}

String? _checkNumber(String? text, {bool required = false}) {
  final t = text?.trim() ?? '';
  if (t.isEmpty) return required ? 'Required' : null;
  final value = _parse(t);
  if (value == null) return 'Not a number';
  if (value < 0) return 'Must be 0 or more';
  return null;
}

class _EditorFrame extends StatelessWidget {
  const _EditorFrame({
    required this.title,
    required this.formKey,
    required this.children,
    required this.onSave,
    this.onDelete,
  });

  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          ...children,
          const SizedBox(height: 8),
          Row(
            children: [
              if (onDelete != null)
                TextButton.icon(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: onSave, child: const Text('Save')),
            ],
          ),
        ],
      ),
    );
  }
}

const _gap = SizedBox(height: 12, width: 12);

// ===================== Accomplishment =====================

class _AccomplishmentEditor extends StatefulWidget {
  const _AccomplishmentEditor({this.row, this.startActivity});
  final AccomplishmentRow? row;
  final String? startActivity;

  @override
  State<_AccomplishmentEditor> createState() => _AccomplishmentEditorState();
}

/// The size fields as typed: the length in km where the activity measures it
/// in km ([Formula.lengthInKm]), otherwise in metres. A row stores metres.
String _lengthText(double? metres, bool inKm) => inKm
    ? formatNumber(metres == null ? null : metres / 1000, decimals: 6)
    : formatNumber(metres);

class _AccomplishmentEditorState extends State<_AccomplishmentEditor> {
  final _form = GlobalKey<FormState>();
  late ActivityItem? _activity = itemByCode(
      activityCodes, widget.row?.activityCode ?? widget.startActivity);
  late final _route = TextEditingController(text: widget.row?.routeNo);
  late final _from = TextEditingController(text: widget.row?.chainageFrom);
  late final _to = TextEditingController(text: widget.row?.chainageTo);
  late final _length = TextEditingController(
      text: _lengthText(widget.row?.length, _formula.lengthInKm));
  late final _width =
      TextEditingController(text: formatNumber(widget.row?.width));
  late final _depth =
      TextEditingController(text: formatNumber(widget.row?.depth));
  late final _value =
      TextEditingController(text: formatNumber(widget.row?.productionValue));
  late final _remarks = TextEditingController(text: widget.row?.remarks);
  late String _siteRef = widget.row?.siteRef ?? '';
  late String _arrive = widget.row?.arrive ?? '';
  late String _depart = widget.row?.depart ?? '';

  /// Typed in until an activity is chosen.
  Formula get _formula => _activity?.formula ?? Formula.typed;

  /// The size fields this activity uses; none until one is chosen.
  List<Dimension> get _dimensions => _activity?.dimensions ?? const [];

  /// The unit goes with the activity and can't be changed.
  String get _unit => _activity?.unit ?? widget.row?.unit ?? '';

  /// The length field in metres, to the millimetre.
  double? get _lengthMetres {
    final length = _parse(_length.text);
    if (length == null || !_formula.lengthInKm) return length;
    return double.parse((length * 1000).toStringAsFixed(3));
  }

  double? _computed() => _formula.compute(
        length: _parse(_length.text),
        width: _parse(_width.text),
        depth: _parse(_depth.text),
      );

  @override
  void initState() {
    super.initState();
    // A worked-out value always matches the size, also on a row saved
    // before the value was locked.
    _sizeChanged();
  }

  void _activityChanged(ActivityItem? item) {
    final wasLocked = _formula.locked;
    final metres = _lengthMetres;
    setState(() {
      _activity = item;
      // Same length, shown in the new activity's unit (m or km).
      if (metres != null) _length.text = _lengthText(metres, _formula.lengthInKm);
      // A value worked out for another unit means nothing here.
      if (wasLocked && !_formula.locked) _value.clear();
    });
    _sizeChanged();
  }

  @override
  void dispose() {
    for (final c in [_route, _from, _to, _length, _width, _depth, _value,
        _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A locked production value follows the size: worked out when the sizes
  /// it needs are there, empty when they aren't.
  void _sizeChanged() {
    if (_formula.locked) _value.text = formatNumber(_computed());
  }

  Future<void> _pickTime(bool arrive) async {
    final current = arrive ? _arrive : _depart;
    final parts = current.split(':');
    final initial = parts.length == 2
        ? TimeOfDay(
            hour: int.tryParse(parts[0]) ?? 8,
            minute: int.tryParse(parts[1]) ?? 0)
        : TimeOfDay(hour: arrive ? 8 : 12, minute: 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      final text = formatTimeOfDay(picked.hour, picked.minute);
      if (arrive) {
        _arrive = text;
      } else {
        _depart = text;
      }
    });
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      RowEdit.saved(AccomplishmentRow(
        id: widget.row?.id ?? newId(),
        activityCode: _activity!.code,
        activityDescription: _activity!.description,
        routeNo: _route.text.trim(),
        chainageFrom: _from.text.trim(),
        chainageTo: _to.text.trim(),
        siteRef: _siteRef,
        arrive: _arrive,
        depart: _depart,
        // Sizes this activity doesn't use are not kept.
        length: _dimensions.contains(Dimension.length) ? _lengthMetres : null,
        width: _dimensions.contains(Dimension.width)
            ? _parse(_width.text)
            : null,
        depth: _dimensions.contains(Dimension.depth)
            ? _parse(_depth.text)
            : null,
        productionValue:
            _formula.locked ? _computed() : _parse(_value.text),
        unit: _unit,
        remarks: _remarks.text.trim(),
      )),
    );
  }

  Widget _number(TextEditingController controller, String label,
      {String? suffix,
      bool required = false,
      FormFieldValidator<String>? validator,
      ValueChanged<String>? onChanged}) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [_decimal],
      validator: validator ?? (v) => _checkNumber(v, required: required),
      onChanged: onChanged,
    );
  }

  /// One size field: required when the value is worked out from it. 3015
  /// needs the length or the width, so the length field asks for one of them.
  Widget _sizeField(Dimension dimension) {
    final (controller, label) = switch (dimension) {
      Dimension.length => (_length, 'Length'),
      Dimension.width => (_width, 'Width'),
      Dimension.depth => (_depth, 'Depth'),
    };
    final eitherOne = _formula == Formula.lengthOrWidthM;
    final required = _formula.inputs.contains(dimension) && !eitherOne;
    return _number(
      controller,
      label,
      suffix: dimension == Dimension.length && _formula.lengthInKm ? 'km' : 'm',
      required: required,
      validator: eitherOne && dimension == Dimension.length
          ? (v) => _length.text.trim().isEmpty && _width.text.trim().isEmpty
              ? 'Length or width'
              : _checkNumber(v)
          : null,
      onChanged: (_) => _sizeChanged(),
    );
  }

  /// Under the size fields: what is optional and why.
  String? _sizeNote() {
    final extras = [
      for (final d in _dimensions)
        if (!_formula.inputs.contains(d)) d.name,
    ];
    final notes = [
      if (_formula == Formula.lengthOrWidthM) 'Fill in the length or the width.',
      if (extras.isNotEmpty)
        '${_capitalised(extras.join(' and '))} '
            '${extras.length == 1 ? 'is' : 'are'} optional and '
            "doesn't change the production value.",
    ];
    return notes.isEmpty ? null : notes.join(' ');
  }

  static String _capitalised(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  Widget _timeButton(String label, String value, bool arrive) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: () => _pickTime(arrive),
        icon: const Icon(Icons.schedule),
        label: Text(value.isEmpty ? label : '$label $value'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _EditorFrame(
      title: widget.row == null ? 'Add accomplishment' : 'Edit accomplishment',
      formKey: _form,
      onSave: _save,
      onDelete: widget.row == null
          ? null
          : () => Navigator.pop(context, const RowEdit<AccomplishmentRow>.deleted()),
      children: [
        DropdownButtonFormField<ActivityItem>(
          initialValue: _activity,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Activity *',
            border: const OutlineInputBorder(),
            // A code that is no longer in the list is shown, not lost.
            helperText: _activity == null &&
                    (widget.row?.activityCode ?? '').isNotEmpty
                ? 'Was ${widget.row!.activityLabel}, no longer in the list. '
                    'Choose again.'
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
          onChanged: _activityChanged,
        ),
        _gap,
        TextFormField(
          controller: _route,
          decoration: const InputDecoration(
            labelText: 'Route No *',
            hintText: 'e.g. Q1289',
            border: OutlineInputBorder(),
          ),
          textCapitalization: TextCapitalization.characters,
          validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
        ),
        _gap,
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _from,
                decoration: const InputDecoration(
                  labelText: 'Chainage from',
                  hintText: '0+200',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            _gap,
            Expanded(
              child: TextFormField(
                controller: _to,
                decoration: const InputDecoration(
                  labelText: 'Chainage to',
                  hintText: '0+300',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        _gap,
        Text('Site ref', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'L', label: Text('L')),
            ButtonSegment(value: 'R', label: Text('R')),
            ButtonSegment(value: 'L/R', label: Text('L/R')),
          ],
          selected: {if (_siteRef.isNotEmpty) _siteRef},
          emptySelectionAllowed: true,
          onSelectionChanged: (s) =>
              setState(() => _siteRef = s.isEmpty ? '' : s.first),
        ),
        _gap,
        Row(
          children: [
            _timeButton('Arrive', _arrive, true),
            _gap,
            _timeButton('Depart', _depart, false),
          ],
        ),
        // Only the sizes this activity uses: none for a counted or typed one.
        if (_dimensions.isNotEmpty) ...[
          _gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, dimension) in _dimensions.indexed) ...[
                if (i > 0) _gap,
                Expanded(child: _sizeField(dimension)),
              ],
            ],
          ),
          if (_sizeNote() case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(note, style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
        _gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              // Locked when worked out from the size: it can't be typed over.
              child: _formula.locked
                  ? TextFormField(
                      key: const ValueKey('productionValue'),
                      controller: _value,
                      readOnly: true,
                      decoration: const InputDecoration(
                        labelText: 'Production value',
                        border: OutlineInputBorder(),
                        filled: true,
                        suffixIcon: Icon(Icons.lock_outline),
                        hintText: 'From the size',
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('productionValue'),
                      child: _number(_value, 'Production value',
                          required: true),
                    ),
            ),
            _gap,
            Expanded(
              flex: 2,
              child: InputDecorator(
                key: const ValueKey('unit'),
                decoration: const InputDecoration(
                  labelText: 'Unit',
                  border: OutlineInputBorder(),
                ),
                child: Text(
                  _activity == null ? '-' : (_unit.isEmpty ? 'None' : _unit),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            switch (_activity) {
              null => 'Choose the activity first.',
              final a when a.formula.locked =>
                'Worked out from ${a.formula.text}.',
              _ => 'Type in the value.',
            },
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        _gap,
        TextFormField(
          controller: _remarks,
          decoration: const InputDecoration(
            labelText: 'Remarks',
            border: OutlineInputBorder(),
          ),
          minLines: 1,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    );
  }
}

// ===================== Labour, equipment, material =====================

const _otherCode = '__other__';

class _ResourceEditor extends StatefulWidget {
  const _ResourceEditor({required this.kind, this.row});
  final ResourceKind kind;
  final ResourceRow? row;

  @override
  State<_ResourceEditor> createState() => _ResourceEditorState();
}

class _ResourceEditorState extends State<_ResourceEditor> {
  final _form = GlobalKey<FormState>();
  late final ResourceRow? _row = widget.row;
  late String? _choice = _row == null
      ? null
      : (itemByCode(widget.kind.codes, _row.code) == null
          ? _otherCode
          : _row.code);
  late final _code = TextEditingController(text: _row?.code);
  late final _description = TextEditingController(text: _row?.description);
  late final _quantity =
      TextEditingController(text: formatNumber(_row?.quantity));
  late final _unit = TextEditingController(text: _row?.unit);
  late final _remarks = TextEditingController(text: _row?.remarks);

  bool get _other => _choice == _otherCode;

  @override
  void dispose() {
    for (final c in [_code, _description, _quantity, _unit, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  void _choose(String? choice) {
    setState(() {
      _choice = choice;
      final item = itemByCode(widget.kind.codes, choice);
      if (item != null) _unit.text = item.unit;
      if (choice == _otherCode) {
        _code.clear();
        _description.clear();
      }
    });
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final item = itemByCode(widget.kind.codes, _choice);
    Navigator.pop(
      context,
      RowEdit.saved(ResourceRow(
        id: _row?.id ?? newId(),
        code: item?.code ?? _code.text.trim(),
        description: item?.description ?? _description.text.trim(),
        quantity: _parse(_quantity.text)!,
        unit: _unit.text.trim(),
        remarks: _remarks.text.trim(),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final showUnit = kind.hasUnit || _other;
    return _EditorFrame(
      title: '${_row == null ? 'Add' : 'Edit'} ${kind.label.toLowerCase()}',
      formKey: _form,
      onSave: _save,
      onDelete: _row == null
          ? null
          : () => Navigator.pop(context, const RowEdit<ResourceRow>.deleted()),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _choice,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: '${kind.label} code *',
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final item in kind.codes)
              DropdownMenuItem(
                value: item.code,
                child: Text(item.label, overflow: TextOverflow.ellipsis),
              ),
            const DropdownMenuItem(
              value: _otherCode,
              child: Text('Other (type it in)'),
            ),
          ],
          validator: (v) => v == null ? 'Choose one' : null,
          onChanged: _choose,
        ),
        if (_other) ...[
          _gap,
          TextFormField(
            controller: _code,
            decoration: const InputDecoration(
              labelText: 'Code',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.characters,
          ),
          _gap,
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(
              labelText: 'Description *',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.sentences,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
          ),
        ],
        _gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: TextFormField(
                controller: _quantity,
                decoration: InputDecoration(
                  labelText: 'Quantity *',
                  // Labour and equipment units come with the code.
                  suffixText: showUnit ? null : _unit.text,
                  border: const OutlineInputBorder(),
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimal],
                validator: (v) {
                  final error = _checkNumber(v, required: true);
                  if (error != null) return error;
                  return _parse(v!)! == 0 ? 'Must be more than 0' : null;
                },
              ),
            ),
            if (showUnit) ...[
              _gap,
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: _unit,
                  decoration: const InputDecoration(
                    labelText: 'Unit',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ],
        ),
        _gap,
        TextFormField(
          controller: _remarks,
          decoration: const InputDecoration(
            labelText: 'Remarks',
            border: OutlineInputBorder(),
          ),
          minLines: 1,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    );
  }
}

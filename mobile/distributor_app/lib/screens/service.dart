import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'warranty.dart';

const _issues = {
  'inverter_not_working': 'Inverter not working',
  'inverter_error_code': 'Error code on the display',
  'inverter_power_or_charging': 'Power output or charging issue',
  'battery_not_charging': 'Battery not charging',
  'battery_low_backup': 'Low backup',
  'battery_discharge_or_not_working': 'Battery discharging / not working',
  'other_inverter_battery': 'Other inverter / battery issue',
};

(String, Color) _complaintStatus(Object? status) => switch (status) {
      'open' || 'pending' => ('Raised', Palette.amber),
      'assigned' => ('Agent assigned', Palette.blue),
      'in_progress' => ('Agent on the job', Palette.blue),
      'resolved' => ('Resolved', Palette.green),
      'closed' => ('Closed', Palette.green),
      'reopened' => ('Reopened', Palette.red),
      'cancelled' => ('Cancelled', Palette.muted),
      _ => (words(status), Palette.muted),
    };

/// Where a request stands, as a short row of dots: Raised, Field agent, Resolved, Closed.
int _step(Object? status) => switch (status) {
      'open' || 'pending' || 'reopened' => 0,
      'assigned' => 1,
      'in_progress' => 2,
      'resolved' => 3,
      'closed' => 4,
      _ => 0,
    };

/// Service requests for the distributor's customers: the ones raised so far, and a way to raise a new one.
class ServiceScreen extends StatefulWidget {
  const ServiceScreen({super.key, required this.api, this.assign = false});

  final Api api;

  /// Lets the distributor assign a field agent. See `assign_flag.dart`.
  final bool assign;

  @override
  State<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends State<ServiceScreen> {
  List<Json> _items = [];
  bool _loaded = false;
  String? _error;
  String _filter = 'All';

  static const _filters = ['All', 'Open', 'Resolved', 'Closed'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final body = await widget.api.get('/v1/complaints', {'limit': '100'});
      if (!mounted) return;
      setState(() {
        _items = listOf(body is Map ? body['data'] : null);
        _loaded = true;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _raise() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => RaiseServiceScreen(api: widget.api)));
    if (done == true) await _load();
  }

  bool _holds(Json c) => switch (_filter) {
        'Open' => !const ['resolved', 'closed', 'cancelled'].contains(c['status']),
        'Resolved' => c['status'] == 'resolved',
        'Closed' => const ['closed', 'cancelled'].contains(c['status']),
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final rows = _items.where(_holds).toList();
    final cards = [
      if (!_loaded)
        _error != null ? Message(_error!, icon: Icons.cloud_off, onRetry: _load) : const CardsSkeleton(rows: 4, lines: 3)
      else ...[
        if (_error != null) StaleNote(_error!, onRetry: _load),
        if (rows.isEmpty)
          Message(
            _items.isEmpty ? 'No service requests yet.\nRaise one when a customer has a problem with an inverter or battery.' : 'No ${_filter.toLowerCase()} requests.',
            icon: Icons.build_circle_outlined,
            action: 'Show all requests',
            onAction: _items.isEmpty ? null : () => setState(() => _filter = 'All'),
          ),
        for (final c in rows) _ComplaintCard(c, api: widget.api, assign: widget.assign, onChanged: _load),
      ],
    ];
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(heroTag: null, onPressed: _raise, icon: const Icon(Icons.add), label: const Text('Raise request')),
      body: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: 120,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 90), children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 16, 20, 18),
            decoration: const BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Customer service', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                !_loaded ? ' ' : '${_items.where((c) => !const ['resolved', 'closed', 'cancelled'].contains(c['status'])).length} open · ${_items.length} in all',
                style: const TextStyle(color: Colors.white70),
              ),
            ]),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WarrantyScreen(api: widget.api))),
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Warranty of products sold'),
            ),
          ),
          ChipRow(labels: _filters, selected: _filters.indexOf(_filter), onSelected: (i) => setState(() => _filter = _filters[i])),
          const SizedBox(height: 4),
          // Each card stands in the list by itself, so only those near the screen are built.
          for (final card in cards) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: card),
        ]),
      ),
    );
  }
}

class _ComplaintCard extends StatelessWidget {
  const _ComplaintCard(this.c, {this.api, this.assign = false, this.onChanged});

  final Json c;
  final Api? api;
  final bool assign;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final step = _step(c['status']);
    return Tile(
      onTap: () async {
        final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _ComplaintDetail(c, api: api, assign: assign)));
        if (changed == true) onChanged?.call();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${c['complaintNo'] ?? 'Request'}', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w900, fontSize: 15))),
          Pill(_complaintStatus(c['status'])),
        ]),
        const SizedBox(height: 4),
        Text(_issues['${c['category']}'] ?? words(c['category']), style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
        Text([c['customerName'], c['model'], day(c['createdAt'])].where((x) => '${x ?? ''}'.isNotEmpty && '$x' != '—').join(' · '), style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        Row(children: [
          for (var i = 0; i < 4; i++) ...[
            Expanded(child: Container(height: 4, decoration: BoxDecoration(color: i < step ? Palette.green : Palette.line, borderRadius: BorderRadius.circular(4)))),
            if (i < 3) const SizedBox(width: 4),
          ],
        ]),
        const SizedBox(height: 4),
        Row(children: [
          for (final (i, label) in ['Raised', 'Agent', 'Resolved', 'Closed'].indexed)
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: i == 0 ? TextAlign.start : (i == 3 ? TextAlign.end : TextAlign.center),
                style: TextStyle(color: i < step ? Palette.green : Palette.muted, fontSize: 10.5, fontWeight: i < step ? FontWeight.w700 : FontWeight.w500),
              ),
            ),
        ]),
      ]),
    );
  }
}

const _steps = ['Raised', 'Agent', 'On the job', 'Resolved', 'Closed'];

/// Five stages as a row of dots: Raised, Field agent assigned, On the job, Resolved, Closed.
class _Stages extends StatelessWidget {
  const _Stages(this.step);

  final int step;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, label) in _steps.indexed) ...[
          Expanded(
            child: Column(children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(shape: BoxShape.circle, color: i <= step ? Palette.green : Colors.white, border: Border.all(color: i <= step ? Palette.green : Palette.line, width: 2)),
                child: Icon(i <= step ? Icons.check_rounded : Icons.circle, size: i <= step ? 15 : 6, color: i <= step ? Colors.white : Palette.line),
              ),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: i <= step ? FontWeight.w800 : FontWeight.w500, color: i <= step ? Palette.ink : Palette.muted)),
            ]),
          ),
        ],
      ]);
}

class _ComplaintDetail extends StatefulWidget {
  const _ComplaintDetail(this.c, {this.api, this.assign = false});

  final Json c;
  final Api? api;

  /// Show the assign-engineer button. See `assign_flag.dart`.
  final bool assign;

  @override
  State<_ComplaintDetail> createState() => _ComplaintDetailState();
}

class _ComplaintDetailState extends State<_ComplaintDetail> {
  late Json c = Json.from(widget.c);
  bool _changed = false;

  bool get _assigned => '${c['engineerName'] ?? ''}'.isNotEmpty;
  bool get _canAssign => widget.assign && widget.api != null && const ['open', 'pending', 'assigned', 'reopened'].contains(c['status']);

  Future<void> _assign() async {
    final result = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AssignSheet(api: widget.api!, complaint: c, reassign: _assigned),
    );
    if (result == null || !mounted) return;
    setState(() {
      c = {...c, ...result, 'status': 'assigned'};
      _changed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${result['engineerName']} is assigned. They get the address, date and note.')));
  }

  @override
  Widget build(BuildContext context) {
    final step = _step(c['status']);
    final note = '${c['assignmentNote'] ?? ''}';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('${c['complaintNo'] ?? 'Request'}')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Tile(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(_issues['${c['category']}'] ?? words(c['category']), style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
                Pill(_complaintStatus(c['status'])),
              ]),
              if (c['status'] != 'cancelled') ...[const SizedBox(height: 14), _Stages(step == 0 ? 0 : step)],
              const Divider(height: 28),
              Info('Customer', c['customerName']),
              Info('Mobile', c['customerMobile']),
              Info('Address', c['serviceAddress']),
              Info('Product', [c['productCategory'], c['model']].where((x) => '${x ?? ''}'.isNotEmpty).map(words).join(' ')),
              Info('Serial no.', c['serialNo']),
              Info('Raised on', dateTime(c['createdAt'])),
            ]),
          ),
          if ('${c['description'] ?? ''}'.isNotEmpty) Tile(child: Text('${c['description']}', style: const TextStyle(color: Palette.ink, height: 1.4))),
          Tile(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Heading('Field agent & visit'),
              if (!_assigned)
                const Text('No field agent is assigned yet.', style: TextStyle(color: Palette.muted))
              else ...[
                Info('Field agent', c['engineerName']),
                if ('${c['engineerMobile'] ?? ''}'.isNotEmpty) Info('Agent phone', c['engineerMobile']),
                Info('Visit on', '${c['scheduledDate'] ?? ''}'.isEmpty ? '—' : day(c['scheduledDate'])),
                if (note.isNotEmpty) Info('Note for field agent', note),
              ],
              if (_canAssign) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(onPressed: _assign, icon: const Icon(Icons.engineering), label: Text(_assigned ? 'Change field agent' : 'Assign field agent')),
                ),
              ],
            ]),
          ),
          if (c['status'] == 'resolved')
            const Tile(child: Text('The service is done. The customer gives a rating and receives a closing OTP on WhatsApp. The field agent enters the OTP to close the request.', style: TextStyle(color: Palette.muted, height: 1.4))),
          if (c['status'] == 'cancelled') const Tile(child: Text('The customer cancelled this request. No visit is needed.', style: TextStyle(color: Palette.muted, height: 1.4))),
          if (!const ['resolved', 'closed', 'cancelled'].contains(c['status']))
            const Tile(child: Text('How it ends: the field agent visits and finishes the work, the customer rates it and gives the OTP, then the field agent closes the request.', style: TextStyle(color: Palette.muted, height: 1.4))),
        ]),
      ),
    );
  }
}

/// Pick the field agent, the visit day and a note. The field agent sees all three.
class _AssignSheet extends StatefulWidget {
  const _AssignSheet({required this.api, required this.complaint, required this.reassign});

  final Api api;
  final Json complaint;
  final bool reassign;

  @override
  State<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends State<_AssignSheet> {
  /// Null while they are loading.
  List<Json>? _engineers;
  String? _loadError;
  bool _busy = false;
  String? _error;
  String? _picked;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  final _note = TextEditingController();
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadError != null) setState(() => _loadError = null);
    try {
      final body = await widget.api.get('/v1/complaints/engineers');
      if (mounted) setState(() => _engineers = listOf(body is Map ? body['data'] : null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 60)));
    if (d != null) setState(() => _date = d);
  }

  String get _iso => '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    if (_picked == null) return setState(() => _error = 'Choose a field agent');
    if (widget.reassign && _reason.text.trim().isEmpty) return setState(() => _error = 'Tell why the field agent is changed');
    setState(() {
      _busy = true;
      _error = null;
    });
    final agent = _engineers!.firstWhere((e) => e['engineerId'] == _picked);
    try {
      await widget.api.post('/v1/complaints/${widget.complaint['id']}/${widget.reassign ? 'reassign' : 'assign'}', {
        'engineerId': _picked,
        'scheduledDate': _iso,
        'note': _note.text.trim(),
        if (widget.reassign) 'reason': _reason.text.trim(),
      });
      if (!mounted) return;
      Navigator.of(context).pop(<String, dynamic>{'engineerName': agent['name'], 'engineerMobile': agent['mobile'], 'scheduledDate': _iso, 'assignmentNote': _note.text.trim()});
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(widget.reassign ? 'Change field agent' : 'Assign a field agent', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 10),
            if (_loadError != null)
              Row(children: [Expanded(child: Text(_loadError!, style: const TextStyle(color: Palette.red))), TextButton(onPressed: _load, child: const Text('Try again'))])
            else if (_engineers == null)
              Skeleton(
                child: Column(children: [
                  for (var i = 0; i < 3; i++)
                    SizedBox(
                      height: 72,
                      child: Row(children: [
                        const SkeletonBox.circle(24),
                        const SizedBox(width: 16),
                        Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(width: 130.0 + i * 14, height: 13), const SizedBox(height: 9), const SkeletonBox(width: 176, height: 10)]),
                      ]),
                    ),
                ]),
              )
            else if (_engineers!.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No field agents are available. Ask your company to add one.', style: TextStyle(color: Palette.muted)))
            else
              for (final e in _engineers!)
                ListTile(
                  onTap: () => setState(() => _picked = '${e['engineerId']}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_picked == '${e['engineerId']}' ? Icons.radio_button_checked : Icons.radio_button_off, color: _picked == '${e['engineerId']}' ? Palette.brand : Palette.muted),
                  title: Text('${e['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${e['activeJobs'] ?? 0} active jobs${'${e['mobile'] ?? ''}'.isEmpty ? '' : ' · ${e['mobile']}'}'),
                ),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event), label: Text('Visit on ${day(_iso)}')),
            const SizedBox(height: 12),
            TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(labelText: 'Note for the field agent (optional)', hintText: 'Gate code, landmark, what to carry')),
            if (widget.reassign) ...[
              const SizedBox(height: 12),
              TextField(controller: _reason, decoration: const InputDecoration(labelText: 'Why change the field agent?')),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: Palette.red))),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : (widget.reassign ? 'Change field agent' : 'Assign field agent')))),
          ]),
        ),
      );
}

/// The form a distributor or dealer fills for a customer; the customer is told on WhatsApp.
class RaiseServiceScreen extends StatefulWidget {
  const RaiseServiceScreen({super.key, required this.api});

  final Api api;

  @override
  State<RaiseServiceScreen> createState() => _RaiseServiceScreenState();
}

class _RaiseServiceScreenState extends State<RaiseServiceScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _model = TextEditingController();
  final _serial = TextEditingController();
  final _address = TextEditingController();
  final _pin = TextEditingController();
  final _description = TextEditingController();
  String _product = 'inverter';
  String? _issue;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _model, _serial, _address, _pin, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  List<MapEntry<String, String>> get _issueChoices => _issues.entries.where((e) => e.key == 'other_inverter_battery' || e.key.startsWith('${_product}_')).toList();

  String? _need(String? v, [String label = 'This']) => (v ?? '').trim().isEmpty ? '$label is needed' : null;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post('/v1/complaints/for-customer', {
        'customerName': _name.text.trim(),
        'customerMobile': _mobile.text.trim(),
        'productCategory': _product,
        'model': _model.text.trim(),
        'serialNo': _serial.text.trim(),
        'category': _issue,
        'description': _description.text.trim(),
        'serviceAddress': _address.text.trim(),
        if (_pin.text.trim().isNotEmpty) 'pin': _pin.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Service request raised')));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _gap(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 14), child: child);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Raise a service request')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Heading('Customer'),
            _gap(TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Customer name'), validator: (v) => _need(v, 'Name'))),
            _gap(TextFormField(
              controller: _mobile,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'WhatsApp number', helperText: 'The rating request and the closing OTP go here'),
              validator: (v) => (v ?? '').replaceAll(RegExp(r'\D'), '').length < 10 ? 'Enter a 10 digit number' : null,
            )),
            _gap(TextFormField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Service address'), validator: (v) => _need(v, 'Address'))),
            _gap(TextFormField(
              controller: _pin,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: 'PIN code (optional)', counterText: ''),
              validator: (v) => (v ?? '').isNotEmpty && !RegExp(r'^\d{6}$').hasMatch(v!) ? 'PIN must be 6 digits' : null,
            )),
            const Heading('Product'),
            _gap(SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'inverter', label: Text('Inverter'), icon: Icon(Icons.electrical_services)), ButtonSegment(value: 'battery', label: Text('Battery'), icon: Icon(Icons.battery_charging_full))],
              selected: {_product},
              onSelectionChanged: (s) => setState(() {
                _product = s.first;
                _issue = null;
              }),
            )),
            _gap(TextFormField(controller: _model, decoration: const InputDecoration(labelText: 'Model'), validator: (v) => _need(v, 'Model'))),
            _gap(TextFormField(controller: _serial, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Serial number'), validator: (v) => _need(v, 'Serial number'))),
            const Heading('Problem'),
            _gap(DropdownButtonFormField<String>(
              initialValue: _issue,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'What is wrong?'),
              items: [for (final e in _issueChoices) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _issue = v),
              validator: (v) => v == null ? 'Choose the problem' : null,
            )),
            _gap(TextFormField(controller: _description, maxLines: 4, decoration: const InputDecoration(labelText: 'Describe the problem', alignLabelWithHint: true), validator: (v) => _need(v, 'Description'))),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: Palette.red))),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending…' : 'Raise request')),
          ]),
        ),
      );
}

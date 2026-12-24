import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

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
      'assigned' => ('Engineer assigned', Palette.blue),
      'in_progress' => ('Engineer on the job', Palette.blue),
      'resolved' => ('Resolved', Palette.green),
      'closed' => ('Closed', Palette.green),
      'reopened' => ('Reopened', Palette.red),
      _ => (words(status), Palette.muted),
    };

/// Where a request stands, as a short row of dots: Raised, Engineer, Resolved, Closed.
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
  const ServiceScreen({super.key, required this.api});

  final Api api;

  @override
  State<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends State<ServiceScreen> {
  List<Json> _items = [];
  bool _loading = true;
  String? _error;
  String _filter = 'All';

  static const _filters = ['All', 'Open', 'Resolved', 'Closed'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body = await widget.api.get('/v1/complaints', {'limit': '100'});
      if (mounted) setState(() => _items = listOf(body is Map ? body['data'] : null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _raise() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => RaiseServiceScreen(api: widget.api)));
    if (done == true) await _load();
  }

  bool _holds(Json c) => switch (_filter) {
        'Open' => !const ['resolved', 'closed'].contains(c['status']),
        'Resolved' => c['status'] == 'resolved',
        'Closed' => c['status'] == 'closed',
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final rows = _items.where(_holds).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: _raise, icon: const Icon(Icons.add), label: const Text('Raise request')),
      body: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: 120,
        child: ListView(padding: EdgeInsets.zero, children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 16, 20, 18),
            decoration: const BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Customer service', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                _loading ? 'Loading…' : '${_items.where((c) => !const ['resolved', 'closed'].contains(c['status'])).length} open · ${_items.length} in all',
                style: const TextStyle(color: Colors.white70),
              ),
            ]),
          ),
          ChipRow(labels: _filters, selected: _filters.indexOf(_filter), onSelected: (i) => setState(() => _filter = _filters[i])),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
            child: _loading && _items.isEmpty
                ? const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator()))
                : _error != null && _items.isEmpty
                    ? Message(_error!, icon: Icons.cloud_off, onRetry: _load)
                    : rows.isEmpty
                        ? Message(_items.isEmpty ? 'No service requests yet.\nRaise one when a customer has a problem with an inverter or battery.' : 'No ${_filter.toLowerCase()} requests.', icon: Icons.build_circle_outlined)
                        : Column(children: [for (final c in rows) _ComplaintCard(c)]),
          ),
        ]),
      ),
    );
  }
}

class _ComplaintCard extends StatelessWidget {
  const _ComplaintCard(this.c);

  final Json c;

  @override
  Widget build(BuildContext context) {
    final step = _step(c['status']);
    return Tile(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _ComplaintDetail(c))),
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
          for (final (i, label) in ['Raised', 'Engineer', 'Resolved', 'Closed'].indexed)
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

class _ComplaintDetail extends StatelessWidget {
  const _ComplaintDetail(this.c);

  final Json c;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${c['complaintNo'] ?? 'Request'}')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Tile(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(_issues['${c['category']}'] ?? words(c['category']), style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
                Pill(_complaintStatus(c['status'])),
              ]),
              const Divider(height: 24),
              Info('Customer', c['customerName']),
              Info('Mobile', c['customerMobile']),
              Info('Product', [c['productCategory'], c['model']].where((x) => '${x ?? ''}'.isNotEmpty).map(words).join(' ')),
              Info('Serial no.', c['serialNo']),
              Info('Raised on', dateTime(c['createdAt'])),
              Info('Engineer', c['engineerName']),
            ]),
          ),
          if ('${c['description'] ?? ''}'.isNotEmpty) Tile(child: Text('${c['description']}', style: const TextStyle(color: Palette.ink, height: 1.4))),
          if (c['status'] == 'resolved')
            const Tile(child: Text('The service is done. The customer receives a rating request and a closing OTP on WhatsApp.', style: TextStyle(color: Palette.muted, height: 1.4))),
        ]),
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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../util/pincode.dart';

/// PIN code box that fills in the city, state and address as soon as 6 digits are typed.
/// When the PIN covers several areas, a list to choose from appears under it.
/// Opening a saved record looks nothing up.
class PincodeField extends StatefulWidget {
  const PincodeField({super.key, required this.pin, required this.address, required this.city, required this.state, this.maxAddress = 300});

  final TextEditingController pin;
  final TextEditingController address;
  final TextEditingController city;
  final TextEditingController state;
  final int maxAddress;

  @override
  State<PincodeField> createState() => _PincodeFieldState();
}

class _PincodeFieldState extends State<PincodeField> {
  List<PincodePlace> _places = [];
  int? _chosen;
  String _area = '';
  String? _hint;
  String _last = '';
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _last = widget.pin.text;
  }

  void _fill(PincodePlace p) {
    widget.city.text = p.district;
    widget.state.text = p.state;
    widget.address.text = fillArea(widget.address.text, _area, p.area, max: widget.maxAddress);
    _area = p.area;
  }

  Future<void> _changed(String pin) async {
    if (pin == _last) return;
    _last = pin;
    final mine = ++_ticket;
    setState(() {
      _places = [];
      _chosen = null;
      _hint = pin.length == 6 ? 'Finding the address…' : null;
    });
    if (pin.length != 6) return;
    List<PincodePlace>? found;
    try {
      found = await lookupPincode(pin);
    } catch (_) {
      found = null;
    }
    if (!mounted || mine != _ticket) return;
    final places = found;
    setState(() {
      if (places == null) {
        _hint = 'Could not look up this PIN. Type the address yourself.';
      } else if (places.isEmpty) {
        _hint = 'No place found for this PIN code. Check it.';
      } else {
        _places = places;
        _hint = places.length > 1 ? 'Now choose the area.' : 'Address filled in. Add the house no. and street.';
        _fill(places.length > 1 ? places.first.withoutArea : places.first);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(
        controller: widget.pin,
        keyboardType: TextInputType.number,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: 'PIN code', counterText: '', helperText: _hint ?? 'Type 6 digits to fill in the address', helperMaxLines: 2),
        validator: (v) => (v ?? '').isEmpty || RegExp(r'^\d{6}$').hasMatch(v!) ? null : 'PIN code is 6 digits',
        onChanged: _changed,
      ),
      if (_places.length > 1) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: ValueKey(_last),
          value: _chosen,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Area'),
          items: [
            for (var i = 0; i < _places.length; i++) DropdownMenuItem(value: i, child: Text(_places[i].area, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (i) {
            if (i == null) return;
            setState(() {
              _chosen = i;
              _hint = 'Address filled in. Add the house no. and street.';
              _fill(_places[i]);
            });
          },
        ),
      ],
    ]);
  }
}

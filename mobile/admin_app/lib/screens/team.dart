import 'package:flutter/material.dart';

import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'field.dart';
import 'hr.dart';

/// The people of the company: office employees, and the field team where the
/// company has field tracking.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  bool _field = false;

  Widget _chip(String label, bool field) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Text(label), showCheckmark: false, selected: _field == field, onSelected: (_) => setState(() => _field = field)),
      );

  @override
  Widget build(BuildContext context) {
    final session = context.session;
    return ResourceScreen(
      _field ? fieldStaffResource(inTeam: true) : employeesResource(pharma: session.isPharma),
      // A new key reloads the list when the other chip is picked.
      key: ValueKey(_field),
      top: !session.has('field_tracking')
          ? null
          : SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [_chip('Employee', false), _chip('Field team', true)]),
            ),
    );
  }
}

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_service.dart';
import '../../models/lead.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import 'field_create_lead_screen.dart';
import 'escalation_notice.dart';
import 'lead_details_sheet.dart';

class FieldLeadsScreen extends StatefulWidget {
  const FieldLeadsScreen({super.key});

  @override
  State<FieldLeadsScreen> createState() => _FieldLeadsScreenState();
}

class _FieldLeadsScreenState extends State<FieldLeadsScreen> {
  String _search = '';
  List<Lead> _allLeads = [];
  bool _loading = true;

  /// Why the list could not be loaded, while there is nothing to show instead.
  String? _error;

  // Date filters: 'today', 'yesterday', 'tomorrow', 'custom', 'all'
  String _dateFilter = 'today';
  DateTime? _customDate;

  // Status filters: 'all', 'pending', 'approved', 'converted', 'rejected'
  String _statusFilter = 'all';

  // Leads that sat 2 days with no action and went to the Support Manager.
  bool _escalatedOnly = false;

  int get _escalatedCount => _allLeads.where((l) => l.escalationDue).length;
  int get _soonCount => _allLeads.where((l) => l.escalationSoon).length;

  final List<String> _statusOptions = [
    'all',
    'pending',
    'approved',
    'converted',
    'rejected',
  ];

  @override
  void initState() {
    super.initState();
    _fetchLeads();
  }

  /// Loads all leads; the search and the filters work on them here. The list on the screen stays until the
  /// new one is there.
  Future<void> _fetchLeads() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final leads = await context.read<ApiService>().fieldGetLeads();
      if (mounted) {
        setState(() {
          _allLeads = leads;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_allLeads.isEmpty) _error = '$e';
      });
      if (_allLeads.isNotEmpty) appSnack(context, 'Could not load leads: $e', error: true);
    }
  }

  Future<void> _selectCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: AppColors.text,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _customDate = picked;
        _dateFilter = 'custom';
      });
    }
  }

  List<Lead> get _filteredLeads {
    return _allLeads.where((lead) {
      // 0. Escalated leads ignore the date filter: they are old by definition.
      if (_escalatedOnly) {
        if (!lead.escalationDue) return false;
      } else {
        // 1. Status Filter
        if (_statusFilter != 'all' && lead.status != _statusFilter) {
          return false;
        }
      }

      // 2. Date Filter
      if (_escalatedOnly) {
        // shown whatever day they were captured
      } else if (_dateFilter == 'today') {
        if (!lead.isToday) return false;
      } else if (_dateFilter == 'yesterday') {
        if (!lead.isYesterday) return false;
      } else if (_dateFilter == 'tomorrow') {
        if (!lead.isTomorrow) return false;
      } else if (_dateFilter == 'custom') {
        if (_customDate != null && !lead.matchesDate(_customDate!)) {
          return false;
        }
      }

      // 3. Search Filter
      final q = _search.toLowerCase();
      if (q.isNotEmpty) {
        final matchesName = lead.name.toLowerCase().contains(q);
        final matchesOwner = lead.contact.ownerName.toLowerCase().contains(q);
        final matchesPhone = lead.contact.phone.contains(q);
        final matchesCity = lead.location.city.toLowerCase().contains(q);
        final matchesNotes = lead.notes.toLowerCase().contains(q);
        if (!matchesName &&
            !matchesOwner &&
            !matchesPhone &&
            !matchesCity &&
            !matchesNotes) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  int _countForDate(String filter) {
    if (filter == 'today') {
      return _allLeads.where((l) => l.isToday).length;
    }
    if (filter == 'yesterday') {
      return _allLeads.where((l) => l.isYesterday).length;
    }
    if (filter == 'tomorrow') {
      return _allLeads.where((l) => l.isTomorrow).length;
    }
    if (filter == 'all') {
      return _allLeads.length;
    }
    if (filter == 'custom' && _customDate != null) {
      return _allLeads.where((l) => l.matchesDate(_customDate!)).length;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredLeads;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Leads'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _fetchLeads,
            tooltip: 'Refresh Leads',
          ),
        ],
        bottom: RefreshLine(_loading && _allLeads.isNotEmpty),
      ),
      body: Column(
        children: [
          // ── Search Bar ──────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SearchField(
              onSearch: (text) => setState(() => _search = text),
              decoration: const InputDecoration(
                hintText: 'Search by shop, owner, phone...',
                prefixIcon: Icon(Icons.search, size: 20),
                contentPadding: EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 16,
                ),
              ),
            ),
          ),

          // ── Date Filters (Today, Yesterday, Tomorrow, Custom, All) ─────────
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                _buildDateChip(
                  key: 'today',
                  label: 'Today',
                  count: _countForDate('today'),
                  icon: Icons.today,
                ),
                const SizedBox(width: 8),
                _buildDateChip(
                  key: 'yesterday',
                  label: 'Yesterday',
                  count: _countForDate('yesterday'),
                  icon: Icons.history,
                ),
                const SizedBox(width: 8),
                _buildDateChip(
                  key: 'tomorrow',
                  label: 'Tomorrow',
                  count: _countForDate('tomorrow'),
                  icon: Icons.event,
                ),
                const SizedBox(width: 8),
                _buildCustomDateChip(),
                const SizedBox(width: 8),
                _buildDateChip(
                  key: 'all',
                  label: 'All Time',
                  count: _countForDate('all'),
                  icon: Icons.calendar_view_day,
                ),
              ],
            ),
          ),

          // ── Status Filter Chips ─────────────────────────────────────────────
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                ..._statusOptions.map((status) {
                  final selected = !_escalatedOnly && _statusFilter == status;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(
                        status == 'all'
                            ? 'All Status'
                            : status[0].toUpperCase() + status.substring(1),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected ? Colors.white : AppColors.muted,
                        ),
                      ),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: AppColors.primary,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: selected ? AppColors.primary : AppColors.border,
                      ),
                      onSelected: (_) => setState(() {
                        _escalatedOnly = false;
                        _statusFilter = status;
                      }),
                    ),
                  );
                }),
                FilterChip(
                  avatar: Icon(
                    Icons.support_agent_rounded,
                    size: 15,
                    color: _escalatedOnly ? Colors.white : AppColors.danger,
                  ),
                  label: Text(
                    'Escalated ($_escalatedCount)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _escalatedOnly ? Colors.white : AppColors.danger,
                    ),
                  ),
                  selected: _escalatedOnly,
                  showCheckmark: false,
                  selectedColor: AppColors.danger,
                  backgroundColor: AppColors.dangerLight,
                  side: BorderSide(
                    color: _escalatedOnly
                        ? AppColors.danger
                        : AppColors.danger.withValues(alpha: 0.3),
                  ),
                  onSelected: (v) => setState(() => _escalatedOnly = v),
                ),
              ],
            ),
          ),

          // ── Escalation banner: leads no one has acted on for 2 days ────────
          if (_escalatedCount > 0 || _soonCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _escalatedCount > 0
                    ? () => setState(() => _escalatedOnly = true)
                    : null,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _escalatedCount > 0
                        ? AppColors.dangerLight
                        : AppColors.warningLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.support_agent_rounded,
                        size: 20,
                        color: _escalatedCount > 0
                            ? AppColors.danger
                            : AppColors.warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          [
                            if (_escalatedCount > 0)
                              '$_escalatedCount lead${_escalatedCount == 1 ? '' : 's'} had no action for 2 days: now with the Support Manager.',
                            if (_soonCount > 0)
                              '$_soonCount will go to the Support Manager within 24 hours. Capture them today.',
                          ].join('\n'),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: _escalatedCount > 0
                                ? AppColors.danger
                                : AppColors.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // ── Leads Count Summary ─────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _loading && _allLeads.isEmpty
                      ? 'Loading leads…'
                      : '${filtered.length} lead${filtered.length == 1 ? '' : 's'} found',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
                if (_dateFilter == 'custom' && _customDate != null)
                  Text(
                    'Selected: ${DateFormat('dd MMM yyyy').format(_customDate!)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
              ],
            ),
          ),

          // ── Leads List ──────────────────────────────────────────────────────
          Expanded(
            child: _loading && _allLeads.isEmpty
                ? const SkeletonList(picture: false, lines: 2)
                : _error != null
                ? AppNotice(
                    icon: Icons.cloud_off_outlined,
                    title: 'Could not load your leads',
                    text: _error!,
                    action: OutlinedButton(
                      onPressed: _fetchLeads,
                      child: const Text('Try again'),
                    ),
                  )
                : filtered.isEmpty
                ? _buildEmptyState()
                : RefreshIndicator(
                    onRefresh: _fetchLeads,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 80),
                      itemCount: filtered.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final lead = filtered[index];
                        return _buildLeadCard(lead);
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'field_leads_tab_fab',
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FieldCreateLeadScreen()),
          );
          _fetchLeads();
        },
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_location_alt),
        label: const Text('Add Lead'),
      ),
    );
  }

  Widget _buildDateChip({
    required String key,
    required String label,
    required int count,
    required IconData icon,
  }) {
    final selected = _dateFilter == key;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 15,
        color: selected ? Colors.white : AppColors.primary,
      ),
      label: Text('$label ($count)'),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: selected ? Colors.white : AppColors.text,
      ),
      selected: selected,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      onSelected: (val) {
        if (val) setState(() => _dateFilter = key);
      },
    );
  }

  Widget _buildCustomDateChip() {
    final selected = _dateFilter == 'custom';
    final dateText = _customDate != null
        ? DateFormat('dd MMM').format(_customDate!)
        : 'Custom Date';

    return ActionChip(
      avatar: Icon(
        Icons.calendar_month,
        size: 15,
        color: selected ? Colors.white : AppColors.primary,
      ),
      label: Text(
        selected ? 'Date: $dateText' : 'Custom...',
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          color: selected ? Colors.white : AppColors.text,
        ),
      ),
      backgroundColor: selected ? AppColors.primary : Colors.white,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      onPressed: _selectCustomDate,
    );
  }

  Widget _buildLeadCard(Lead lead) {
    return Card(
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showLeadDetails(context, lead, onChanged: _fetchLeads),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title & Status
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      lead.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: leadStatusBg(lead.status),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      lead.isCompleted && lead.status == 'pending'
                          ? 'COMPLETED'
                          : lead.status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: leadStatusColor(lead.status),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (lead.escalationDue || lead.escalationSoon) ...[
                EscalationNotice(lead: lead, compact: true),
                const SizedBox(height: 8),
              ],

              // Owner & Call Action
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.person,
                        size: 15,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        lead.contact.ownerName,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (lead.contact.phone.isNotEmpty)
                    InkWell(
                      onTap: () =>
                          launchUrl(Uri.parse('tel:${lead.contact.phone}')),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.successLight,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.phone,
                              size: 13,
                              color: AppColors.success,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              lead.contact.phone,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.success,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),

              if (lead.location.formattedAddress.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        lead.location.formattedAddress,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),

              // Bottom row: Interest + Time
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    lead.interest,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                  Text(
                    formatLeadDate(lead.capturedAt),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.folder_open, size: 54, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              _search.isNotEmpty
                  ? 'No lead matches "$_search"'
                  : _dateFilter == 'today'
                  ? 'No leads added today'
                  : _dateFilter == 'yesterday'
                  ? 'No leads added yesterday'
                  : _dateFilter == 'tomorrow'
                  ? 'No leads scheduled for tomorrow'
                  : _dateFilter == 'custom'
                  ? 'No leads found for selected date'
                  : 'No leads found',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _search.isNotEmpty
                  ? _dateFilter == 'all' && _statusFilter == 'all'
                        ? 'Try a shorter word, or the phone number.'
                        : 'Only the chosen day and status are searched. Choose "All Time" to search every lead.'
                  : 'Tap "Add Lead" below to add a new shop or customer from the field.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

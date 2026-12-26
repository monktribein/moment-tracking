import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_theme.dart';

/// How the agent travelled. Each mode has an allowance rate per km.
///
/// The rates are placeholders until the company's policy is fixed: change
/// [ratePerKm] here and every screen follows.
enum TravelMode {
  bike('Bike', Icons.two_wheeler_rounded, 3.0, maxKm: bikeLimitKm),
  bus('Bus', Icons.directions_bus_rounded, 2.0),
  train('Train', Icons.train_rounded, 1.5);

  const TravelMode(this.label, this.icon, this.ratePerKm, {this.maxKm});

  final String label;
  final IconData icon;

  /// Allowance in rupees for each km travelled.
  final double ratePerKm;

  /// Longest distance this mode may be claimed for; null means no limit.
  final double? maxKm;

  /// Whether a day's [km] can be claimed with this mode.
  bool allows(double km) => maxKm == null || km <= maxKm!;
}

/// A bike can cover at most this many km in a day. Beyond it: Bus or Train.
const double bikeLimitKm = 50;

/// Travel allowance for the day: pick bike, bus or train and see the amount.
///
/// A bike is allowed for 50 km at most. Past that the bike is locked and the
/// agent must choose Bus or Train themselves. The choice is kept on this phone
/// only; nothing is sent to the server.
class TravelAllowanceCard extends StatefulWidget {
  const TravelAllowanceCard({
    super.key,
    required this.distanceKm,
    required this.userId,
    this.locked = false,
  });

  /// Distance covered today; null while it is not known yet.
  final double? distanceKm;

  /// Whose choice this is (each agent keeps their own, per day).
  final String userId;

  /// The shift is over, so the choice can no longer change.
  final bool locked;

  @override
  State<TravelAllowanceCard> createState() => _TravelAllowanceCardState();
}

class _TravelAllowanceCardState extends State<TravelAllowanceCard> {
  /// Null while a choice is still needed (nothing picked, or the bike was
  /// dropped because the day went past the limit).
  TravelMode? _mode = TravelMode.bike;
  bool _bikeDropped = false;

  String get _key {
    final day = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return 'travel_mode_${widget.userId}_$day';
  }

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void didUpdateWidget(covariant TravelAllowanceCard old) {
    super.didUpdateWidget(old);
    _enforceLimit();
  }

  Future<void> _restore() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (!mounted) return;
    final found = TravelMode.values.where((m) => m.name == saved);
    if (found.isNotEmpty) setState(() => _mode = found.first);
    _enforceLimit();
  }

  /// Past 50 km the bike cannot be claimed: ask for Bus or Train.
  void _enforceLimit() {
    final mode = _mode;
    if (mode == null || mode.allows(widget.distanceKm ?? 0)) return;
    setState(() {
      _mode = null;
      _bikeDropped = true;
    });
    SharedPreferences.getInstance().then((p) => p.remove(_key));
  }

  Future<void> _select(TravelMode mode) async {
    setState(() {
      _mode = mode;
      _bikeDropped = false;
    });
    await (await SharedPreferences.getInstance()).setString(_key, mode.name);
  }

  @override
  Widget build(BuildContext context) {
    final known = widget.distanceKm != null;
    final km = widget.distanceKm ?? 0;
    final over = km > bikeLimitKm;
    final mode = _mode;
    final amount = mode == null || !known ? null : km * mode.ratePerKm;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Title ────────────────────────────────────────────────────
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.payments_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Travel Allowance',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      Text(
                        'Choose how you travelled today',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (widget.locked)
                  const Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: AppColors.faint,
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // ── The rule, always visible ─────────────────────────────────
            _RuleBanner(over: over),
            const SizedBox(height: 12),

            // ── Distance against the bike limit ──────────────────────────
            _LimitMeter(km: widget.distanceKm),
            const SizedBox(height: 14),

            // ── Mode picker ──────────────────────────────────────────────
            Row(
              children: [
                for (final m in TravelMode.values) ...[
                  if (m != TravelMode.values.first) const SizedBox(width: 10),
                  Expanded(
                    child: _ModeTile(
                      mode: m,
                      selected: mode == m,
                      disabled: !m.allows(km),
                      onTap: widget.locked || !m.allows(km)
                          ? null
                          : () => _select(m),
                    ),
                  ),
                ],
              ],
            ),

            // ── A choice is needed ───────────────────────────────────────
            if (mode == null && !widget.locked) ...[
              const SizedBox(height: 12),
              _Notice(
                icon: Icons.touch_app_rounded,
                color: AppColors.danger,
                background: AppColors.dangerLight,
                text: _bikeDropped
                    ? 'You have covered ${km.toStringAsFixed(1)} km, which is '
                          'more than ${bikeLimitKm.toStringAsFixed(0)} km. '
                          'Bike is not allowed now. Choose Bus or Train.'
                    : 'Choose Bus or Train to see your allowance.',
              ),
            ],

            // ── Amount ───────────────────────────────────────────────────
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Estimated allowance',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          amount == null
                              ? '—'
                              : '₹${amount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: amount == null
                                ? AppColors.faint
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        known ? '${km.toStringAsFixed(2)} km' : '—',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        mode == null
                            ? 'No mode chosen'
                            : '${mode.label} · ₹${mode.ratePerKm.toStringAsFixed(2)}/km',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Bike up to 50 km. Over 50 km: Bus or Train." in a form that is hard to miss.
class _RuleBanner extends StatelessWidget {
  const _RuleBanner({required this.over});

  final bool over;

  @override
  Widget build(BuildContext context) {
    final limit = bikeLimitKm.toStringAsFixed(0);
    return Row(
      children: [
        Expanded(
          child: _RuleChip(
            icon: Icons.two_wheeler_rounded,
            title: 'Up to $limit km',
            subtitle: 'Bike allowed',
            color: AppColors.success,
            background: AppColors.successLight,
            active: !over,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _RuleChip(
            icon: Icons.directions_bus_rounded,
            title: 'Over $limit km',
            subtitle: 'Bus or Train only',
            color: AppColors.danger,
            background: AppColors.dangerLight,
            active: over,
          ),
        ),
      ],
    );
  }
}

class _RuleChip extends StatelessWidget {
  const _RuleChip({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.background,
    required this.active,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Color background;

  /// The rule that applies to today's distance.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: active ? background : AppColors.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? color : AppColors.border,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: active ? color : AppColors.faint),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OneLine(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: active ? color : AppColors.muted,
                  ),
                ),
                OneLine(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? color : AppColors.faint,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's distance against the 50 km a bike can cover.
class _LimitMeter extends StatelessWidget {
  const _LimitMeter({required this.km});

  /// Null while it is not known yet.
  final double? km;

  @override
  Widget build(BuildContext context) {
    final km = this.km ?? 0;
    final over = km > bikeLimitKm;
    final near = !over && km >= bikeLimitKm * 0.8;
    final color = over
        ? AppColors.danger
        : near
        ? AppColors.warning
        : AppColors.success;
    final left = bikeLimitKm - km;
    final text = this.km == null
        ? ''
        : over
        ? '${(km - bikeLimitKm).toStringAsFixed(1)} km over the bike limit'
        : '${left.toStringAsFixed(1)} km left on a bike';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${this.km == null ? '—' : km.toStringAsFixed(1)} / ${bikeLimitKm.toStringAsFixed(0)} km',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (km / bikeLimitKm).clamp(0.0, 1.0).toDouble(),
            minHeight: 8,
            color: color,
            backgroundColor: AppColors.border,
          ),
        ),
      ],
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.mode,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final TravelMode mode;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = disabled
        ? AppColors.faint
        : selected
        ? AppColors.primary
        : AppColors.muted;

    return Material(
      color: disabled
          ? const Color(0xFFF1F5F9)
          : selected
          ? AppColors.primaryLight
          : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(mode.icon, size: 28, color: color),
                  if (disabled)
                    const Positioned(
                      right: -8,
                      bottom: -4,
                      child: Icon(
                        Icons.lock_rounded,
                        size: 14,
                        color: AppColors.danger,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                mode.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                disabled
                    ? 'Max ${mode.maxKm!.toStringAsFixed(0)} km'
                    : '₹${mode.ratePerKm.toStringAsFixed(2)}/km',
                style: TextStyle(
                  fontSize: 11,
                  color: disabled ? AppColors.danger : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, height: 1.35, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

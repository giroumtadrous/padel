import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/errors/friendly_error.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/features/discounts/data/models/discount_code.dart';
import 'package:padel/features/discounts/data/services/discount_service.dart';
import 'package:padel/features/finance/data/services/finance_service.dart';

final _dayFmt = DateFormat('d MMM yyyy');

/// Admin tab: create discount codes and see how much each one was used.
class DiscountCodesView extends StatefulWidget {
  /// Injectable for tests/previews; default to Firestore.
  final DiscountService? service;
  final FinanceService? financeService;
  const DiscountCodesView({super.key, this.service, this.financeService});

  @override
  State<DiscountCodesView> createState() => _DiscountCodesViewState();
}

class _DiscountCodesViewState extends State<DiscountCodesView> {
  late final DiscountService _service = widget.service ?? DiscountService();
  late final Stream<List<DiscountCode>> _codes = _service.watchAll();
  Map<String, String> _venueNames = {};

  @override
  void initState() {
    super.initState();
    (widget.financeService ?? FinanceService()).venueNames().then((v) {
      if (mounted) setState(() => _venueNames = v);
    }).catchError((_) {});
  }

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.error : null),
    );
  }

  Future<void> _edit([DiscountCode? existing]) async {
    final result = await showModalBottomSheet<DiscountCode>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true, // draw above the floating tab bar
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _CodeForm(existing: existing, venueNames: _venueNames),
    );
    if (result == null || !mounted) return;
    try {
      if (existing == null) {
        await _service.create(result);
        _snack('Code ${result.code} created');
      } else {
        await _service.update(result);
        _snack('Code ${result.code} saved');
      }
    } catch (e) {
      if (mounted) _snack(friendlyError(e), error: true);
    }
  }

  Future<void> _delete(DiscountCode code) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${code.code}?'),
        content: const Text('Players won\'t be able to use it any more. Bookings that already used it keep their discount.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.delete(code.code);
    } catch (e) {
      if (mounted) _snack(friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: FloatingActionButton.extended(
          heroTag: 'new-discount-code',
          backgroundColor: AppColors.primary,
          onPressed: () => _edit(),
          icon: const Icon(Icons.add_rounded, color: Colors.white),
          label: const Text('New code', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ),
      ),
      body: StreamBuilder<List<DiscountCode>>(
        stream: _codes,
        builder: (context, snap) {
          if (snap.hasError) return AppErrorView(message: friendlyError(snap.error!));
          if (!snap.hasData) return const AppLoadingSpinner();
          final codes = snap.data!;
          if (codes.isEmpty) {
            return const AppEmptyView(
              title: 'No discount codes yet',
              subtitle: 'Tap "New code" to make one. Players enter it when they book.',
              icon: Icons.local_offer_outlined,
            );
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 96 + bottom),
            itemCount: codes.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              if (i == 0) {
                return const Text(
                  'Discounts come off what players pay in the app. Malaaby pays for them — venues still get their full half.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                );
              }
              final c = codes[i - 1];
              return _CodeCard(
                code: c,
                venueNames: _venueNames,
                onEdit: () => _edit(c),
                onDelete: () => _delete(c),
                onToggle: (v) => _service.setActive(c.code, v).catchError((e) {
                  if (mounted) _snack(friendlyError(e), error: true);
                }),
              );
            },
          );
        },
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  final DiscountCode code;
  final Map<String, String> venueNames;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  const _CodeCard({
    required this.code,
    required this.venueNames,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final (statusText, statusColor) = !code.active
        ? ('Paused', AppColors.textHint)
        : code.isExpired(now)
            ? ('Expired', AppColors.error)
            : code.isUsedUp
                ? ('Used up', AppColors.warning)
                : ('Active', AppColors.success);
    final venues = code.venueIds.isEmpty
        ? 'All venues'
        : code.venueIds.map((id) => venueNames[id] ?? id).join(', ');
    final uses = code.maxUses == null ? '${code.usedCount} used' : '${code.usedCount} / ${code.maxUses} used';

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onEdit,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.local_offer_rounded, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(code.code,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary, letterSpacing: 0.5)),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(statusText,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(code.label,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary)),
                    const SizedBox(height: 4),
                    Text(
                      [uses, code.expiresAt == null ? 'No expiry' : 'Until ${_dayFmt.format(code.expiresAt!)}', venues]
                          .join(' · '),
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Switch(value: code.active, activeThumbColor: AppColors.primary, onChanged: onToggle),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.textHint),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Create / edit form. Returns the code to save.
class _CodeForm extends StatefulWidget {
  final DiscountCode? existing;
  final Map<String, String> venueNames;
  const _CodeForm({this.existing, required this.venueNames});

  @override
  State<_CodeForm> createState() => _CodeFormState();
}

class _CodeFormState extends State<_CodeForm> {
  final _form = GlobalKey<FormState>();
  late final _codeCtrl = TextEditingController(text: widget.existing?.code ?? '');
  late final _valueCtrl = TextEditingController(text: _fmt(widget.existing?.value));
  late final _usesCtrl = TextEditingController(text: widget.existing?.maxUses?.toString() ?? '');
  late String _type = widget.existing?.type ?? DiscountCode.percent;
  late DateTime? _expires = widget.existing?.expiresAt;
  late final Set<String> _venues = {...?widget.existing?.venueIds};

  bool get _editing => widget.existing != null;

  static String _fmt(double? v) =>
      v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  @override
  void dispose() {
    _codeCtrl.dispose();
    _valueCtrl.dispose();
    _usesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expires ?? now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 3)),
      helpText: 'Last day the code works',
    );
    // Works until the end of the chosen day.
    if (picked != null) setState(() => _expires = DateTime(picked.year, picked.month, picked.day, 23, 59, 59));
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final uses = _usesCtrl.text.trim();
    Navigator.pop(
      context,
      DiscountCode(
        code: DiscountCode.normalize(_codeCtrl.text),
        type: _type,
        value: double.parse(_valueCtrl.text.trim()),
        maxUses: uses.isEmpty ? null : int.parse(uses),
        usedCount: widget.existing?.usedCount ?? 0,
        expiresAt: _expires,
        venueIds: _venues.toList(),
        active: widget.existing?.active ?? true,
        createdAt: widget.existing?.createdAt ?? DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final percent = _type == DiscountCode.percent;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Text(_editing ? 'Edit ${widget.existing!.code}' : 'New discount code',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 16),
              TextFormField(
                controller: _codeCtrl,
                enabled: !_editing,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Code', hintText: 'e.g. WELCOME20'),
                validator: (v) {
                  final c = DiscountCode.normalize(v ?? '');
                  if (c.length < 3) return 'At least 3 characters';
                  if (c.length > 20) return 'At most 20 characters';
                  if (!RegExp(r'^[A-Z0-9_-]+$').hasMatch(c)) return 'Letters, numbers, - and _ only';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              const Text('Discount', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: DiscountCode.percent, label: Text('Percentage'), icon: Icon(Icons.percent_rounded)),
                  ButtonSegment(value: DiscountCode.fixed, label: Text('Amount (EGP)'), icon: Icon(Icons.payments_outlined)),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _valueCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: percent ? 'Percent off' : 'EGP off',
                  suffixText: percent ? '%' : 'EGP',
                  helperText: 'Taken off what the player pays in the app',
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim());
                  if (n == null || n <= 0) return 'Enter a number above 0';
                  if (percent && n > 100) return 'At most 100%';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _usesCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'How many times it can be used',
                  helperText: _editing
                      ? 'Used ${widget.existing!.usedCount} times so far. Leave empty for no limit.'
                      : 'Leave empty for no limit',
                ),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return null;
                  final n = int.tryParse(t);
                  if (n == null || n < 1) return 'Enter a whole number, 1 or more';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_rounded),
                title: Text(_expires == null ? 'No expiry date' : 'Works until ${_dayFmt.format(_expires!)}'),
                subtitle: const Text('Optional'),
                trailing: _expires == null
                    ? TextButton(onPressed: _pickExpiry, child: const Text('Set date'))
                    : TextButton(onPressed: () => setState(() => _expires = null), child: const Text('Remove')),
                onTap: _pickExpiry,
              ),
              const SizedBox(height: 4),
              const Text('Venues', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 4),
              Text(_venues.isEmpty ? 'Works at every venue. Pick venues to limit it.' : 'Only works at the venues picked.',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in widget.venueNames.entries)
                    FilterChip(
                      label: Text(e.value),
                      selected: _venues.contains(e.key),
                      selectedColor: AppColors.primary.withValues(alpha: 0.15),
                      checkmarkColor: AppColors.primary,
                      onSelected: (on) => setState(() => on ? _venues.add(e.key) : _venues.remove(e.key)),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _save,
                child: Text(_editing ? 'Save' : 'Create code'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

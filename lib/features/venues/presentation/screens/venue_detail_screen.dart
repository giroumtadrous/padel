import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/data/models/time_slot_model.dart';
import 'package:padel/features/booking/data/services/booking_service.dart';
import 'package:padel/features/booking/data/services/slot_alert_service.dart';
import 'package:padel/features/booking/presentation/bloc/booking_bloc.dart';
import 'package:padel/features/booking/presentation/bloc/booking_event.dart';
import 'package:padel/features/booking/presentation/bloc/booking_state.dart';
import 'package:padel/features/venues/data/models/court_model.dart';
import 'package:padel/features/venues/data/models/venue_model.dart';
import 'package:padel/features/venues/presentation/bloc/venues_bloc.dart';
import 'package:padel/features/venues/presentation/bloc/venues_event.dart';
import 'package:padel/features/venues/presentation/bloc/venues_state.dart';
import 'package:padel/core/widgets/liquid_glass.dart';
import 'package:padel/features/venues/presentation/widgets/venue_filters.dart';

class VenueDetailScreen extends StatefulWidget {
  final String venueId;

  /// Day to open on (e.g. from a "slot is free" notification).
  final DateTime? initialDate;
  const VenueDetailScreen({super.key, required this.venueId, this.initialDate});

  @override
  State<VenueDetailScreen> createState() => _VenueDetailScreenState();
}

class _VenueDetailScreenState extends State<VenueDetailScreen> {
  late DateTime _selectedDate = _startDate();
  CourtModel? _selectedCourt;
  final List<TimeSlotModel> _selectedSlots = [];

  // Courts x time grid: loaded once per date change (a one-shot fetch, not a
  // live stream — good enough for browsing/picking; the actual hold/confirm
  // step still re-validates availability atomically server-side).
  Map<String, List<TimeSlotModel>> _slotsByCourt = {};

  /// Taken slots (ids) the player asked to be told about when they free up.
  Set<String> _alertSlotIds = {};
  late final _alerts = SlotAlertService();
  bool _gridLoading = false;
  String? _loadedForDateKey;

  static final _dateLabelFmt = DateFormat('EEE');
  static final _dateDayFmt = DateFormat('d');
  static final _timeFmt = DateFormat('HH:mm');
  static final _dateKeyFmt = DateFormat('yyyy-MM-dd');

  DateTime _startDate() {
    final now = DateTime.now();
    final d = widget.initialDate;
    final today = DateTime(now.year, now.month, now.day);
    if (d == null || d.isBefore(today) || d.difference(today).inDays > 13) return now;
    return d;
  }

  @override
  void initState() {
    super.initState();
    // BookingBloc is a single app-wide instance, so it may still be holding
    // state left over from a previous visit (a completed/errored booking,
    // an unreleased hold, etc). Reset it so this visit always starts fresh.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<BookingBloc>().add(const ResetBooking());
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VenuesBloc, VenuesState>(
      builder: (context, state) {
        if (state is VenueDetailLoading || state is VenuesLoading) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: AppLoadingSpinner(),
          );
        }
        if (state is VenuesError) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(),
            body: AppErrorView(
              message: state.message,
              onRetry: () => context.read<VenuesBloc>().add(
                LoadVenueDetail(widget.venueId),
              ),
            ),
          );
        }
        if (state is VenueDetailLoaded) {
          return _buildContent(context, state.venue, state.courts);
        }
        return const Scaffold(
          backgroundColor: AppColors.background,
          body: AppLoadingSpinner(),
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    VenueModel venue,
    List<CourtModel> courts,
  ) {
    _loadGridIfNeeded(venue, courts);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildHero(context, venue)),
          SliverToBoxAdapter(child: _buildInfoChips(venue, courts)),
          SliverToBoxAdapter(child: _buildDateStrip(venue, courts)),
          SliverToBoxAdapter(child: _buildCourtsTimeGrid(venue, courts)),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
      // Book button at bottom
      bottomNavigationBar: _buildBookBar(context, venue),
    );
  }

  Future<void> _openMaps(VenueModel venue) async {
    final query = '${venue.address}, ${venue.city}';
    final stored = venue.googleMapsUrl?.trim() ?? '';
    final fallback = Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}');
    final uri = stored.isNotEmpty
        ? Uri.parse(stored)
        : venue.latitude != 0.0 && venue.longitude != 0.0
            ? Uri.parse('https://www.google.com/maps/search/?api=1&query=${venue.latitude},${venue.longitude}')
            : fallback;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        await launchUrl(fallback, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      await launchUrl(fallback);
    }
  }

  /// Big photo (or court illustration) with the venue's name on top.
  Widget _buildHero(BuildContext context, VenueModel venue) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: 250 + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (venue.imageUrls.isNotEmpty)
            Image.network(
              venue.imageUrls.first,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const _HeroArt(),
            )
          else
            const _HeroArt(),
          // Darken the bottom so the text stays readable on any photo.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x55000000), Color(0x00000000), Color(0xCC0B1F3A)],
                stops: [0, 0.35, 1],
              ),
            ),
          ),
          Positioned(
            top: top + 8,
            left: 12,
            right: 12,
            child: Row(
              children: [
                _GlassCircle(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onTap: () => context.canPop() ? context.pop() : context.go('/venues'),
                ),
                const Spacer(),
                _GlassCircle(
                  icon: Icons.directions_rounded,
                  tooltip: 'Directions',
                  onTap: () => _openMaps(venue),
                ),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  venue.name,
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.star_rounded, size: 18, color: AppColors.gold),
                    const SizedBox(width: 3),
                    Text(
                      venue.reviewCount > 0
                          ? '${venue.rating.toStringAsFixed(1)} (${venue.reviewCount})'
                          : 'New',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 12),
                    const Icon(Icons.location_on_rounded, size: 16, color: Colors.white70),
                    const SizedBox(width: 2),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _openMaps(venue),
                        child: Text(
                          venue.address.isNotEmpty ? '${venue.address}, ${venue.city}' : venue.city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, decoration: TextDecoration.underline, decorationColor: Colors.white54),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Open now · from EGP X/hr · N courts · amenities.
  Widget _buildInfoChips(VenueModel venue, List<CourtModel> courts) {
    final minPrice = courts.isNotEmpty
        ? courts.map((c) => c.offPeakPrice).reduce((a, b) => a < b ? a : b)
        : null;
    final open = venue.isOpenAt(DateTime.now());
    final chips = <(IconData, String, Color)>[
      (Icons.schedule_rounded, '${open ? 'Open now' : 'Closed'} · ${venue.hoursLabel}', open ? AppColors.success : AppColors.textSecondary),
      if (minPrice != null) (Icons.sell_rounded, 'From EGP ${minPrice.toInt()}/hr', AppColors.primary),
      (Icons.sports_tennis_rounded, '${courts.length} court${courts.length == 1 ? '' : 's'}', AppColors.secondary),
      if (venue.amenities.hasParking) (Icons.local_parking_rounded, 'Parking', AppColors.navy),
      if (venue.amenities.hasShowers) (Icons.shower_rounded, 'Showers', AppColors.navy),
      if (venue.amenities.hasRacketRental) (Icons.sports_tennis_rounded, 'Rackets', AppColors.navy),
      if (venue.amenities.hasCafe) (Icons.local_cafe_rounded, 'Café', AppColors.navy),
    ];
    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final (icon, label, color) = chips[i];
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildDateStrip(VenueModel venue, List<CourtModel> courts) {
    final today = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pick a day',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 14,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final date = today.add(Duration(days: i));
                final isSelected = _selectedDate.year == date.year &&
                    _selectedDate.month == date.month &&
                    _selectedDate.day == date.day;
                final top = i == 0 ? 'Today' : i == 1 ? 'Tmrw' : _dateLabelFmt.format(date);
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedDate = date;
                      _selectedSlots.clear();
                      _selectedCourt = null;
                    });
                    context.read<BookingBloc>().add(const ResetBooking());
                    _loadGrid(venue, courts);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 58,
                    decoration: BoxDecoration(
                      gradient: isSelected ? AppColors.primaryGradient : null,
                      color: isSelected ? null : AppColors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: isSelected ? Colors.transparent : AppColors.divider),
                      boxShadow: isSelected
                          ? [BoxShadow(color: AppColors.primary.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))]
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          top,
                          style: TextStyle(
                            fontSize: 11,
                            color: isSelected ? Colors.white.withValues(alpha: 0.9) : AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _dateDayFmt.format(date),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.white : AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          DateFormat('MMM').format(date),
                          style: TextStyle(
                            fontSize: 10,
                            color: isSelected ? Colors.white.withValues(alpha: 0.85) : AppColors.textHint,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Triggers the grid fetch at most once per date (guarded so rebuilds from
  /// unrelated state changes — e.g. the booking hold listener — don't
  /// refetch on every frame).
  void _loadGridIfNeeded(VenueModel venue, List<CourtModel> courts) {
    final key = _dateKeyFmt.format(_selectedDate);
    if (_loadedForDateKey == key || _gridLoading) return;
    _loadGrid(venue, courts);
  }

  void _loadGrid(VenueModel venue, List<CourtModel> courts) {
    final key = _dateKeyFmt.format(_selectedDate);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() => _gridLoading = true);
      try {
        final result = await context
            .read<BookingService>()
            .getVenueSlotsForDate(
              venueId: venue.id,
              courts: courts,
              date: _selectedDate,
              openingHour: venue.openingHour,
              closingHour: venue.closingHour,
            );
        final uid = _currentUserId(context);
        var alerts = <String>{};
        // Alerts are a nice-to-have: never let them break the slot grid.
        try {
          if (uid != null) alerts = await _alerts.watchedSlotIds(uid: uid, venueId: venue.id, date: key);
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _slotsByCourt = result;
          _alertSlotIds = alerts;
          _loadedForDateKey = key;
          _gridLoading = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _gridLoading = false);
      }
    });
  }

  Widget _buildCourtsTimeGrid(VenueModel venue, List<CourtModel> courts) {
    if (_gridLoading && _slotsByCourt.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    final hasAny = _slotsByCourt.values.any((s) => s.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Pick a time',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
              _LegendDot(color: AppColors.primary, label: 'Selected'),
              const SizedBox(width: 10),
              _LegendDot(color: AppColors.textHint, label: 'Taken'),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Each slot is 30 minutes — tap more than one in a row for a longer game. '
            'Tap a taken slot to be notified if it frees up.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (!hasAny)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('No slots for this day. Try another date.', style: TextStyle(color: AppColors.textSecondary)),
            )
          else
            for (final court in courts) _buildCourtCard(venue, court),
        ],
      ),
    );
  }

  /// One court: all its slots, one after another.
  Widget _buildCourtCard(VenueModel venue, CourtModel court) {
    final slots = [...(_slotsByCourt[court.id] ?? const <TimeSlotModel>[])]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    if (slots.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _selectedCourt?.id == court.id ? AppColors.primary : AppColors.border),
        boxShadow: [BoxShadow(color: AppColors.navy.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.sports_tennis_rounded, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(court.name,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ),
              Text('from EGP ${court.offPeakPrice.toInt()}/hr',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final s in slots) _buildSlotChip(venue, court, s)],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildSlotChip(VenueModel venue, CourtModel court, TimeSlotModel slot) {
    final isSelected = _selectedSlots.any((s) => s.id == slot.id);
    final isPast = slot.startTime.isBefore(DateTime.now());
    final isBooked = slot.status == SlotStatus.booked ||
        slot.status == SlotStatus.maintenance ||
        (slot.status == SlotStatus.held && slot.heldBy != _currentUserId(context));
    final isUnavailable = isBooked || isPast;
    // Taken but still ahead: the player can ask to be told if it frees up.
    final canAlert = isBooked && !isPast;
    final alertOn = canAlert && _alertSlotIds.contains(slot.id);

    final Color subColor;
    if (isSelected) {
      subColor = Colors.white70;
    } else if (alertOn) {
      subColor = AppColors.secondary;
    } else if (canAlert) {
      subColor = AppColors.textSecondary;
    } else {
      subColor = AppColors.textHint;
    }

    return GestureDetector(
      onTap: canAlert
          ? () => _toggleAlert(venue, court, slot)
          : (isUnavailable ? null : () => _toggleSlot(court, slot)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 74,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          gradient: isSelected ? AppColors.primaryGradient : null,
          color: isSelected ? null : (isUnavailable ? AppColors.cardElevated : AppColors.card),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? Colors.transparent
                : alertOn
                    ? AppColors.secondary
                    : (isUnavailable ? AppColors.cardElevated : AppColors.divider),
          ),
        ),
        child: Column(
          children: [
            Text(
              _timeFmt.format(slot.startTime),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : (isUnavailable ? AppColors.textHint : AppColors.textPrimary),
                decoration: isBooked && !isSelected ? TextDecoration.lineThrough : null,
              ),
            ),
            if (canAlert)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    alertOn ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                    size: 12,
                    color: subColor,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    alertOn ? 'On' : 'Notify',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: subColor),
                  ),
                ],
              )
            else
              Text(
                isPast ? 'Passed' : 'EGP ${slot.price.toInt()}',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: subColor),
              ),
          ],
        ),
      ),
    );
  }

  /// Turns the "tell me when it's free" alert for a taken slot on or off.
  Future<void> _toggleAlert(VenueModel venue, CourtModel court, TimeSlotModel slot) async {
    final uid = _currentUserId(context);
    if (uid == null) return;
    final on = !_alertSlotIds.contains(slot.id);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _alertSlotIds = on ? {..._alertSlotIds, slot.id} : ({..._alertSlotIds}..remove(slot.id)));
    try {
      if (on) {
        await _alerts.watch(uid: uid, slot: slot, venueName: venue.name, courtName: court.name);
      } else {
        await _alerts.unwatch(uid: uid, venueId: slot.venueId, slotId: slot.id);
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(on
              ? "We'll notify you if ${court.name} at ${_timeFmt.format(slot.startTime)} becomes free."
              : 'Alert turned off.'),
        ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _alertSlotIds = on ? ({..._alertSlotIds}..remove(slot.id)) : {..._alertSlotIds, slot.id});
      messenger.showSnackBar(const SnackBar(
        content: Text("Couldn't update the alert. Please try again."),
        backgroundColor: AppColors.error,
      ));
    }
  }

  String? _currentUserId(BuildContext context) {
    final authState = context.read<AuthBloc>().state;
    return authState is AuthAuthenticated ? authState.user.uid : null;
  }

  /// Toggles a slot in/out of the selection. Tapping an already-selected slot
  /// removes it (from either end of the run); tapping a new slot only adds it
  /// if it's immediately adjacent to the current contiguous selection, so the
  /// resulting booking always spans one continuous time range. Tapping a slot
  /// on a *different* court than the current selection starts a fresh
  /// selection there instead — a booking can only ever be for one court.
  void _toggleSlot(CourtModel court, TimeSlotModel slot) {
    if (_selectedCourt?.id != court.id) {
      setState(() {
        _selectedCourt = court;
        _selectedSlots
          ..clear()
          ..add(slot);
      });
      return;
    }

    setState(() {
      final idx = _selectedSlots.indexWhere((s) => s.id == slot.id);
      if (idx != -1) {
        final isAtEdge =
            slot.id == _selectedSlots.first.id ||
            slot.id == _selectedSlots.last.id;
        if (isAtEdge) {
          _selectedSlots.removeAt(idx);
        } else {
          _showSnack('Remove slots from the start or end of your selection');
        }
        return;
      }

      if (_selectedSlots.isEmpty) {
        _selectedSlots.add(slot);
        return;
      }

      if (slot.startTime.isAtSameMomentAs(_selectedSlots.last.endTime)) {
        _selectedSlots.add(slot);
      } else if (slot.endTime.isAtSameMomentAs(
        _selectedSlots.first.startTime,
      )) {
        _selectedSlots.insert(0, slot);
      } else {
        _showSnack('Please select consecutive time slots');
      }
    });
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildBookBar(BuildContext context, VenueModel venue) {
    final totalPrice = _selectedSlots.fold(0.0, (sum, s) => sum + s.price);
    final hasSelection = _selectedSlots.isNotEmpty;
    final authState = context.read<AuthBloc>().state;
    final isAuthenticated = authState is AuthAuthenticated;

    return BlocListener<BookingBloc, BookingState>(
      listener: (context, state) {
        if (state is SlotHeld) {
          context.push(
            '/booking/confirm',
            extra: {
              'venueName': venue.name,
              'courtName': _selectedCourt?.name ?? '',
            },
          );
        } else if (state is BookingError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message),
              backgroundColor: AppColors.error,
            ),
          );
        }
      },
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SafeArea(
          top: false,
          child: BlocBuilder<BookingBloc, BookingState>(
            builder: (context, bookingState) {
              final isLoading = bookingState is SlotHolding;
              final buttonLabel = !isAuthenticated
                  ? 'Sign in to book'
                  : hasSelection
                  ? 'Book for EGP ${totalPrice.toStringAsFixed(0)}'
                  : 'Select a time slot';
              return ElevatedButton(
                onPressed: hasSelection && !isLoading
                    ? () => isAuthenticated
                          ? _holdSlot(context)
                          : _promptSignIn(context)
                    : null,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: hasSelection
                      ? AppColors.primary
                      : AppColors.textHint,
                ),
                child: isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        buttonLabel,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _holdSlot(BuildContext context) {
    if (_selectedSlots.isEmpty) return;
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) {
      _promptSignIn(context);
      return;
    }

    context.read<BookingBloc>().add(
      HoldSlots(slots: List.of(_selectedSlots), userId: authState.user.uid),
    );
  }

  void _promptSignIn(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign in to book'),
        content: const Text(
          'Court availability is public, but booking a court requires an account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.push('/login');
            },
            child: const Text('Go to login'),
          ),
        ],
      ),
    );
  }
}

class _GlassCircle extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _GlassCircle({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(22),
      tint: Colors.black,
      opacity: 0.25,
      shadow: false,
      child: Material(
        type: MaterialType.transparency,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

/// Fallback header art when a venue has no photo: navy gradient + court.
class _HeroArt extends StatelessWidget {
  const _HeroArt();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.navyGradient),
      alignment: const Alignment(0, -0.1),
      child: Opacity(
        opacity: 0.35,
        child: CustomPaint(size: const Size(240, 120), painter: _CourtHeroPainter()),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _CourtHeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final w = size.width;
    final h = size.height;

    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), paint);
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), paint);
    canvas.drawLine(
      Offset(w * 0.25, h * 0.2),
      Offset(w * 0.25, h * 0.8),
      paint,
    );
    canvas.drawLine(
      Offset(w * 0.75, h * 0.2),
      Offset(w * 0.75, h * 0.8),
      paint,
    );
    canvas.drawLine(Offset(w * 0.25, h / 2), Offset(w * 0.75, h / 2), paint);
    paint.strokeWidth = 4;
    canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

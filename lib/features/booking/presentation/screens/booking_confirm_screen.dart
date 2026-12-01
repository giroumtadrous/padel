import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/core/services/notification_service.dart';
import 'package:padel/core/services/payment_proof_storage_service.dart';
import 'package:padel/core/widgets/app_button.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/presentation/bloc/booking_bloc.dart';
import 'package:padel/features/booking/presentation/bloc/booking_event.dart';
import 'package:padel/features/booking/presentation/bloc/booking_state.dart';
import 'package:padel/features/booking/presentation/widgets/cancellation_policy_dialog.dart';
import 'package:padel/features/booking/domain/booking_pricing.dart';
import 'package:padel/core/widgets/round_icon_button.dart';
import 'package:padel/core/widgets/send_money_card.dart';
import 'package:padel/core/errors/friendly_error.dart';
import 'package:padel/features/discounts/data/models/discount_code.dart';
import 'package:padel/features/discounts/data/services/discount_service.dart';

class BookingConfirmScreen extends StatefulWidget {
  final String venueName;
  final String courtName;

  /// Injectable for tests/previews; defaults to Firestore.
  final DiscountService? discountService;

  const BookingConfirmScreen({
    super.key,
    required this.venueName,
    required this.courtName,
    this.discountService,
  });

  @override
  State<BookingConfirmScreen> createState() => _BookingConfirmScreenState();
}

class _BookingConfirmScreenState extends State<BookingConfirmScreen> {
  String _selectedPayment = AppConstants.paymentInstaPay;

  late final PaymentProofStorageService _proofStorage = PaymentProofStorageService.instance;
  XFile? _proofImage;
  bool _uploadingProof = false;
  bool _policyDialogShown = false;

  // Cached once we have a real hold, so the UI keeps showing the booking
  // summary through BookingInProgress/BookingSuccess instead of flashing a
  // "No slot selected" fallback while the confirmation is in flight.
  SlotHeld? _lastHeld;

  // Discount code
  final _codeCtrl = TextEditingController();
  DiscountCode? _code;
  bool _checkingCode = false;
  String? _codeError;

  /// True when the discount covers the whole in-app payment.
  bool _nothingToPay = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  static final _dateFmt = DateFormat('EEE, MMM d');
  static final _timeFmt = DateFormat('HH:mm');

  bool get _isManualPayment => !_nothingToPay && AppConstants.manualPaymentMethods.contains(_selectedPayment);
  bool get _isCardPayment => !_nothingToPay && _selectedPayment == AppConstants.paymentCard;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BookingBloc, BookingState>(
      listener: (context, state) async {
        if (state is BookingSuccess) {
          final booking = state.booking;
          // Only say "confirmed" when it is — transfers wait for Malaaby.
          if (booking.paymentStatus == AppConstants.paymentPaid) {
            await NotificationService().showBookingConfirmation(
              venueName: booking.venueName,
              date: _dateFmt.format(booking.startTime),
              time: _timeFmt.format(booking.startTime),
            );
          }

          // Straight to My Bookings with the new booking opened.
          if (context.mounted) {
            context.go('/bookings?booking=${booking.id}&new=1');
          }
        } else if (state is BookingError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.message), backgroundColor: AppColors.error),
          );
        }
      },
      builder: (context, state) {
        if (state is SlotHeld) _lastHeld = state;
        final held = state is SlotHeld ? state : _lastHeld;

        if (held == null) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(title: const Text('Confirm Booking')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No slot selected.'),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('Go back'),
                  ),
                ],
              ),
            ),
          );
        }

        final authState = context.read<AuthBloc>().state;
        final user = authState is AuthAuthenticated ? authState.user : null;

        final pricing = BookingPricing.calculate(
          courtPrice: held.totalPrice,
          durationMinutes: held.durationMinutes,
        );
        final double discount = _code?.discountOn(pricing.payOnline) ?? 0;
        final double depositAmount = pricing.payOnlineAfter(discount);
        _nothingToPay = depositAmount <= 0;
        final bool walletSufficient =
            (user?.walletBalance ?? 0) >= depositAmount;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: const Text('Confirm Booking'),
            leading: BackButton(
              onPressed: () {
                context.read<BookingBloc>().add(ReleaseHold(authState is AuthAuthenticated ? authState.user.uid : ''));
                context.pop();
              },
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildBookingSummary(context, held),
                const SizedBox(height: 20),

                // Discount first, so the amount to send below is already right.
                _buildDiscountSection(held),
                const SizedBox(height: 20),

                // Payment method
                if (!_nothingToPay) ...[
                  _buildPaymentSection(user?.walletBalance ?? 0, walletSufficient),
                  const SizedBox(height: 20),
                ],

                // Payment proof (manual transfer methods only)
                if (_isManualPayment) ...[
                  _buildPaymentProofSection(depositAmount),
                  const SizedBox(height: 20),
                ],

                // Total row
                _buildTotalRow(pricing, held.durationMinutes, discount, depositAmount),
                const SizedBox(height: 20),

                AppButton(
                  label: _nothingToPay
                      ? 'Confirm booking'
                      : _isCardPayment
                          ? 'Enter Card Details (EGP ${depositAmount.toStringAsFixed(0)})'
                          : 'Pay EGP ${depositAmount.toStringAsFixed(0)} & Confirm',
                  isLoading: state is BookingInProgress || _uploadingProof,
                  onPressed: () => _proceed(context),
                ),
                const SizedBox(height: 12),
                AppButton(
                  label: 'Cancel',
                  isOutlined: true,
                  onPressed: () {
                    context.read<BookingBloc>().add(ReleaseHold(authState is AuthAuthenticated ? authState.user.uid : ''));
                    context.pop();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBookingSummary(BuildContext context, SlotHeld held) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          _SummaryRow(icon: Icons.sports_tennis_rounded, label: 'Venue', value: widget.venueName),
          const Divider(height: 20),
          _SummaryRow(icon: Icons.grid_view_rounded, label: 'Court', value: widget.courtName),
          const Divider(height: 20),
          _SummaryRow(
            icon: Icons.calendar_today_rounded,
            label: 'Date',
            value: _dateFmt.format(held.startTime),
          ),
          const Divider(height: 20),
          _SummaryRow(
            icon: Icons.access_time_rounded,
            label: 'Time',
            value: '${_timeFmt.format(held.startTime)} — ${_timeFmt.format(held.endTime)}',
          ),
          const Divider(height: 20),
          _SummaryRow(
            icon: Icons.timer_outlined,
            label: 'Duration',
            value: '${held.durationMinutes} min${held.slots.length > 1 ? ' (${held.slots.length} slots)' : ''}',
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentSection(double walletBalance, bool walletSufficient) {
    final methods = [
      (AppConstants.paymentInstaPay, Icons.send_rounded, 'InstaPay', false, null),
      (AppConstants.paymentVodafone, Icons.phone_android_rounded, 'Mobile wallet', false,
          const Text('Vodafone Cash, Orange…', style: TextStyle(color: AppColors.textHint, fontSize: 11))),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Payment Method',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            children: [
              ...methods.map((m) {
                final isSelected = _selectedPayment == m.$1;
                return _PaymentOption(
                  icon: m.$2,
                  label: m.$3,
                  isSelected: isSelected,
                  disabled: m.$4,
                  suffix: m.$5,
                  onTap: () => setState(() => _selectedPayment = m.$1),
                );
              }),
              // Wallet option
              _PaymentOption(
                icon: Icons.account_balance_wallet_rounded,
                label:
                    'Wallet (Balance: EGP ${walletBalance.toStringAsFixed(2)})',
                isSelected: _selectedPayment == AppConstants.paymentWallet,
                disabled: !walletSufficient,
                suffix: !walletSufficient
                    ? const Text(
                        'Insufficient',
                        style: TextStyle(color: AppColors.error, fontSize: 11),
                      )
                    : null,
                onTap: walletSufficient
                    ? () => setState(() => _selectedPayment = AppConstants.paymentWallet)
                    : null,
              ),
            ],
          ),
        ),
        if (_isManualPayment) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.secondary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.secondary.withOpacity(0.2)),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline_rounded, color: AppColors.secondary, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Please send the money to the number the admin assigns to his court, then upload the screenshot below.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDiscountSection(SlotHeld held) {
    final code = _code;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: code != null ? AppColors.success : AppColors.divider),
      ),
      child: code != null
          ? Row(
              children: [
                const Icon(Icons.local_offer_rounded, color: AppColors.success, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(code.code,
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      Text('${code.label} what you pay in the app',
                          style: const TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _code = null;
                    _codeCtrl.clear();
                  }),
                  child: const Text('Remove'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Discount code',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _applyCode(held),
                        onChanged: (_) {
                          if (_codeError != null) setState(() => _codeError = null);
                        },
                        decoration: InputDecoration(
                          hintText: 'Enter code',
                          errorText: _codeError,
                          isDense: true,
                          prefixIcon: const Icon(Icons.local_offer_outlined, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: _checkingCode ? null : () => _applyCode(held),
                        child: _checkingCode
                            ? const SizedBox(
                                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Future<void> _applyCode(SlotHeld held) async {
    final input = DiscountCode.normalize(_codeCtrl.text);
    if (input.isEmpty) {
      setState(() => _codeError = 'Enter a code first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _checkingCode = true;
      _codeError = null;
    });
    try {
      final code = await (widget.discountService ?? DiscountService()).find(input);
      if (!mounted) return;
      final problem = code == null ? 'That code does not exist.' : code.problemFor(held.venueId, DateTime.now());
      setState(() {
        _code = problem == null ? code : null;
        _codeError = problem;
      });
    } catch (e) {
      if (mounted) setState(() => _codeError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _checkingCode = false);
    }
  }

  Widget _buildTotalRow(BookingPricing pricing, int durationMinutes, double discount, double payNow) {
    final slots = (durationMinutes / AppConstants.slotMinutes).round();
    Widget line(String label, double amount, {bool strong = false, Color? color}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: strong ? 14 : 13,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                  color: strong ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
            Text(
              'EGP ${amount.toStringAsFixed(0)}',
              style: TextStyle(
                fontSize: strong ? 15 : 13,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                color: color ?? (strong ? AppColors.textPrimary : AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('Court price', pricing.courtPrice, strong: true),
          const Divider(height: 20),
          const Text(
            'Pay now in the app',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textHint),
          ),
          const SizedBox(height: 4),
          line('Half of the court price', pricing.venueShare),
          line(
            'Booking fee (EGP ${AppConstants.appFeePerSlot.toStringAsFixed(0)} × $slots slot${slots == 1 ? '' : 's'})',
            pricing.appFee,
          ),
          if (discount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Discount (${_code?.code ?? ''})',
                        style: const TextStyle(fontSize: 13, color: AppColors.success, fontWeight: FontWeight.w600)),
                  ),
                  Text('− EGP ${discount.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 13, color: AppColors.success, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Pay now',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              Text(
                'EGP ${payNow.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          line('Pay at the venue (cash)', pricing.cashAtVenue, strong: true),
          const SizedBox(height: 2),
          line('Total', pricing.playerTotal - discount, color: AppColors.textHint),
        ],
      ),
    );
  }
  Widget _buildPaymentProofSection(double amountToSend) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SendMoneyCard(amount: amountToSend, method: _selectedPayment),
          const SizedBox(height: 14),
          const Text(
            'Payment screenshot',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          const Text(
            'Crop it so the amount and the date are clear.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          if (_proofImage == null)
            Container(
              height: 120,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'No screenshot yet',
                style: TextStyle(color: AppColors.textHint, fontSize: 12),
              ),
            )
          else
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FutureBuilder<Uint8List>(
                    future: _proofImage!.readAsBytes(),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const SizedBox(
                          height: 160,
                          child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                        );
                      }
                      return Image.memory(
                        snapshot.data!,
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      );
                    },
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: RoundIconButton(
                    icon: Icons.close,
                    iconSize: 16,
                    tooltip: 'Remove screenshot',
                    background: Colors.black54,
                    onPressed: _uploadingProof ? null : () => setState(() => _proofImage = null),
                  ),
                ),
                Positioned(
                  top: 6,
                  left: 6,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.black54,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _uploadingProof ? null : _recropProof,
                    icon: const Icon(Icons.crop_rounded, size: 16, color: Colors.white),
                    label: const Text('Crop', style: TextStyle(color: Colors.white)),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _uploadingProof ? null : () => _pickProofImage(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Take photo'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _uploadingProof ? null : () => _pickProofImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _recropProof() async {
    final current = _proofImage;
    if (current == null) return;
    final cropped = await _proofStorage.crop(context, current);
    if (mounted) setState(() => _proofImage = cropped);
  }

  Future<void> _pickProofImage(ImageSource source) async {
    try {
      final image = source == ImageSource.camera
          ? await _proofStorage.pickFromCamera()
          : await _proofStorage.pickFromGallery();
      if (image == null || !mounted) return;
      final cropped = await _proofStorage.crop(context, image);
      if (!mounted) return;
      setState(() => _proofImage = cropped);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick image: $e')),
      );
    }
  }

  /// Card payment needs its own details screen; every other method confirms
  /// right here (manual transfer methods just need the proof photo above;
  /// wallet needs nothing extra at all).
  Future<void> _proceed(BuildContext context) async {
    // Only show the policy dialog once per session
    if (!_policyDialogShown) {
      _policyDialogShown = true;
      await showCancellationPolicyDialog(
        context,
        onAgree: () async {
          if (_isCardPayment) {
            final authState = context.read<AuthBloc>().state;
            if (authState is! AuthAuthenticated) return;
            if (context.mounted) {
              context.push('/booking/card-payment', extra: {
                'venueName': widget.venueName,
                'courtName': widget.courtName,
              });
            }
            return;
          }
          await _confirm(context);
        },
      );
    } else {
      // Policy already shown this session, proceed directly
      if (_isCardPayment) {
        final authState = context.read<AuthBloc>().state;
        if (authState is! AuthAuthenticated) return;
        if (context.mounted) {
          context.push('/booking/card-payment', extra: {
            'venueName': widget.venueName,
            'courtName': widget.courtName,
          });
        }
        return;
      }
      await _confirm(context);
    }
  }

  Future<void> _confirm(BuildContext context) async {
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) return;

    if (_isManualPayment && _proofImage == null) {
      _showSnack(context, 'Please add a photo of your payment screenshot.');
      return;
    }

    final bookingBloc = context.read<BookingBloc>();
    final bookingState = bookingBloc.state;
    if (bookingState is! SlotHeld) return;

    String? proofUrl;
    if (_isManualPayment) {
      setState(() => _uploadingProof = true);
      try {
        proofUrl = await _proofStorage.uploadPaymentProof(
          image: _proofImage!,
          userId: authState.user.uid,
          bookingId: '${bookingState.venueId}_${bookingState.courtId}_${bookingState.slots.first.id}',
        );
      } catch (e) {
        if (!context.mounted) return;
        _showSnack(context, 'Failed to upload payment screenshot: $e');
        setState(() => _uploadingProof = false);
        return;
      }
      if (!context.mounted) return;
      setState(() => _uploadingProof = false);
    }

    bookingBloc.add(ConfirmBooking(
          userId: authState.user.uid,
          venueName: widget.venueName,
          courtName: widget.courtName,
          paymentMethod: _selectedPayment,
          paymentProofUrl: proofUrl,
          discountCode: _code?.code,
        ));
  }

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SummaryRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SummaryRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.primary),
        const SizedBox(width: 10),
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        const Spacer(),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }
}

class _PaymentOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final bool disabled;
  final Widget? suffix;
  final VoidCallback? onTap;

  const _PaymentOption({
    required this.icon,
    required this.label,
    required this.isSelected,
    this.disabled = false,
    this.suffix,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: disabled ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon,
                size: 18,
                color: disabled
                    ? AppColors.textHint
                    : isSelected
                        ? AppColors.primary
                        : AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: disabled ? AppColors.textHint : AppColors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (suffix != null) suffix!,
            if (!disabled)
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: isSelected ? AppColors.primary : AppColors.textHint,
                size: 18,
              ),
          ],
        ),
      ),
    );
  }
}

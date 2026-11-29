class AppConstants {
  static const String appName = 'Malaaby';

  static const List<int> slotDurations = [60, 90, 120];
  static const double minSkillLevel = 1.0;
  static const double maxSkillLevel = 7.0;
  static const int slotHoldMinutes = 5;
  static const int maxMatchPlayers = 4;

  // Firestore collections
  static const String usersCollection = 'users';
  static const String venuesCollection = 'venues';
  static const String courtsSubcollection = 'courts';
  static const String slotsSubcollection = 'slots';
  static const String bookingsCollection = 'bookings';
  static const String openMatchesCollection = 'open_matches';
  static const String reviewsCollection = 'reviews';
  static const String tournamentsCollection = 'tournaments';
  static const String marketItemsCollection = 'market_items';
  static const String skillRequestsCollection = 'skill_requests';
  static const String notificationsCollection = 'notifications';

  // Used to detach business records from a deleted account while preserving
  // venue/admin history where needed.
  static const String deletedAccountUserId = 'deleted-account';
  static const String deletedAccountDisplayName = 'Deleted account';

  static const String rolePlayer = 'player';
  static const String roleAdmin = 'admin';

  static const String sideForerhand = 'forehand';
  static const String sideBackhand = 'backhand';

  static const String statusAvailable = 'available';
  static const String statusHeld = 'held';
  static const String statusBooked = 'booked';
  static const String statusMaintenance = 'maintenance';

  static const String bookingUpcoming = 'upcoming';
  static const String bookingCompleted = 'completed';
  static const String bookingCancelled = 'cancelled';

  static const String matchOpen = 'open';
  static const String matchFull = 'full';
  static const String matchCancelled = 'cancelled';
  static const String matchCompleted = 'completed';

  static const String tournamentScheduled = 'scheduled';
  static const String tournamentCancelled = 'cancelled';
  static const String tournamentCompleted = 'completed';

  static const String marketItemActive = 'active';
  static const String marketItemSold = 'sold';
  static const String marketItemRemoved = 'removed';

  static const String skillRequestPending = 'pending';
  static const String skillRequestApproved = 'approved';
  static const String skillRequestRejected = 'rejected';

  // Payment methods
  static const String paymentCard = 'card';
  static const String paymentVodafone = 'vodafone_cash';
  static const String paymentFawry = 'fawry';
  static const String paymentInstaPay = 'instapay';
  static const String paymentWallet = 'wallet';

  // Where players send InstaPay / mobile-wallet transfers (bookings and
  // wallet top-ups). Malaaby checks the screenshot and confirms.
  static const String paymentReceiverNumber = '01283567813';

  // Manual (non-instant) payment methods require photo proof + admin review.
  static const List<String> manualPaymentMethods = [
    paymentVodafone,
    paymentFawry,
    paymentInstaPay,
  ];

  // Payment (deposit) statuses
  static const String paymentPending = 'pending_verification';
  static const String paymentPaid = 'paid';
  static const String paymentRejected = 'rejected';

  // Booking payments (see BookingPricing): the player pays half the court
  // price + Malaaby's fee online, and the other half in cash at the venue.
  // Malaaby keeps the fee (15 EGP per 30-min slot = 30 EGP/hour) and pays the
  // venue the half it collected online.
  static const int slotMinutes = 30;
  static const double appFeePerSlot = 15.0;
}

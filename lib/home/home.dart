import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/Home_options/driving_time_sheet.dart';
import 'package:riden_driver_app/Home_options/earnings_sheet.dart';
import 'package:riden_driver_app/Home_options/home_options_sheet.dart';
import 'package:riden_driver_app/Home_options/insurance_certificate_sheet.dart';
import 'package:riden_driver_app/Home_options/payout_detail_sheet.dart';
import 'package:riden_driver_app/Home_options/payout_history_sheet.dart';
import 'package:riden_driver_app/Home_options/record_check_sheet.dart';
import 'package:riden_driver_app/Home_options/way_bill_sheet.dart';
import 'package:riden_driver_app/Menu/About_us/about_us.dart';
import 'package:riden_driver_app/Menu/About_us/faq_sheet.dart';
import 'package:riden_driver_app/Menu/About_us/legal_sheet.dart';
import 'package:riden_driver_app/Menu/About_us/terms_sheet.dart';
import 'package:riden_driver_app/Menu/Account/account.dart';
import 'package:riden_driver_app/Menu/Account/email_verification_sheet.dart';
import 'package:riden_driver_app/Menu/Activities/activities.dart';
import 'package:riden_driver_app/Menu/Activities/ride_detail_screen.dart';
import 'package:riden_driver_app/Menu/Complaint/complaint.dart';
import 'package:riden_driver_app/Menu/Complaint/complaint_detail.dart';
import 'package:riden_driver_app/Menu/Complaint/complaints_list.dart';
import 'package:riden_driver_app/Menu/Document/documents_sheet.dart';
import 'package:riden_driver_app/Menu/Settings/change_password.dart';
import 'package:riden_driver_app/Menu/Settings/delete_account_sheet.dart';
import 'package:riden_driver_app/Menu/Settings/password changed.dart';
import 'package:riden_driver_app/Menu/Settings/set_new_password.dart';
import 'package:riden_driver_app/Menu/Settings/settings_sheet.dart';
import 'package:riden_driver_app/Menu/Support/support_sheet.dart';
import 'package:riden_driver_app/Menu/Vehicles/add_new_car.dart';
import 'package:riden_driver_app/Menu/Vehicles/vehicle_documents_sheet.dart';
import 'package:riden_driver_app/Menu/Vehicles/vehicle_settings.dart';
import 'package:riden_driver_app/Registration/activation_status_screen.dart';
import 'package:riden_driver_app/Registration/add_car_details_sheet.dart';
import 'package:riden_driver_app/Registration/bank_details_sheet.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart'
    show openPhoneVerifyGate;
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/controllers/matching_hints_controller.dart';
import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/models/payout.dart';
import 'package:riden_driver_app/models/ride_ending.dart';
import 'package:riden_driver_app/screens/airport_queue/airport_queue_screen.dart';
import 'package:riden_driver_app/screens/earnings/earnings_records_screen.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_banner.dart';
import 'package:riden_driver_app/screens/photo_check/photo_check_screen.dart';
import 'package:riden_driver_app/screens/trip_issues/my_reports_sheet.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:riden_driver_app/services/go_online_email_policy.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/offer_risk_gate.dart';
import 'package:riden_driver_app/services/photo_verification_push.dart';
import 'package:riden_driver_app/services/server_offline_service.dart';
import 'package:riden_driver_app/services/staff_messages.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/theme_extensions.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/trip_summary.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/p1_trip_lifecycle.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/widgets/arsb_card_queue_host.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/services/arsb_flag_sync.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/widgets/ride_swap_widgets.dart';
import 'package:riden_driver_app/widgets/connection_banner.dart';
import 'package:riden_driver_app/widgets/trip_complete_sheet.dart';
import 'package:riden_driver_app/widgets/activation_banner.dart';
import 'package:riden_driver_app/widgets/activation_blocking_prompt.dart';
import 'package:riden_driver_app/widgets/demand_map_button.dart';
import 'package:riden_driver_app/widgets/document_expiry_banner.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_card.dart';
import 'package:riden_driver_app/widgets/go_online_blocked_dialog.dart';
import 'package:riden_driver_app/widgets/nav_banner.dart';
import 'package:riden_driver_app/widgets/place_nav_panel.dart';
import 'package:riden_driver_app/widgets/riden_map_view.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/risk_challenge.dart';
import 'package:riden_driver_app/widgets/route_change_banner.dart';
import 'package:riden_driver_app/widgets/route_choice_card.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';
import 'package:riden_driver_app/widgets/voice_consent_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../Menu/menu.dart';
import '../Ride/active_ride_sheet.dart';
import '../Ride/pickup_details_sheet.dart';
import '../Ride/rating_sheet.dart';
import '../chat/call_sheet.dart';
import '../chat/chat_sheet.dart';
import '../widgets/logout_popup.dart';
import '../widgets/reason_popup.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/services/pickup_move_api.dart';
import 'package:riden_driver_app/services/pickup_move_controller.dart';
import 'package:riden_driver_app/widgets/pickup_move_sheet.dart';
import 'package:riden_driver_app/widgets/pickup_move_status_card.dart';
import 'notification.dart';
import 'package:riden_driver_app/utils/debug_log.dart';
import 'sheet_navigation_history.dart';

enum DriverState {
  offline,
  online,
  moving,
  requesting,
  arriving,
  pickup,
  activeRide,
  review,
  rating,
  menu,
  account,
  aboutUs,
  faq,
  legal,
  terms,
  support,
  supportCall,
  supportChat,
  complaint,
  settings,
  changePassword,
  verification,
  setNewPassword,
  passwordChanged,
  notifications,
  activities,
  rideDetail,
  complaintsList,
  complaintDetail,
  vehicleSettings,
  addNewCar,
  documents,
  bankDetails,
  homeOptions,
  drivingTime,
  wayBill,
  insuranceCertificate,
  recordCheck,
  earnings,
  payoutDetail,
  payoutHistory,
  scheduledPayouts,
}

const Set<DriverState> _homeDriverStates = {
  DriverState.offline,
  DriverState.online,
  DriverState.moving,
  DriverState.requesting,
  DriverState.arriving,
  DriverState.pickup,
  DriverState.activeRide,
  DriverState.review,
  DriverState.rating,
};

/// What a restored-online resume does with a go-online refusal.
enum ResumeRefusalAction { refuse, retry, giveUp }

/// Back-off between resume retries when the server couldn't be reached.
const resumeRetryDelays = [Duration(seconds: 10), Duration(seconds: 30)];

/// The server took the driver offline (HOS limit, left the jurisdiction):
/// the screen state, and where Back / closing a menu returns to, after the
/// flip. The online map (and the Home options sheet over it) becomes the
/// offline map; a menu screen stays open but returns to offline. Ride
/// screens are never touched (the server never does this mid-ride).
({DriverState state, DriverState? previous}) serverOfflineStates(
  DriverState state,
  DriverState? previous,
) {
  const ride = {
    DriverState.requesting,
    DriverState.arriving,
    DriverState.pickup,
    DriverState.activeRide,
    DriverState.review,
    DriverState.rating,
  };
  if (ride.contains(state) || ride.contains(previous)) {
    return (state: state, previous: previous);
  }
  const online = {DriverState.online, DriverState.moving};
  final next = online.contains(state) || state == DriverState.homeOptions
      ? DriverState.offline
      : state;
  final back = previous == null || online.contains(previous)
      ? DriverState.offline
      : previous;
  return (state: next, previous: back);
}

/// [state] made to agree with the driver's online flag: an Online/Moving
/// screen for an offline driver becomes Offline and vice versa. Anything
/// else (sheets, ride states) is left as it is. Used for the screens a
/// sheet will return to when the flag changes while that sheet is open
/// (server took the driver offline, Go Online/Offline from the car).
@visibleForTesting
DriverState stateForOnlineFlag(DriverState state, bool isOnline) {
  if (!isOnline &&
      (state == DriverState.online || state == DriverState.moving)) {
    return DriverState.offline;
  }
  if (isOnline && state == DriverState.offline) return DriverState.online;
  return state;
}

/// A cold start straight into a live ride (Splash passed arriving or
/// activeRide) for a driver who is online: the 8 s position heartbeat must
/// run, as it does after the Go Online tap. Only the online/moving restore
/// used to start it, so after such a restart the server never heard from
/// the phone again — 15 min after the trip its stale sweep took the driver
/// offline while the app still said "You're Online".
@visibleForTesting
bool heartbeatOnRideResume(DriverState? initialState, bool isOnline) =>
    isOnline &&
    (initialState == DriverState.arriving ||
        initialState == DriverState.activeRide);

/// A refusal with a server code is a real decision (rest required, photo
/// check, vehicle...): go offline. Without one the server said nothing we
/// can act on (timeout, socket error, 5xx, plain-text reply): retry, and only
/// after [resumeRetryDelays] run out give up (offline on both sides).
ResumeRefusalAction resumeRefusalAction(GoOnlineRefusal refusal, int attempt) {
  if (refusal.code != null) return ResumeRefusalAction.refuse;
  return attempt < resumeRetryDelays.length
      ? ResumeRefusalAction.retry
      : ResumeRefusalAction.giveUp;
}

/// Where Home goes when the bell sheet closes. A row's router hook may have
/// already moved Home (documents, status, vehicle settings): leave that be.
/// Otherwise return to the state the bell was opened from, never forcing
/// "online" on a driver who is offline.
@visibleForTesting
DriverState stateAfterNotifications(
  DriverState current,
  DriverState? previous,
  bool isOnline,
) {
  if (current != DriverState.notifications) return current;
  if (previous == null ||
      previous == DriverState.notifications ||
      previous == DriverState.menu) {
    return isOnline ? DriverState.online : DriverState.offline;
  }
  return previous;
}

class HomeScreen extends StatefulWidget {
  final DriverState? initialState;
  const HomeScreen({super.key, this.initialState});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    implements StaffMessageNavigator {
  late DriverState _state;
  final SheetNavigationHistory<DriverState> _sheetHistory =
      SheetNavigationHistory<DriverState>();
  bool _sheetHistoryReady = false;
  bool _skipSheetHistory = false;

  @override
  void setState(VoidCallback fn) {
    final previous = _sheetHistoryReady ? _state : null;
    super.setState(fn);
    if (previous == null || _skipSheetHistory || _state == previous) return;
    if (_homeDriverStates.contains(_state)) {
      _sheetHistory.clear();
    } else {
      _sheetHistory.record(previous);
    }
  }

  DriverState _homeDestination() {
    final homeState = _sheetHistory.homeState(_homeDriverStates.contains);
    if (homeState != null) return homeState;
    final previous = _previousState;
    if (previous != null && _homeDriverStates.contains(previous)) {
      return previous;
    }
    return authController.isOnline.value
        ? DriverState.online
        : DriverState.offline;
  }

  void _backToPreviousSheet() {
    if (!mounted) return;
    final destination = _sheetHistory.popPrevious() ?? _homeDestination();
    _setStateWithoutSheetHistory(destination);
  }

  void _dismissAllSheets() {
    if (!mounted) return;
    final destination = _homeDestination();
    _sheetHistory.clear();
    _setStateWithoutSheetHistory(destination);
  }

  void _setStateWithoutSheetHistory(DriverState destination) {
    _skipSheetHistory = true;
    try {
      setState(() => _state = destination);
    } finally {
      _skipSheetHistory = false;
    }
  }

  /// Set only when Complaint is opened from Account Details, so that one
  /// specific entry pre-fills the form as a name-change request — every
  /// other entry (Support's own "File a Complaint") leaves these null and
  /// the form behaves exactly as before.
  String? _complaintPrefillType;
  String? _complaintPrefillTitle;
  String? _complaintPrefillDescription;
  bool _isNameChangeRequest = false;

  /// Set by a tap on an expiring-document banner (ARSB D-3): the Documents
  /// sheet starts that document's upload when it opens. Handed over once.
  String? _documentsFocusKey;
  String? _documentsFocusVehicleId;
  // False for a review push: highlight the card instead of starting the
  // upload. Reset each time the sheet takes the focus.
  bool _documentsFocusUpload = true;
  // Bumped to rebuild an open Documents sheet at a new card.
  int _documentsSheetGen = 0;

  /// Offers whose risk challenge (ARSB D-4) was passed; they are not asked
  /// again if the same offer is shown a second time. Shared with the car
  /// surface, whose Accept goes through the same gate (Phase K Item 6).
  Set<String> get _riskVerifiedIds => OfferRiskGate.verified;
  double _requestProgress = 1.0;
  String _payoutId = "";
  String _payoutAmount = "";
  String _payoutPeriod = "";
  Color _payoutColor = Colors.blue;
  String _selectedTicketId = "";
  // Set while the add-car form is editing an existing car (Vehicle
  // Settings → Edit); null when it is adding a new one.
  DriverVehicle? _editingVehicle;
  bool _isHeaderExpanded = false;
  Timer? _requestTimer;
  Timer? _resumeRetryTimer;

  /// A Go Online attempt is in flight (see [_handleAction]).
  bool _goingOnline = false;

  /// True only for the brief first attempt of [_resumeDutySession] after a
  /// cold resume into online/moving (restored from cache, before the
  /// backend has confirmed it). Layers a light frosted overlay on top of
  /// the real "You're Online" screen (see _buildResumeConfirmingLoader) so
  /// a resume that's actually refused doesn't settle on it first. Cleared
  /// as soon as that first attempt resolves either way — including into a
  /// retry, which (like today) keeps the driver online optimistically
  /// rather than blocking on the retry backoff (10s/30s): an ambiguous
  /// failure most likely still means they're on duty server-side.
  bool _confirmingResume = false;
  int _remainingSeconds = 10;
  String _pickupActionText = "Heading To Your Pick Up";
  // Visual-only free-wait countdown (item 7): when the driver arrived, and a
  // ticker that just rebuilds the UI every second while it's showing.
  DateTime? _arrivedAtPickupTime;
  Timer? _waitingChargeTicker;
  DriverState? _previousState;
  final bool _isNotificationVisible = false;
  BookingModel? _selectedActivityBooking;
  ActivityTab _activitiesInitialTab = ActivityTab.all;
  // Caps the ride-request ringtone/screen to 3 presentations per booking id
  // before auto-declining — see _presentRideRequest().
  final Map<String, int> _requestRingCount = {};
  // The booking id currently showing on the requesting screen, if any — lets
  // _presentRideRequest() tell "this is the same request still being shown"
  // (a duplicate socket push, a redundant poll tick, a rebuild) apart from
  // "this is a genuinely new/different request", so the sound/timer can't
  // be re-triggered for a request the driver is already looking at.
  String? _lastPresentedRequestId;
  // True while the Accept tap's acceptAvailableRide() call is in flight —
  // shows a loading indicator and disables the Accept/Decline buttons on
  // the requesting screen so a second tap can't fire a duplicate request.
  bool _isAcceptingRequest = false;
  // True while the no-show report is in flight (disables the link).
  bool _reportingNoShow = false;
  // Snapshot of the ride RatingSheet is about to show, captured right before
  // clearCompletedRideState() nulls out the controller's currentBooking —
  // rating reads this instead of the live (by-then-null) booking.
  BookingModel? _completedRideSnapshot;

  // ── Phase 1 trip-lifecycle UI (every part behind its own flag) ──────────
  // The one-card ARSB queue, auto-arrive / "At destination?" prompts, and the
  // "Trip complete" count-up that precedes the rating sheet.
  P1TripLifecycle? _p1;
  TripSummary? _tripSummary;
  bool _ratingRequested = false;
  // Threaded through the Change Password flow: phone number the reset OTP
  // was sent to, then the OTP itself, both needed together for the final
  // /auth/reset-password call.
  String _resetPhone = '';
  String _resetOtp = '';
  final authController = Get.find<AuthController>();
  final bookingController = Get.find<BookingController>();
  late final TrackingService _trackingService = Get.find<TrackingService>();
  Worker? _bookingWorker;
  Worker? _cancelWorker;
  Worker? _statusAheadWorker;
  Worker? _swapOfferWorker;
  Worker? _swappedAwayWorker;
  Worker? _nearPickupWorker;
  Worker? _serverOfflineWorker;

  @override
  void initState() {
    super.initState();

    // Demand-map "Navigate here": watches the booking so an accepted ride
    // ends navigation to the place (the panel below shows its progress).
    PlaceNavController.ensure();

    // ARSB D-6: the matching-hints controller watches the driver's online flag
    // and the current booking, so hints only ever appear while online and idle.
    if (ArsbUiFlags.matchingHints &&
        !Get.isRegistered<MatchingHintsController>()) {
      Get.put(
        MatchingHintsController(
          online: authController.isOnline,
          booking: bookingController.rxCurrentBooking,
        ),
      );
    }

    // Replay a notification that launched the app from a terminated state.
    // FCMService captures it during startup, when the splash screen is still
    // up and there is no navigator to push onto; this is the first point where
    // acting on it can actually work.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) NotificationRouter.dispatchPending();
      // Messages from Riden staff the driver hasn't answered yet (a pop-up,
      // never over a ride).
      if (mounted) unawaited(StaffMessages.I.check());
      // An SOS still open on the server (the app was killed, or this is
      // another phone) comes back on screen.
      if (mounted) unawaited(DriverSos.I.restore());
    });
    // ARSB: wire the safety overlays (check-in sheet, geofence / coaching
    // banners) and the server cards feed. Does nothing while their flags are
    // off. The server's client flags can switch them on (or off) later:
    // ArsbFlagSync re-runs on every change, and this screen rebuilds and
    // offers the voice consent when voice check-ins arrive late.
    ArsbFlagSync.I.start();
    _arsbVoiceSeen = FeatureFlags.arsbVoiceCheckin;
    ArsbRemoteFlags.I.addListener(_onArsbFlagsChanged);
    unawaited(ClientConfigService.I.refresh());
    PickupMoveController.I.changes.addListener(_onPickupMoveChanged);
    // A few seconds after Home appears, offer the one-time voice-check-in
    // consent to a driver who has never answered (never mid-ride, never twice
    // in a session). Does nothing at all while FeatureFlags.arsbVoiceCheckin
    // is off.
    _offerVoiceConsent();
    // Lost & found pushes open the finished trip they're about.
    NotificationRouter.openPastTrip = _openPastTrip;
    // A resolved trip-issue report (tapped push, or the report sheet's link)
    // opens "My reports".
    TripIssuePush.openMyReports = _openMyReports;
    // Phase K 7b: an earnings push (adjustment notice, completed trip) opens
    // that ride's record; "View ticket" on a dispute opens the complaint.
    EarningsRecordPush.openRecord = _openEarningsRecord;
    EarningsRecordPush.openStatement = _openEarningsStatement;
    EarningsRecordPush.openRecords = _openEarningsRecords;
    EarningsRecordPush.refreshEarnings = _refreshEarnings;
    EarningsRecordsNav.openTicket = _openTicketFromRecords;
    // A lost-item chat must not take over a ride screen: tell it when this
    // screen is on one (the live booking alone misses the post-ride rating).
    LostItemPush.homeBusy = _onRideScreen;
    // "Your licence expires in 7 days" pushes open the Documents sheet.
    DocumentExpiryPush.openDocumentsHook = _openDocumentsFromPush;
    // Staff message pop-up buttons open screens from here.
    StaffMessages.I.attach(this);
    // Review decisions (K0-1): status and rejected-document pushes open the
    // Approval status screen.
    DriverActivationPush.openStatusHook = _openActivationStatusFromPush;
    DriverActivationPush.openDocumentsHook = _openDocumentsFromPush;
    // Phase K Item 4: a document decision opens Documents at that card; a
    // car-photo decision opens Vehicle Settings, where the photo lives.
    DriverActivationPush.openDocumentCardHook = _openDocumentCardFromPush;
    DriverActivationPush.openVehicleSettingsHook = _openVehicleSettingsFromPush;
    // Photo verification (K3): a challenge push opens the selfie screen,
    // never over a ride screen.
    PhotoVerificationPush.openScreenHook = _openPhotoCheckFromPush;
    // CarPlay / Android Auto accept or decline an offer: keep this screen in
    // step with the car (Phase K Item 6).
    CarBridgeService.onCarAccepted = _onCarAccepted;
    CarBridgeService.onCarDeclined = _onCarDeclined;
    CarBridgeService.onCarCancelled = _onCarCancelled;
    CarBridgeService.onCarEndedEarly = _onCarEndedEarly;
    CarBridgeService.onCarArrived = _onCarArrived;
    CarBridgeService.onCarStarted = _onCarStarted;
    CarBridgeService.onCarCompleted = _onCarCompleted;
    CarBridgeService.onCarOnlineChanged = _onCarOnlineChanged;
    // The real activation status (Home's banner and the go-online restore
    // below read it). Offline keeps the cached flag.
    unawaited(DriverActivationService.I.refresh());
    // The terms are the onboarding step the activation status doesn't
    // carry; only a driver still onboarding needs them here.
    if (!authController.isApproved.value) {
      unawaited(OnboardingService.I.refreshTerms());
    }
    // Restore the driver's actual last online/offline status (already
    // persisted in AuthController.isOnline) instead of always resetting to
    // Offline — HomeScreen gets recreated from scratch whenever Android
    // kills the process in the background (e.g. switching to another app),
    // which previously made every such restart look like the driver had
    // gone offline even if they hadn't.
    if (authController.isApproved.value && authController.hasVehicle.value) {
      _state =
          widget.initialState ??
          (authController.isOnline.value
              ? DriverState.online
              : DriverState.offline);
    } else {
      _state = widget.initialState ?? DriverState.offline;
    }
    _sheetHistoryReady = true;

    // Restoring 'online' above only fixes the toggle's visual state — it
    // doesn't resume anything the driver was actually doing. If the app
    // process was killed mid-ride (backgrounded and reclaimed, crashed,
    // rebuilt) and relaunched, auto-assign polling previously only ever
    // (re)started from the driver manually tapping the action button, so a
    // driver with an ALREADY-ACCEPTED ride would sit here fully online with
    // no polling running at all — silently losing incoming-call and chat
    // notifications (startCallListener/startChatNotifications only fire
    // from inside fetchAvailableRides()) until they happened to tap
    // something. Kick polling off immediately so an in-progress ride (and
    // its listeners) gets picked back up without requiring any tap.
    if (_state == DriverState.online || _state == DriverState.moving) {
      bookingController.startAutoAssignPolling();
      // The duty session and its 8 s position heartbeat only ever started
      // from the Go Online tap, so a process restart that restored 'online'
      // left the matcher with a stale (or no) idle position and possibly a
      // closed duty session — this driver silently stopped receiving offers.
      _confirmingResume = true;
      unawaited(_resumeDutySession());
    }

    // Same idea, for a driver resumed straight into a live ride (Splash
    // detected an active booking and passed arriving/activeRide as
    // initialState): the normal tap-driven transitions
    // (requesting->arriving->activeRide) start live location tracking and
    // set the action-button text as they go, but a cold resume skips
    // straight to the destination state without ever running that code.
    if (widget.initialState == DriverState.arriving) {
      final booking = bookingController.currentBooking;
      // Already marked arrived before the process died: offer "Start Ride",
      // not "Arrive" again (re-posting arrived restarted the free wait).
      final alreadyArrived =
          booking != null &&
          const {'driver_arrived', 'arrived'}.contains(booking.status);
      _pickupActionText = alreadyArrived ? 'Start Ride' : 'Arrive';
      if (booking != null) _trackingService.startPickup(booking);
    } else if (widget.initialState == DriverState.activeRide) {
      _pickupActionText = 'Drop Off Complete';
      // Resumed mid-ride: hand it the booking (drop-off, stops, ids) — nothing
      // else set them in this process.
      _trackingService.startDropoff(resume: bookingController.currentBooking);
    }
    // Resumed into a ride: no duty re-open here (the server keeps a driver
    // on a trip on duty, and a refusal must never drop a live ride screen),
    // just the heartbeat, which also carries the server-offline notice.
    if (heartbeatOnRideResume(
      widget.initialState,
      authController.isOnline.value,
    )) {
      HosApi.startHeartbeat(
        () => MapCacheService().cachedLocation?.latitude,
        () => MapCacheService().cachedLocation?.longitude,
      );
    }

    // Automatically transition to requesting state when a new booking arrives
    // The server took the driver offline by itself (HOS limit, left the
    // licensed jurisdiction): ServerOfflineService already did the Go
    // Offline work (flag, polling, heartbeat) — here the screen follows and
    // the server's words are shown.
    ServerOfflineService.onRideScreen = _onRideScreen;
    _serverOfflineWorker = ever(ServerOfflineService.I.notice, (
      ServerOfflineNotice? n,
    ) {
      if (n == null || !mounted) return;
      _resumeRetryTimer?.cancel();
      _resumeRetryTimer = null;
      final next = serverOfflineStates(_state, _previousState);
      setState(() {
        _state = next.state;
        _previousState = next.previous;
      });
      // Sheets open (Menu > Earnings…) return through the sheet history,
      // which still says Online: Back/Home would land an offline driver on
      // the Online screen, waiting for offers that never come.
      _sheetHistory.updateAll((s) => stateForOnlineFlag(s, false));
      RidenSnackbar.warning(title: n.title, message: n.message);
      // The active car stopped being dispatchable (suspended / re-tagged
      // by Riden): re-read it so the menu card and garage show why.
      if (n.reason == ServerOfflineNotice.vehicleNotDispatchable &&
          Get.isRegistered<VehicleController>()) {
        final vc = Get.find<VehicleController>();
        vc.fetchMyVehicle();
        vc.fetchGarage();
      }
    });

    _bookingWorker = ever(bookingController.rxCurrentBooking, (
      BookingModel? booking,
    ) {
      if (booking != null &&
          booking.isOpenRequest &&
          (_state == DriverState.online || _state == DriverState.moving)) {
        _presentRideRequest(booking);
      }
    });

    // Arrive button unlocks once the driver is actually near the pickup
    // point (TrackingService.isNearPickup), instead of a flat timer.
    _nearPickupWorker = ever(_trackingService.isNearPickup, (bool near) {
      if (!mounted) return;
      if (near &&
          _state == DriverState.arriving &&
          _pickupActionText == 'Heading To Your Pick Up') {
        setState(() => _pickupActionText = 'Arrive');
      }
    });

    // Wrong-car swap: an offer for the other car's rider, and this driver's
    // own rider leaving for another car.
    _swapOfferWorker = ever(bookingController.swapOffer, _onSwapOfferChanged);
    // Server-fed ARSB cards (P1_CARD_QUEUE): read at go-online and on resume.
    // Attached by ArsbFlagSync above (now, or when the flag arrives).
    _swappedAwayWorker = ever(
      bookingController.swappedAwayAlert,
      _onSwappedAway,
    );

    // Passenger cancelled an in-progress ride — startCancellationWatcher()
    // already played the alert sound and cleared the booking; this just
    // resets the driver's screen back to online/idle so they aren't stuck
    // staring at a dead ride view.
    // An Arrive/Start whose reply was lost but which reached the server:
    // the watcher saw the ride ahead of this screen. Catch up the way the
    // car's taps do (both handlers ignore a step the screen already shows).
    _statusAheadWorker = ever(
      bookingController.rideStatusAhead,
      _onServerStatusAhead,
    );

    _cancelWorker = ever(bookingController.cancelledRideAlert, (
      String? rideId,
    ) {
      if (rideId == null || !mounted) return;
      _requestTimer?.cancel(); // a cancelled offer's countdown is over too
      _requestRingCount.remove(rideId);
      if (_lastPresentedRequestId == rideId) _lastPresentedRequestId = null;
      RidenSnackbar.stopRideRequestSound();
      _trackingService.stopTracking();
      // The free-wait countdown belongs to the ride that just died — left
      // running, the next ride showed the previous ride's wait timer.
      _waitingChargeTicker?.cancel();
      _waitingChargeTicker = null;
      _arrivedAtPickupTime = null;
      RidenSnackbar.error(
        title: bookingController.cancelledRideTitle ?? 'Ride Cancelled',
        message:
            bookingController.cancelledRideMessage ??
            'The passenger cancelled this ride.',
        playFeedback: false,
      );
      setState(() {
        _state = DriverState.online;
        bookingController.startAutoAssignPolling();
      });
    });
  }

  /// FeatureFlags.arsbVoiceCheckin as of the last flag change this screen saw.
  bool _arsbVoiceSeen = false;

  void _offerVoiceConsent() {
    unawaited(
      VoiceConsentSheet.offerAfterHome(
        mounted: () => mounted,
        isBusy: () => bookingController.currentBooking != null,
      ),
    );
  }

  /// The server's ARSB client flags changed (ArsbFlagSync has already attached
  /// or detached the services). Rebuild so the card queue / AI pill / liveness
  /// follow, and when voice check-ins have just become available offer the
  /// consent sheet and open the channel for a ride already under way (both
  /// still need the driver's consent).
  void _onArsbFlagsChanged() {
    if (!mounted) return;
    final voice = FeatureFlags.arsbVoiceCheckin;
    if (voice && !_arsbVoiceSeen) {
      _offerVoiceConsent();
      bookingController.resumeArsbVoice();
    }
    _arsbVoiceSeen = voice;
    setState(() {});
  }

  @override
  void dispose() {
    StaffMessages.I.detach(this);
    ArsbRemoteFlags.I.removeListener(_onArsbFlagsChanged);
    PickupMoveController.I.changes.removeListener(_onPickupMoveChanged);
    if (NotificationRouter.openPastTrip == _openPastTrip) {
      NotificationRouter.openPastTrip = null;
    }
    if (LostItemPush.homeBusy == _onRideScreen) LostItemPush.homeBusy = null;
    if (TripIssuePush.openMyReports == _openMyReports) {
      TripIssuePush.openMyReports = null;
    }
    if (EarningsRecordPush.openRecord == _openEarningsRecord) {
      EarningsRecordPush.openRecord = null;
    }
    if (EarningsRecordPush.openStatement == _openEarningsStatement) {
      EarningsRecordPush.openStatement = null;
    }
    if (EarningsRecordPush.openRecords == _openEarningsRecords) {
      EarningsRecordPush.openRecords = null;
    }
    if (EarningsRecordPush.refreshEarnings == _refreshEarnings) {
      EarningsRecordPush.refreshEarnings = null;
    }
    if (EarningsRecordsNav.openTicket == _openTicketFromRecords) {
      EarningsRecordsNav.openTicket = null;
    }
    if (DocumentExpiryPush.openDocumentsHook == _openDocumentsFromPush) {
      DocumentExpiryPush.openDocumentsHook = null;
    }
    if (DriverActivationPush.openStatusHook == _openActivationStatusFromPush) {
      DriverActivationPush.openStatusHook = null;
    }
    if (DriverActivationPush.openDocumentsHook == _openDocumentsFromPush) {
      DriverActivationPush.openDocumentsHook = null;
    }
    if (DriverActivationPush.openDocumentCardHook ==
        _openDocumentCardFromPush) {
      DriverActivationPush.openDocumentCardHook = null;
    }
    if (DriverActivationPush.openVehicleSettingsHook ==
        _openVehicleSettingsFromPush) {
      DriverActivationPush.openVehicleSettingsHook = null;
    }
    if (PhotoVerificationPush.openScreenHook == _openPhotoCheckFromPush) {
      PhotoVerificationPush.openScreenHook = null;
    }
    if (CarBridgeService.onCarAccepted == _onCarAccepted) {
      CarBridgeService.onCarAccepted = null;
    }
    if (CarBridgeService.onCarDeclined == _onCarDeclined) {
      CarBridgeService.onCarDeclined = null;
    }
    if (CarBridgeService.onCarCancelled == _onCarCancelled) {
      CarBridgeService.onCarCancelled = null;
    }
    if (CarBridgeService.onCarEndedEarly == _onCarEndedEarly) {
      CarBridgeService.onCarEndedEarly = null;
    }
    if (CarBridgeService.onCarArrived == _onCarArrived) {
      CarBridgeService.onCarArrived = null;
    }
    if (CarBridgeService.onCarStarted == _onCarStarted) {
      CarBridgeService.onCarStarted = null;
    }
    if (CarBridgeService.onCarCompleted == _onCarCompleted) {
      CarBridgeService.onCarCompleted = null;
    }
    if (CarBridgeService.onCarOnlineChanged == _onCarOnlineChanged) {
      CarBridgeService.onCarOnlineChanged = null;
    }
    if (Get.isRegistered<MatchingHintsController>()) {
      Get.delete<MatchingHintsController>(); // cancels its polling
    }
    _requestTimer?.cancel();
    _resumeRetryTimer?.cancel();
    _waitingChargeTicker?.cancel();
    _p1?.dispose();
    if (FeatureFlags.arsbCardQueue) {
      ArsbCardQueue.I.removeKind(ArsbCardKind.request);
      ArsbCardQueue.I.removeKind(ArsbCardKind.swapOffer);
    }
    _bookingWorker?.dispose();
    _cancelWorker?.dispose();
    _statusAheadWorker?.dispose();
    _swapOfferWorker?.dispose();
    _swappedAwayWorker?.dispose();
    _nearPickupWorker?.dispose();
    _serverOfflineWorker?.dispose();
    if (ServerOfflineService.onRideScreen == _onRideScreen) {
      ServerOfflineService.onRideScreen = null;
    }
    super.dispose();
  }

  /// Restored-online after a process restart: re-open/verify the duty
  /// session and restart the heartbeat, mirroring what the Go Online tap
  /// does. Failure-tolerant — HOS problems must never brick the restore;
  /// server-side enforcement at ride-accept is the backstop.
  Future<void> _resumeDutySession({int attempt = 0}) async {
    _resumeRetryTimer?.cancel();
    _resumeRetryTimer = null;
    try {
      if (MapCacheService().cachedLocation == null &&
          Get.isRegistered<LocationController>()) {
        await Get.find<LocationController>().refreshLocation();
      }
      final loc = MapCacheService().cachedLocation;
      if (loc == null) return;
      // Went offline while the location was resolving: never re-open duty.
      if (!mounted || !authController.isOnline.value) return;
      // Idempotent server-side: re-opens the session if the backend closed
      // it while the app was dead, verifies it otherwise. A refusal (rest
      // required) is surfaced instead of pretending to be on duty.
      final refusal = await HosApi.goOnline(loc.latitude, loc.longitude);
      if (refusal != null) {
        if (!mounted) return;
        // The driver went offline (or the screen moved on) while the call
        // was out: nothing left to resume.
        if (!authController.isOnline.value) return;
        switch (resumeRefusalAction(refusal, attempt)) {
          case ResumeRefusalAction.retry:
            // No server decision (timeout, socket error, 5xx): the driver
            // is most likely still on duty server-side. Keep them online
            // and the position heartbeat going, and try again shortly.
            HosApi.startHeartbeat(
              () => MapCacheService().cachedLocation?.latitude,
              () => MapCacheService().cachedLocation?.longitude,
            );
            _resumeRetryTimer = Timer(
              resumeRetryDelays[attempt],
              () => _resumeDutySession(attempt: attempt + 1),
            );
            return;
          case ResumeRefusalAction.giveUp:
            // Still unconfirmed after every retry: go offline on BOTH
            // sides, so the server doesn't keep matching a driver whose
            // app shows offline (and the duty clock stops).
            unawaited(HosApi.endDuty());
            break;
          case ResumeRefusalAction.refuse:
            HosApi.stopHeartbeat(); // a retry may have started it
            break;
        }
        setState(() => _state = DriverState.offline);
        authController.setOnlineStatus(false);
        bookingController.stopAutoAssignPolling();
        // A photo check (K3) gets its own screen; the server never asks for
        // one during a trip, and this never opens over a ride screen.
        if (refusal.isPhotoVerification && !_onRideScreen()) {
          await _showGoOnlineRefusal(refusal);
          return;
        }
        RidenSnackbar.error(
          title: 'Cannot Go Online',
          message: refusal.message,
        );
        return;
      }
      // Offline tap landed while the POST was out: its endDuty may have
      // raced ahead of this re-open, so close it again instead of beating.
      if (!mounted || !authController.isOnline.value) {
        unawaited(HosApi.endDuty());
        return;
      }
      HosApi.startHeartbeat(
        () => MapCacheService().cachedLocation?.latitude,
        () => MapCacheService().cachedLocation?.longitude,
      );
    } catch (e) {
      debugPrint('Duty-session resume failed: $e');
    } finally {
      // Only the first attempt gates the loader (see _confirmingResume) — a
      // scheduled retry (attempt > 0) runs silently in the background behind
      // the already-revealed "You're Online" screen, exactly as before this
      // flag existed, rather than blocking on the 10s/30s retry backoff.
      if (attempt == 0 && mounted && _confirmingResume) {
        setState(() => _confirmingResume = false);
      }
    }
  }

  /// True while this screen is on a ride-critical state: an offer, heading to
  /// the pickup, carrying a passenger, or the post-ride review and rating.
  bool _onRideScreen() =>
      mounted &&
      (_state == DriverState.requesting ||
          _state == DriverState.arriving ||
          _state == DriverState.pickup ||
          _state == DriverState.activeRide ||
          _state == DriverState.review ||
          _state == DriverState.rating);

  void _closeDocumentsSheet() {
    if (!mounted) return;
    _backToPreviousSheet();
    unawaited(DriverActivationService.I.refresh());
  }

  /// A held payout's action button (`action.type` from the payout API):
  /// bank details, document verification, or support.
  void _openPayoutAction(String actionType) {
    setState(() {
      switch (payoutActionKind(actionType)) {
        case PayoutActionKind.bankDetails:
          _state = DriverState.bankDetails;
          break;
        case PayoutActionKind.verification:
          _state = DriverState.documents;
          break;
        case PayoutActionKind.support:
          _state = DriverState.support;
          break;
      }
    });
  }

  /// Opens the Documents sheet from a `document_expiring` push or its in-app
  /// notice. Never from a ride screen — the push is only a notice there. Back
  /// returns to where the driver was (the map), not into the menu.
  bool _openDocumentsFromPush() {
    if (!mounted || _onRideScreen()) return false;
    if (_state == DriverState.documents) return true;
    // Still onboarding and not at the documents yet: the sequence instead.
    if (!_onboardingAllows(OnboardingStep.documents)) return true;
    setState(() {
      _state = DriverState.documents;
    });
    return true;
  }

  /// A document review push (Phase K Item 4): open Documents scrolled to
  /// that document's card, highlighted (no upload starts by itself). An open
  /// sheet is rebuilt so it jumps to the card too.
  bool _openDocumentCardFromPush(String? documentKey, String? vehicleId) {
    if (!mounted || _onRideScreen()) return false;
    _documentsFocusKey = documentKey;
    _documentsFocusVehicleId = vehicleId;
    _documentsFocusUpload = false;
    if (_state == DriverState.documents) {
      setState(() => _documentsSheetGen++);
      return true;
    }
    if (!_openDocumentsFromPush()) {
      _documentsFocusKey = null;
      _documentsFocusVehicleId = null;
      _documentsFocusUpload = true;
      return false;
    }
    return true;
  }

  /// A car-photo review push: Vehicle Settings, never over a ride screen.
  bool _openVehicleSettingsFromPush(String? vehicleId) {
    if (!mounted || _onRideScreen()) return false;
    if (_state != DriverState.vehicleSettings) {
      setState(() => _state = DriverState.vehicleSettings);
    }
    return true;
  }

  // ── Staff message pop-up buttons (StaffMessageNavigator) ──
  // Never from a ride screen (the pop-up itself waits for the trip to end);
  // false sends the action to Documents instead.

  /// One document's upload, through the Documents sheet (driver or vehicle
  /// paperwork); still onboarding before the documents: the sequence.
  @override
  bool openDocument(String key, {String? vehicleId}) {
    if (!mounted || _onRideScreen()) return false;
    if (!_onboardingAllows(OnboardingStep.documents)) return true;
    _documentsFocusKey = key;
    _documentsFocusVehicleId = vehicleId;
    _documentsFocusUpload = true;
    if (_state == DriverState.documents) {
      setState(() => _documentsSheetGen++);
      return true;
    }
    if (_openDocumentsFromPush()) return true;
    _documentsFocusKey = null;
    _documentsFocusVehicleId = null;
    return false;
  }

  @override
  bool openDocuments() => _openDocumentsFromPush();

  @override
  bool addVehicle() {
    if (!mounted || _onRideScreen()) return false;
    if (!_onboardingAllows(OnboardingStep.vehicle)) return true;
    setState(() {
      _editingVehicle = null;
      _state = DriverState.addNewCar;
    });
    return true;
  }

  /// Still onboarding: the sequence (its photo row); else Account.
  @override
  bool profilePhoto() {
    if (!mounted || _onRideScreen()) return false;
    if (OnboardingService.I.progress().gates) {
      unawaited(_openOnboarding());
    } else {
      setState(() => _state = DriverState.account);
    }
    return true;
  }

  /// Still onboarding: the sequence (its Legal Agreements step); else the
  /// Legal sheet.
  @override
  bool legalAgreements() {
    if (!mounted || _onRideScreen()) return false;
    if (OnboardingService.I.progress().gates) {
      unawaited(_openOnboarding());
    } else {
      setState(() => _state = DriverState.legal);
    }
    return true;
  }

  @override
  bool bankDetails() {
    if (!mounted || _onRideScreen()) return false;
    setState(() => _state = DriverState.bankDetails);
    return true;
  }

  /// "Reply": the Instant Support chat (the message is in that thread).
  @override
  bool openSupportChat() {
    if (!mounted || _onRideScreen()) return false;
    setState(() => _state = DriverState.supportChat);
    return true;
  }

  /// A tap on an expiring-document banner: open the Documents sheet at that
  /// document's upload. Only from an idle screen, like the push.
  void _openDocumentFromBanner(DriverDocumentStatus status) {
    _documentsFocusKey = status.type;
    _documentsFocusVehicleId = status.vehicleId;
    if (!_openDocumentsFromPush()) {
      _documentsFocusKey = null;
      _documentsFocusVehicleId = null;
    }
  }

  /// The demand-map (flame) button. With matching hints on, it steps up above
  /// the hint cards so they never cover it.
  Widget _demandMapButton() {
    if (!ArsbUiFlags.matchingHints ||
        !Get.isRegistered<MatchingHintsController>()) {
      return const Positioned(bottom: 218, right: 25, child: DemandMapButton());
    }
    final hints = Get.find<MatchingHintsController>();
    return Obx(() {
      // The hints sit at bottom: 168; the button clears their top edge.
      return Positioned(
        bottom: _idleFloatBottom(hints.stackHeight.value),
        right: 25,
        child: const DemandMapButton(),
      );
    });
  }

  /// Bottom offset of the demand-map button (and of the SOS shield opposite
  /// it): it steps up above the matching-hint cards so they never cover it.
  double _idleFloatBottom(double hintStack) =>
      hintStack > 0 ? (168 + hintStack + 12).clamp(218.0, 2000.0) : 218.0;

  /// The SOS shield on the idle map: same height as the demand-map button,
  /// on the left edge every SOS placement shares.
  Widget _sosOnIdleMap() {
    return const SizedBox();
  }

  /// The airport-queue pill, level with the SOS shield and the flame.
  Widget _airportQueueOnIdleMap() {
    Widget at(double bottom) => Positioned(
      bottom: bottom,
      left: 76 + MediaQuery.paddingOf(context).left,
      right: 76 + MediaQuery.paddingOf(context).right,
      child: const Center(child: AirportQueuePill()),
    );
    if (!ArsbUiFlags.matchingHints ||
        !Get.isRegistered<MatchingHintsController>()) {
      return at(_idleFloatBottom(0));
    }
    final hints = Get.find<MatchingHintsController>();
    return Obx(() => at(_idleFloatBottom(hints.stackHeight.value)));
  }

  /// The SOS shield on a ride sheet: like the recenter button on the right
  /// (RidenMapView), it sits just above the sheet's top edge and follows it,
  /// but never rises into the back button / turn banner row. Pulled all the
  /// way up, the sheet is under the shield's corner rather than the other
  /// way round: the shield must stay reachable.
  Widget _sosOnRideSheet() {
    return const SizedBox();
  }

  /// ARSB D-3: on the idle screens the banners sit at the top and push the
  /// overlay down; every other screen, and the flag off, is untouched.
  Widget _withDocumentBanners(Widget overlay) {
    if (!ArsbUiFlags.documentExpiryBanner) return overlay;
    final idle =
        _state == DriverState.offline ||
        _state == DriverState.online ||
        _state == DriverState.moving;
    if (!idle) return overlay;
    return DocumentExpiryBannerShell(
      onOpen: _openDocumentFromBanner,
      child: overlay,
    );
  }

  /// Hands the banner's target to the Documents sheet exactly once.
  String? _takeDocumentsFocusKey() {
    final key = _documentsFocusKey;
    _documentsFocusKey = null;
    return key;
  }

  bool _takeDocumentsFocusUpload() {
    final upload = _documentsFocusUpload;
    _documentsFocusUpload = true;
    return upload;
  }

  String? _takeDocumentsFocusVehicleId() {
    final id = _documentsFocusVehicleId;
    _documentsFocusVehicleId = null;
    return id;
  }

  /// One ride's earnings record (Phase K 7b), from a push or the bell.
  void _openEarningsRecord(String rideId) {
    if (!mounted) return;
    EarningsRecordDetailScreen.open(rideId);
  }

  /// A "statement ready" push: the Month tab of the records screen.
  void _openEarningsStatement(DateTime month) {
    if (!mounted) return;
    EarningsRecordsScreen.open(initialTab: 2, initialAnchor: month);
  }

  /// A "cancellation compensated" push: the trip records list.
  void _openEarningsRecords() {
    if (!mounted) return;
    EarningsRecordsScreen.open();
  }

  void _refreshEarnings() {
    try {
      Get.find<EarningController>().fetchEarnings();
    } catch (_) {}
  }

  /// "View ticket" after an adjustment dispute: the complaint's thread.
  void _openTicketFromRecords(String complaintId) {
    if (!mounted) return;
    setState(() {
      _selectedTicketId = complaintId;
      _state = DriverState.complaintDetail;
    });
  }

  /// "My reports" (trip-issue reports and their status), over whatever is
  /// on screen.
  void _openMyReports() {
    if (!mounted) return;
    MyReportsSheet.show(context, onDismiss: _dismissAllSheets);
  }

  void _openMyReportsFromSupport() {
    if (!mounted) return;
    MyReportsSheet.show(context, onDismiss: _dismissAllSheets);
  }

  /// "Skip stop N": the driver picks a reason, the server skips the stop and
  /// tells the rider. Only offered for a stop not reached yet.
  void _askSkipStop(BookingModel booking, int index) {
    final rideId = booking.stringId ?? '';
    if (rideId.isEmpty) return;
    showDialog(
      context: context,
      builder: (context) => ReasonPopup(
        title: 'Why skip stop ${index + 1}?',
        onBack: () => Navigator.pop(context),
        reasons: const [
          'Rider asked to skip it',
          "Can't reach the stop",
          'Not safe to stop there',
          'Other',
        ],
        onSubmit: (reason) async {
          await bookingController.skipStop(rideId, index, reason);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  /// Shows a finished trip's detail sheet (with its lost & found case),
  /// from a push or a bell tap. The trip comes from the Activities list,
  /// fetched first if it isn't loaded yet.
  Future<bool> _openPastTrip(String rideId) async {
    final booking =
        bookingController.bookingHistory.firstWhereOrNull(
          (b) => b.stringId == rideId,
        ) ??
        await bookingController.findPastRide(rideId);
    if (!mounted) return false;
    if (booking == null) {
      // The bell sheet already closed for this tap; say why nothing opened.
      RidenSnackbar.warning(
        title: "Couldn't open that trip",
        message: 'Find it in Menu › Activities.',
      );
      return false;
    }
    // Only a finished trip: a chat push for the ride in progress (e.g. on a
    // cold start before the live ride is restored) belongs to the live screen.
    final s = booking.status.toLowerCase();
    if (!(s.contains('complet') ||
        s.contains('ended') ||
        s.contains('cancel') ||
        s.contains('expired'))) {
      return false;
    }
    setState(() {
      _selectedActivityBooking = booking;
      _state = DriverState.rideDetail;
    });
    return true;
  }

  /// Counts the request card down to the server's offer expiry
  /// (`offer_expires_at` / `offer_timeout_seconds` from the `ride_offer`
  /// frame, see [OfferWindows]); without one, the default 10 s from now.
  /// When it runs out the offer is declined once on the server, so the same
  /// ride doesn't ring again, and the card goes.
  void _startRequestTimer(String rideId) {
    final window = bookingController.offerWindows.windowFor(rideId);
    void tick() {
      final now = DateTime.now();
      _requestProgress = window.progressAt(now);
      _remainingSeconds = window.secondsLeftAt(now);
    }

    tick();
    _requestTimer?.cancel();
    _requestTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (window.remainingAt(DateTime.now()) > Duration.zero) {
        setState(tick);
      } else {
        timer.cancel();
        _expireRequest(rideId);
      }
    });
  }

  /// The offer window closed with no answer: decline it (once — the timer
  /// that calls this has already stopped) and go back to looking.
  void _expireRequest(String rideId) {
    _requestRingCount.remove(rideId);
    if (_lastPresentedRequestId == rideId) _lastPresentedRequestId = null;
    final current = bookingController.currentBooking;
    final stillShown =
        current != null &&
        current.isOpenRequest &&
        (current.stringId ?? current.id.toString()) == rideId;
    if (!mounted || _state != DriverState.requesting) {
      // The driver already left the offer (declined, accepted, went
      // offline, opened another screen): its countdown must not yank them
      // back to "moving" or restart polling. Only a card still parked
      // behind another screen while the driver is online is dropped, so
      // offers can arrive again.
      if (mounted && stillShown && authController.isOnline.value) {
        bookingController.dismissOpenRequest(rideId);
        bookingController.startAutoAssignPolling();
      }
      return;
    }
    RidenSnackbar.stopRideRequestSound();
    setState(() {
      _requestProgress = 0;
      _remainingSeconds = 0;
      _state = DriverState.moving; // Go back to moving if expired
    });
    if (stillShown && !bookingController.offerWindows.wasOffered(rideId)) {
      // A ride from the open list, never offered to this driver: hide the
      // card but don't decline (that would hide the ride from them for good).
      // The presentation cap below still declines a ride that keeps coming
      // back unanswered.
      bookingController.dismissOpenRequest(rideId);
      bookingController.startAutoAssignPolling();
    } else if (stillShown) {
      // declineRide also drops the card and ends the map preview. Polling
      // restarts once the server has the decline, so the next poll can't
      // bring the same offer straight back.
      bookingController.declineRide(rideId).whenComplete(() {
        // Not if the driver went offline (or took a ride) meanwhile.
        if (mounted && _state == DriverState.moving) {
          bookingController.startAutoAssignPolling();
        }
      });
    } else {
      MapCacheService().endPreview(); // the request ran out: follow again
      bookingController.startAutoAssignPolling();
    }
  }

  /// Single entry point for showing a ride request + playing its sound,
  /// capping it at 3 presentations per booking id. The expiry above now
  /// declines on the server, so a repeat should be rare; the cap stays as a
  /// backstop for a decline that didn't reach the server.
  void _presentRideRequest(BookingModel booking) {
    final id = booking.stringId ?? booking.id.toString();
    // Already showing this exact request — a duplicate socket push, a
    // redundant poll tick, or a GetX refresh() must not restart the
    // countdown or replay the sound for a request already on screen.
    if (_state == DriverState.requesting && _lastPresentedRequestId == id) {
      return;
    }
    final count = _requestRingCount[id] ?? 0;
    if (count >= 3) {
      _requestRingCount.remove(id);
      _lastPresentedRequestId = null;
      RidenSnackbar.stopRideRequestSound();
      bookingController.declineRide(id);
      if (mounted) {
        setState(() {
          _state = DriverState.moving;
          bookingController.startAutoAssignPolling();
        });
      }
      return;
    }
    _requestRingCount[id] = count + 1;
    _lastPresentedRequestId = id;
    if (!mounted) return;
    setState(() {
      _state = DriverState.requesting;
      bookingController.stopAutoAssignPolling();
      // A challenged offer (ARSB D-4) only starts its countdown once the
      // driver has passed the verification screen.
      if (!_awaitsRiskChallenge(booking, id)) _startRequestTimer(id);
      RidenSnackbar.playRideRequestSound();
    });
    // "Long drive back" advice for the offer card: one read per offer,
    // fire-and-forget (2.5 s cap). It never delays the card, the timer or
    // Accept / Decline; an answer that lands after the offer ended is dropped.
    final sid = booking.stringId;
    if (sid != null && sid.isNotEmpty) {
      DeadheadAdviceService.I.requestForOffer(
        sid,
        isLive: () =>
            mounted &&
            _state == DriverState.requesting &&
            _lastPresentedRequestId == id,
      );
    }
  }

  // ── Wrong-car swap ──────────────────────────────────────────────────────

  /// A swap offer arrived or went away. With the card queue on it is a queue
  /// entry (the queue decides when it shows); with it off the build below
  /// shows it directly.
  void _onSwapOfferChanged(SwapOffer? offer) {
    if (!mounted) return;
    if (FeatureFlags.arsbCardQueue) {
      final queue = ArsbCardQueue.I;
      queue.removeKind(ArsbCardKind.swapOffer);
      if (offer != null) queue.submit(_swapCard(offer));
    }
    setState(() {});
  }

  ArsbCard _swapCard(SwapOffer offer) => swapOfferQueueCard(
    offer: offer,
    accepting: bookingController.swapAccepting,
    onAccept: () => _acceptSwapOffer(offer.rideId),
    onDecline: () =>
        unawaited(bookingController.declineSwapOffer(offer.rideId)),
    onExpired: () => bookingController.dismissSwapOffer(offer.rideId),
  );

  /// Accept: the other car's rider becomes this driver's ride, through the
  /// normal pickup flow.
  Future<void> _acceptSwapOffer(String rideId) async {
    if (!await bookingController.acceptSwapOffer(rideId)) return;
    if (!mounted) return;
    _requestTimer?.cancel();
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = null;
    _arrivedAtPickupTime = null;
    bookingController.stopAutoAssignPolling();
    _trackingService.stopTracking();
    _enterPickup(bookingController.effectiveBooking);
  }

  /// The ride on screen moved to another driver: back to online/idle exactly
  /// as after a rider cancel, but with no cancel sound, alert or fee UI (the
  /// banner says what happened).
  void _onSwappedAway(String? rideId) {
    if (rideId == null || !mounted) return;
    _requestTimer?.cancel();
    _requestRingCount.remove(rideId);
    if (_lastPresentedRequestId == rideId) _lastPresentedRequestId = null;
    RidenSnackbar.stopRideRequestSound();
    _trackingService.stopTracking();
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = null;
    _arrivedAtPickupTime = null;
    setState(() {
      _state = DriverState.online;
      bookingController.startAutoAssignPolling();
    });
  }

  /// The swap offer (queue off) and the swapped-away banner, over every
  /// screen. Nothing in the tree while there is neither.
  List<Widget> _swapLayers() {
    return [
      if (!FeatureFlags.arsbCardQueue)
        Positioned.fill(
          child: Obx(() {
            final offer = bookingController.swapOffer.value;
            if (offer == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(left: 12, right: 12, bottom: 104),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SwapOfferCard(
                  key: ValueKey<String>('swap-offer-${offer.rideId}'),
                  offer: offer,
                  isAccepting: bookingController.swapAccepting.value,
                  onAccept: () => _acceptSwapOffer(offer.rideId),
                  onDecline: () => unawaited(
                    bookingController.declineSwapOffer(offer.rideId),
                  ),
                  onExpired: () =>
                      bookingController.dismissSwapOffer(offer.rideId),
                ),
              ),
            );
          }),
        ),
      Positioned.fill(
        child: Obx(() {
          final notice = bookingController.swapAwayNotice.value;
          if (notice == null) return const SizedBox.shrink();
          return SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: GestureDetector(
                  onTap: () => bookingController.swapAwayNotice.value = null,
                  child: SwapAwayBanner(notice: notice),
                ),
              ),
            ),
          );
        }),
      ),
    ];
  }

  /// The offer was accepted (here or from the car): flip to the pickup
  /// screen immediately — don't make the driver wait on the route draw
  /// (which can take up to 8s on OSRM) before they see the ride was
  /// accepted. The route appears shortly after, in the background.
  void _enterPickup(BookingModel booking) {
    if (!mounted) return;
    setState(() {
      _requestTimer?.cancel();
      _isAcceptingRequest = false;
      _state = DriverState.arriving;
      _pickupActionText = 'Heading To Your Pick Up';
    });
    unawaited(
      _trackingService.startPickup(booking).catchError((error) {
        debugPrint('Failed to start ride tracking: $error');
        if (mounted) {
          RidenSnackbar.error(
            title: 'Navigation unavailable',
            message: 'The ride was accepted, but the route could not load.',
          );
        }
      }),
    );
  }

  Future<void> _confirmRideAfterIssueReport() async {
    if (!mounted || _state != DriverState.activeRide) return;
    final cancelRide = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Report submitted'),
        content: const Text(
          'Would you like to cancel this ride or continue the ride?',
        ),
        actions: [
          TextButton(
            key: const Key('continue-ride-after-issue'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Continue ride'),
          ),
          TextButton(
            key: const Key('cancel-ride-after-issue'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );
    if (cancelRide == true && mounted) {
      _showEarlyDropOffDialog();
    }
  }

  void _showEarlyDropOffDialog() {
    showDialog(
      context: context,
      builder: (context) => ReasonPopup(
        title: "Why you want to Drop Off early?",
        onBack: () => Navigator.pop(context),
        showSuccessNotification: false,
        reasons: const ["Passenger request", "Emergency", "Other"],
        onSubmit: (reason) async {
          final rideId =
              bookingController.effectiveBooking.stringId ??
              bookingController.effectiveBooking.id.toString();
          if (rideId.isEmpty || rideId == '0') {
            RidenSnackbar.error(
              title: 'Error',
              message: 'Ride ID not found. Cannot end ride.',
            );
            return;
          }
          bookingController.endRideEarly(rideId, reason).then((success) async {
            if (mounted && success) {
              final booking = bookingController.effectiveBooking;
              final actualDropoff = await _trackingService
                  .captureDropoffAtCurrentLocation();
              if (actualDropoff == null) {
                debugPrint(
                  'Could not update the early drop-off location: no fresh GPS fix is available.',
                );
              } else {
                await bookingController.recordCompletedActivityDropoff(
                  booking,
                  actualDropoff,
                );
              }
              _completedRideSnapshot = booking;
              _captureTripSummary();
              bookingController.clearCompletedRideState();
              if (actualDropoff == null) {
                _trackingService.stopTracking();
              } else {
                unawaited(
                  _trackingService.showCompletedEarlyDropoffRoute(
                    booking: booking,
                    destination: actualDropoff,
                  ),
                );
              }
              setState(() => _state = DriverState.rating);
            }
          });
        },
      ),
    );
  }

  /// The car accepted the offer on screen through the same accept call:
  /// bring the phone along so both show the pickup.
  void _onCarAccepted(BookingModel booking) {
    final id = booking.stringId ?? booking.id.toString();
    _requestRingCount.remove(id);
    if (_lastPresentedRequestId == id) _lastPresentedRequestId = null;
    _enterPickup(booking);
  }

  /// The car declined the offer on screen (the same decline call as the X):
  /// drop the request screen like the Decline button does. The car restarts
  /// polling once the server has the decline.
  void _onCarDeclined(String id) {
    _requestRingCount.remove(id);
    if (_lastPresentedRequestId == id) _lastPresentedRequestId = null;
    _requestTimer?.cancel();
    if (mounted && _state == DriverState.requesting) {
      setState(() => _state = DriverState.online);
    }
  }

  /// The car cancelled the ride (same cancel call as the phone's Cancel
  /// Ride popup): leave the ride screen like that popup's success path.
  void _onCarCancelled(String rideId) {
    if (!mounted) return;
    if (_state != DriverState.arriving && _state != DriverState.activeRide) {
      return;
    }
    _trackingService.stopTracking();
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = null;
    _arrivedAtPickupTime = null;
    setState(() {
      _state = DriverState.moving;
      bookingController.startAutoAssignPolling();
    });
  }

  /// The car ended the trip early (same end-early call as the phone's Drop
  /// Off Early popup): go to the rating screen like that popup does.
  void _onCarEndedEarly(String rideId) {
    unawaited(_finishCarEndedEarly());
  }

  Future<void> _finishCarEndedEarly() async {
    if (!mounted || _state != DriverState.activeRide) return;
    final booking = bookingController.effectiveBooking;
    final actualDropoff = await _trackingService
        .captureDropoffAtCurrentLocation();
    if (actualDropoff != null) {
      await bookingController.recordCompletedActivityDropoff(
        booking,
        actualDropoff,
      );
    }
    _completedRideSnapshot = booking;
    _captureTripSummary();
    bookingController.clearCompletedRideState();
    if (actualDropoff == null) {
      _trackingService.stopTracking();
    } else {
      unawaited(
        _trackingService.showCompletedEarlyDropoffRoute(
          booking: booking,
          destination: actualDropoff,
        ),
      );
    }
    setState(() => _state = DriverState.rating);
  }

  /// See [BookingController.rideStatusAhead].
  void _onServerStatusAhead(RideStatusAhead? ahead) {
    if (ahead == null || !mounted || _state != DriverState.arriving) return;
    if (ahead.status == 'started') {
      _onCarStarted(ahead.rideId);
      RidenSnackbar.success(
        title: 'Ride Started',
        message: 'Your Start Ride went through.',
      );
    } else if (_pickupActionText == 'Arrive') {
      _onCarArrived(ahead.rideId);
      RidenSnackbar.success(
        title: 'Arrived',
        message: 'Your Arrive went through.',
      );
    }
  }

  /// The car marked Arrived (the phone's Arrive tap): start the free-wait
  /// ticker and show the drop-off route, and the button becomes Start Ride.
  void _onCarArrived(String rideId) {
    if (!mounted || _state != DriverState.arriving) return;
    if (_pickupActionText == 'Start Ride') return;
    _arrivedAtPickupTime = DateTime.now();
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {}); // ticks the countdown text
    });
    unawaited(
      _trackingService.showDropoffRoute().catchError(
        (Object e) => debugPrint('Failed to show destination route: $e'),
      ),
    );
    setState(() => _pickupActionText = 'Start Ride');
  }

  /// The car started the trip (the phone's Start Ride tap): drop-off
  /// tracking and the active ride screen.
  void _onCarStarted(String rideId) {
    if (!mounted || _state != DriverState.arriving) return;
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = null;
    _arrivedAtPickupTime = null;
    bookingController.waitingFeeNotice.value = null;
    unawaited(
      _trackingService
          .startDropoff(
            resume: bookingController.consumeSwapStart()
                ? bookingController.effectiveBooking
                : null,
          )
          .catchError(
            (Object e) => debugPrint('Failed to start drop-off tracking: $e'),
          ),
    );
    setState(() {
      _state = DriverState.activeRide;
      _pickupActionText = 'Drop Off Complete';
    });
  }

  /// The car completed the trip (the phone's Drop Off Complete tap): stop
  /// tracking, clear the finished ride and go to the rating screen. Cleanup
  /// runs from any screen; only the rating screen needs the ride screen.
  void _onCarCompleted(String rideId) {
    unawaited(_finishCarCompletedRide());
  }

  Future<void> _finishCarCompletedRide() async {
    final booking = bookingController.currentBooking;
    if (booking != null) {
      final actualDropoff = await _trackingService
          .captureDropoffAtCurrentLocation();
      if (actualDropoff != null) {
        await bookingController.recordCompletedActivityDropoff(
          booking,
          actualDropoff,
        );
      }
      _completedRideSnapshot = booking;
      _captureTripSummary();
    }
    _trackingService.stopTracking();
    bookingController.clearCompletedRideState();
    if (mounted && _state == DriverState.activeRide) {
      setState(() => _state = DriverState.rating);
    } else if (authController.isOnline.value) {
      bookingController.startAutoAssignPolling();
    }
  }

  /// The car's Go Online / Go Offline went through (the flag and polling are
  /// already set): the phone's screen follows, so offers ring here too.
  void _onCarOnlineChanged(bool online) {
    if (!mounted) return;
    if (online && _state == DriverState.offline) {
      setState(() => _state = DriverState.online);
    } else if (!online &&
        (_state == DriverState.online || _state == DriverState.moving)) {
      setState(() => _state = DriverState.offline);
    } else {
      // A sheet is open on the phone: where it returns to must follow the
      // car's switch too (it still said Online / Offline from before).
      final previous = _previousState;
      if (previous != null) {
        _previousState = stateForOnlineFlag(previous, online);
      }
      _sheetHistory.updateAll((s) => stateForOnlineFlag(s, online));
    }
  }

  bool _awaitsRiskChallenge(BookingModel booking, String id) =>
      OfferRiskGate.needsChallenge(booking);

  /// The risk challenge was failed or timed out: decline like the Decline
  /// button does.
  void _declineChallengedOffer(String id) {
    _requestTimer?.cancel(); // the offer is answered: its countdown ends
    _riskVerifiedIds.remove(id);
    _requestRingCount.remove(id);
    if (_lastPresentedRequestId == id) _lastPresentedRequestId = null;
    RidenSnackbar.stopRideRequestSound();
    bookingController.declineRide(id);
    if (mounted) {
      setState(() {
        _state = DriverState.online;
        // Polling was stopped when the offer was presented — restart it.
        bookingController.startAutoAssignPolling();
      });
    }
  }

  void _toggleMenu() {
    setState(() {
      if (_state == DriverState.menu) {
        _state = _previousState ?? DriverState.online;
      } else {
        // Bouncing straight from Home Options into Menu (or vice versa, see
        // _toggleHomeOptions below) must not overwrite _previousState with
        // the overlay we're leaving — that clobbered the real underlying
        // screen (online/offline/moving/…) with DriverState.menu or
        // .homeOptions, so dismissing either overlay afterwards landed back
        // on the OTHER overlay instead of the real Home screen, and anything
        // reading _previousState (e.g. the Go Offline button's enabled
        // state) saw the wrong value too.
        if (_state != DriverState.homeOptions) {
          _previousState = _state;
        }
        _state = DriverState.menu;
      }
    });
  }

  void _toggleHomeOptions() {
    setState(() {
      if (_state == DriverState.homeOptions) {
        _state = _previousState ?? DriverState.online;
      } else {
        if (_state != DriverState.menu) {
          _previousState = _state;
        }
        _state = DriverState.homeOptions;
      }
    });
  }

  String _getCurrentActionText() {
    DriverState currentState = _state == DriverState.menu
        ? (_previousState ?? DriverState.online)
        : _state;
    switch (currentState) {
      case DriverState.offline:
      case DriverState.online:
        return "You Are Online Now";
      case DriverState.moving:
        return "We Are On The Move";
      case DriverState.requesting:
        return "Accepting...";
      case DriverState.arriving:
        return _pickupActionText;
      case DriverState.pickup:
        return "Pick Up Passenger";
      case DriverState.activeRide:
        return _pickupActionText;
      case DriverState.review:
      case DriverState.rating:
        return "Submit Rating";
      default:
        return "Heading To Your Pick Up";
    }
  }

  /// Menu › Support › "Call 911": the same SOS flow as the shield button —
  /// a 3 s countdown, Riden alerted first, then the country's emergency
  /// number (unless the driver picks the silent alert).
  void _callEmergencyHelpline() {
    DriverSos.I.begin(source: SosSource.appSupport);
  }

  /// Gate for going online: the driver's email must be verified — but only
  /// while the server says so (`driver_email_required_to_go_online` on
  /// /config/client-flags, see [GoOnlineEmailPolicy]). The server's
  /// go-online has no email check today, so by default this lets the driver
  /// through.
  ///
  /// A cached `true` is taken at face value — verification never reverts, so
  /// re-asking the backend on every tap would just add latency to the common
  /// case. A cached `false` is NOT trusted: the driver may have clicked the
  /// link on another device (or in this session before the flag was stored),
  /// so we confirm with the backend before blocking them.
  ///
  /// When still unverified this sends a fresh link and opens the existing
  /// [EmailVerificationSheet]. That sheet only fires `onVerified` once
  /// [AuthController.checkEmailVerification] has confirmed it server-side —
  /// both from its poll and from the "I've Verified" button — so there is no
  /// path here that lets an unverified driver through.
  ///
  /// Returns true when the driver may go online now.
  Future<bool> _ensureEmailVerified({VoidCallback? onVerified}) async {
    if (authController.emailVerified.value) return true;
    if (!await GoOnlineEmailPolicy.I.emailRequired()) return true;

    if (await authController.checkEmailVerification()) return true;

    final email = authController.userEmail.value.trim();
    if (email.isEmpty || !email.contains('@')) {
      RidenSnackbar.error(
        title: 'Email Required',
        message:
            'Add your email address in Account, then verify it to go online.',
      );
      if (mounted) setState(() => _state = DriverState.account);
      return false;
    }

    RidenSnackbar.error(
      title: 'Verify Your Email',
      message: 'Please verify $email before going online.',
    );

    final sent = await authController.sendEmailVerificationLink(email);
    if (!sent || !mounted) return false;

    Get.bottomSheet(
      EmailVerificationSheet(
        email: email,
        onVerified: () {
          Get.back();
          // Confirmed server-side by the sheet — resume the action the driver
          // originally asked for instead of making them tap Go Online again.
          onVerified?.call();
        },
        onBack: () => Get.back(),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
    return false;
  }

  /// "Passenger didn't show up?" on the arrived sheet: confirm, then ask the
  /// server. It decides everything — whether no-show exists (404 hides the
  /// link for the session), whether the wait is long enough (409 → the link
  /// counts down from its seconds_left), and any fee.
  Future<void> _reportNoShow(String rideId) async {
    if (_reportingNoShow || rideId.isEmpty) return;
    // Captured at the tap, before the confirm dialog covers the sheet: was
    // the wait countdown on screen for this ride? (Not after a cold resume
    // at the pickup, where the local arrival time is unknown and no
    // countdown is drawn.)
    final countdownShown = bookingController.waitCountdown.isShowing(rideId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report a no-show?'),
        content: const Text(
          "This closes the ride because the passenger didn't come to the "
          'pickup. Riden applies any no-show fee.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep waiting'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Report no-show'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _reportingNoShow = true);
    final outcome = await bookingController.reportNoShow(
      rideId,
      countdownShown: countdownShown,
    );
    if (!mounted) return;
    setState(() => _reportingNoShow = false);
    switch (outcome.result) {
      case NoShowResult.recorded:
        _trackingService.stopTracking();
        _waitingChargeTicker?.cancel();
        _waitingChargeTicker = null;
        _arrivedAtPickupTime = null;
        RidenSnackbar.success(
          title: RideEnding.noShowRecorded.title,
          message: outcome.recordedMessage,
        );
        setState(() {
          _state = DriverState.moving;
          bookingController.startAutoAssignPolling();
        });
      case NoShowResult.tooEarly:
        // The countdown needs a 1 s rebuild; after a cold resume at the
        // pickup the free-wait ticker isn't running.
        _waitingChargeTicker ??= Timer.periodic(const Duration(seconds: 1), (
          _,
        ) {
          if (mounted) setState(() {});
        });
        RidenSnackbar.error(title: 'Not yet', message: outcome.message);
      case NoShowResult.kept:
        break;
      case NoShowResult.unavailable:
      case NoShowResult.notArrived:
      case NoShowResult.conflict:
      case NoShowResult.failed:
        RidenSnackbar.error(
          title: "Couldn't report no-show",
          message: outcome.message,
        );
    }
  }

  /// Go Online refused. The vehicle/profile gate (decision 3) gets a dialog
  /// with the server's reason and, where the app can fix it, a way to the
  /// vehicle screens; anything else (HOS rest, no GPS, network) keeps the
  /// snackbar.
  Future<void> _showGoOnlineRefusal(GoOnlineRefusal refusal) async {
    if (!mounted) return;
    // One warning sound for every refusal this function shows — the plain
    // snackbar below, the blocked-vehicle/document/location/jurisdiction
    // dialog, and the photo-check hand-off all used to give no audible
    // feedback at all (the gate dialog and photo check never played a
    // sound; only this one snackbar branch did, via its own error chime).
    // playFeedback: false on that snackbar below avoids playing it twice.
    RidenSnackbar.playWarningSound();
    // The mobile number isn't verified: straight to the phone check.
    if (refusal.needsPhoneVerification) {
      await openPhoneVerifyGate();
      return;
    }
    if (!refusal.isGate) {
      RidenSnackbar.error(
        title: 'Cannot Go Online',
        message: refusal.message,
        playFeedback: false,
      );
      return;
    }
    // Not activated / application rejected (K0-1): the cached "approved"
    // flag was wrong — drop it and re-read the real status (Home's banner
    // follows).
    if (refusal.isActivationRefusal) {
      unawaited(DriverActivationService.I.markNotActivated());
      unawaited(DriverActivationService.I.refresh());
    }
    // Photo verification (K3): a selfie is due — straight to the Photo
    // check screen, no dialog in between.
    if (refusal.needsSelfie) {
      await _openPhotoCheck(
        verificationId: refusal.verificationId,
        expiresAt: refusal.expiresAt,
      );
      return;
    }
    final fix = await showGoOnlineBlockedDialog(context, refusal);
    if (!mounted) return;
    switch (fix) {
      case GoOnlineFix.viewVehicle:
        setState(() => _state = DriverState.vehicleSettings);
      case GoOnlineFix.addVehicle:
        setState(() {
          _editingVehicle = null;
          _state = DriverState.addNewCar;
        });
      case GoOnlineFix.viewStatus:
        await _openActivationStatus();
      case GoOnlineFix.contactSupport:
        setState(() => _state = DriverState.support);
      case GoOnlineFix.photoCheck:
        await _openPhotoCheck(
          verificationId: refusal.verificationId,
          expiresAt: refusal.expiresAt,
        );
      case GoOnlineFix.editProfilePhoto:
        setState(() => _state = DriverState.account);
      case GoOnlineFix.openDocuments:
        _openDocumentsFromPush();
      case GoOnlineFix.openLocationSettings:
        unawaited(openLocationSettings());
      case GoOnlineFix.none:
        break;
    }
  }

  bool _photoCheckOpen = false;

  /// The Photo check screen (K3), and whatever the driver chose on it. One
  /// at a time: the go-online refusal and the challenge push arrive
  /// together.
  Future<void> _openPhotoCheck({
    String? verificationId,
    DateTime? expiresAt,
  }) async {
    if (_photoCheckOpen || PhotoCheckScreen.isShowing) return;
    _photoCheckOpen = true;
    final PhotoCheckResult result;
    try {
      result = await PhotoCheckScreen.open(
        verificationId: verificationId,
        expiresAt: expiresAt,
      );
    } finally {
      _photoCheckOpen = false;
    }
    if (!mounted) return;
    switch (result) {
      case PhotoCheckResult.goOnline:
        if (_state == DriverState.offline) _handleAction();
      case PhotoCheckResult.contactSupport:
        setState(() => _state = DriverState.support);
      case PhotoCheckResult.none:
        break;
    }
  }

  /// From a photo-verification push: open the Photo check screen, unless
  /// the driver is on a ride screen (then the push waits for the trip to
  /// end). An open screen re-reads the server by itself.
  bool _openPhotoCheckFromPush({String? verificationId, DateTime? expiresAt}) {
    if (!mounted || _onRideScreen()) return false;
    if (_photoCheckOpen || PhotoCheckScreen.isShowing) return true;
    unawaited(
      _openPhotoCheck(verificationId: verificationId, expiresAt: expiresAt),
    );
    return true;
  }

  bool _activationStatusOpen = false;

  /// The Approval status screen (K0-1), and whatever the driver chose on it.
  Future<void> _openActivationStatus() async {
    if (_activationStatusOpen) return;
    _activationStatusOpen = true;
    final ActivationAction action;
    try {
      await DriverActivationService.I.refresh();
      if (!mounted) return;
      action = await ActivationStatusScreen.open(
        lockUntilActivated:
            DriverActivationService.I.status.value?.canGoOnline != true,
      );
    } finally {
      _activationStatusOpen = false;
    }
    if (!mounted) return;
    switch (action) {
      case ActivationAction.openDocuments:
        _openDocumentsFromPush();
      case ActivationAction.addVehicle:
        setState(() {
          _editingVehicle = null;
          _state = DriverState.addNewCar;
        });
      case ActivationAction.editProfile:
        setState(() => _state = DriverState.account);
      case ActivationAction.contactSupport:
        setState(() => _state = DriverState.support);
      case ActivationAction.goOnline:
        if (_state != DriverState.offline) {
          setState(() => _state = DriverState.offline);
        }
        _handleAction();
      case ActivationAction.photoCheck:
        await _openPhotoCheck();
      case ActivationAction.openVehicleDocuments:
        _openVehicleDocuments(
          DriverActivationService.I.status.value?.vehicleStep?.vehicleId,
        );
      case ActivationAction.bankDetails:
        _openBankDetails();
      case ActivationAction.continueOnboarding:
        await _openOnboarding();
      case ActivationAction.done:
        break;
      case ActivationAction.none:
        break;
    }
  }

  bool _onboardingOpen = false;

  /// The onboarding sequence (ComplianceScreen), at its first unfinished
  /// step. Home re-reads the status when the driver comes back.
  Future<void> _openOnboarding() async {
    if (_onboardingOpen || !mounted || _onRideScreen()) return;
    _onboardingOpen = true;
    try {
      await ComplianceScreen.open();
    } finally {
      _onboardingOpen = false;
    }
    unawaited(DriverActivationService.I.refresh());
  }

  /// Home's "not activated" banner: the sequence while the driver still has
  /// steps to do, else the approval status (everything is with Riden).
  Future<void> _openOnboardingOrStatus() async {
    if (OnboardingService.opensSequence(OnboardingService.I.progress())) {
      return _openOnboarding();
    }
    return _openActivationStatus();
  }

  /// Entry points into one step's own screen (Menu › Documents / Vehicles,
  /// Go Online, a documents push): true when the onboarding sequence has
  /// reached [target] (always, once activated). Otherwise it opens the
  /// sequence at the driver's current step and returns false.
  bool _onboardingAllows(OnboardingStep target) {
    final p = OnboardingService.I.progress();
    if (p.canOpen(target)) return true;
    RidenSnackbar.warning(
      title: 'Finish the earlier steps first',
      message:
          'You are on ${p.progressLabel.toLowerCase()}: ${p.current.title}.',
    );
    unawaited(_openOnboarding());
    return false;
  }

  /// The bank details sheet (Item 9: the activation screen's non-blocking
  /// step).
  void _openBankDetails() {
    if (!mounted || _onRideScreen()) return;
    setState(() => _state = DriverState.bankDetails);
  }

  /// One vehicle's paperwork (Item 9, journey audit N3: the activation
  /// vehicle step names the vehicle). Without an id, the vehicle list.
  void _openVehicleDocuments(String? vehicleId) {
    if (!mounted) return;
    if (vehicleId == null || vehicleId.isEmpty) {
      setState(() => _state = DriverState.vehicleSettings);
      return;
    }
    Get.bottomSheet(
      VehicleDocumentsSheet(vehicleId: vehicleId),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
    );
  }

  /// From a review-decision push: open the status screen, unless the driver
  /// is on a ride screen.
  bool _openActivationStatusFromPush() {
    if (!mounted || _onRideScreen()) return false;
    unawaited(_openActivationStatus());
    return true;
  }

  /// The main action button. Going online is guarded: the flow awaits a
  /// DNS check, the email policy, a location fix and a 10 s POST, and a
  /// second tap meanwhile would run it twice (two POSTs, stacked refusal
  /// dialogs, a double state flip).
  /// Posts "arrived" and moves the pickup sheet into its post-arrival state.
  /// Shared by the normal Arrive button (once the driver is within
  /// [TrackingService.nearPickupThresholdMeters]) and Early Pickup (a manual
  /// override for when the passenger reaches the driver before GPS confirms
  /// proximity) — both end up at the exact same backend call and local
  /// state transition, so there is nothing for them to conflict on; a
  /// duplicate/overlapping call is already dropped by
  /// BookingController's own in-flight guard on this endpoint.
  Future<void> _performArrive() async {
    final rideIdArr =
        bookingController.effectiveBooking.stringId ??
        bookingController.effectiveBooking.id.toString();
    final arrived = await bookingController.arrivedRide(rideIdArr);
    if (!mounted) return;
    if (arrived) await _applyArrival();
  }

  /// The heading-to / waiting-at-pickup cancel (reason popup, or the
  /// "couldn't stop safely" card): tells the backend, which re-matches the
  /// rider, then leaves the ride screen.
  Future<void> _cancelFromPickup(String reason, {String? reasonCode}) async {
    // Tell the backend: it re-matches the rider and applies any cancellation
    // fee. The popup used to reset local state only, leaving the ride
    // assigned to this driver forever.
    final rideId =
        bookingController.effectiveBooking.stringId ??
        bookingController.effectiveBooking.id.toString();
    final err = await bookingController.cancelRide(
      rideId,
      reason,
      reasonCode: reasonCode,
    );
    if (!mounted) return;
    if (err != null) {
      RidenSnackbar.error(
        title: err == rideStateChangedMessage
            ? 'Ride updated'
            : "Couldn't cancel",
        message: err,
      );
      // cancelRide() can resolve a "not your ride" 403 by clearing its own
      // booking state even though it reports an error (the ride wasn't
      // cancelled by THIS call, but the driver is confirmed off it
      // regardless) — without this, the screen's outer gate stayed on
      // arriving while the inner booking went null, which rendered as a
      // stuck loading spinner forever.
      if (bookingController.currentBooking == null) {
        _trackingService.stopTracking();
        _waitingChargeTicker?.cancel();
        _waitingChargeTicker = null;
        _arrivedAtPickupTime = null;
        setState(() {
          _state = DriverState.moving;
          bookingController.startAutoAssignPolling();
        });
      }
      return;
    }
    _trackingService.stopTracking();
    // Clear the free-wait countdown with the ride.
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = null;
    _arrivedAtPickupTime = null;
    setState(() {
      _state = DriverState.moving;
      bookingController.startAutoAssignPolling();
    });
  }

  /// "Ask rider to move" (Part D): pick a spot, send it, then the status
  /// card waits for the rider's answer.
  Future<void> _askRiderToMove(BookingModel booking) async {
    final rideId = booking.stringId ?? booking.id.toString();
    final moves = PickupMoveController.I;
    final result = await PickupMoveSheet.show(
      context,
      pickupLat: booking.pickupLat,
      pickupLng: booking.pickupLng,
      hazards: booking.pickupStopCheck.hazards,
      loadSuggestion: () => moves.suggest(rideId),
      onSend: (draft) => moves.send(rideId, draft),
    );
    if (!mounted || result == null) return;
    if (result.status == PickupMoveSendStatus.notSupported) {
      RidenSnackbar.warning(title: 'Not available', message: result.message);
    }
    setState(() {});
  }

  PickupMoveState? _handledMove;

  /// The rider answered (or the request expired). When they moved and the
  /// driver was already waiting at the pickup, the server restarted the
  /// waiting clock: so does the free-wait countdown here.
  void _onPickupMoveChanged() {
    if (!mounted) return;
    final s = PickupMoveController.I.state.value;
    final b = bookingController.currentBooking;
    final onScreen = b == null ? '' : (b.stringId ?? b.id.toString());
    if (s.phase == PickupMovePhase.moved &&
        s.rideId == onScreen &&
        !identical(s, _handledMove)) {
      _handledMove = s;
      if (_arrivedAtPickupTime != null) {
        _arrivedAtPickupTime = DateTime.now();
      }
      bookingController.waitingFeeNotice.value = null;
    }
    setState(() {});
  }

  /// "Cancel — couldn't stop safely" on the "Rider kept their pickup" card.
  Future<void> _confirmUnsafeCancel(String rideId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('pickup-move-unsafe-confirm'),
        title: const Text('Cancel this ride?'),
        content: const Text(
          "You couldn't stop safely at the pickup. This won't count "
          'against your cancellation rate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep ride'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    PickupMoveController.I.dismiss(rideId);
    await _cancelFromPickup(
      unsafePickupCancelReason,
      reasonCode: unsafePickupReasonCode,
    );
  }

  /// The waiting / "kept their pickup" card over the pickup map.
  Widget _pickupMoveStatus() {
    final b = bookingController.currentBooking;
    if (b == null) return const SizedBox.shrink();
    final rideId = b.stringId ?? b.id.toString();
    return ValueListenableBuilder<PickupMoveState>(
      valueListenable: PickupMoveController.I.state,
      builder: (context, s, _) {
        if (!s.isFor(rideId) ||
            (s.phase != PickupMovePhase.waiting &&
                s.phase != PickupMovePhase.declined)) {
          return const SizedBox.shrink();
        }
        return Obx(() {
          final choice = _trackingService.routeChoice.value != null;
          return Positioned(
            top: MediaQuery.of(context).padding.top + (choice ? 200 : 72),
            left: 12,
            right: 12,
            child: PickupMoveStatusCard(
              state: s,
              onDismiss: () => PickupMoveController.I.dismiss(rideId),
              onUnsafeCancel: () => _confirmUnsafeCancel(rideId),
            ),
          );
        });
      },
    );
  }

  /// What follows a successful arrival, however it happened (the Arrive tap,
  /// Early Pickup, or the Phase 1 auto-arrive): the free-wait clock, the
  /// drop-off route, and the button turning into Start Ride. Returns the
  /// arrival time, or null if the screen has already moved on.
  Future<DateTime?> _applyArrival() async {
    if (!mounted || _state != DriverState.arriving) return null;
    if (_pickupActionText == 'Start Ride') return _arrivedAtPickupTime;
    final actualPickup = await _trackingService
        .capturePickupAtCurrentLocation();
    if (actualPickup == null) {
      debugPrint(
        'Could not update the pickup marker: no real GPS fix is available.',
      );
    } else {
      unawaited(
        bookingController.updateLivePickupLocation(
          actualPickup.latitude,
          actualPickup.longitude,
        ),
      );
    }
    final at = DateTime.now();
    _arrivedAtPickupTime = at;
    _waitingChargeTicker?.cancel();
    _waitingChargeTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {}); // ticks the countdown text
    });
    try {
      await _trackingService.showDropoffRoute();
    } catch (error) {
      debugPrint('Failed to show destination route: $error');
    }
    if (!mounted) return at;
    setState(() {
      _pickupActionText = 'Start Ride';
    });
    return at;
  }

  Future<void> _handleAction() async {
    if (_state != DriverState.offline) return _runAction();
    if (_goingOnline) return;
    setState(() => _goingOnline = true);
    try {
      await _runAction();
    } finally {
      _goingOnline = false;
      if (mounted) setState(() {});
    }
  }

  /// True when a document needs a new upload (the same condition
  /// [ActivationBlockingPrompt] uses for its red banner) — opens Documents,
  /// the same place tapping that banner does, instead of letting the caller
  /// go online / search for rides.
  bool _blockedByMissingDocument() {
    final step = DriverActivationService.I.status.value?.documentsStep;
    if (step == null ||
        !step.needsDriver ||
        !step.blocking ||
        LostItemPush.isBusy()) {
      return false;
    }
    _openDocumentsFromPush();
    return true;
  }

  Future<void> _runAction() async {
    if (_state == DriverState.offline) {
      if (!await ConnectionMonitor.I.checkReachability()) {
        RidenSnackbar.error(
          title: 'No Internet Connection',
          message: 'An active internet connection is required to go online.',
        );
        return;
      }
    }

    if (!mounted) return;

    switch (_state) {
      case DriverState.offline:
        // A document needs a new upload (the same red banner ActivationBlockingPrompt
        // shows unconditionally): block Go Online on it too, the same way —
        // no server round trip, straight to Documents like tapping the banner.
        if (_blockedByMissingDocument()) break;
        // A driver still onboarding: finish the steps in order first (the
        // vehicle guard below used to send a driver with no documents yet
        // straight to Add vehicle).
        if (!_onboardingAllows(OnboardingStep.review)) break;
        // Guard: driver must have vehicle details before going online
        // (shared with the CarPlay bridge — see AuthController.needsVehicleForOnline).
        if (authController.needsVehicleForOnline) {
          RidenSnackbar.error(
            title: 'Vehicle Required',
            message:
                'Please upload your vehicle details first before going online.',
          );
          if (mounted) setState(() => _state = DriverState.addNewCar);
          break;
        }
        // Driver-level verification/background check must be approved before
        // taking rides (shared with the CarPlay bridge — see
        // AuthController.ensureApprovedForOnline).
        if (!await authController.ensureApprovedForOnline()) {
          if (!mounted) break;
          RidenSnackbar.error(
            title: 'Verification Pending',
            message:
                'Your account verification is still under review. You\'ll be able to go online once it\'s approved.',
          );
          break;
        }
        if (!mounted) break;
        // Email must be verified before the driver can take rides. Runs after
        // the vehicle guard so an unverified driver with no car is told about
        // the car first, matching the order of the registration flow.
        if (!await _ensureEmailVerified(onVerified: _handleAction)) break;
        if (!mounted) break;

        // HOS duty clock: refuse when the 14 h cycle is spent and the 8 h
        // rest isn't complete; otherwise this opens the duty session.
        {
          // The on-duty stream only starts once online; get one fix now so
          // the duty call carries a real position (it refuses without one).
          if (MapCacheService().cachedLocation == null &&
              Get.isRegistered<LocationController>()) {
            await Get.find<LocationController>().refreshLocation();
          }
          if (!mounted) break;
          final loc = MapCacheService().cachedLocation;
          final refusal = await HosApi.goOnline(loc?.latitude, loc?.longitude);
          if (refusal != null) {
            // Still offline: nothing below runs.
            await _showGoOnlineRefusal(refusal);
            break;
          }
          // Keep the matcher's idle position fresh for the whole shift.
          HosApi.startHeartbeat(
            () => MapCacheService().cachedLocation?.latitude,
            () => MapCacheService().cachedLocation?.longitude,
          );
        }
        if (!mounted) break;
        // The backend just confirmed it — only now does the driver actually
        // hear "you're online" (used to fire instantly on tap, before any of
        // the checks above, so a refused attempt still sounded like success).
        RidenSnackbar.playGoOnlineSound();
        if (mounted) setState(() => _state = DriverState.online);
        // Record it on the controller too. Only CarPlay ever did this, so
        // authController.isOnline stayed false for a driver who went online in
        // the app — which broke both the restore-after-app-kill logic and the
        // auto-offline grace period, since both read that flag.
        authController.setOnlineStatus(true);
        // Go straight to moving/requesting — no artificial delay before the
        // driver is ready to receive requests.
        {
          final booking = bookingController.currentBooking;
          if (booking != null && booking.isOpenRequest) {
            _presentRideRequest(booking);
          } else {
            setState(() {
              _state = DriverState.moving;
              bookingController.startAutoAssignPolling();
            });
          }
        }
        break;

      case DriverState.online:
        // Same document guard as the offline case above: a document needing
        // a new upload blocks starting to search for rides too.
        if (_blockedByMissingDocument()) break;
        // Tap confirmation while already online — the driver expects to
        // hear the same "online" tone on every tap of this button, not
        // just the one-time offline→online transition above.
        RidenSnackbar.playGoOnlineSound();
        final bookingOnline = bookingController.currentBooking;
        if (bookingOnline != null && bookingOnline.isOpenRequest) {
          _presentRideRequest(bookingOnline);
        } else {
          setState(() {
            _state = DriverState.moving;
            bookingController.startAutoAssignPolling();
          });
        }
        break;

      case DriverState.moving:
        // Non-clickable for navigation purposes — rides appear automatically
        // — but still confirm the tap was registered with the same tone.
        RidenSnackbar.playGoOnlineSound();
        break;

      case DriverState.requesting:
        if (_isAcceptingRequest) return; // already processing a tap
        final booking = bookingController.currentBooking;
        if (booking == null) {
          RidenSnackbar.error(
            title: 'Ride still loading',
            message: 'Please wait for the live ride request to load.',
          );
          return;
        }
        final rideIdReq = booking.stringId ?? booking.id.toString();
        // Everything here happens BEFORE the network call: the ringtone
        // and the 3-minute countdown must stop the instant the driver
        // taps Accept, not only once the backend responds — the request
        // screen stays up (with a loading indicator) while it's in
        // flight, but it's no longer "live" from the driver's point of
        // view.
        _requestRingCount.remove(rideIdReq);
        if (_lastPresentedRequestId == rideIdReq) {
          _lastPresentedRequestId = null;
        }
        RidenSnackbar.stopRideRequestSound();
        setState(() {
          _requestTimer?.cancel();
          _isAcceptingRequest = true;
        });
        final success = await bookingController.acceptAvailableRide(rideIdReq);
        if (!mounted) return;
        if (success) {
          _enterPickup(booking);
        } else {
          // acceptAvailableRide() already declines this specific ride with
          // the backend on an explicit rejection (e.g. rider blocked this
          // driver), so it won't be re-presented.
          setState(() {
            _isAcceptingRequest = false;
            _state = DriverState.moving;
            bookingController.startAutoAssignPolling();
          });
        }
        break;

      case DriverState.arriving:
        if (_pickupActionText == 'Arrive') {
          await _performArrive();
        } else if (_pickupActionText == 'Start Ride') {
          // Step 2: Driver pressed "Start Ride" — post start status and
          // transition to the active ride / drop-off screen.
          final rideIdStart =
              bookingController.effectiveBooking.stringId ??
              bookingController.effectiveBooking.id.toString();
          final started = await bookingController.startRide(rideIdStart);
          if (!mounted) return;
          if (started) {
            _waitingChargeTicker?.cancel();
            _waitingChargeTicker = null;
            _arrivedAtPickupTime = null;
            bookingController.waitingFeeNotice.value = null;
            // No "Waiting Charge Added" snackbar: the /start waiting fee is
            // the rider's charge (Amendment 3). The driver's share is in
            // driver_earning at completion.
            try {
              // Took another rider's trip with their PIN: the drop-off route
              // is that ride's, not the one the driver was heading to.
              await _trackingService.startDropoff(
                resume: bookingController.consumeSwapStart()
                    ? bookingController.effectiveBooking
                    : null,
              );
            } catch (error) {
              debugPrint('Failed to start drop-off tracking: $error');
              if (mounted) {
                RidenSnackbar.error(
                  title: 'Navigation unavailable',
                  message: 'The destination route could not load.',
                );
              }
            }
            setState(() {
              _state = DriverState.activeRide;
              _pickupActionText = 'Drop Off Complete';
            });
          }
        }
        break;

      case DriverState.activeRide:
        // In activeRide the only driver action is completing the drop-off.
        // (Start Ride is now handled while still in DriverState.arriving.)
        await _completeTrip();
        break;

      case DriverState.rating:
        if (mounted) setState(() => _state = DriverState.offline);
        break;

      default:
        break;
    }
  }

  // ── Phase 1: trip complete, card queue, auto-arrive, "At destination?" ──

  /// Right after a completion the backend confirmed: keeps the driver's own
  /// money for the "Trip complete" screen (P1_TRIP_COMPLETE). Nothing without
  /// the server's `driver_earning` (an older API, or a completion saved while
  /// offline): the rating sheet follows directly, as before.
  void _captureTripSummary() {
    _tripSummary = null;
    _ratingRequested = false;
    if (!FeatureFlags.tripCompleteCountUp) return;
    final done = bookingController.lastCompletion.value;
    if (done == null) return;
    final ec = Get.isRegistered<EarningController>()
        ? Get.find<EarningController>()
        : null;
    final before = ec?.todayEarning.value ?? 0.0;
    final symbol = done.currency != null
        ? moneySymbol(done.currency)
        : (ec != null && ec.currency.value.isNotEmpty
              ? ec.currency.value
              : moneySymbol(null));
    final summary = TripSummary(
      net: done.net,
      tip: done.tip,
      tolls: done.tolls,
      symbol: symbol,
      passengerName: _completedRideSnapshot?.passenger.name ?? '',
      todayBefore: before,
      todayAfter: TripSummary.estimateAfter(before, done.net, done.tip),
    );
    _tripSummary = summary;
    if (ec != null) unawaited(_refreshTripToday(ec, summary));
  }

  /// Re-reads today's total; once the server has counted the trip, the
  /// screen counts on to the server's figure.
  Future<void> _refreshTripToday(EarningController ec, TripSummary s) async {
    await ec.fetchEarnings();
    if (!mounted || !identical(_tripSummary, s)) return;
    final after = ec.todayEarning.value;
    if (after > s.todayBefore) {
      setState(() => _tripSummary = s.withTodayAfter(after));
    }
  }

  /// Where the trip is, for the card queue and the GPS prompts.
  TripLeg _tripLeg() {
    if (_state == DriverState.arriving) {
      return _pickupActionText == 'Start Ride'
          ? TripLeg.atPickup
          : TripLeg.toPickup;
    }
    if (_state == DriverState.activeRide) return TripLeg.onTrip;
    return TripLeg.none;
  }

  P1TripLifecycle _lifecycle() {
    return _p1 ??= P1TripLifecycle(
      queue: ArsbCardQueue.I,
      fixes: _trackingService.fixes,
      pickup: () => _trackingService.pickupTarget,
      destination: () => _trackingService.dropoffTarget,
      hasPendingStops: () => _trackingService.hasPendingStops,
      serverNear: () => _trackingService.nearDestination.value,
      serverNearChanges: _trackingService.nearDestination.stream,
      postAutoArrive: bookingController.arrivedRideAuto,
      applyArrival: _applyArrival,
      completeTrip: _completeTrip,
    );
  }

  /// Keeps the Phase 1 pieces in step with the screen. Called after every
  /// build and idempotent; does nothing while all its flags are off.
  void _syncP1() {
    if (!mounted) return;
    final queueOn = FeatureFlags.arsbCardQueue;
    final tripPrompts =
        FeatureFlags.autoArrive || FeatureFlags.atDestinationPrompt;
    if (!queueOn && !tripPrompts) return;
    final queue = ArsbCardQueue.I;
    final leg = _tripLeg();
    if (tripPrompts) {
      final b = leg == TripLeg.none ? null : bookingController.currentBooking;
      _lifecycle().sync(
        leg,
        b == null
            ? null
            : TripInfo(
                rideId: b.stringId ?? b.id.toString(),
                passengerName: b.passenger.name,
                pickupAddress: b.pickupAddress,
                destinationAddress: b.destinationAddress,
                earnLabel: b.estimateLabel,
              ),
      );
    } else {
      queue.setTripActive(leg != TripLeg.none);
    }
    if (queueOn) _syncRequestCard(queue);
  }

  /// A ride request is a queue entry: it shows when it is at the front, and
  /// leaves the queue when the offer is answered, runs out, or the driver
  /// leaves the request screen.
  void _syncRequestCard(ArsbCardQueue queue) {
    final booking = bookingController.currentBooking;
    if (_state != DriverState.requesting || booking == null) {
      queue.removeKind(ArsbCardKind.request);
      return;
    }
    final id = booking.stringId ?? booking.id.toString();
    final window = bookingController.offerWindows.windowFor(id);
    final left = window.remainingAt(DateTime.now());
    queue.submitIfAbsent(
      ArsbCard(
        id: 'request:$id',
        kind: ArsbCardKind.request,
        expiresAt: left > Duration.zero ? DateTime.now().add(left) : null,
      ),
    );
  }

  /// A ride request waits (and is not drawn) while a higher-priority ARSB card
  /// holds the front. Always visible with the queue off.
  bool _requestMayShow(BookingModel booking) {
    if (!FeatureFlags.arsbCardQueue) return true;
    return ArsbCardQueue.I.requestMayShow;
  }

  /// Drop Off Complete: the one complete flow, used by the button and by the
  /// Phase 1 "At destination?" card alike.
  Future<void> _completeTrip() async {
    if (_state != DriverState.activeRide ||
        _pickupActionText != 'Drop Off Complete') {
      return;
    }
    final rideIdComplete =
        bookingController.effectiveBooking.stringId ??
        bookingController.effectiveBooking.id.toString();
    final completed = await bookingController.completeRideFastApi(
      rideIdComplete,
    );
    if (!mounted) return;
    if (completed) {
      // Only once the backend confirmed: stopping tracking first left
      // a failed completion on a dead ride screen with location posts
      // already off and no way to retry.
      final booking = bookingController.effectiveBooking;
      final actualDropoff = await _trackingService
          .captureDropoffAtCurrentLocation();
      if (actualDropoff != null) {
        await bookingController.recordCompletedActivityDropoff(
          booking,
          actualDropoff,
        );
      }
      _trackingService.stopTracking();
      _completedRideSnapshot = booking;
      _captureTripSummary();
      bookingController.clearCompletedRideState();
      setState(() => _state = DriverState.rating);
    }
  }

  // (The old local "waiting → blocked → approved" demo popups were removed:
  // they marked the driver approved on the device with no admin decision.
  // Approval now comes only from DriverActivationService — K0-1.)

  void _showAddCarDetails() {
    Get.bottomSheet(
      AddCarDetailsSheet(
        onSave: () async {
          Get.back(); // Close sheet

          // Update status in controller and storage
          authController.hasVehicle.value = true;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('has_vehicle', true);

          setState(() {
            _state = DriverState.online;
          });
          RidenSnackbar.success(
            title: 'Success',
            message: 'Vehicle registered. You are now online!',
          );
        },
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  void _showNotifications() {
    setState(() {
      _previousState = _state;
      _state = DriverState.notifications;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Block the hardware back button from exiting the app mid-ride (and
    // while online/moving/requesting) without a confirmation — HomeScreen
    // is the app's root-most route, so an unhandled back press here just
    // backgrounds/exits the app with no warning that a ride is in progress.
    final blocksBack =
        _state == DriverState.arriving ||
        _state == DriverState.activeRide ||
        _state == DriverState.moving ||
        _state == DriverState.requesting;

    // Phase 1: after this frame, bring the card queue / GPS prompts in step.
    if (FeatureFlags.arsbCardQueue ||
        FeatureFlags.autoArrive ||
        FeatureFlags.atDestinationPrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncP1());
    }

    return PopScope(
      canPop: !blocksBack,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Exit app?'),
            content: const Text(
              'You have an active ride — are you sure you want to exit?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Stay'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Exit'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          // Nothing left to pop within the app (HomeScreen is root-most) —
          // honoring "Exit" means backgrounding/closing the app itself.
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: context.bgColor,
        body: Stack(
          children: [
            // 1. Map background — hidden while the Ride Detail sheet is
            // open, since that sheet has its own separate map
            // (_StaticRouteMap, for the historical route). Two live map
            // platform views at once broke iOS compositing under Google Maps
            // (nothing rendered on top of the second one); one map at a time
            // is kept with Mapbox as well.
            if (_state != DriverState.rideDetail)
              Positioned.fill(
                child: Builder(
                  builder: (context) {
                    // Sits flush with the bottom edge on every iPhone — the
                    // Home/Go-Online bar (kLogoGapAboveOrnament in
                    // state_overlays.dart) sits well clear above it on its
                    // own fixed schedule, so this never has to move to avoid
                    // it.
                    final bottomSafe = MediaQuery.paddingOf(context).bottom;
                    final isBottomBarState =
                        _state == DriverState.offline ||
                        _state == DriverState.online ||
                        _state == DriverState.moving;
                    final ornamentBottomMargin = isBottomBarState
                        ? 0.0
                        : (bottomSafe - 18).clamp(4.0, double.infinity);
                    return RidenMapView(
                      showSosButton: _state == DriverState.activeRide,
                      ornamentBottomMargin: ornamentBottomMargin,
                    );
                  },
                ),
              ),

            // Subtle Map Overlay for better text readability
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        context.bgColor.withValues(alpha: 0.5),
                        Colors.transparent,
                        context.bgColor.withValues(alpha: 0.5),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            // Map Location Dot (Optional, Google Map usually has its own)
            /* 
          Positioned(
            top: MediaQuery.of(context).size.height * 0.55,
            right: MediaQuery.of(context).size.width * 0.25,
            child: const LocationDot(),
          ),
          */

            // (Radar wave overlay removed — the driver's own position renders
            // as the sprite car on the map, matching the ops console.)

            // 2. RIDEN Header
            SafeArea(
              child: Column(
                children: [
                  if (_state != DriverState.online &&
                      _state != DriverState.moving &&
                      _state != DriverState.requesting)
                    Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 10.h),
                        child: Text(
                          'RIDEN',
                          style: GoogleFonts.audiowide(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? context.textColor.withValues(alpha: 0.2)
                                : AppColors.primaryBlue.withValues(alpha: 0.3),
                            fontSize: 32.sp,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                  SizedBox(height: 12.h),
                ],
              ),
            ),

            // 3. State Overlays
            _withDocumentBanners(_buildCurrentOverlay()),

            // 4. Notification Sheet
            if (_state == DriverState.notifications)
              Positioned.fill(
                child: NotificationSheet(
                  onHomePressed: _dismissAllSheets,
                  onBackPressed: _backToPreviousSheet,
                  onDismiss: _dismissAllSheets,
                  onMenuPressed: _toggleMenu,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 4a. A lost-item chat waiting for the driver (a push that came
            // mid-ride, or one not opened yet). Hidden during a ride.
            // 4a. …and, above it, "Account not activated yet" (K0-1) while
            // the server says this driver can't go online — the way back to
            // the Approval status screen after a relaunch.
            Positioned(
              top: 0,
              left: MediaQuery.paddingOf(context).left,
              right: MediaQuery.paddingOf(context).right,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A missing/rejected document: a red banner that can't be
                  // dismissed, unconditional on `_state` so it keeps showing
                  // (and reappears on relaunch) no matter which screen the
                  // driver is on, until the document is actually uploaded.
                  ActivationBlockingPrompt(
                    onOpen: () => _openDocumentsFromPush(),
                    documentsOpen: _state == DriverState.documents,
                  ),
                  if (_state == DriverState.offline)
                    ActivationBanner(onOpen: _openOnboardingOrStatus),
                  LostItemBanner(suppress: _onRideScreen()),
                ],
              ),
            ),

            // 4a'. Turn-by-turn: the next manoeuvre, in the top row between the
            // back and notification buttons.
            if (_state == DriverState.arriving ||
                _state == DriverState.activeRide)
              Positioned(
                top: MediaQuery.of(context).padding.top + 4,
                left: 64 + MediaQuery.paddingOf(context).left,
                right: 64 + MediaQuery.paddingOf(context).right,
                child: const NavBanner(),
              ),

            // 4a''. Smart routing (Phase K Item 5): "Fastest · U-turn
            // required" vs "Avoid U-turn · +N min", under the turn banner,
            // only when the fastest route of a new leg needs a U-turn.
            if (_state == DriverState.arriving ||
                _state == DriverState.activeRide)
              Obx(() {
                final prompt = _trackingService.routeChoice.value;
                if (prompt == null) return const SizedBox.shrink();
                return Positioned(
                  top: MediaQuery.of(context).padding.top + 72,
                  left: 12 + MediaQuery.paddingOf(context).left,
                  right: 12 + MediaQuery.paddingOf(context).right,
                  child: RouteChoiceCard(
                    prompt: prompt,
                    timeout: TrackingService.routeChoiceTimeout,
                    onChoose: _trackingService.chooseRoute,
                  ),
                );
              }),

            // 4a'''. "Meet here instead" (Part D): waiting for the rider, or
            // "Rider kept their pickup" with the no-fault cancel.
            if (_state == DriverState.arriving) _pickupMoveStatus(),

            // 4b. Demand Map (flame) — where the requests are right now.
            if (_state != DriverState.requesting &&
                _state != DriverState.arriving &&
                _state != DriverState.activeRide)
              _demandMapButton(),

            // 4b'. SOS shield on the idle map, level with the demand-map
            // button on the opposite side.
            if (_state == DriverState.online || _state == DriverState.moving)
              _sosOnIdleMap(),

            // 4b''. Airport queue pill, between the SOS shield and the flame:
            // only inside an airport zone (or while holding a queue spot).
            if (_state == DriverState.online || _state == DriverState.moving)
              _airportQueueOnIdleMap(),

            // 4c. This week's earnings forecast: a quiet card above the bottom
            // bar. It renders nothing while loading, when the backend has the
            // feature off, and on any error. While the driver navigates to a
            // place picked on the demand map, that navigation's card (where,
            // how far, End) takes this spot instead.
            if (_state == DriverState.offline ||
                _state == DriverState.online ||
                _state == DriverState.moving)
              Positioned(
                bottom: 100,
                left: 15 + MediaQuery.paddingOf(context).left,
                right: 15 + MediaQuery.paddingOf(context).right,
                child: PlaceNavPanel(fallback: EarningsForecastCard()),
              ),

            // 5. Pickup & Active Ride Sheet
            if (_state == DriverState.arriving ||
                _state == DriverState.activeRide)
              Positioned.fill(
                child: Obx(() {
                  final liveBooking = bookingController.currentBooking;
                  if (liveBooking == null) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (_state == DriverState.activeRide) {
                    final nextStop = liveBooking.nextStopIndex;
                    final atStop =
                        nextStop >= 0 && liveBooking.stops[nextStop].isCurrent;
                    return ActiveRideSheet(
                      booking: liveBooking,
                      // While the passenger's stops are pending, the main
                      // button walks through them; Drop Off Complete returns
                      // once the last stop is done.
                      actionText: nextStop < 0
                          ? null
                          : (atStop
                                ? 'Continue to ${nextStop + 1 < liveBooking.stops.length ? 'stop ${nextStop + 2}' : 'drop-off'}'
                                : 'Arrived at stop ${nextStop + 1}'),
                      onActionPressed: nextStop < 0
                          ? null
                          : () async {
                              final id =
                                  liveBooking.stringId ??
                                  liveBooking.id.toString();
                              if (atStop) {
                                await bookingController.departStop(
                                  id,
                                  nextStop,
                                );
                              } else {
                                await bookingController.arriveAtStop(
                                  id,
                                  nextStop,
                                );
                              }
                              if (mounted) setState(() {});
                            },
                      // Skip the next stop while it hasn't been reached
                      // (hidden once the server said it can't skip).
                      onSkipStop:
                          nextStop >= 0 &&
                              !atStop &&
                              bookingController.stopSkipSupported
                          ? () => _askSkipStop(liveBooking, nextStop)
                          : null,
                      onIssueReported: _confirmRideAfterIssueReport,
                      onCancelRide: () {
                        showDialog(
                          context: context,
                          builder: (context) => ReasonPopup(
                            title: "Why you want to cancel Ride?",
                            onBack: () => Navigator.pop(context),
                            reasons: const [
                              "Passenger emergency",
                              "Vehicle breakdown",
                              "Safety concerns",
                              "Other",
                            ],
                            onSubmit: (reason) async {
                              // A STARTED trip can't be cancelled server-side
                              // (only ended early) — the backend answers 400 and
                              // the ride keeps running, so tell the driver rather
                              // than silently resetting the screen.
                              final rideId =
                                  bookingController.effectiveBooking.stringId ??
                                  bookingController.effectiveBooking.id
                                      .toString();
                              final err = await bookingController.cancelRide(
                                rideId,
                                reason,
                              );
                              if (!mounted) return;
                              if (err != null) {
                                RidenSnackbar.error(
                                  title: err == rideStateChangedMessage
                                      ? 'Ride updated'
                                      : "Can't cancel a started trip",
                                  message: err.isEmpty
                                      ? 'Use Early Drop Off to end this trip.'
                                      : err,
                                );
                                // cancelRide() can resolve a "not your ride"
                                // 403 by clearing its own booking state even
                                // though it reports an error — without this,
                                // the screen's outer gate stayed on
                                // arriving/activeRide while the inner
                                // booking went null, rendering a stuck
                                // loading spinner instead of leaving.
                                if (bookingController.currentBooking == null) {
                                  _trackingService.stopTracking();
                                  setState(() {
                                    _state = DriverState.moving;
                                    bookingController.startAutoAssignPolling();
                                  });
                                }
                                return;
                              }
                              _trackingService.stopTracking();
                              setState(() {
                                _state = DriverState.moving;
                                bookingController.startAutoAssignPolling();
                              });
                            },
                          ),
                        );
                      },
                      onEarlyDropOff: () {
                        _showEarlyDropOffDialog();
                      },
                      onDropOff: () {
                        // The complete endpoint needs the ride's Mongo string id,
                        // not the legacy int booking id.
                        final rideId =
                            bookingController.effectiveBooking.stringId ??
                            bookingController.effectiveBooking.id.toString();
                        if (rideId.isEmpty || rideId == '0') {
                          RidenSnackbar.error(
                            title: 'Error',
                            message: 'Ride ID not found. Cannot complete ride.',
                          );
                          return;
                        }
                        unawaited(_completeTrip());
                      },
                    );
                  }

                  final pickupRideId =
                      liveBooking.stringId ?? liveBooking.id.toString();
                  final feeNotice = bookingController.waitingFeeNotice.value;
                  // No-show: only once arrived, and only while the server
                  // hasn't said it has no such feature (404 hides it for the
                  // session). A 409 "too early" counts down here — the 1 s
                  // free-wait ticker rebuilds this.
                  final noShowLeft = bookingController.noShowGate.secondsLeft(
                    pickupRideId,
                    DateTime.now(),
                  );
                  // 'Start Ride' = arrived (also after a cold resume at the
                  // pickup, where the local arrival time is unknown).
                  final showNoShow =
                      _pickupActionText == 'Start Ride' &&
                      bookingController.noShowGate.available;
                  return PickupDetailsSheet(
                    booking: liveBooking,
                    isActiveRide: false,
                    actionButtonText: _pickupActionText,
                    arrivedAtPickupTime: _arrivedAtPickupTime,
                    waitingFeeLabel: feeNotice?.rideId == pickupRideId
                        ? feeNotice!.label
                        : null,
                    noShowLabel: showNoShow
                        ? NoShowGate.labelFor(noShowLeft)
                        : null,
                    noShowEnabled: noShowLeft == 0 && !_reportingNoShow,
                    onNoShowPressed: () => _reportNoShow(pickupRideId),
                    waitCountdown: bookingController.waitCountdown,
                    onAskRiderToMove:
                        PickupMoveController.I.canAsk(pickupRideId)
                        ? () => _askRiderToMove(liveBooking)
                        : null,
                    onCancelPressed: () {
                      // "Couldn't stop safely" (no-fault UNSAFE_PICKUP) only
                      // where the server allows it: the pickup has hazards
                      // or the rider kept it after being asked to move.
                      final unsafeOk =
                          liveBooking.pickupStopCheck.hasHazards ||
                          PickupMoveController.I.declinedFor(pickupRideId);
                      showDialog(
                        context: context,
                        builder: (context) => ReasonPopup(
                          title: "Why you want to cancel Ride?",
                          onBack: () => Navigator.pop(context),
                          reasons: [
                            "Passenger didn't show up",
                            "Passenger asked to cancel",
                            "Wrong address/location",
                            if (unsafeOk) unsafePickupCancelReason,
                            "Emergency situation",
                            "Other",
                          ],
                          onSubmit: (reason) => _cancelFromPickup(
                            reason,
                            reasonCode: reason == unsafePickupCancelReason
                                ? unsafePickupReasonCode
                                : null,
                          ),
                        ),
                      );
                    },
                    onEarlyDropOff: () {}, // Not used in arriving state
                    onEarlyPickup:
                        _pickupActionText == 'Heading To Your Pick Up'
                        ? _performArrive
                        : null,
                    onActionPressed: _handleAction,
                  );
                }),
              ),

            // 5b. "Rider added a stop" / "New destination": the route-change
            // banner over the ride sheets, until it times out or is closed.
            if (_state == DriverState.arriving ||
                _state == DriverState.activeRide)
              Obx(() {
                final banner = bookingController.routeBanner.value;
                if (banner == null) return const SizedBox.shrink();
                return Positioned(
                  top: 0,
                  left: 12 + MediaQuery.paddingOf(context).left,
                  right: 12 + MediaQuery.paddingOf(context).right,
                  child: SafeArea(
                    child: RouteChangeBanner(
                      announcement: banner,
                      onClose: bookingController.dismissRouteBanner,
                    ),
                  ),
                );
              }),

            // 6. SOS shield on the pickup / arrived / in-trip sheet: the left
            // twin of the map's recenter button, riding the sheet's top edge.
            if (_state == DriverState.arriving ||
                _state == DriverState.activeRide)
              _sosOnRideSheet(),

            // 7. Rating Sheet — reads the snapshot captured right before
            // clearCompletedRideState() nulled the controller's currentBooking,
            // not the (by now null) live booking, and not reactively: the ride
            // is over, nothing about it changes while this sheet is up.
            if (_state == DriverState.rating &&
                _completedRideSnapshot != null &&
                _tripSummary != null &&
                !_ratingRequested)
              // Phase 1 (P1_TRIP_COMPLETE): the earnings count-up comes first;
              // "Rate" opens the rating sheet below, "Find next ride" skips it
              // exactly as the rating sheet's own back does.
              Positioned.fill(
                child: TripCompleteSheet(
                  net: _tripSummary!.net,
                  tip: _tripSummary!.tip,
                  tolls: _tripSummary!.tolls,
                  symbol: _tripSummary!.symbol,
                  todayBefore: _tripSummary!.todayBefore,
                  todayAfter: _tripSummary!.todayAfter,
                  passengerName: _tripSummary!.passengerName,
                  onFindNext: () {
                    setState(() {
                      _tripSummary = null;
                      _state = DriverState.online;
                      bookingController.startAutoAssignPolling();
                    });
                  },
                  onRate: () => setState(() => _ratingRequested = true),
                ),
              )
            else if (_state == DriverState.rating &&
                _completedRideSnapshot != null)
              Positioned.fill(
                child: Builder(
                  builder: (context) {
                    final booking = _completedRideSnapshot!;
                    return RatingSheet(
                      passengerName: booking.passenger.name,
                      passengerImage: booking.passenger.profilePicture,
                      bookingId: booking.id,
                      passengerId: booking.passenger.id,
                      rideId: booking.stringId ?? booking.id.toString(),
                      // Back/dismiss from the rating sheet: the ride is
                      // already completed and cleared, so returning to
                      // activeRide only showed an endless spinner over a
                      // null booking (with PopScope blocking back — an app
                      // kill was the only way out). Go back online instead,
                      // polling restarted, same as completing the rating.
                      onHomePressed: () {
                        setState(() {
                          _state = DriverState.online;
                          bookingController.startAutoAssignPolling();
                        });
                      },
                      onMenuPressed: _toggleMenu,

                      onComplete: () {
                        setState(() {
                          _state = DriverState.online;
                          // Without this, no offers arrive until the driver
                          // happens to tap the online pill again.
                          bookingController.startAutoAssignPolling();
                        });
                      },
                    );
                  },
                ),
              ),

            // 8. Driver Menu Sheet
            if (_state == DriverState.menu)
              Positioned.fill(
                child: Obx(
                  () => DriverMenuSheet(
                    driverName: authController.userFullName.value.isNotEmpty
                        ? authController.userFullName.value
                        : "Driver",
                    // Never a third-party avatar service (it would get the
                    // driver's name): no photo shows local initials
                    // (DriverAvatar).
                    driverImage: authController.userAvatar.value,
                    rating: authController.userRating.value,
                    onHomePressed: _toggleHomeOptions,
                    onMenuPressed: _toggleMenu,
                    onBackPressed: _backToPreviousSheet,
                    onDismiss: _dismissAllSheets,
                    currentActionText: _getCurrentActionText(),
                    onActionPressed: () {
                      _toggleMenu();
                      _handleAction();
                    },
                    onAccountPressed: () {
                      setState(() {
                        _state = DriverState.account;
                      });
                    },
                    onAboutUsPressed: () {
                      setState(() {
                        _state = DriverState.aboutUs;
                      });
                    },
                    onSupportPressed: () {
                      setState(() => _state = DriverState.support);
                    },
                    onSettingsPressed: () {
                      setState(() => _state = DriverState.settings);
                    },
                    onComplaintPressed: () {
                      setState(() => _state = DriverState.complaintsList);
                    },
                    onActivitiesPressed: () {
                      setState(() {
                        _activitiesInitialTab = ActivityTab.all;
                        _state = DriverState.activities;
                      });
                    },
                    onVehiclePressed: () {
                      if (!_onboardingAllows(OnboardingStep.vehicle)) return;
                      setState(() => _state = DriverState.vehicleSettings);
                    },
                    onPaymentsPressed: () {
                      setState(() => _state = DriverState.bankDetails);
                    },
                    onDocumentsPressed: () {
                      if (!_onboardingAllows(OnboardingStep.documents)) return;
                      setState(() => _state = DriverState.documents);
                    },
                  ),
                ),
              ),

            // 9. Account Sheet
            if (_state == DriverState.account)
              Positioned.fill(
                child: Obx(
                  () => AccountSheet(
                    driverName: authController.userFullName.value,
                    // Never a third-party avatar service (it would get the
                    // driver's name): no photo shows local initials
                    // (DriverAvatar).
                    driverImage: authController.userAvatar.value,
                    email: authController.userEmail.value,
                    phone: authController.userPhone.value,
                    onBackPressed: _backToPreviousSheet,
                    onNameUpdated: (name) =>
                        authController.userFullName.value = name,
                    onRequestNameChange: () {
                      setState(() {
                        _isNameChangeRequest = true;
                        _complaintPrefillType = 'account';
                        _complaintPrefillTitle = 'Name Change Request';
                        _complaintPrefillDescription =
                            'I would like to request a name change from '
                            '"${authController.userFullName.value}" to: ';
                        _state = DriverState.complaint;
                      });
                    },
                    onImageUpdated: (image) {
                      authController.saveUserData(
                        id: authController.userId.value,
                        name: authController.userFullName.value,
                        email: authController.userEmail.value,
                        phone: authController.userPhone.value,
                        avatar: authController.userAvatar.value,
                        authToken: authController.token.value,
                        isApprvd: authController.isApproved.value,
                        hasVeh: authController.hasVehicle.value,
                        localImagePath: image,
                      );
                    },
                    onHomePressed: _dismissAllSheets,
                    onMenuPressed: () {
                      setState(() {
                        _state = DriverState.menu;
                      });
                    },
                    currentActionText: _getCurrentActionText(),
                    onActionPressed: () {
                      setState(() {
                        _state = _previousState ?? DriverState.online;
                      });
                      _handleAction();
                    },
                  ),
                ),
              ),

            // 10. About Us Sheet
            if (_state == DriverState.aboutUs)
              Positioned.fill(
                child: AboutUsSheet(
                  onBackPressed: _backToPreviousSheet,
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() {
                      _state = DriverState.menu;
                    });
                  },
                  onFaqPressed: () {
                    setState(() {
                      _state = DriverState.faq;
                    });
                  },
                  onLegalPressed: () {
                    setState(() {
                      _state = DriverState.legal;
                    });
                  },
                  onTermsPressed: () {
                    setState(() {
                      _state = DriverState.terms;
                    });
                  },
                  onSupportPressed: () {
                    setState(() {
                      _state = DriverState.support;
                    });
                  },
                  currentActionText: _getCurrentActionText(),
                  onActionPressed: () {
                    setState(() {
                      _state = _previousState ?? DriverState.online;
                    });
                    _handleAction();
                  },
                ),
              ),

            // 11. FAQ Sheet
            if (_state == DriverState.faq)
              Positioned.fill(
                child: FaqSheet(
                  onHomePressed: () {
                    _dismissAllSheets();
                  },
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                ),
              ),

            // 12. Legal Sheet
            if (_state == DriverState.legal)
              Positioned.fill(
                child: LegalSheet(
                  onHomePressed: () {
                    _dismissAllSheets();
                  },
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                ),
              ),

            // 13. Terms Sheet
            if (_state == DriverState.terms)
              Positioned.fill(
                child: TermsSheet(
                  onHomePressed: () {
                    _dismissAllSheets();
                  },
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                ),
              ),

            // 14. Support Sheet
            if (_state == DriverState.support)
              Positioned.fill(
                child: SupportSheet(
                  // Opened from the side menu: restore whatever screen was
                  // really active (online or offline), not force online.
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onCallPressed: _callEmergencyHelpline,
                  onChatPressed: () {
                    setState(() => _state = DriverState.supportChat);
                  },
                  onComplaintPressed: () {
                    setState(() {
                      _isNameChangeRequest = false;
                      _complaintPrefillType = null;
                      _complaintPrefillTitle = null;
                      _complaintPrefillDescription = null;
                      _state = DriverState.complaint;
                    });
                  },
                  onMyReportsPressed: _openMyReportsFromSupport,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 15. Support Call Sheet
            if (_state == DriverState.supportCall)
              Positioned(
                bottom: 0,
                left: MediaQuery.paddingOf(context).left,
                right: MediaQuery.paddingOf(context).right,
                child: CallSheet(
                  passengerName: "Riden Support",
                  onEndCall: () {
                    _backToPreviousSheet();
                  },
                  onBackPressed: _backToPreviousSheet,
                  onDismiss: _dismissAllSheets,
                ),
              ),

            // 16. Support Chat Sheet
            if (_state == DriverState.supportChat)
              Positioned.fill(
                child: ChatSheet(
                  // Sentinel ride id: the backend maps /rides/support/messages to
                  // this driver's Instant Support (dispatch) thread.
                  rideId: 'support',
                  passengerName: "Riden Support",
                  onCallPressed: () {
                    setState(() => _state = DriverState.supportCall);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onDismiss: _dismissAllSheets,
                ),
              ),

            // 17. Complaint Sheet
            if (_state == DriverState.complaint)
              Positioned.fill(
                child: ComplaintSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  initialComplaintType: _complaintPrefillType,
                  initialTitle: _complaintPrefillTitle,
                  initialDescription: _complaintPrefillDescription,
                  isNameChangeRequest: _isNameChangeRequest,
                ),
              ),

            // 18. Settings Sheet
            if (_state == DriverState.settings)
              Positioned.fill(
                child: SettingsSheet(
                  // Opened from the side menu: restore whatever screen was
                  // really active (online or offline), not force online.
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onChangePasswordPressed: () {
                    setState(() => _state = DriverState.changePassword);
                  },
                  onDocumentsPressed: () {
                    if (!_onboardingAllows(OnboardingStep.documents)) return;
                    setState(() => _state = DriverState.documents);
                  },
                  onLogoutPressed: () {
                    showDialog(
                      context: context,
                      builder: (context) => LogoutPopup(
                        onLogout: () async {
                          Navigator.pop(context);
                          await Get.find<AuthController>().logout();
                          Get.offAll(() => const SignInScreen());
                        },
                        onStay: () => Navigator.pop(context),
                      ),
                    );
                  },
                  onDeleteAccountPressed: () {
                    Get.bottomSheet(
                      const DeleteAccountSheet(),
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                    );
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 19. Change Password Sheet
            if (_state == DriverState.changePassword)
              Positioned.fill(
                child: ChangePasswordSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onSendCode: (phone) {
                    _resetPhone = phone;
                    setState(() => _state = DriverState.verification);
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 20. Verification Sheet
            if (_state == DriverState.verification)
              Positioned.fill(
                child: VerificationSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onVerify: (otp) async {
                    final verified = await authController.confirmFirebaseOtp(
                      otp,
                    );
                    if (!verified || !mounted) return;
                    _resetOtp = otp;
                    setState(() => _state = DriverState.setNewPassword);
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 21. Set New Password Sheet
            if (_state == DriverState.setNewPassword)
              Positioned.fill(
                child: SetNewPasswordSheet(
                  phone: _resetPhone,
                  otp: _resetOtp,
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onChangePassword: () {
                    setState(() => _state = DriverState.passwordChanged);
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 22. Password Changed Sheet
            if (_state == DriverState.passwordChanged)
              Positioned.fill(
                child: PasswordChangedSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onGoBackToHome: _dismissAllSheets,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 23. Activities Sheet
            if (_state == DriverState.activities)
              Positioned.fill(
                child: ActivitiesSheet(
                  onHomePressed: _dismissAllSheets,
                  onBackPressed: _backToPreviousSheet,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  initialTab: _activitiesInitialTab,
                  onRideDetailPressed: (booking) {
                    // TEMP: confirming this callback fires and _state actually
                    // flips — remove once the sheet-not-opening issue is
                    // confirmed fixed.
                    debugLog(
                      '🔍 [Home] onRideDetailPressed fired, booking=${booking.stringId ?? booking.id}, state before=$_state',
                    );
                    setState(() {
                      _selectedActivityBooking = booking;
                      _state = DriverState.rideDetail;
                    });
                    debugLog(
                      '🔍 [Home] state after=$_state, selectedBooking set=${_selectedActivityBooking != null}',
                    );
                  },
                ),
              ),

            // 24. Ride Detail Sheet
            if (_state == DriverState.rideDetail &&
                _selectedActivityBooking != null)
              Positioned.fill(
                child: ActivityRideDetailSheet(
                  booking: _selectedActivityBooking!,
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                  },
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 26. Complaints List Sheet
            if (_state == DriverState.complaintsList)
              Positioned.fill(
                child: ComplaintsTicketSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onTicketTap: (id) => setState(() {
                    _selectedTicketId = id;
                    _state = DriverState.complaintDetail;
                  }),
                ),
              ),

            // 27. Complaint Detail Sheet
            if (_state == DriverState.complaintDetail)
              Positioned.fill(
                child: ComplaintDetailSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  ticketId: _selectedTicketId,
                ),
              ),

            // 28. Vehicle Settings Sheet
            if (_state == DriverState.vehicleSettings)
              Positioned.fill(
                child: VehicleSettingsSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onAddNewCarPressed: () => setState(() {
                    _editingVehicle = null;
                    _state = DriverState.addNewCar;
                  }),
                  onEditCarPressed: (vehicle) => setState(() {
                    _editingVehicle = vehicle;
                    _state = DriverState.addNewCar;
                  }),
                ),
              ),

            // 29. Add New Car Sheet
            if (_state == DriverState.addNewCar)
              Positioned.fill(
                child: AddNewCarSheet(
                  // Keyed per car so switching between edit targets (or to
                  // adding) starts a fresh, correctly prefilled form.
                  key: ValueKey('add_car_${_editingVehicle?.id ?? 'new'}'),
                  editing: _editingVehicle,
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onSuccess: () {
                    // Transition back to Offline state so the driver can explicitly press "Go Online"
                    setState(() {
                      _state = DriverState.offline;
                    });
                  },
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 30. Documents Sheet
            if (_state == DriverState.documents)
              Positioned.fill(
                child: DocumentsSheet(
                  key: ValueKey('documents_$_documentsSheetGen'),
                  // Both the arrow and drag handle return to the sheet that
                  // opened Documents.
                  // Leaving Documents without finishing an upload must not
                  // let a still-missing required document go quiet: re-read
                  // the activation status so the blocking popup (if the
                  // documents step is still action_needed) comes right back.
                  onHomePressed: _closeDocumentsSheet,
                  onMenuPressed: () {
                    setState(() => _state = DriverState.menu);
                    unawaited(DriverActivationService.I.refresh());
                  },
                  onBackPressed: _closeDocumentsSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  focusDocumentKey: _takeDocumentsFocusKey(),
                  focusVehicleId: _takeDocumentsFocusVehicleId(),
                  focusStartsUpload: _takeDocumentsFocusUpload(),
                  onViewStatus: _openActivationStatus,
                ),
              ),

            // 31. Bank Details Sheet
            if (_state == DriverState.bankDetails)
              Positioned.fill(
                child: Stack(
                  children: [
                    // Top bar with back arrow (floats over the existing map)
                    Positioned(
                      top: 30.h,
                      left: MediaQuery.paddingOf(context).left,
                      right: MediaQuery.paddingOf(context).right,
                      child: SafeArea(
                        child: RidenTopBar(onBack: _backToPreviousSheet),
                      ),
                    ),
                    // Bank Details sheet slides up from the bottom
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Obx(
                        () => BankDetailsSheet(
                          isLoading: authController.isLoading.value,
                          onDismiss: _dismissAllSheets,
                          onComplete: () async {
                            _backToPreviousSheet();
                            RidenSnackbar.success(
                              title: 'Success',
                              message: 'Bank details verified',
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // 32. Home Options Sheet
            if (_state == DriverState.homeOptions)
              Positioned.fill(
                child: HomeOptionsSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: _toggleMenu,
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  // A ride in progress must be finished or cancelled first —
                  // Go Offline silently abandoning it left the backend ride
                  // open with no driver screen showing it. And the driver
                  // can already be offline when they open this sheet (the
                  // Home icon is reachable from the offline screen too) —
                  // the button must reflect that, not just the ride guard.
                  canGoOffline:
                      _previousState != DriverState.arriving &&
                      _previousState != DriverState.activeRide &&
                      _previousState != DriverState.offline,
                  isAlreadyOffline: _previousState == DriverState.offline,
                  onGoOffline: () async {
                    _resumeRetryTimer?.cancel();
                    _resumeRetryTimer = null;
                    setState(() => _state = DriverState.offline);
                    // Keep the controller in step with the UI; see the matching
                    // setOnlineStatus(true) in _handleAction.
                    authController.setOnlineStatus(false);
                    bookingController.stopAutoAssignPolling();
                    // Duty session closes; 8 h rest starts. The local UI flip
                    // above already happened (don't block leaving online), but
                    // a failure here means the backend still thinks the driver
                    // is on duty — retry once, then surface it if it still
                    // fails.
                    var ok = await HosApi.endDuty();
                    if (!ok) ok = await HosApi.endDuty();
                    if (ok) {
                      // Only once the server actually confirmed it — not on
                      // the optimistic UI flip above, so a failed confirm
                      // (below) never also sounds like success.
                      RidenSnackbar.playGoOfflineSound();
                    } else if (mounted) {
                      RidenSnackbar.warning(
                        title: 'Offline status not confirmed',
                        message:
                            "Couldn't confirm offline status with the server.",
                      );
                    }
                  },
                  onDrivingTimePressed: () {
                    setState(() => _state = DriverState.drivingTime);
                  },
                  onWayBillPressed: () {
                    setState(() => _state = DriverState.wayBill);
                  },
                  onEarningsPressed: () {
                    setState(() => _state = DriverState.earnings);
                  },
                ),
              ),

            // 37. Earnings Sheet
            if (_state == DriverState.earnings)
              Positioned.fill(
                child: EarningsSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onPayoutPressed: (payoutId, amount, period, color) {
                    setState(() {
                      _payoutId = payoutId;
                      _payoutAmount = amount;
                      _payoutPeriod = period;
                      _payoutColor = color;
                      _state = DriverState.payoutDetail;
                    });
                  },
                  onSeeAllPressed: () =>
                      setState(() => _state = DriverState.payoutHistory),
                  onScheduledPayoutsPressed: () =>
                      setState(() => _state = DriverState.scheduledPayouts),
                  onCompletedRidesPressed: () {
                    setState(() {
                      _activitiesInitialTab = ActivityTab.completed;
                      _state = DriverState.activities;
                    });
                  },
                  onCancelledRidesPressed: () {
                    setState(() {
                      _activitiesInitialTab = ActivityTab.cancelled;
                      _state = DriverState.activities;
                    });
                  },
                  onPayoutAction: _openPayoutAction,
                ),
              ),

            // 39. Payout History Sheet
            if (_state == DriverState.payoutHistory)
              Positioned.fill(
                child: PayoutHistorySheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onPayoutPressed: (payoutId, amount, period, color) {
                    setState(() {
                      _payoutId = payoutId;
                      _payoutAmount = amount;
                      _payoutPeriod = period;
                      _payoutColor = color;
                      _state = DriverState.payoutDetail;
                    });
                  },
                  onPayoutAction: _openPayoutAction,
                ),
              ),

            if (_state == DriverState.scheduledPayouts)
              Positioned.fill(
                child: PayoutHistorySheet(
                  title: 'Scheduled Payouts',
                  initialStatus: 'scheduled',
                  lockStatusFilter: true,
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onPayoutPressed: (payoutId, amount, period, color) {
                    setState(() {
                      _payoutId = payoutId;
                      _payoutAmount = amount;
                      _payoutPeriod = period;
                      _payoutColor = color;
                      _state = DriverState.payoutDetail;
                    });
                  },
                  onPayoutAction: _openPayoutAction,
                ),
              ),

            // 38. Payout Detail Sheet
            if (_state == DriverState.payoutDetail)
              Positioned.fill(
                child: PayoutDetailSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  payoutId: _payoutId,
                  amount: _payoutAmount,
                  period: _payoutPeriod,
                  statusColor: _payoutColor,
                  onPayoutAction: _openPayoutAction,
                ),
              ),

            // 34. Way Bill Sheet
            if (_state == DriverState.wayBill)
              Positioned.fill(
                child: WayBillSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                  onInsurancePressed: () =>
                      setState(() => _state = DriverState.insuranceCertificate),
                  onRecordCheckPressed: () =>
                      setState(() => _state = DriverState.recordCheck),
                ),
              ),

            // 36. Record Check Sheet
            if (_state == DriverState.recordCheck)
              Positioned.fill(
                child: RecordCheckSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 35. Insurance Certificate Sheet
            if (_state == DriverState.insuranceCertificate)
              Positioned.fill(
                child: InsuranceCertificateSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // 33. Driving Time Sheet
            if (_state == DriverState.drivingTime)
              Positioned.fill(
                child: DrivingTimeSheet(
                  onHomePressed: _dismissAllSheets,
                  onMenuPressed: () =>
                      setState(() => _state = DriverState.menu),
                  onBackPressed: _backToPreviousSheet,
                  onActionPressed: _handleAction,
                  currentActionText: _getCurrentActionText(),
                ),
              ),

            // Phase 1, on top of every screen: the "Connection lost" banner
            // (P1_OFFLINE_QUEUE) and the one-at-a-time ARSB card queue
            // (P1_CARD_QUEUE / auto-arrive / "At destination?"). Flag off =
            // not in the tree.
            if (FeatureFlags.offlineActionQueue)
              ConnectionBanner(
                monitor: ConnectionMonitor.I,
                queue: OfflineActionQueue.I,
                active: _onRideScreen(),
              ),
            if (FeatureFlags.arsbCardQueue ||
                FeatureFlags.autoArrive ||
                FeatureFlags.atDestinationPrompt)
              ArsbCardQueueHost(queue: ArsbCardQueue.I),
            ..._swapLayers(),
          ],
        ),
      ),
    );
  }

  /// Layered on TOP of the real online/moving screen (not instead of it)
  /// while [_confirmingResume] is true — a light frosted-glass effect, like
  /// other apps' loading states: the button and its label stay faintly
  /// visible underneath, just softened, with a small spinner over it.
  Widget _buildResumeConfirmingLoader() {
    return Positioned.fill(
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
          child: Container(
            color: Colors.black.withValues(alpha: 0.06),
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentOverlay() {
    switch (_state) {
      case DriverState.offline:
        return Obx(
          () => OfflineOverlay(
            name: authController.userFullName.value.isNotEmpty
                ? authController.userFullName.value
                : "Driver",
            onGoOnline: _handleAction,
            isGoingOnline: _goingOnline,
            onHome: _toggleHomeOptions,
            onMenu: _toggleMenu,
          ),
        );
      case DriverState.online:
        // Cold resume from cache, backend not confirmed yet (see
        // _confirmingResume/_resumeDutySession) — the real screen still
        // renders underneath; only a light frosted layer sits on top of it
        // until the first confirm attempt resolves.
        return Stack(
          children: [
            OnlineOverlay(
              onAction: _handleAction,
              onHome: _toggleHomeOptions,
              onMenu: _toggleMenu,
              onNotificationTap: _showNotifications,
              isHeaderExpanded: _isHeaderExpanded,
              onHeaderTap: () {
                setState(() {
                  _isHeaderExpanded = !_isHeaderExpanded;
                });
              },
              onSeeMoreDetails: () {
                setState(() {
                  _isHeaderExpanded = false;
                  _state = DriverState.earnings;
                });
              },
            ),
            if (_confirmingResume) _buildResumeConfirmingLoader(),
          ],
        );
      case DriverState.moving:
        return Stack(
          children: [
            MovingOverlay(
              onAction: _handleAction,
              onHome: _toggleHomeOptions,
              onMenu: _toggleMenu,
              onNotificationTap: _showNotifications,
              isHeaderExpanded: _isHeaderExpanded,
              onHeaderTap: () {
                setState(() {
                  _isHeaderExpanded = !_isHeaderExpanded;
                });
              },
              onSeeMoreDetails: () {
                setState(() {
                  _isHeaderExpanded = false;
                  _state = DriverState.earnings;
                });
              },
            ),
            if (_confirmingResume) _buildResumeConfirmingLoader(),
          ],
        );
      case DriverState.requesting:
        // A function, not a value: with the Phase 1 queue the ListenableBuilder
        // below must build a FRESH Obx on every queue change.
        Widget requestOverlay() => Obx(() {
          final booking = bookingController.currentBooking;
          if (booking == null) {
            return const Center(child: CircularProgressIndicator());
          }
          // Phase 1: a higher-priority ARSB card (a safety check) holds the
          // front; the request waits, its countdown still running.
          if (!_requestMayShow(booking)) return const SizedBox.shrink();
          final offer = RequestingOverlay(
            booking: booking,
            onAccept: _handleAction,
            isAccepting: _isAcceptingRequest,
            onDecline: _isAcceptingRequest
                ? null
                : () {
                    final id = booking.stringId ?? booking.id.toString();
                    // Declined: the offer's countdown ends here, or its
                    // expiry later yanks the driver out of whatever they
                    // opened next (or back online after Go Offline).
                    _requestTimer?.cancel();
                    _requestRingCount.remove(id);
                    if (_lastPresentedRequestId == id) {
                      _lastPresentedRequestId = null;
                    }
                    RidenSnackbar.stopRideRequestSound();
                    bookingController.declineRide(id);
                    setState(() {
                      _state = DriverState.online;
                      // _presentRideRequest stopped polling for the offer;
                      // declining must restart it or no offers arrive until
                      // the driver taps the pill.
                      bookingController.startAutoAssignPolling();
                    });
                  },
            onHome: () => setState(() => _state = DriverState.homeOptions),
            onMenu: () => setState(() => _state = DriverState.menu),
            remainingSeconds: _remainingSeconds,
            progress: _requestProgress,
            routeUpdated:
                bookingController.offerRouteUpdated.value == booking.stringId,
          );
          if (!ArsbUiFlags.riskChallenge) return offer;
          // ARSB D-4: a challenged offer shows the verification screen first.
          final rideId = booking.stringId ?? booking.id.toString();
          return RiskChallengeGate(
            rideId: rideId,
            risk: booking.risk,
            alreadyVerified: _riskVerifiedIds.contains(rideId),
            onVerified: () {
              _riskVerifiedIds.add(rideId);
              if (mounted && _state == DriverState.requesting) {
                _startRequestTimer(rideId);
              }
            },
            onDeclined: (_) => _declineChallengedOffer(rideId),
            child: offer,
          );
        });
        if (!FeatureFlags.arsbCardQueue) return requestOverlay();
        return ListenableBuilder(
          listenable: ArsbCardQueue.I,
          builder: (context, _) => requestOverlay(),
        );
      default:
        return const SizedBox.shrink(); // Handled by respective detail sheets
    }
  }
}

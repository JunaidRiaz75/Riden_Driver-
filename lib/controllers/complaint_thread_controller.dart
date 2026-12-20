import 'dart:async';

import 'package:get/get.dart';
import 'package:riden_driver_app/models/complaint_message.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Why a complaint request failed, worded for the driver.
class ComplaintFailure implements Exception {
  const ComplaintFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The complaint endpoints the thread needs. ComplaintController implements
/// it; tests pass a fake.
abstract class ComplaintThreadApi {
  Future<SupportTicketModel> fetchComplaint(String id);
  Future<List<ComplaintMessage>> fetchComplaintMessages(String id);
  Future<ComplaintMessage> sendComplaintMessage(String id, String text);
}

/// The conversation on one complaint, while its detail sheet is open.
///
///  * Opening re-reads the complaint (status, support's latest reply) and its
///    messages.
///  * While open it re-reads every [pollInterval] — the same light poll the
///    lost-item chat falls back to — and at once when the socket says support
///    replied (`complaint.message`, see [openFor]).
///  * Sending goes through REST; the sent message shows straight away and the
///    next read brings the server's copy.
class ComplaintThreadController extends GetxController {
  ComplaintThreadController({
    required this.complaintId,
    required ComplaintThreadApi api,
    this.pollInterval = const Duration(seconds: 8),
    Timer Function(Duration, void Function(Timer))? periodic,
    void Function(String title, String message)? toast,
  })  : _api = api,
        _periodic = periodic ?? Timer.periodic,
        _toast = toast ??
            ((title, message) =>
                RidenSnackbar.error(title: title, message: message));

  /// The API's limit on one message (SendComplaintMessageRequest).
  static const int maxMessageLength = 3000;

  final String complaintId;
  final Duration pollInterval;
  final ComplaintThreadApi _api;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final void Function(String title, String message) _toast;

  static final Map<String, ComplaintThreadController> _open = {};

  /// The thread currently open for [complaintId], if any.
  static ComplaintThreadController? openFor(String complaintId) =>
      _open[complaintId];

  final messages = <ComplaintMessage>[].obs;
  final adminResponse = RxnString();

  /// True until the first read settles.
  final loading = true.obs;

  /// Why the first read failed (null otherwise).
  final loadError = RxnString();
  final sending = false.obs;

  /// The thread as shown under the complaint's own description.
  List<ComplaintMessage> get thread =>
      ComplaintMessage.thread(messages, adminResponse: adminResponse.value);

  Timer? _poll;
  Future<void>? _reloading;
  bool _again = false;
  bool _started = false;
  bool _disposed = false;

  /// Loads the thread and starts polling. Safe to call more than once.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _open[complaintId] = this;
    _poll = _periodic(pollInterval, (_) {
      if (!_disposed) unawaited(reload());
    });
    await reload();
  }

  /// Stops polling. Safe to call twice.
  void shutdown() => onClose();

  @override
  void onClose() {
    _disposed = true;
    if (identical(_open[complaintId], this)) _open.remove(complaintId);
    _poll?.cancel();
    _poll = null;
    super.onClose();
  }

  /// Re-reads the complaint and its messages. (Not `refresh`: GetxController
  /// has one.) Calls made while a read is in flight are folded into ONE
  /// follow-up read, so a message sent (or a reply pushed) mid-read is never
  /// answered by a read that started before it.
  Future<void> reload() {
    final running = _reloading;
    if (running != null) {
      _again = true;
      return running;
    }
    return _reloading = () async {
      try {
        do {
          _again = false;
          await _readOnce();
        } while (_again && !_disposed);
      } finally {
        _reloading = null;
      }
    }();
  }

  Future<void> _readOnce() async {
    try {
      final results = await Future.wait([
        _api.fetchComplaint(complaintId),
        _api.fetchComplaintMessages(complaintId),
      ]);
      if (_disposed) return;
      adminResponse.value = (results[0] as SupportTicketModel).adminResponse;
      messages.assignAll(results[1] as List<ComplaintMessage>);
      loadError.value = null;
    } catch (e) {
      if (_disposed) return;
      // A later poll failing keeps what is already on screen.
      if (loading.value) {
        loadError.value = e is ComplaintFailure
            ? e.message
            : 'Connection error. Please try again.';
      }
    } finally {
      if (!_disposed) loading.value = false;
    }
  }

  /// Sends [text]. Returns true when it went; on failure the caller keeps the
  /// text in the box so nothing typed is lost.
  Future<bool> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || sending.value) return false;
    if (t.length > maxMessageLength) {
      _toast('Message too long',
          'Keep it under $maxMessageLength characters (it\'s ${t.length}).');
      return false;
    }
    sending.value = true;
    try {
      final sent = await _api.sendComplaintMessage(complaintId, t);
      if (_disposed) return true;
      if (!messages.any((m) => m.id == sent.id)) messages.add(sent);
      unawaited(reload());
      return true;
    } catch (e) {
      _toast(
        'Message not sent',
        e is ComplaintFailure ? e.message : 'Connection error. Please try again.',
      );
      return false;
    } finally {
      if (!_disposed) sending.value = false;
    }
  }
}

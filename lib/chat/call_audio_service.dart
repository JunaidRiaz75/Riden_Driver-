import 'dart:convert';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Real voice audio for one active call, via Agora RTC. The backend's
/// /calls/* endpoints only track call STATE (ringing/accepted/ended, mute,
/// speaker) — they never carry audio. Both sides join the same Agora
/// channel (named after the call_id, so it's unique per call and known to
/// both driver and passenger from the same CallResponse) and Agora relays
/// the actual audio between them.
class CallAudioService {
  CallAudioService._();
  static final CallAudioService instance = CallAudioService._();

  RtcEngine? _engine;
  String? _channelId;
  bool _muted = false;
  bool _speakerOn = true;

  bool get isMuted => _muted;
  bool get isSpeakerOn => _speakerOn;

  /// Fired when the other party's audio connects/disconnects — the most
  /// accurate "call actually connected" signal available (the backend has
  /// no endpoint to poll a call's live status). Set by the call screen
  /// before calling join().
  void Function()? onRemoteJoined;
  void Function()? onRemoteLeft;

  /// Fired when the LOCAL join itself fails — e.g. Agora rejects an invalid/
  /// missing token. joinChannel() doesn't throw for this (it's an async
  /// server-side rejection, not a client-side error), so without this the
  /// call sheet just sits on "Connecting…" forever with no signal that
  /// audio never came up. [reason] is a short, human-readable cause.
  void Function(String reason)? onJoinFailed;

  /// False until a real Agora App ID is dropped into ApiConstants.agoraAppId
  /// (see console.agora.io) — the rest of the call flow (ringing, accept,
  /// hang-up) still works without it, there's just no audio yet.
  bool get isConfigured => ApiConstants.agoraAppId.isNotEmpty;

  /// Joins the Agora channel for [callId]. Requests mic permission first.
  /// Returns false — leaving audio silently unavailable while the rest of
  /// the call UI still works — if Agora isn't configured yet or the mic
  /// permission is denied.
  Future<bool> join(String callId) async {
    if (!isConfigured) {
      debugLog('📞 [CallAudioService] Agora App ID not configured — no audio.');
      onJoinFailed?.call('Voice calling is not configured yet');
      return false;
    }
    // Do NOT hard-gate on permission_handler here. Its iOS microphone strategy
    // is compiled in behind a PERMISSION_MICROPHONE build macro, so a project
    // that hasn't set that macro gets a flat "denied" without ever showing a
    // prompt — indistinguishable from a real refusal, and it blocked audio
    // entirely. Agora requests the microphone natively on join, so we report
    // the status for diagnostics and let the join proceed; a genuine refusal
    // then surfaces as an Agora error with a real code.
    PermissionStatus mic = PermissionStatus.denied;
    try {
      mic = await Permission.microphone.request();
    } catch (e) {
      debugLog('📞 [Mic] permission_handler threw: $e');
    }
    debugLog('📞 [Mic] status=$mic  granted=${mic.isGranted} '
        'permanentlyDenied=${mic.isPermanentlyDenied} restricted=${mic.isRestricted}');
    if (mic.isPermanentlyDenied) {
      // Only a genuine, user-made refusal stops us — that one can't be
      // recovered from in-app and needs Settings.
      onJoinFailed?.call('Microphone access is off — enable it in Settings');
      return false;
    }

    await leave(); // guard against a stale session from a previous call

    try {
      _engine = createAgoraRtcEngine();
      await _engine!.initialize(RtcEngineContext(appId: ApiConstants.agoraAppId));
      await _engine!.enableAudio();
      await _engine!.setDefaultAudioRouteToSpeakerphone(true);
      _engine!.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (connection, elapsed) {
          debugLog('📞 [Agora] JOINED  channel="${connection.channelId}" '
              'localUid=${connection.localUid}  (${elapsed}ms)');
        },
        onUserJoined: (connection, remoteUid, elapsed) {
          debugLog('📞 [Agora] REMOTE JOINED  uid=$remoteUid  '
              'channel="${connection.channelId}"');
          onRemoteJoined?.call();
        },
        onUserOffline: (connection, remoteUid, reason) {
          debugLog('📞 [Agora] REMOTE LEFT  uid=$remoteUid  reason=$reason');
          onRemoteLeft?.call();
        },
        onLeaveChannel: (connection, stats) {
          debugLog('📞 [Agora] LEFT  channel="${connection.channelId}"');
        },
        onError: (err, msg) {
          debugLog('📞 [CallAudioService] Agora error: $err — $msg');
          onJoinFailed?.call('$err');
        },
        onConnectionStateChanged: (connection, state, reason) {
          debugLog('📞 [CallAudioService] Connection state: $state (reason: $reason)');
          if (state == ConnectionStateType.connectionStateFailed) {
            final tokenIssue = reason == ConnectionChangedReasonType.connectionChangedInvalidToken ||
                reason == ConnectionChangedReasonType.connectionChangedTokenExpired;
            onJoinFailed?.call(tokenIssue ? 'Invalid or missing RTC token' : '$reason');
          }
        },
      ));

      final rtc = await _fetchToken(callId);
      if (rtc == null) {
        onJoinFailed?.call('Could not get a call token');
        await leave();
        return false;
      }

      // The token is minted for ONE channel ("call_{id}") and ONE numeric
      // uid, both chosen by the backend. Joining the bare call id with uid 0
      // made Agora reject the token on every call — both apps now join
      // exactly what /calls/{id}/rtc-token hands back, so they meet in the
      // same channel.
      final appId = ApiConstants.agoraAppId;
      debugLog('📞 [Agora] joining channel="${rtc.channel}"  uid=${rtc.uid}  '
          'token=present(${rtc.token.length})  '
          'appId=${appId.length >= 8 ? appId.substring(0, 8) : appId}...');

      await _engine!.joinChannel(
        token: rtc.token,
        channelId: rtc.channel,
        uid: rtc.uid,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          channelProfile: ChannelProfileType.channelProfileCommunication,
        ),
      );
      _channelId = callId;
      _muted = false;
      _speakerOn = true;
      return true;
    } catch (e) {
      debugLog('📞 [CallAudioService] Join failed: $e');
      onJoinFailed?.call('$e');
      await leave();
      return false;
    }
  }

  Future<void> leave() async {
    if (_engine == null) return;
    try {
      await _engine!.leaveChannel();
      await _engine!.release();
    } catch (_) {}
    _engine = null;
    _channelId = null;
    // NOTE: deliberately does NOT clear onRemoteJoined/onRemoteLeft. join()
    // calls leave() first to drop a stale engine, so clearing them here wiped
    // the callbacks the call sheet had just installed — the second call of a
    // session then never learned that the other side had joined.
  }

  // A non-null engine is not necessarily a READY engine: after a failed join,
  // or once release() has run, these throw AgoraRtcException(-3) and it
  // surfaced as an unhandled exception that took the isolate down. The mute and
  // speaker toggles are best-effort UI state, never worth crashing over.
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    try {
      if (_engine != null) await _engine!.muteLocalAudioStream(muted);
    } catch (e) {
      debugLog('📞 [CallAudioService] setMuted ignored (engine not ready): $e');
    }
    if (_channelId != null) _postState(_channelId!, muted: muted);
  }

  Future<void> setSpeaker(bool on) async {
    _speakerOn = on;
    try {
      if (_engine != null) await _engine!.setEnableSpeakerphone(on);
    } catch (e) {
      debugLog('📞 [CallAudioService] setSpeaker ignored (engine not ready): $e');
    }
    if (_channelId != null) _postState(_channelId!, speaker: on);
  }

  /// GET /calls/{call_id}/rtc-token → {token, channel_name, uid}. The Agora
  /// project has an App Certificate, so tokens are ENFORCED and bound to
  /// that channel + uid. Null when the call is no longer active.
  Future<({String token, String channel, int uid})?> _fetchToken(
      String callId) async {
    try {
      final token = Get.find<AuthController>().token.value;
      final res = await http.get(
        Uri.parse(ApiConstants.callRtcTokenEndpoint(callId)),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final d = json.decode(res.body) as Map<String, dynamic>;
        final t = d['token']?.toString() ?? '';
        if (t.isEmpty) return null;
        return (
          token: t,
          channel: d['channel_name']?.toString() ?? 'call_$callId',
          uid: (d['uid'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _postState(String callId, {bool? muted, bool? speaker}) async {
    try {
      final token = Get.find<AuthController>().token.value;
      final body = <String, dynamic>{};
      if (muted != null) body['muted'] = muted;
      if (speaker != null) body['speaker'] = speaker;
      await http.post(
        Uri.parse(ApiConstants.callStateEndpoint(callId)),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );
    } catch (_) {}
  }
}

import 'dart:async';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/chat/chat_realtime.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/services/support_typing_sender.dart';
import 'package:riden_driver_app/chat/support_chat_widgets.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

class ChatSheet extends StatefulWidget {
  /// Ride id for REST chat. Empty (e.g. Support chat) disables the backend
  /// history/send/polling and just shows the sheet.
  final String rideId;
  final String passengerName;
  final String? passengerAvatar;
  final VoidCallback onCallPressed;
  final VoidCallback onBackPressed;
  final VoidCallback? onDismiss;

  const ChatSheet({
    super.key,
    this.rideId = '',
    required this.passengerName,
    this.passengerAvatar,
    required this.onCallPressed,
    required this.onBackPressed,
    this.onDismiss,
  });

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  final ChatService _svc = ChatService();
  final TextEditingController _input = TextEditingController();
  // Support chat only: our typing indicator, so the support assistant waits
  // while we type (ride chats don't send one).
  late final SupportTypingSender _typing =
      SupportTypingSender((v) => _svc.sendTyping(widget.rideId, v));
  final ScrollController _scroll = ScrollController();

  List<ChatMessage> _messages = [];
  Timer? _poll;
  WebSocket? _ws;
  bool _sending = false;
  bool _historyInitialized = false;
  // Instant Support only: "Talk to a person" state.
  bool _humanRequested = false;
  bool _humanUnavailable = false;
  bool _humanBusy = false;
  // Realtime: the other side's typing line, read ticks, closed ticket.
  StreamSubscription<ChatRealtimeEvent>? _rt;
  Timer? _typingHide;
  bool _otherTyping = false;
  DateTime? _readThrough;
  bool _closed = false;

  /// Support poll while the driver socket is live (events do the real work).
  @visibleForTesting
  static const Duration livePollInterval = Duration(seconds: 30);

  /// Poll when there is no socket to tell us anything.
  @visibleForTesting
  static const Duration fallbackPollInterval = Duration(seconds: 5);

  /// How long a "typing…" line survives without a refresh.
  @visibleForTesting
  static const Duration typingTimeout = Duration(seconds: 5);

  bool get _isSupportChat => widget.rideId == ChatService.supportSentinel;

  /// The link shows once the AI (or the automated fallback) has spoken, so a
  /// thread without the new fields looks exactly as before.
  bool get _showTalkToPerson =>
      _isSupportChat &&
      !_humanUnavailable &&
      !_humanRequested &&
      _messages.any((m) => m.isAi || m.isAutomated);

  @override
  void initState() {
    super.initState();
    // Support chat (no ride) has no backend thread — just show the sheet.
    if (widget.rideId.isEmpty) return;
    _loadHistory();
    _svc.markRead(widget.rideId);
    // Realtime via the WebSocket the backend provides; poll is a fallback.
    // Support chat is ticket-based, not ride-scoped — there's no ride WS
    // channel for it, so skip straight to polling.
    if (widget.rideId == ChatService.supportSentinel) {
      Get.find<BookingController>().markSupportMessagesRead();
    } else {
      _connectWs();
    }
    _rt = ChatRealtime.I.events.listen(_onRealtime);
    if (_isSupportChat) {
      ChatRealtime.I.socketConnected.addListener(_onSocketLink);
    }
    _startPoll();
  }

  /// (Re)starts the history poll: 30 s while the driver socket is up on the
  /// support chat, 5 s otherwise; none once the ticket is closed.
  void _startPoll() {
    _poll?.cancel();
    _poll = null;
    if (_closed) return;
    final live = _isSupportChat && ChatRealtime.I.socketConnected.value;
    _poll = Timer.periodic(
      live ? livePollInterval : fallbackPollInterval,
      (_) => _loadHistory(),
    );
  }

  void _onSocketLink() {
    if (!mounted) return;
    _startPoll();
    // Frames sent while the socket was down are gone: catch up once.
    if (ChatRealtime.I.socketConnected.value) _loadHistory();
  }

  bool _isMine(ChatRealtimeEvent e) =>
      e.userId.isNotEmpty && e.userId == _svc.myId;

  bool _forThisChat(ChatRealtimeEvent e) => _isSupportChat
      ? e.support
      : !e.support && (e.rideId.isEmpty || e.rideId == widget.rideId);

  void _onRealtime(ChatRealtimeEvent e) {
    if (!mounted || !_forThisChat(e)) return;
    switch (e.kind) {
      case ChatRealtimeKind.message:
        _loadHistory();
      case ChatRealtimeKind.typing:
        if (!_isMine(e)) _setTyping(e.isTyping);
      case ChatRealtimeKind.read:
        if (!_isMine(e)) _markOwnRead();
      case ChatRealtimeKind.closed:
        _setClosed();
    }
  }

  void _setTyping(bool typing) {
    _typingHide?.cancel();
    if (typing) _typingHide = Timer(typingTimeout, () => _setTyping(false));
    if (_otherTyping != typing) setState(() => _otherTyping = typing);
  }

  /// Everything the driver has sent so far counts as read.
  void _markOwnRead() {
    final mine = _messages.where((m) => m.isMe);
    if (mine.isEmpty) return;
    setState(() => _readThrough = mine.last.createdAt);
  }

  void _setClosed() {
    _poll?.cancel();
    _poll = null;
    _typingHide?.cancel();
    if (!_closed || _otherTyping) {
      setState(() {
        _closed = true;
        _otherTyping = false;
      });
    }
  }

  bool _isRead(ChatMessage m) =>
      m.isRead || (_readThrough != null && !m.createdAt.isAfter(_readThrough!));

  Future<void> _connectWs() async {
    final token = _svc.authToken;
    if (token.isEmpty) return;
    try {
      final ws = await WebSocket.connect(
        ApiConstants.rideChatWsUrl(widget.rideId, token),
        headers: ApiConstants.wsAuthHeaders(token),
      );
      // The sheet may have been closed while connecting — don't leak the
      // socket (dispose() already ran and can't close it).
      if (!mounted) {
        ws.close();
        return;
      }
      _ws = ws;
      // Typing / read frames update the sheet in place; any other push →
      // pull the authoritative history via REST.
      _ws!.listen(
        (data) {
          if (mounted) _onRideFrame(data);
        },
        onError: (_) {},
        onDone: () {},
        cancelOnError: false,
      );
    } catch (_) {
      // Fall back to polling only.
    }
  }

  void _onRideFrame(dynamic data) {
    final e = ChatRealtimeEvent.parseRaw(data);
    if (e != null && e.kind != ChatRealtimeKind.message) {
      _onRealtime(e);
    } else {
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    final msgs = await _svc.fetchMessages(widget.rideId);
    // A failed poll keeps what's on screen instead of blanking the thread.
    if (!mounted || msgs == null) return;
    // New-message detection by the newest message, not the count: history
    // is capped at the newest 50, so at the cap a new message keeps the
    // length the same and used to go unannounced and unscrolled.
    final grew = hasNewerMessage(_messages, msgs);
    final newIncoming = _historyInitialized
        ? newIncomingMessages(_messages, msgs)
        : const <ChatMessage>[];
    _historyInitialized = true;
    if (_isSupportChat) {
      await _svc.fetchTicket();
      if (!mounted) return;
    }
    final staffRead = _svc.lastStaffReadAt;
    if (staffRead != null &&
        (_readThrough == null || staffRead.isAfter(_readThrough!))) {
      _readThrough = staffRead;
    }
    setState(() {
      _messages = msgs;
      if (newIncoming.isNotEmpty) _otherTyping = false; // they sent it
    });
    if (_isSupportChat && _svc.ticketClosed) _setClosed();
    if (grew) _scrollToBottom();
    final chatType = widget.rideId == ChatService.supportSentinel
        ? 'support'
        : 'ride:${widget.rideId}';
    for (final message in newIncoming) {
      RidenSnackbar.playMessageSound(
        dedupeKey: '$chatType:${message.notificationKey}',
      );
    }
  }

  Future<void> _talkToPerson() async {
    setState(() => _humanBusy = true);
    final r = await _svc.requestHuman();
    if (!mounted) return;
    setState(() {
      _humanBusy = false;
      if (r == HumanRequestResult.requested) _humanRequested = true;
      if (r == HumanRequestResult.unavailable) _humanUnavailable = true;
    });
    if (r == HumanRequestResult.requested) {
      _scrollToBottom();
    } else if (r == HumanRequestResult.failed) {
      RidenSnackbar.error(
        title: 'Could not reach a person',
        message: 'Check your connection and try again.',
      );
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || widget.rideId.isEmpty) return;
    setState(() => _sending = true);
    _input.clear();
    _typing.onSent();
    final sent = await _svc.sendMessage(widget.rideId, text);
    if (sent != null && mounted && _closed) {
      // Writing to a closed ticket opens a new one: listen again.
      setState(() => _closed = false);
      _startPoll();
    }
    if (sent != null && mounted) {
      // Refresh from server so ordering/ids stay authoritative.
      await _loadHistory();
    } else if (sent == null && mounted) {
      // Don't lose what they typed, and say why it didn't go.
      if (_input.text.isEmpty) _input.text = text;
      RidenSnackbar.error(title: 'Message not sent', message: _svc.lastError ?? '');
    }
    if (mounted) setState(() => _sending = false);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _typingHide?.cancel();
    if (_isSupportChat) _typing.dispose();
    _rt?.cancel();
    ChatRealtime.I.socketConnected.removeListener(_onSocketLink);
    _ws?.close();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
          decoration: BoxDecoration(
            color: context.sheetBackground,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag handle
                RidenDragHandle(
                  onDismiss: widget.onDismiss ?? widget.onBackPressed,
                ),
                // Header
                Padding(
                  padding: EdgeInsets.all(20.r),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          GestureDetector(
                            onTap: widget.onBackPressed,
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : const Color(0xFFF0F0F0).withValues(alpha: 0.7),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white12
                                      : Colors.black.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Icon(
                                Icons.arrow_back,
                                color: context.textPrimary,
                                size: 20.sp,
                              ),
                            ),
                          ),
                          const Spacer(),
                        ],
                      ),
                      SizedBox(height: 12.h),
                      Row(
                        children: [
                          DriverAvatar(
                            radius: 20,
                            borderColor: isDark ? Colors.white : Colors.black,
                            borderWidth: 1,
                            imageUrl: widget.passengerAvatar,
                          ),
                          SizedBox(width: 12.w),
                          Text(
                            widget.passengerName,
                            style: AppTypography.h3(context.textPrimary),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: widget.onCallPressed,
                            child: Container(
                              padding: EdgeInsets.all(8.r),
                              decoration: BoxDecoration(
                                color: RidenColors.primaryBlue.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.phone,
                                color: RidenColors.primaryBlue,
                                size: 22.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(
                  color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08),
                  height: 1,
                ),

                // Chat Messages
                Flexible(
                  child: _messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(24.r),
                            child: Text(
                              'No messages yet. Say hello 👋',
                              style: AppTypography.bodySmall(context.textSecondary),
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          shrinkWrap: true,
                          padding: EdgeInsets.all(20.r),
                          itemCount: _messages.length + (_humanRequested ? 1 : 0),
                          itemBuilder: (context, i) => i >= _messages.length
                              ? _buildLocalNote(context)
                              : _buildMessage(context, _messages[i]),
                        ),
                ),

                if (_otherTyping || _closed) _buildStatusLine(context),

                // Input Area
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      20, 10, 20, MediaQuery.of(context).viewInsets.bottom + 20),
                  child: _withTalkToPerson(
                    isDark,
                    Container(
                    // Grows with the message (up to 6 lines, then scrolls) so
                    // the whole message can be read before sending.
                    constraints: const BoxConstraints(minHeight: 56),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.1)
                          : const Color(0xFFF0F0F0).withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(28.r),
                      border: Border.all(
                        color: isDark ? Colors.white12 : Colors.white,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: 15.w),
                        Icon(
                          Icons.emoji_emotions_outlined,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.7)
                              : Colors.black54,
                        ),
                        SizedBox(width: 10.w),
                        Expanded(
                          child: TextField(
                            key: const Key('chat-input'),
                            controller: _input,
                            style: AppTypography.bodyMedium(context.textPrimary),
                            textInputAction: TextInputAction.send,
                            minLines: 1,
                            maxLines: 6,
                            onChanged: (t) {
                              if (_isSupportChat) _typing.onDraftChanged(t);
                            },
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              hintText: 'Type your message',
                              hintStyle: AppTypography.caption(
                                isDark ? Colors.white54 : Colors.black38,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        SizedBox(width: 10.w),
                        GestureDetector(
                          onTap: _send,
                          child: Icon(Icons.send, color: RidenColors.primaryBlue),
                        ),
                        SizedBox(width: 15.w),
                      ],
                    ),
                  ),
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }

  /// Adds the "Talk to a person" link under the input (Instant Support only).
  Widget _withTalkToPerson(bool isDark, Widget input) {
    if (!_showTalkToPerson) return input;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        input,
        TalkToPersonRow(
          requested: _humanRequested,
          busy: _humanBusy,
          onTap: _talkToPerson,
          color: isDark ? const Color(0xFFA9B0D6) : Colors.black54,
        ),
      ],
    );
  }

  /// One caption line above the input: "… is typing…" or the closed notice.
  Widget _buildStatusLine(BuildContext context) {
    final closed = _closed;
    final text = closed
        ? 'This conversation is closed. Send a message to start a new one.'
        : _isSupportChat
        ? 'Riden Support is typing…'
        : '${widget.passengerName} is typing…';
    return Padding(
      padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          key: ValueKey(closed ? 'chat-closed-note' : 'chat-typing-line'),
          style: AppTypography.caption(context.textSecondary),
        ),
      ),
    );
  }

  Widget _buildLocalNote(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: 15.h),
        child: Center(
          child: Text(
            'A teammate will reply shortly',
            key: const ValueKey('human-requested-note'),
            style: AppTypography.caption(context.textSecondary),
          ),
        ),
      );

  /// A bubble, preceded by a sender label and followed by action chips when
  /// the server marked it as AI / automated / staff. Without those fields
  /// this is exactly the old bubble.
  Widget _buildMessage(BuildContext context, ChatMessage m) {
    final sender = _isSupportChat ? supportSenderFor(m) : null;
    if (sender == null) {
      return _buildChatBubble(
        context,
        m.text,
        m.isMe,
        tickRead: m.isMe ? _isRead(m) : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SupportSenderLabel(
          sender: sender,
          nameColor: context.textPrimary,
          mutedColor: context.textSecondary,
        ),
        _buildChatBubble(
          context,
          m.text,
          false,
          footer: m.isAi ? AiActionChips(actions: m.aiActions) : null,
        ),
      ],
    );
  }

  Widget _buildChatBubble(
    BuildContext context,
    String text,
    bool isMe, {
    Widget? footer,
    bool? tickRead,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final double maxWidth = MediaQuery.of(context).size.width * 0.7;
    final bubbleText = Text(
      text,
      style: AppTypography.bodyMedium(
        isMe
            ? (isDark ? Colors.white : RidenColors.primaryBlue)
            : context.textPrimary,
      ),
    );

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(bottom: 15.h),
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          color: isMe
              ? (isDark ? const Color(0xFF0D2644) : RidenColors.primaryBlue.withValues(alpha: 0.12))
              : (isDark ? const Color(0xFF0D192B) : const Color(0xFFF0F0F0).withValues(alpha: 0.7)),
          borderRadius: BorderRadius.circular(16.r).copyWith(
            bottomRight: isMe ? Radius.circular(0.r) : Radius.circular(16.r),
            bottomLeft: isMe ? Radius.circular(16.r) : Radius.circular(0.r),
          ),
          border: Border.all(
            color: isDark ? Colors.white10 : Colors.white,
          ),
        ),
        child: footer == null && tickRead == null
            ? bubbleText
            : Column(
                crossAxisAlignment: tickRead == null
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  bubbleText,
                  ?footer,
                  if (tickRead != null) _readTick(tickRead),
                ],
              ),
      ),
    );
  }
}

/// Sent (one tick) or read (two ticks) under the driver's own bubble.
Widget _readTick(bool read) => Padding(
  padding: const EdgeInsets.only(top: 2),
  child: Icon(
    read ? Icons.done_all : Icons.done,
    key: ValueKey(read ? 'tick-read' : 'tick-sent'),
    size: 14,
    color: read ? RidenColors.primaryBlue : Colors.grey,
  ),
);

/// Whether [next] (oldest → newest) ends in a message [previous] did not
/// have: a different newest id that is not older than the previous newest.
/// Works at the history cap, where the list length stops changing.
@visibleForTesting
bool hasNewerMessage(List<ChatMessage> previous, List<ChatMessage> next) {
  if (next.isEmpty) return false;
  if (previous.isEmpty) return true;
  final before = previous.last;
  final after = next.last;
  final sameMessage = (after.id.isNotEmpty || before.id.isNotEmpty)
      ? after.id == before.id
      : after.createdAt == before.createdAt && after.text == before.text;
  if (sameMessage) return false;
  return !after.createdAt.isBefore(before.createdAt);
}

/// Incoming messages in [next] whose stable IDs were not in [previous].
/// Comparing IDs instead of list length also works at the history cap and
/// sounds each newly received message when several arrive between fetches.
@visibleForTesting
List<ChatMessage> newIncomingMessages(
  List<ChatMessage> previous,
  List<ChatMessage> next,
) {
  final previousIds = previous.map((message) => message.notificationKey).toSet();
  return next
      .where(
        (message) =>
            !message.isMe && !previousIds.contains(message.notificationKey),
      )
      .toList();
}

import 'dart:async';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/theme.dart';
import 'package:core/call_state.dart';
import 'package:core/services/ringtone_service.dart';
import 'package:core/voice/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

import '../utils/safe_map.dart';

enum CallLifecycleStatus { calling, ringing, connecting, connected, declined }

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.title,
    required this.peerName,
    this.rideId,
    this.callId,
    this.subtitle,
    this.statusLabel = 'Good connection',
    this.avatarLabel,
    this.onCallStarted,
    this.onCallEnded,
    this.initialStatus = CallLifecycleStatus.calling,
  });

  final String title;
  final String peerName;
  final String? subtitle;
  final String statusLabel;
  final String? avatarLabel;
  final Future<void> Function()? onCallStarted;
  final Future<void> Function(CallLifecycleStatus status)? onCallEnded;
  final CallLifecycleStatus initialStatus;
  final String? rideId;
  final String? callId;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Duration _elapsed = Duration.zero;
  bool _muted = false;
  bool _speakerOn = false;
  Timer? _timer;
  final VoiceService _voice = VoiceService.instance;
  StreamSubscription<CallEvent>? _callEventsSub;
  int _lastTerminationVersion = -1;
  late CallLifecycleStatus _status;
  bool _startingCall = false;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    if (_status == CallLifecycleStatus.connected) {
      _startTimer();
    }
    _syncRingtone();
    _callEventsSub = _voice.events.listen(_handleVoiceEvent);
    _startCallFlow();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _callEventsSub?.cancel();
    RingtoneService.stop();
    super.dispose();
  }

  Future<void> _startCallFlow() async {
    if (widget.onCallStarted == null || _startingCall) return;
    _startingCall = true;
    try {
      await widget.onCallStarted!.call();
      if (!mounted) return;
      _setStatus(CallLifecycleStatus.ringing);
    } catch (error) {
      if (!mounted) return;
      _setStatus(CallLifecycleStatus.declined);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is String ? error : error.toString())),
      );
    } finally {
      _startingCall = false;
    }
  }

  void _setStatus(CallLifecycleStatus status) {
    if (_status == status) return;
    setState(() {
      _status = status;
      if (status == CallLifecycleStatus.connected) {
        _elapsed = Duration.zero;
      }
    });
    _syncRingtone();
    if (status == CallLifecycleStatus.connected) {
      _startTimer();
    }
  }

  void _syncRingtone() {
    if (_status == CallLifecycleStatus.calling ||
        _status == CallLifecycleStatus.ringing) {
      RingtoneService.start();
    } else {
      RingtoneService.stop();
    }
  }

  void _startTimer() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_status == CallLifecycleStatus.connected) {
        setState(() {
          _elapsed += const Duration(seconds: 1);
        });
      }
    });
  }

  void _handleVoiceEvent(CallEvent event) {
    switch (event) {
      case CallEvent.ringing:
        _setStatus(CallLifecycleStatus.ringing);
        break;
      case CallEvent.connected:
      case CallEvent.reconnected:
      case CallEvent.answer:
        _setStatus(CallLifecycleStatus.connected);
        break;
      case CallEvent.callEnded:
      case CallEvent.declined:
      case CallEvent.missedCall:
        _setStatus(CallLifecycleStatus.declined);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
        break;
      case CallEvent.mute:
        setState(() => _muted = true);
        break;
      case CallEvent.unmute:
        setState(() => _muted = false);
        break;
      case CallEvent.speakerOn:
        setState(() => _speakerOn = true);
        break;
      case CallEvent.speakerOff:
        setState(() => _speakerOn = false);
        break;
    }
  }

  void _toggleMute() {
    final next = !_muted;
    setState(() => _muted = next);
    unawaited(_voice.toggleMute(next));
  }

  void _toggleSpeaker() {
    final next = !_speakerOn;
    setState(() => _speakerOn = next);
    unawaited(_voice.toggleSpeaker(next));
  }

  String _format(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String get _avatarLabel {
    if (widget.avatarLabel != null && widget.avatarLabel!.trim().isNotEmpty) {
      return widget.avatarLabel!.trim();
    }
    final tokens = widget.peerName
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return '?';
    if (tokens.length == 1) {
      return tokens.first[0].toUpperCase();
    }
    final first = tokens.first[0];
    final second = tokens[1][0];
    return '$first$second'.toUpperCase();
  }

  String get _statusText {
    switch (_status) {
      case CallLifecycleStatus.calling:
        return 'Calling...';
      case CallLifecycleStatus.ringing:
        return 'Ringing...';
      case CallLifecycleStatus.connecting:
        return 'Connecting...';
      case CallLifecycleStatus.connected:
        return widget.statusLabel;
      case CallLifecycleStatus.declined:
        return 'Declined';
    }
  }

  Color get _statusColor {
    switch (_status) {
      case CallLifecycleStatus.declined:
        return const Color(0xFFE8282F);
      case CallLifecycleStatus.connected:
        return const Color(0xFF4DE472);
      case CallLifecycleStatus.calling:
      case CallLifecycleStatus.ringing:
      case CallLifecycleStatus.connecting:
        return Colors.amber.shade400;
    }
  }

  Future<void> _handleEndCall() async {
    final wasConnected = _status == CallLifecycleStatus.connected;
    _setStatus(CallLifecycleStatus.declined);
    await _voice.hangUp();
    await widget.onCallEnded
        ?.call(wasConnected ? CallLifecycleStatus.connected : _status);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    _handleTerminationIfNeeded();
    return ResponsiveScaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppTheme.primary,
              AppTheme.primary,
              AppTheme.primary,
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () {
                          unawaited(_handleEndCall());
                        },
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.white24,
                        child: Text(
                          _avatarLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.peerName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            if (widget.subtitle != null)
                              Text(
                                widget.subtitle!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.primarySoft,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: _statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _statusText,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 36),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        width: 130,
                        height: 130,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.3),
                            width: 1.8,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            _avatarLabel,
                            style: const TextStyle(
                              fontSize: 42,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _format(_elapsed),
                        style: const TextStyle(
                          fontSize: 22,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: _statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _statusText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    children: [
                      if (_status == CallLifecycleStatus.connected)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 16,
                            horizontal: 24,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _CallToggleButton(
                                icon: _muted ? Icons.mic_off : Icons.mic,
                                label: _muted ? 'Muted' : 'Microphone',
                                active: _muted,
                                onTap: _toggleMute,
                              ),
                              _CallToggleButton(
                                icon: Icons.volume_up,
                                label: 'Speaker',
                                active: _speakerOn,
                                onTap: _toggleSpeaker,
                              ),
                            ],
                          ),
                        ),
                      if (_status == CallLifecycleStatus.connected)
                        const SizedBox(height: 16),
                      _EndCallButton(
                        isConnected:
                            _status == CallLifecycleStatus.connected,
                        onTap: _handleEndCall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleTerminationIfNeeded() {
    IncomingCallNotifier? notifier;
    try {
      notifier = Provider.of<IncomingCallNotifier>(context);
    } catch (_) {
      return;
    }
    final termination = notifier.terminationEvent;
    if (termination == null ||
        termination.version == _lastTerminationVersion) {
      return;
    }
    final matchesCallId = widget.callId != null &&
        widget.callId!.isNotEmpty &&
        widget.callId == termination.callId;
    final matchesRide = widget.rideId != null &&
        widget.rideId!.isNotEmpty &&
        widget.rideId == termination.rideId;
    if (matchesCallId || matchesRide) {
      _lastTerminationVersion = termination.version;
      _setStatus(CallLifecycleStatus.declined);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }
}

class _CallToggleButton extends StatelessWidget {
  const _CallToggleButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppTheme.primary : const Color(0xFFF1F5F9);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Icon(
              icon,
              color: active ? Colors.white : AppTheme.primary,
              size: 26,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EndCallButton extends StatelessWidget {
  const _EndCallButton({
    required this.onTap,
    required this.isConnected,
  });

  final Future<void> Function() onTap;
  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () {
        unawaited(onTap());
      },
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFE8282F),
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.call_end_outlined),
          const SizedBox(width: 10),
          Text(
            isConnected ? 'End Call' : 'Cancel Call',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class MessagingScreen extends StatefulWidget {
  const MessagingScreen({
    super.key,
    required this.peerName,
    required this.rideId,
    required this.role,
    this.peerTitle = 'Your Customer',
    this.statusLabel = 'Online',
    this.onSendMessage,
  });

  final String peerName;
  final String rideId;
  final String role;
  final String peerTitle;
  final String statusLabel;
  final Future<void> Function(String message)? onSendMessage;

  @override
  State<MessagingScreen> createState() => _MessagingScreenState();
}

class _MessagingScreenState extends State<MessagingScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  final List<String> _quickReplies = const [
    "I'm here",
    '5 minutes away',
    'Thanks!',
    'Where are you?',
    'On my way',
  ];
  Timer? _poller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMessages();
      _poller = Timer.periodic(const Duration(seconds: 6), (_) => _loadMessages());
    });
  }

  Future<void> _sendMessage([String? override]) async {
    final text = (override ?? _controller.text).trim();
    if (text.isEmpty) return;
    _controller.clear();
    setState(() {
      _messages.add(
        _ChatMessage(
          text: text,
          time: _friendlyTimestamp(),
          isFromMe: true,
        ),
      );
    });
    try {
      if (widget.onSendMessage != null) {
        await widget.onSendMessage!(text);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is String ? error : error.toString())),
      );
    } finally {
      await _loadMessages();
      _scrollToBottom();
    }
  }

  String _friendlyTimestamp() {
    return _formatTimeLabel(DateTime.now());
  }

  String _formatTimeLabel(DateTime value) {
    final local = value.toLocal();
    final hourValue = local.hour % 12;
    final hour = hourValue == 0 ? 12 : hourValue;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute$period';
  }

  String _formatIncomingTimestamp(dynamic raw) {
    DateTime? parsed;
    if (raw is DateTime) {
      parsed = raw;
    } else if (raw is int) {
      final isSeconds = raw < 1000000000000;
      parsed = DateTime.fromMillisecondsSinceEpoch(
        isSeconds ? raw * 1000 : raw,
        isUtc: true,
      );
    } else if (raw is String) {
      parsed = DateTime.tryParse(raw);
    }
    if (parsed != null) {
      return _formatTimeLabel(parsed);
    }
    return _friendlyTimestamp();
  }

  Future<void> _loadMessages() async {
    if (widget.rideId.isEmpty) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    try {
      final api = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
      final response = await api
          .get('/communications/messages?ride_id=${Uri.encodeComponent(widget.rideId)}');
      final rawMessages = response['messages'] as List<dynamic>? ?? [];
      final updated = rawMessages.map<_ChatMessage>((raw) {
        final map = safeMap(raw);
        final role = map['from_role']?.toString() ?? widget.role;
        return _ChatMessage(
          text: map['message']?.toString() ?? '',
          time: _formatIncomingTimestamp(map['timestamp']),
          isFromMe: role == widget.role,
        );
      }).toList();
      setState(() {
        _messages
          ..clear()
          ..addAll(updated);
      });
      _scrollToBottom();
    } catch (_) {
      // swallow errors for now
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF048A33),
                  Color(0xFFBBD32B),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(28),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.white24,
                  child: Text(
                    _initials(widget.peerName),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.peerTitle,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        widget.peerName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: const BoxDecoration(
                    color: Color(0xFF4DE472),
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  widget.statusLabel,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                return _ChatBubble(message: message);
              },
            ),
          ),
          SafeArea(
            top: false,
            bottom: true,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1A0F172A),
                    blurRadius: 20,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickReplies.map((reply) {
                      return ActionChip(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        backgroundColor: const Color(0xFFF5F7FF),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        label: Text(reply),
                      onPressed: () => _sendMessage(reply),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendMessage(),
                          decoration: InputDecoration(
                            hintText: 'Type a message...',
                            filled: true,
                            fillColor: const Color(0xFFF5F7FF),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppTheme.primary,
                      child: IconButton(
                        icon: const Icon(Icons.send, color: Colors.white),
                        onPressed: () => _sendMessage(),
                      ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String value) {
    final parts =
        value.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message});

  final _ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final alignment =
        message.isFromMe ? Alignment.centerRight : Alignment.centerLeft;
    final bubbleColor =
        message.isFromMe ? AppTheme.primary : AppTheme.primarySoft;
    final textColor = message.isFromMe ? Colors.white : AppTheme.text;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: alignment,
        child: Column(
          crossAxisAlignment: message.isFromMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Container(
              constraints: const BoxConstraints(maxWidth: 280),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                message.text,
                style: TextStyle(color: textColor),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message.time,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.time,
    required this.isFromMe,
  });

  final String text;
  final String time;
  final bool isFromMe;
}




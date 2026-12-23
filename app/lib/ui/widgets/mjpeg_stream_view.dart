import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class MjpegStreamView extends StatefulWidget {
  const MjpegStreamView({
    super.key,
    required this.streamUrl,
    this.onError,
    this.fit = BoxFit.cover,
  });

  final String streamUrl;
  final VoidCallback? onError;
  final BoxFit fit;

  @override
  State<MjpegStreamView> createState() => _MjpegStreamViewState();
}

class _MjpegStreamViewState extends State<MjpegStreamView> {
  http.Client? _client;
  StreamSubscription<List<int>>? _sub;
  Uint8List? _frame;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _startStream();
  }

  @override
  void didUpdateWidget(covariant MjpegStreamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl) {
      _stopStream();
      _frame = null;
      _failed = false;
      _startStream();
    }
  }

  Future<void> _startStream() async {
    final client = http.Client();
    _client = client;
    try {
      final request = http.Request('GET', Uri.parse(widget.streamUrl));
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) {
        _markFailed();
        return;
      }

      final buffer = <int>[];
      var inFrame = false;
      _sub = response.stream.listen(
        (chunk) {
          for (final byte in chunk) {
            if (!inFrame) {
              if (buffer.isNotEmpty && buffer.last == 0xFF && byte == 0xD8) {
                buffer
                  ..clear()
                  ..add(0xFF)
                  ..add(0xD8);
                inFrame = true;
              } else {
                buffer
                  ..clear()
                  ..add(byte);
              }
            } else {
              buffer.add(byte);
              if (buffer.length > 2 &&
                  buffer[buffer.length - 2] == 0xFF &&
                  byte == 0xD9) {
                final bytes = Uint8List.fromList(buffer);
                buffer.clear();
                inFrame = false;
                if (mounted) {
                  setState(() => _frame = bytes);
                }
              } else if (buffer.length > 512 * 1024) {
                buffer.clear();
                inFrame = false;
              }
            }
          }
        },
        onError: (_) => _markFailed(),
        onDone: () {
          if (_frame == null) _markFailed();
        },
        cancelOnError: true,
      );
    } on Object {
      _markFailed();
    }
  }

  void _markFailed() {
    if (!mounted || _failed) return;
    setState(() => _failed = true);
    widget.onError?.call();
  }

  void _stopStream() {
    _sub?.cancel();
    _sub = null;
    _client?.close();
    _client = null;
  }

  @override
  void dispose() {
    _stopStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    if (frame != null) {
      return Image.memory(
        frame,
        gaplessPlayback: true,
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
      );
    }
    if (_failed) {
      return const Center(
        child: Icon(Icons.videocam_off_rounded, size: 42, color: Colors.white54),
      );
    }
    return const Center(
      child: CircularProgressIndicator(color: Colors.white),
    );
  }
}

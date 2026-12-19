import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

typedef ScannerBuilder =
    Widget Function(
      ValueChanged<Uint8List> onComplete,
      ValueChanged<Object> onError,
    );

/// A mobile demo page for scanning one transfer at a time.
class ReceivePage extends StatefulWidget {
  /// Creates the receiving page.
  const ReceivePage({super.key, this.scannerBuilder = _nativeScanner});

  /// Builds the scanner which reports results to the page.
  final ScannerBuilder scannerBuilder;

  @override
  State<ReceivePage> createState() => _ReceivePageState();
}

Widget _nativeScanner(
  ValueChanged<Uint8List> onComplete,
  ValueChanged<Object> onError,
) => HoshizoraScanner(
  onComplete: onComplete,
  onError: onError,
  allowCircularFrames: true,
  frameStatusBuilder: _frameStatus,
);

Widget _frameStatus(BuildContext context, HoshizoraScanFrameStatus status) {
  final label = switch (status) {
    HoshizoraScanFrameStatus.searching => '枠を探しています',
    HoshizoraScanFrameStatus.frameDetected => '枠を検出 · データ未読',
    HoshizoraScanFrameStatus.unsupportedFormat => '未対応の送信形式です',
    HoshizoraScanFrameStatus.packetDecoded => '枠を検出 · データ読み取り中',
  };
  return Padding(
    padding: const EdgeInsets.all(12),
    child: Chip(label: Text(label)),
  );
}

class _ReceivePageState extends State<ReceivePage> {
  Uint8List? _received;
  bool _failed = false;

  void _complete(Uint8List bytes) {
    if (mounted) setState(() => _received = bytes);
  }

  void _fail(Object error) {
    if (mounted) setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _received = null;
      _failed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _received;
    return Scaffold(
      appBar: AppBar(title: const Text('読み取り')),
      body: SafeArea(
        child: _failed || bytes != null
            ? _result(bytes)
            : widget.scannerBuilder(_complete, _fail),
      ),
    );
  }

  Widget _result(Uint8List? bytes) {
    final text = bytes == null ? null : _readableText(bytes);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            bytes == null
                ? const Text('カメラを利用できません。アクセスを確認して再試行してください。')
                : Text('${bytes.length} バイト受信しました'),
            if (text case final value?) ...[
              const SizedBox(height: 12),
              SelectableText(value),
            ],
            const SizedBox(height: 20),
            FilledButton(onPressed: _retry, child: const Text('もう一度読み取る')),
          ],
        ),
      ),
    );
  }
}

String? _readableText(Uint8List bytes) {
  try {
    final text = utf8.decode(bytes);
    if (text.isEmpty ||
        text.codeUnits.any((c) => c < 32 && c != 9 && c != 10 && c != 13)) {
      return null;
    }
    return text;
  } on FormatException {
    return null;
  }
}

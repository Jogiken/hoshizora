import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

void main() => runApp(const HoshizoraDemo());

/// Web demo for sending text with the public Flutter widget.
class HoshizoraDemo extends StatelessWidget {
  /// Creates the transmitter demo.
  const HoshizoraDemo({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Hoshizora',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xffffd400),
        brightness: Brightness.dark,
      ),
    ),
    home: const _SendPage(),
  );
}

class _SendPage extends StatefulWidget {
  const _SendPage();

  @override
  State<_SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<_SendPage> {
  final _text = TextEditingController();
  ({Uint8List bytes, String label})? _transmission;
  String? _error;
  int _generation = 0;

  void _sendText() {
    if (_text.text.isEmpty) {
      setState(() => _error = '送信するテキストを入力してください。');
      return;
    }
    _start(utf8.encode(_text.text), 'テキスト');
  }

  void _start(Uint8List bytes, String label) {
    final limit = HoshizoraEncoder.maxPayloadBytes();
    if (bytes.length > limit) {
      setState(() => _error = '送信できるサイズは $limit バイトまでです。');
      return;
    }
    setState(() {
      _transmission = (bytes: bytes, label: label);
      _error = null;
      _generation++;
    });
  }

  void _stop() {
    setState(() {
      _transmission = null;
      _error = null;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transmission = _transmission;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Hoshizora', style: theme.textTheme.headlineLarge),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _text,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: '送信するテキスト',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: _sendText,
                        child: const Text('テキストを送信'),
                      ),
                      if (transmission != null)
                        TextButton(onPressed: _stop, child: const Text('停止')),
                    ],
                  ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 12),
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  if (transmission != null) ...[
                    const SizedBox(height: 24),
                    Text(
                      '${transmission.label} · ${transmission.bytes.length} バイト',
                    ),
                    const SizedBox(height: 8),
                    HoshizoraTransmitter(
                      key: ValueKey(_generation),
                      payload: transmission.bytes,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

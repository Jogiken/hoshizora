import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:hoshizora_flutter/hoshizora_flutter.dart';

import 'long_sample.dart';
import 'receive_page.dart';

void main() => runApp(const HoshizoraDemo());

/// Web demo for sending text or files with the public Flutter widget.
class HoshizoraDemo extends StatelessWidget {
  /// Creates the transmitter demo.
  const HoshizoraDemo({super.key, this.selectFile});

  /// Overrides the file dialog for an embedded demo or a widget test.
  final Future<XFile?> Function()? selectFile;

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
    home: _SendPage(selectFile: selectFile ?? openFile),
  );
}

class _SendPage extends StatefulWidget {
  const _SendPage({required this.selectFile});

  final Future<XFile?> Function() selectFile;

  @override
  State<_SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<_SendPage> {
  static final _defaultStyle = HoshizoraStyle();

  final _text = TextEditingController();
  ({Uint8List bytes, String label})? _transmission;
  String? _error;
  int _generation = 0;
  int _framesPerSecond = 8;
  HoshizoraProfile _profile = HoshizoraProfile.p15;
  bool _circularPlate = false;
  bool _selecting = false;
  Color _dotColor = _defaultStyle.dotColor;
  Color _accentColor = _defaultStyle.accentColor;
  bool _randomAccentDots = true;

  void _sendText() {
    if (_text.text.isEmpty) {
      setState(() => _error = '送信するテキストを入力してください。');
      return;
    }
    _start(utf8.encode(_text.text), 'テキスト');
  }

  Future<void> _pickFile() async {
    setState(() {
      _selecting = true;
      _error = null;
    });
    try {
      final file = await widget.selectFile();
      if (file == null || !mounted) return;
      final length = await file.length();
      if (!mounted) return;
      final limit = HoshizoraEncoder.maxPayloadBytes(profile: _profile);
      if (length > limit) {
        setState(() => _error = '送信できるサイズは $limit バイトまでです。');
        return;
      }
      final bytes = await file.readAsBytes();
      if (mounted) _start(bytes, file.name);
    } catch (_) {
      if (mounted) setState(() => _error = '選んだファイルを読み込めませんでした。');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  void _start(Uint8List bytes, String label) {
    final limit = HoshizoraEncoder.maxPayloadBytes(profile: _profile);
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

  void _changeProfile(HoshizoraProfile profile) {
    final limit = HoshizoraEncoder.maxPayloadBytes(profile: profile);
    if ((_transmission?.bytes.length ?? 0) > limit) {
      setState(() => _error = 'この設定で送信できるサイズは $limit バイトまでです。');
      return;
    }
    setState(() {
      _profile = profile;
      _error = null;
    });
    if (_transmission != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('新しい送信を開始しました。受信側で読み取りをやり直してください。')),
        );
    }
  }

  void _stop() {
    setState(() {
      _transmission = null;
      _error = null;
    });
  }

  Widget _colorButton(
    String label,
    Color color,
    ValueChanged<Color> onChanged,
  ) => OutlinedButton.icon(
    icon: Icon(Icons.circle, color: color, size: 16),
    label: Text(label),
    onPressed: () async {
      final selected = await _pickColor(label, color);
      if (selected != null && mounted) setState(() => onChanged(selected));
    },
  );

  Future<Color?> _pickColor(String label, Color color) {
    final form = GlobalKey<FormState>();
    var selected = color;
    final hex = (color.toARGB32() & 0xffffff)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    return showDialog<Color>(
      context: context,
      builder: (context) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.of(context).pop(selected);
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text(label),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              initialValue: '#$hex',
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'RGB（#RRGGBB）'),
              onFieldSubmitted: (_) => submit(),
              validator: (value) {
                final match = RegExp(
                  r'^#?([0-9a-fA-F]{6})$',
                ).firstMatch(value?.trim() ?? '');
                if (match == null) return 'RGBを16進数6桁で入力してください。';
                final entered = Color(
                  0xff000000 | int.parse(match[1]!, radix: 16),
                );
                if (HoshizoraStyle.contrastLStar(
                      entered,
                      _defaultStyle.plateColor,
                    ) <
                    40) {
                  return '背景との明度差が40 L*以上の色を選んでください。';
                }
                selected = entered;
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('キャンセル'),
            ),
            FilledButton(onPressed: submit, child: const Text('適用')),
          ],
        );
      },
    );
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
    final style = HoshizoraStyle(
      framesPerSecond: _framesPerSecond,
      circularFrame: _circularPlate,
      dotColor: _dotColor,
      accentColor: _accentColor,
      randomAccentDots: _randomAccentDots,
    );
    final canScan =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return Scaffold(
      appBar: canScan
          ? AppBar(
              actions: [
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const ReceivePage()),
                  ),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('読み取る'),
                ),
              ],
            )
          : null,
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
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => _text.text = longSampleText,
                      child: const Text('長文サンプル（約6 KB）'),
                    ),
                  ),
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
                        onPressed: _selecting ? null : _sendText,
                        child: const Text('テキストを送信'),
                      ),
                      OutlinedButton(
                        onPressed: _selecting ? null : _pickFile,
                        child: Text(_selecting ? '選択中…' : 'ファイルを選ぶ'),
                      ),
                      if (transmission != null)
                        TextButton(
                          onPressed: _selecting ? null : _stop,
                          child: const Text('停止'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      const Text('送信速度'),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 4, label: Text('4 fps')),
                          ButtonSegment(value: 6, label: Text('6 fps')),
                          ButtonSegment(value: 8, label: Text('8 fps')),
                        ],
                        selected: {_framesPerSecond},
                        showSelectedIcon: false,
                        onSelectionChanged: (selected) =>
                            setState(() => _framesPerSecond = selected.single),
                      ),
                    ],
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      const Text('プレート'),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('四角')),
                          ButtonSegment(value: true, label: Text('円形')),
                        ],
                        selected: {_circularPlate},
                        showSelectedIcon: false,
                        onSelectionChanged: (selected) =>
                            setState(() => _circularPlate = selected.single),
                      ),
                    ],
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      const Text('1枚あたりのデータ（バイト）'),
                      SegmentedButton<HoshizoraProfile>(
                        segments: [
                          for (final profile in HoshizoraProfile.values)
                            ButtonSegment(
                              value: profile,
                              label: Text(
                                '${HoshizoraEncoder.frameDataBytes(profile: profile)}',
                              ),
                            ),
                        ],
                        selected: {_profile},
                        showSelectedIcon: false,
                        onSelectionChanged: (selected) =>
                            _changeProfile(selected.single),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _colorButton(
                        'ドット色',
                        _dotColor,
                        (color) => _dotColor = color,
                      ),
                      _colorButton(
                        'アクセント色',
                        _accentColor,
                        (color) => _accentColor = color,
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ランダムな色付きドット'),
                    value: _randomAccentDots,
                    onChanged: (enabled) =>
                        setState(() => _randomAccentDots = enabled),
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
                      profile: _profile,
                      style: style,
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

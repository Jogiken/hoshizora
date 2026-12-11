# Hoshizora transmitter demo

From the repository root, install the workspace dependencies and launch the
web demo with the pinned Flutter version.

```sh
fvm flutter pub get
cd example
fvm flutter run -d chrome
```

Paste text and choose **テキストを送信** to display the animated transmission.
Choose **ファイルを選ぶ** to send the bytes of a local file. The filename is
shown for reference in the demo and is not part of the payload. Choose
**停止** to stop the transmission.

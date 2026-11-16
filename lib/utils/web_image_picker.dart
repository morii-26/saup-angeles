import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Opens the browser's own "choose a file" window for images and returns the
/// chosen file's bytes, or `null` if the window was closed without choosing.
///
/// This talks to the browser directly (a hidden <input type="file">), so it
/// doesn't depend on any Flutter plugin being registered. It must be called
/// straight from a click handler, because browsers only allow the file window
/// to open in response to a user click.
Future<Uint8List?> pickImageBytes() {
  final completer = Completer<Uint8List?>();

  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..style.display = 'none';

  // Some browsers (Safari) only open the window for inputs that are in the page.
  web.document.body?.appendChild(input);

  void finish([Uint8List? bytes, Object? error, StackTrace? stack]) {
    if (!completer.isCompleted) {
      if (error != null) {
        completer.completeError(error, stack);
      } else {
        completer.complete(bytes);
      }
    }
    input.remove();
  }

  // `toJS` only accepts synchronous callbacks that return void, so the async
  // reading happens in a separate function that the callback just starts.
  Future<void> readChosenFile() async {
    final file = input.files?.item(0);
    if (file == null) {
      finish();
      return;
    }
    try {
      final buffer = await file.arrayBuffer().toDart;
      finish(buffer.toDart.asUint8List());
    } catch (e, stack) {
      finish(null, e, stack);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      unawaited(readChosenFile());
    }).toJS,
  );

  // Fired when the window is closed without choosing a file.
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      finish();
    }).toJS,
  );

  input.click();

  return completer.future;
}
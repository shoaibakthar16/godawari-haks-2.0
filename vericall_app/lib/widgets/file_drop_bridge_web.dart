import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

typedef DropHoverCallback = void Function(bool hovering);
typedef DropFileCallback = void Function(String filename, Uint8List bytes);

JSFunction? _dragOverListener;
JSFunction? _dragLeaveListener;
JSFunction? _dropListener;

void attachFileDropListener({
  required DropHoverCallback onHover,
  required DropFileCallback onDrop,
}) {
  detachFileDropListener();

  _dragOverListener = ((web.DragEvent event) {
    event.preventDefault();
    onHover(true);
  }).toJS;

  _dragLeaveListener = ((web.DragEvent event) {
    event.preventDefault();
    onHover(false);
  }).toJS;

  _dropListener = ((web.DragEvent event) {
    event.preventDefault();
    onHover(false);
    final dt = event.dataTransfer;
    if (dt == null || dt.files.length == 0) return;
    final file = dt.files.item(0);
    if (file == null) return;
    final reader = web.FileReader();
    reader.onloadend = ((web.Event _) {
      final result = reader.result;
      if (result != null && result.isA<JSArrayBuffer>()) {
        final buffer = (result as JSArrayBuffer).toDart;
        onDrop(file.name, buffer.asUint8List());
      }
    }).toJS;
    reader.readAsArrayBuffer(file);
  }).toJS;

  web.window.addEventListener('dragover', _dragOverListener);
  web.window.addEventListener('dragleave', _dragLeaveListener);
  web.window.addEventListener('drop', _dropListener);
}

void detachFileDropListener() {
  if (_dragOverListener != null) {
    web.window.removeEventListener('dragover', _dragOverListener);
    _dragOverListener = null;
  }
  if (_dragLeaveListener != null) {
    web.window.removeEventListener('dragleave', _dragLeaveListener);
    _dragLeaveListener = null;
  }
  if (_dropListener != null) {
    web.window.removeEventListener('drop', _dropListener);
    _dropListener = null;
  }
}

import 'dart:typed_data';

typedef DropHoverCallback = void Function(bool hovering);
typedef DropFileCallback = void Function(String filename, Uint8List bytes);

void attachFileDropListener({
  required DropHoverCallback onHover,
  required DropFileCallback onDrop,
}) {}

void detachFileDropListener() {}

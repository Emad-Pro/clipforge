import 'dart:math' as math;
import 'dart:typed_data';

/// Builds ISO base media file format boxes in memory.
class BoxWriter {
  /// Starts with room for [capacity] bytes; it grows as needed.
  BoxWriter([int capacity = 4096]) : _buf = Uint8List(math.max(16, capacity));

  Uint8List _buf;
  int _length = 0;
  final List<int> _open = <int>[];

  /// Bytes written so far.
  int get length => _length;

  void _reserve(int extra) {
    final int need = _length + extra;
    if (need <= _buf.length) return;
    int size = _buf.length * 2;
    while (size < need) {
      size *= 2;
    }
    final Uint8List next = Uint8List(size)..setRange(0, _length, _buf);
    _buf = next;
  }

  ByteData get _view => _buf.buffer.asByteData();

  /// Writes one byte.
  void u8(int v) {
    _reserve(1);
    _buf[_length++] = v & 0xFF;
  }

  /// Writes a big-endian 16-bit value.
  void u16(int v) {
    _reserve(2);
    _view.setUint16(_length, v & 0xFFFF);
    _length += 2;
  }

  /// Writes a big-endian 24-bit value.
  void u24(int v) {
    u8(v >> 16);
    u8(v >> 8);
    u8(v);
  }

  /// Writes a big-endian 32-bit value.
  void u32(int v) {
    _reserve(4);
    _view.setUint32(_length, v & 0xFFFFFFFF);
    _length += 4;
  }

  /// Writes a big-endian 64-bit value.
  void u64(int v) {
    u32(v ~/ 0x100000000);
    u32(v % 0x100000000);
  }

  /// Writes a big-endian signed 32-bit value.
  void i32(int v) {
    _reserve(4);
    _view.setInt32(_length, v);
    _length += 4;
  }

  /// Writes a four-character code.
  void fourcc(String code) {
    assert(code.length == 4, 'four characters');
    bytes(code.codeUnits);
  }

  /// Writes raw bytes.
  void bytes(List<int> data) {
    _reserve(data.length);
    _buf.setRange(_length, _length + data.length, data);
    _length += data.length;
  }

  /// Writes [count] zero bytes.
  void zeros(int count) {
    _reserve(count);
    _buf.fillRange(_length, _length + count, 0);
    _length += count;
  }

  /// Opens a box of [type]; close it with [end].
  void begin(String type) {
    _open.add(_length);
    u32(0); // size, set by end()
    fourcc(type);
  }

  /// Closes the box opened last.
  void end() {
    final int start = _open.removeLast();
    _view.setUint32(start, _length - start);
  }

  /// Writes a box of [type] whose body is written by [body].
  void box(String type, void Function() body) {
    begin(type);
    body();
    end();
  }

  /// Writes a full box, which starts with a version and flags.
  void fullBox(
    String type,
    void Function() body, {
    int version = 0,
    int flags = 0,
  }) {
    begin(type);
    u8(version);
    u24(flags);
    body();
    end();
  }

  /// Everything written, with all boxes closed.
  Uint8List takeBytes() {
    assert(_open.isEmpty, 'a box is still open');
    return Uint8List.sublistView(_buf, 0, _length);
  }
}

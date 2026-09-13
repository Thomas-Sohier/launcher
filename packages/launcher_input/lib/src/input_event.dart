// Portable values. Numeric codes retain Linux evdev semantics for config compatibility.
const int evSyn = 0x00;
const int evKey = 0x01;
const int evRel = 0x02;
const int evAbs = 0x03;

class InputEvent {
  const InputEvent(this.type, this.code, this.value);

  final int type;
  final int code;
  final int value;

  bool get isSyn => type == evSyn;
  bool get isKey => type == evKey;
  bool get isAbs => type == evAbs;

  bool get isPress => type == evKey && value == 1;
  bool get isRelease => type == evKey && value == 0;
  bool get isRepeat => type == evKey && value == 2;

  @override
  String toString() =>
      'InputEvent(type:$type code:0x${code.toRadixString(16)} value:$value)';
}

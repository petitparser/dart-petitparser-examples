import 'dart:math';

/// Mathematical constants mapped to their [num] values.
const Map<String, num> constants = {'e': e, 'pi': pi};

/// Single-argument mathematical functions mapped to unary evaluation closures.
const Map<String, num Function(num)> functions1 = {
  'acos': acos,
  'asin': asin,
  'atan': atan,
  'cos': cos,
  'exp': exp,
  'log': log,
  'sin': sin,
  'sqrt': sqrt,
  'tan': tan,
  'abs': _abs,
  'ceil': _ceil,
  'floor': _floor,
  'round': _round,
  'sign': _sign,
  'truncate': _truncate,
};

/// Two-argument mathematical functions mapped to binary evaluation closures.
const Map<String, num Function(num, num)> functions2 = {
  'atan2': atan2,
  'max': max,
  'min': min,
  'pow': pow,
};

num _abs(num x) => x.abs();
num _ceil(num x) => x.ceil();
num _floor(num x) => x.floor();
num _round(num x) => x.round();
num _sign(num x) => x.sign;
num _truncate(num x) => x.truncate();

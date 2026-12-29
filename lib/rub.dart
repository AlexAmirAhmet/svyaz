import 'dart:math' as math;
import 'dart:ui';

/// Считает, сколько раз потёрли экран. Каждое движение в одну сторону — один раз, скорость не важна.
///
/// Движение длится, пока палец уходит от его начала. Пошёл назад — движение закончилось в самой дальней точке.
class RubCounter {
  RubCounter(Offset at, Duration time)
      : _start = at,
        _farAt = at,
        _last = at,
        _time = time;

  static const _min = 18.0;
  static const _back = 10.0;

  /// Палец замер дольше этого — счёт начинается заново.
  static const _rest = Duration(milliseconds: 1500);

  Offset _start, _farAt, _last;
  Duration _time;
  double _far = 0;
  int _done = 0;

  int get count => _done + (_far >= _min ? 1 : 0);

  void move(Offset at, Duration time) {
    if ((at - _last).distance >= 2) {
      if (time - _time > _rest) {
        _start = _farAt = at;
        _far = 0;
        _done = 0;
      }
      _time = time;
      _last = at;
    }
    final away = (at - _start).distance;
    if (away > _far) {
      _far = away;
      _farAt = at;
    } else if (_far >= _min && _far - away > math.max(_back, _far * .25)) {
      _done++;
      _start = _farAt;
      _far = (at - _start).distance;
      _farAt = at;
    }
  }
}

import 'dart:math' as math;

class SolarTerm {
  final String name;
  final String poemText;
  final String poemAuthor;

  const SolarTerm({
    required this.name,
    required this.poemText,
    required this.poemAuthor,
  });
}

/// Ordered by ecliptic longitude index starting at 0° (春分).
const List<SolarTerm> kSolarTerms = [
  SolarTerm(name: '春分', poemText: '沾衣欲湿杏花雨，吹面不寒杨柳风。', poemAuthor: '志南'),
  SolarTerm(name: '清明', poemText: '梨花风起正清明，游子寻春半出城。', poemAuthor: '吴惟信'),
  SolarTerm(name: '谷雨', poemText: '谷雨春光晓，山川黛色青。', poemAuthor: '元稹'),
  SolarTerm(name: '立夏', poemText: '绿树阴浓夏日长，楼台倒影入池塘。', poemAuthor: '高骈'),
  SolarTerm(name: '小满', poemText: '梅子金黄杏子肥，麦花雪白菜花稀。', poemAuthor: '范成大'),
  SolarTerm(name: '芒种', poemText: '时雨及芒种，四野皆插秧。', poemAuthor: '陆游'),
  SolarTerm(name: '夏至', poemText: '绿筠尚含粉，圆荷始散芳。', poemAuthor: '韦应物'),
  SolarTerm(name: '小暑', poemText: '倏忽温风至，因循小暑来。', poemAuthor: '元稹'),
  SolarTerm(name: '大暑', poemText: '荷风送香气，竹露滴清响。', poemAuthor: '孟浩然'),
  SolarTerm(name: '立秋', poemText: '乳鸦啼散玉屏空，一枕新凉一扇风。', poemAuthor: '刘翰'),
  SolarTerm(name: '处暑', poemText: '离离暑云散，袅袅凉风起。', poemAuthor: '白居易'),
  SolarTerm(name: '白露', poemText: '蒹葭苍苍，白露为霜。', poemAuthor: '诗经'),
  SolarTerm(name: '秋分', poemText: '金气秋分，风清露冷秋期半。', poemAuthor: '谢逸'),
  SolarTerm(name: '寒露', poemText: '远上寒山石径斜，白云生处有人家。', poemAuthor: '杜牧'),
  SolarTerm(name: '霜降', poemText: '停车坐爱枫林晚，霜叶红于二月花。', poemAuthor: '杜牧'),
  SolarTerm(name: '立冬', poemText: '细雨生寒未有霜，庭前木叶半青黄。', poemAuthor: '仇远'),
  SolarTerm(name: '小雪', poemText: '晚来天欲雪，能饮一杯无？', poemAuthor: '白居易'),
  SolarTerm(name: '大雪', poemText: '绿蚁新醅酒，红泥小火炉。', poemAuthor: '白居易'),
  SolarTerm(name: '冬至', poemText: '天时人事日相催，冬至阳生春又来。', poemAuthor: '杜甫'),
  SolarTerm(name: '小寒', poemText: '墙角数枝梅，凌寒独自开。', poemAuthor: '王安石'),
  SolarTerm(name: '大寒', poemText: '寒夜客来茶当酒，竹炉汤沸火初红。', poemAuthor: '杜耒'),
  SolarTerm(name: '立春', poemText: '律回岁晚冰霜少，春到人间草木知。', poemAuthor: '张栻'),
  SolarTerm(name: '雨水', poemText: '好雨知时节，当春乃发生。', poemAuthor: '杜甫'),
  SolarTerm(name: '惊蛰', poemText: '微雨众卉新，一雷惊蛰始。', poemAuthor: '韦应物'),
];

double _degToRad(double deg) => deg * math.pi / 180.0;

double _norm360(double deg) {
  final r = deg % 360.0;
  return r < 0 ? r + 360.0 : r;
}

/// Apparent solar ecliptic longitude in degrees [0, 360) for a given Julian Day (UT).
/// Based on Jean Meeus, *Astronomical Algorithms* (Ch. 25), accurate within ~1 minute for 1900–2100.
double _solarApparentLongitude(double jd) {
  final t = (jd - 2451545.0) / 36525.0;
  final l0 = _norm360(280.46646 + 36000.76983 * t + 0.0003032 * t * t);
  final m = _norm360(357.52911 + 35999.05029 * t - 0.0001537 * t * t);
  final mRad = _degToRad(m);
  final c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * math.sin(mRad) +
      (0.019993 - 0.000101 * t) * math.sin(2 * mRad) +
      0.000289 * math.sin(3 * mRad);
  final trueLon = l0 + c;
  final omega = 125.04 - 1934.136 * t;
  return _norm360(trueLon - 0.00569 - 0.00478 * math.sin(_degToRad(omega)));
}

double _utcToJd(DateTime utc) =>
    2440587.5 + utc.millisecondsSinceEpoch / 86400000.0;

final Map<String, SolarTerm> _solarTermCache = {};

/// Returns a map of `yyyy-MM-dd` (Beijing time UTC+8) -> [SolarTerm] for a given year.
Map<String, SolarTerm> _yearSolarTerms(int year) {
  final out = <String, SolarTerm>{};
  final startUtc = DateTime.utc(year, 1, 1, 0, 0);
  // Check ecliptic longitude crossing every day (step 1 day, then refine via bisection).
  var prevJd = _utcToJd(startUtc.subtract(const Duration(days: 1)));
  var prevLon = _solarApparentLongitude(prevJd);

  for (var day = 0; day < 367; day++) {
    final curUtc = startUtc.add(Duration(days: day));
    final curJd = _utcToJd(curUtc);
    final curLon = _solarApparentLongitude(curJd);

    final prevBucket = (prevLon / 15.0).floor();
    final curBucket = (curLon / 15.0).floor();
    if (curBucket != prevBucket) {
      final targetDeg = (curBucket % 24) * 15.0;
      var lo = prevJd;
      var hi = curJd;
      for (var i = 0; i < 24; i++) {
        final mid = (lo + hi) / 2.0;
        final midLon = _solarApparentLongitude(mid);
        final diff = ((midLon - targetDeg + 540.0) % 360.0) - 180.0;
        if (diff < 0) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final exactMs = ((lo + hi) / 2.0 - 2440587.5) * 86400000.0;
      final beijingDt = DateTime.fromMillisecondsSinceEpoch(
        exactMs.round(),
        isUtc: true,
      ).add(const Duration(hours: 8));
      if (beijingDt.year == year) {
        final key =
            '${beijingDt.year}-${beijingDt.month.toString().padLeft(2, '0')}-${beijingDt.day.toString().padLeft(2, '0')}';
        out[key] = kSolarTerms[curBucket % 24];
      }
    }
    prevJd = curJd;
    prevLon = curLon;
  }
  return out;
}

final Set<int> _computedYears = {};

void _ensureYear(int year) {
  if (_computedYears.add(year)) {
    _solarTermCache.addAll(_yearSolarTerms(year));
  }
}

/// Returns the solar term for [date] in Beijing time (UTC+8), or `null` if not a solar term day.
SolarTerm? getSolarTermForDate(DateTime date) {
  _ensureYear(date.year);
  final key =
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  return _solarTermCache[key];
}

/// Returns the solar term for an ISO `yyyy-MM-dd` date string (Beijing time UTC+8), or `null`.
SolarTerm? getSolarTermForIsoDate(String isoDate) {
  final clean = isoDate.trim();
  if (clean.length < 10) return null;
  final datePart = clean.substring(0, 10);
  final year = int.tryParse(datePart.substring(0, 4));
  if (year == null) return null;
  _ensureYear(year);
  return _solarTermCache[datePart];
}

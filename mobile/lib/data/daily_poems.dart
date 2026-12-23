import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/delta_models.dart';
import 'solar_terms.dart';

class DailyPoem {
  final String tag;
  final String text;
  final String author;
  final String? title;
  final String? dynasty;
  final List<String> fullLines;

  const DailyPoem({
    required this.tag,
    required this.text,
    required this.author,
    this.title,
    this.dynasty,
    this.fullLines = const [],
  });

  bool get hasFullText => fullLines.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'tag': tag,
        'text': text,
        'author': author,
        if (title != null && title!.isNotEmpty) 'title': title,
        if (dynasty != null && dynasty!.isNotEmpty) 'dynasty': dynasty,
        if (fullLines.isNotEmpty) 'fullLines': fullLines,
      };

  factory DailyPoem.fromJson(Map<String, dynamic> json) {
    final rawLines = json['fullLines'];
    final lines = rawLines is List
        ? rawLines.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final rawTitle = json['title']?.toString().trim();
    final rawDynasty = json['dynasty']?.toString().trim();
    return DailyPoem(
      tag: (json['tag'] ?? 'online').toString(),
      text: (json['text'] ?? '').toString().trim(),
      author: (json['author'] ?? '').toString().trim(),
      title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : null,
      dynasty: (rawDynasty != null && rawDynasty.isNotEmpty) ? rawDynasty : null,
      fullLines: lines,
    );
  }

  /// Parses the free no-key `https://v2.jinrishici.com/one.json` response payload.
  static DailyPoem? fromJinrishiciJson(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map || decoded['status'] != 'success') return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final content = (data['content'] ?? '').toString().trim();
      final origin = data['origin'];
      if (content.isEmpty || origin is! Map) return null;
      final author = (origin['author'] ?? '').toString().trim();
      final title = (origin['title'] ?? '').toString().trim();
      final dynasty = (origin['dynasty'] ?? '').toString().trim();
      final rawLines = origin['content'];
      final fullLines = rawLines is List
          ? rawLines.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
          : const <String>[];
      if (author.isEmpty) return null;
      return DailyPoem(
        tag: 'online',
        text: content,
        author: author,
        title: title.isNotEmpty ? title : null,
        dynasty: dynasty.isNotEmpty ? dynasty : null,
        fullLines: fullLines,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fetches one matched classical Chinese poem from the free Jinrishici API.
/// Returns null on any network/timeout/format error so the offline pool stays seamless.
Future<DailyPoem?> fetchOnlineDailyPoem({http.Client? client}) async {
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    final resp = await httpClient
        .get(Uri.parse('https://v2.jinrishici.com/one.json'))
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    return DailyPoem.fromJinrishiciJson(utf8.decode(resp.bodyBytes));
  } catch (_) {
    return null;
  } finally {
    if (ownClient) httpClient.close();
  }
}

/// 60 curated offline poems linked lightly to daily weather conditions.
const List<DailyPoem> kDailyPoems = [
  // sunny (12)
  DailyPoem(tag: 'sunny', text: '清风徐来，水波不兴。', author: '苏轼'),
  DailyPoem(tag: 'sunny', text: '迟日江山丽，春风花草香。', author: '杜甫'),
  DailyPoem(tag: 'sunny', text: '晴空一鹤排云上，便引诗情到碧霄。', author: '刘禹锡'),
  DailyPoem(tag: 'sunny', text: '等闲识得东风面，万紫千红总是春。', author: '朱熹'),
  DailyPoem(tag: 'sunny', text: '云淡风轻近午天，傍花随柳过前川。', author: '程颢'),
  DailyPoem(tag: 'sunny', text: '水光潋滟晴方好，山色空蒙雨亦奇。', author: '苏轼'),
  DailyPoem(tag: 'sunny', text: '明月松间照，清泉石上流。', author: '王维'),
  DailyPoem(tag: 'sunny', text: '最爱湖东行不足，绿杨阴里白沙堤。', author: '白居易'),
  DailyPoem(tag: 'sunny', text: '绿树阴浓夏日长，楼台倒影入池塘。', author: '高骈'),
  DailyPoem(tag: 'sunny', text: '日出江花红胜火，春来江水绿如蓝。', author: '白居易'),
  DailyPoem(tag: 'sunny', text: '远上寒山石径斜，白云生处有人家。', author: '杜牧'),
  DailyPoem(tag: 'sunny', text: '胜日寻芳泗水滨，无边光景一时新。', author: '朱熹'),

  // rain (10)
  DailyPoem(tag: 'rain', text: '莫听穿林打叶声，何妨吟啸且徐行。', author: '苏轼'),
  DailyPoem(tag: 'rain', text: '竹杖芒鞋轻胜马，谁怕？一蓑烟雨任平生。', author: '苏轼'),
  DailyPoem(tag: 'rain', text: '好雨知时节，当春乃发生。', author: '杜甫'),
  DailyPoem(tag: 'rain', text: '空山新雨后，天气晚来秋。', author: '王维'),
  DailyPoem(tag: 'rain', text: '沾衣欲湿杏花雨，吹面不寒杨柳风。', author: '志南'),
  DailyPoem(tag: 'rain', text: '天街小雨润如酥，草色遥看近却无。', author: '韩愈'),
  DailyPoem(tag: 'rain', text: '小楼一夜听春雨，深巷明朝卖杏花。', author: '陆游'),
  DailyPoem(tag: 'rain', text: '黑云翻墨未遮山，白雨跳珠乱入船。', author: '苏轼'),
  DailyPoem(tag: 'rain', text: '细雨鱼儿出，微风燕子斜。', author: '杜甫'),
  DailyPoem(tag: 'rain', text: '青箬笠，绿蓑衣，斜风细雨不须归。', author: '张志和'),

  // cold (10)
  DailyPoem(tag: 'cold', text: '晚来天欲雪，能饮一杯无？', author: '白居易'),
  DailyPoem(tag: 'cold', text: '绿蚁新醅酒，红泥小火炉。', author: '白居易'),
  DailyPoem(tag: 'cold', text: '寒夜客来茶当酒，竹炉汤沸火初红。', author: '杜耒'),
  DailyPoem(tag: 'cold', text: '墙角数枝梅，凌寒独自开。', author: '王安石'),
  DailyPoem(tag: 'cold', text: '梅须逊雪三分白，雪却输梅一段香。', author: '卢钺'),
  DailyPoem(tag: 'cold', text: '疏影横斜水清浅，暗香浮动月黄昏。', author: '林逋'),
  DailyPoem(tag: 'cold', text: '一年好景君须记，最是橙黄橘绿时。', author: '苏轼'),
  DailyPoem(tag: 'cold', text: '寻常一样窗前月，才有梅花便不同。', author: '杜耒'),
  DailyPoem(tag: 'cold', text: '遥知不是雪，为有暗香来。', author: '王安石'),
  DailyPoem(tag: 'cold', text: '忽如一夜春风来，千树万树梨花开。', author: '岑参'),

  // warm (8)
  DailyPoem(tag: 'warm', text: '接天莲叶无穷碧，映日荷花别样红。', author: '杨万里'),
  DailyPoem(tag: 'warm', text: '小荷才露尖尖角，早有蜻蜓立上头。', author: '杨万里'),
  DailyPoem(tag: 'warm', text: '稻花香里说丰年，听取蛙声一片。', author: '辛弃疾'),
  DailyPoem(tag: 'warm', text: '水晶帘动微风起，满架蔷薇一院香。', author: '高骈'),
  DailyPoem(tag: 'warm', text: '荷风送香气，竹露滴清响。', author: '孟浩然'),
  DailyPoem(tag: 'warm', text: '树阴满地日当午，梦觉流莺时一声。', author: '苏舜钦'),
  DailyPoem(tag: 'warm', text: '明月别枝惊鹊，清风半夜鸣蝉。', author: '辛弃疾'),
  DailyPoem(tag: 'warm', text: '纷纷红紫已成尘，布谷声中夏令新。', author: '陆游'),

  // cloudy (6)
  DailyPoem(tag: 'cloudy', text: '行到水穷处，坐看云起时。', author: '王维'),
  DailyPoem(tag: 'cloudy', text: '众鸟高飞尽，孤云独去闲。', author: '李白'),
  DailyPoem(tag: 'cloudy', text: '采菊东篱下，悠然见南山。', author: '陶渊明'),
  DailyPoem(tag: 'cloudy', text: '山气日夕佳，飞鸟相与还。', author: '陶渊明'),
  DailyPoem(tag: 'cloudy', text: '不畏浮云遮望眼，自缘身在最高层。', author: '王安石'),
  DailyPoem(tag: 'cloudy', text: '云无心以出岫，鸟倦飞而知还。', author: '陶渊明'),

  // any (14)
  DailyPoem(tag: 'any', text: '人间有味是清欢。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '日啖荔枝三百颗，不辞长作岭南人。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '雪沫乳花浮午盏，蓼茸蒿笋试春盘。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '且将新火试新茶，诗酒趁年华。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '万物静观皆自得，四时佳兴与人同。', author: '程颢'),
  DailyPoem(tag: 'any', text: '春有百花秋有月，夏有凉风冬有雪。', author: '无门慧开'),
  DailyPoem(tag: 'any', text: '若无闲事挂心头，便是人间好时节。', author: '无门慧开'),
  DailyPoem(tag: 'any', text: '结庐在人境，而无车马喧。', author: '陶渊明'),
  DailyPoem(tag: 'any', text: '久在樊笼里，复得返自然。', author: '陶渊明'),
  DailyPoem(tag: 'any', text: '醉后不知天在水，满船清梦压星河。', author: '唐温如'),
  DailyPoem(tag: 'any', text: '试上超然台上看，半壕春水一城花。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '晨兴理荒秽，带月荷锄归。', author: '陶渊明'),
  DailyPoem(tag: 'any', text: '粗缯大布裹生涯，腹有诗书气自华。', author: '苏轼'),
  DailyPoem(tag: 'any', text: '山重水复疑无路，柳暗花明又一村。', author: '陆游'),
];

/// Stable FNV-1a 32-bit hash for deterministic cross-run date selection.
int _stableDateHash(String dateKey) {
  var hash = 0x811c9dc5;
  for (final code in dateKey.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

List<DailyPoem> poemPoolForCondition(String? weatherCondition) {
  if (weatherCondition != null && WeatherConditions.all.contains(weatherCondition)) {
    return kDailyPoems
        .where((p) => p.tag == weatherCondition || p.tag == 'any')
        .toList(growable: false);
  }
  return kDailyPoems;
}

DailyPoem pickDailyPoem(String dateKey, {String? weatherCondition}) {
  final term = getSolarTermForIsoDate(dateKey);
  if (term != null) {
    return DailyPoem(
      tag: 'solar_term',
      text: term.poemText,
      author: term.poemAuthor,
    );
  }
  final pool = poemPoolForCondition(weatherCondition);
  final idx = _stableDateHash(dateKey) % pool.length;
  return pool[idx];
}

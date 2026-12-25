import '../models/delta_models.dart';
import '../ui/widgets/shared_widgets.dart';

/// Local UI presentation mode (`full` = default classic Delta, `lite` = calm editorial mode).
abstract final class UiModes {
  static const String full = 'full';
  static const String lite = 'lite';
}

/// Humanized speaking style shared across Full mode, Lite mode, and AI prompts.
enum VoiceStyle {
  buddy(
    code: 'buddy',
    label: '合拍损友',
    tagline: '嘴欠心软，像认识十年的饭搭子',
  ),
  warm(
    code: 'warm',
    label: '慢热老友',
    tagline: '不催不评判，安静把情绪接住',
  ),
  coach(
    code: 'coach',
    label: '实在教练',
    tagline: '话不多、说实话，带点冷幽默',
  ),
  plain(
    code: 'plain',
    label: '安静白描',
    tagline: '克制中性，只陈述事实与数字',
  );

  final String code;
  final String label;
  final String tagline;

  const VoiceStyle({
    required this.code,
    required this.label,
    required this.tagline,
  });

  static VoiceStyle parse(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in VoiceStyle.values) {
      if (v.code == clean) return v;
    }
    return VoiceStyle.buddy;
  }

  /// Prompt instruction appended cleanly to AI system prompts when tone is active.
  String get aiToneInstruction => switch (this) {
        VoiceStyle.buddy =>
          '【回复语气：合拍损友】像认识很多年的饭搭子说话：嘴欠心软，会轻巧地吐槽熬夜、高钠或奶茶，但看到认真运动、好好记录或体重稳步下降会真心肯定。绝不刻薄羞辱、不说油腻鸡汤或客服套话，数据结论必须准确。',
        VoiceStyle.warm =>
          '【回复语气：慢热老友】温和真诚、有分寸，先接住情绪再给轻量建议；把单日体重波动解释为水分与节奏起伏，不催促、不制造愧疚感。禁止空洞套话。',
        VoiceStyle.coach =>
          '【回复语气：实在教练】短平快、抓重点，偶尔带一点克制的冷幽默；夸人克制、指出问题直接、不骂人也不 PUA，给出可直接执行的下一步。',
        VoiceStyle.plain =>
          '【回复语气：安静白描】保持简洁、客观、中性，直接陈述数据与建议，不带情绪修饰。',
      };
}

class VoicePersona {
  final VoiceStyle style;

  const VoicePersona(this.style);

  /// Classifies short free-text captures so instant feedback hits the right note.
  static String classifyTextKind(String raw) {
    final txt = raw.trim();
    if (RegExp(r'奶茶|甜点|蛋糕|可乐|雪糕|冰激凌').hasMatch(txt)) return 'milktea';
    if (RegExp(r'炸鸡|汉堡|烧烤|火锅|宵夜|夜宵|螺蛳粉').hasMatch(txt)) return 'fried';
    if (RegExp(r'熬|失眠|晚睡|1\s*点|2\s*点|通宵').hasMatch(txt)) return 'late';
    if (RegExp(r'跑|骑|游泳|健身|撸铁|快走|跳绳|羽毛球').hasMatch(txt)) return 'run';
    if (RegExp(r'美式|咖啡|拿铁').hasMatch(txt)) return 'coffee';
    if (RegExp(r'睡').hasMatch(txt)) return 'sleep';
    if (RegExp(r'斤|kg|公斤|晨重|体重', caseSensitive: false).hasMatch(txt)) {
      return 'weight';
    }
    return 'default';
  }

  /// Segmented headline parts for Lite Today hero (`isAccent` highlights key number).
  List<({String text, bool isAccent, bool isOver})> heroHeadlineParts({
    required bool isToday,
    required String dateShortLabel,
    required DailyEnergySummary energy,
    required EntryItem? workout,
    required DailyWeather? weather,
  }) {
    final intakeStr = formatCommaInt(energy.intakeKcal);
    if (!energy.hasConfirmedMeal) {
      final pending = energy.hasPendingMeal;
      return [
        (
          text: isToday
              ? (pending ? '今天的饮食记录还在待确认。' : '今天还没记录饮食。')
              : '$dateShortLabel ${pending ? '的饮食记录还在待确认。' : '还没有饮食记录。'}',
          isAccent: false,
          isOver: false,
        ),
      ];
    }
    if (energy.hasUnknownMealEnergy) {
      return [
        (text: isToday ? '今天已记小计 ' : '$dateShortLabel 已记小计 ', isAccent: false, isOver: false),
        (text: intakeStr, isAccent: true, isOver: false),
        (text: ' kcal，另有热量待补充。', isAccent: false, isOver: false),
      ];
    }
    if (energy.remainingKcal == null) {
      return [
        (text: isToday ? '今天已记小计 ' : '$dateShortLabel 已记小计 ', isAccent: false, isOver: false),
        (text: intakeStr, isAccent: true, isOver: false),
        (text: ' kcal，预算待确认。', isAccent: false, isOver: false),
      ];
    }
    final remainingKcal = energy.remainingKcal!;
    final absRem = formatCommaInt(remainingKcal.abs());
    final temp = weather?.tempCurrent?.round() ?? weather?.tempMax?.round();
    final isCold = temp != null && temp <= 10;
    final workoutDist =
        (workout?.distanceKm != null && workout!.distanceKm! > 0)
            ? '${workout.distanceKm!.toStringAsFixed(1)} km'
            : null;

    if (!isToday) {
      return switch (style) {
        VoiceStyle.buddy => [
            (text: '翻回 $dateShortLabel，那天已记小计 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.warm => [
            (text: '$dateShortLabel 那天，已记小计 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.coach => [
            (text: '$dateShortLabel 复盘：已记小计 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.plain => [
            (text: '$dateShortLabel 已记小计 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
      };
    }

    if (remainingKcal < 0) {
      return switch (style) {
        VoiceStyle.buddy => [
            (text: '今天多干了 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: false, isOver: true),
            (text: ' kcal，嘴上是真没亏待自己。', isAccent: false, isOver: false),
          ],
        VoiceStyle.warm => [
            (text: '今天多吃了 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: false, isOver: true),
            (text: ' kcal，偶尔痛快吃一顿也没关系的。', isAccent: false, isOver: false),
          ],
        VoiceStyle.coach => [
            (text: '今天超了 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: false, isOver: true),
            (text: ' kcal。不骂你，明天拉回来。', isAccent: false, isOver: false),
          ],
        VoiceStyle.plain => [
            (text: '今日已超出预算 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: false, isOver: true),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
      };
    }

    if (workout != null) {
      final act = workoutDist ?? '这场运动';
      return switch (style) {
        VoiceStyle.buddy => [
            (
              text: isCold
                  ? '$temp°C 的天还真出门动了 $act，今晚留了 '
                  : '没鸽自己，真完成了 $act，今晚留了 ',
              isAccent: false,
              isOver: false,
            ),
            (text: absRem, isAccent: true, isOver: false),
            (text: ' kcal 兜底。', isAccent: false, isOver: false),
          ],
        VoiceStyle.warm => [
            (
              text: isCold
                  ? '$temp°C 的天气动完 $act 辛苦了，今晚还能安心吃 '
                  : '完成 $act 真了不起，今晚还能安心吃 ',
              isAccent: false,
              isOver: false,
            ),
            (text: absRem, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.coach => [
            (text: '$act 到位，今晚还有 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: true, isOver: false),
            (text: ' kcal 空间。', isAccent: false, isOver: false),
          ],
        VoiceStyle.plain => [
            (text: '今日剩余预算 ', isAccent: false, isOver: false),
            (text: absRem, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
      };
    }

    return switch (style) {
      VoiceStyle.buddy => [
          (text: '今天挺老实，还稳稳留着 ', isAccent: false, isOver: false),
          (text: absRem, isAccent: true, isOver: false),
          (text: ' kcal。', isAccent: false, isOver: false),
        ],
      VoiceStyle.warm => [
          (text: '今天节奏很舒展，还留有 ', isAccent: false, isOver: false),
          (text: absRem, isAccent: true, isOver: false),
          (text: ' kcal 空间。', isAccent: false, isOver: false),
        ],
      VoiceStyle.coach => [
          (text: '今日余量 ', isAccent: false, isOver: false),
          (text: absRem, isAccent: true, isOver: false),
          (text: ' kcal，目前执行不错。', isAccent: false, isOver: false),
        ],
      VoiceStyle.plain => [
          (text: '今日剩余预算 ', isAccent: false, isOver: false),
          (text: absRem, isAccent: true, isOver: false),
          (text: ' kcal。', isAccent: false, isOver: false),
        ],
    };
  }

  String heroSubline({
    required DailyEnergySummary energy,
    required bool hasHighSodium,
    required double? sleepHours,
    required double? weightDeltaJin,
  }) {
    if (!energy.hasConfirmedMeal) {
      if (energy.hasPendingMeal) {
        return switch (style) {
          VoiceStyle.buddy => '待确认的饮食还没入账，先不替你评价今天。',
          VoiceStyle.warm => '饮食还在待确认，没入账的部分先不下结论。',
          VoiceStyle.coach => '尚无已确认饮食，暂不评价摄入或剩余。',
          VoiceStyle.plain => '饮食记录待确认，不计算剩余额度。',
        };
      }
      return switch (style) {
        VoiceStyle.buddy => '还没记下饮食，先不替你评价今天。',
        VoiceStyle.warm => '今天还没有饮食记录，没记下的部分不急着下结论。',
        VoiceStyle.coach => '尚无已确认饮食，暂不评价摄入或剩余。',
        VoiceStyle.plain => '尚未记录饮食，不计算剩余额度。',
      };
    }
    if (energy.hasUnknownMealEnergy) {
      return switch (style) {
        VoiceStyle.buddy => '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，另有热量待补充；先不报确定余额。',
        VoiceStyle.warm => '目前只能按已记内容估算，${formatCommaInt(energy.intakeKcal)} kcal 之外还有热量待补充。',
        VoiceStyle.coach => '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，热量信息不完整，不计算确定剩余。',
        VoiceStyle.plain => '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，热量待补充，不计算确定剩余额度。',
      };
    }
    if (energy.remainingKcal == null) {
      return switch (style) {
        VoiceStyle.buddy => '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，预算还没确认，先不算余额。',
        VoiceStyle.warm => '预算待确认，目前只保留已记小计 ${formatCommaInt(energy.intakeKcal)} kcal。',
        VoiceStyle.coach => '预算待确认，不计算剩余额度。',
        VoiceStyle.plain => '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，预算待确认，不计算剩余额度。',
      };
    }
    final remainingKcal = energy.remainingKcal!;
    final balance = remainingKcal < 0
        ? '超出 ${formatCommaInt(remainingKcal.abs())} kcal'
        : '剩余 ${formatCommaInt(remainingKcal)} kcal';
    final shortSleep = sleepHours != null && sleepHours > 0 && sleepHours < 7.0;
    if (hasHighSodium || shortSleep) {
      final note = hasHighSodium && shortSleep
          ? '已记内容里有高钠和偏短睡眠，明早体重可能受水分影响；'
          : hasHighSodium
              ? '已记内容里有高钠记录，明早体重可能受水分影响；'
              : '已记睡眠偏短；';
      return '$note按已记内容估算当前$balance，不代表全天结论。';
    }
    return switch (style) {
      VoiceStyle.buddy =>
        '按已记内容估算，当前$balance；这只是已记小计，不代表全天结论。',
      VoiceStyle.warm => '按已记内容估算，当前$balance；没记全的部分先不下结论。',
      VoiceStyle.coach => '按已记内容估算，当前$balance；仅统计已确认记录，不评价全天。',
      VoiceStyle.plain =>
        '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal，运动消耗 ${formatCommaInt(energy.workoutKcal)} kcal；$balance（按已记内容估算）。',
    };
  }

  List<String> pokes({
    required int remainingKcal,
    required DailyWeather? weather,
    required EntryItem? workout,
  }) {
    final rem = formatCommaInt(remainingKcal < 0 ? 0 : remainingKcal);
    final temp = weather?.tempCurrent?.round() ?? weather?.tempMax?.round();
    return switch (style) {
      VoiceStyle.buddy => [
          '是不是又在翻外卖软件了？还剩 $rem kcal，点份清淡热乎的就行。',
          if (temp != null && temp <= 10)
            '外头才 $temp°C，晚上喝碗热汤比硬啃冷沙拉舒服多了，真的。'
          else
            '别光盯着克数算，细嚼慢咽比少吃两口饭管用。',
          if (workout != null)
            '今天都肯去「${workout.summary}」了，允许你骄傲三分钟——仅限三分钟啊。'
          else
            '今天要是不想动，饭后下楼遛个弯也算交代过去了。',
          '水杯是不是又在桌角晾半天了？顺手喝两口。',
        ],
      VoiceStyle.warm => [
          '能一直平静地记录自己的日常，其实已经是很了不起的坚持了。',
          '如果今晚很累，就早点洗漱躺下，减脂从来不是和自己较劲。',
          '你的身体其实一直记得你每一顿认真吃下的饭、走过的路。',
          remainingKcal > 500
              ? '今晚还有不少余量，记得好好吃顿热饭，不要挨饿。'
              : '今天照顾得挺踏实了，喝杯温水早点休息吧。',
        ],
      VoiceStyle.coach => [
          '别光划屏幕，手边水杯还剩半杯，先喝完。',
          workout != null
              ? '今天训练算合格，下次配速稳住，拉伸别偷工减料。'
              : '哪怕不做正式训练，晚饭后快走 20 分钟也比瘫着强。',
          '减脂拼的是连续 8 周能做到 80 分，不是三天 100 分然后摆烂。',
          '23:30 前放下手机，睡眠欠账比热量欠账更难还。',
        ],
      VoiceStyle.plain => [
          '当前剩余额度 $rem kcal。',
          '单日体重波动受水分影响较大，建议关注 7 日移动平均线。',
        ],
    };
  }

  String entryRemark(EntryItem entry, {required double exerciseBonusRatio}) {
    if (entry.status == EntryStatuses.pendingAi) {
      return switch (style) {
        VoiceStyle.buddy => '原话先替你收着，点开可以重新整理。',
        VoiceStyle.warm => '原话已经先记下来了，抽空点开重新整理就好。',
        VoiceStyle.coach => '原文已暂存，点开重新整理入账。',
        VoiceStyle.plain => '原文已暂存，待整理。',
      };
    }
    if (style == VoiceStyle.plain) {
      return entry.aiComment.trim();
    }
    if (entry.status == EntryStatuses.draft) {
      return switch (style) {
        VoiceStyle.buddy => 'AI 先估了个大概，顺手核对一下就点确认吧。',
        VoiceStyle.warm => '已经帮你先记个草稿，有空点一下确认就好。',
        VoiceStyle.coach => '草稿待核对，没问题就确认入账。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.kind == EntryKinds.weight) {
      return switch (style) {
        VoiceStyle.buddy => '记下来了，单日起伏别慌，咱看周线。',
        VoiceStyle.warm => '曲线稳稳朝前走着，你的规律作息身体都记得。',
        VoiceStyle.coach => '体重入库，看 7 日均线方向。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.kind == EntryKinds.workout) {
      return switch (style) {
        VoiceStyle.buddy => '没放自己鸽子，动起来就赚到了；当天运动会合计后再折算额度。',
        VoiceStyle.warm => '动完这一场，整个人应该轻快了不少。',
        VoiceStyle.coach => '运动已记录，日末按当天合计折算额度，记得拉伸。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.kind == EntryKinds.note &&
        entry.sleepHours != null &&
        entry.sleepHours! > 0 &&
        entry.sleepHours! < 7.0) {
      return switch (style) {
        VoiceStyle.buddy => '不到 7 小时有点勉强，今晚早点放下手机躺着吧。',
        VoiceStyle.warm => '昨晚睡得有点少，今晚早点休息补补觉。',
        VoiceStyle.coach => '睡眠不足 7 小时，今晚尽量提前半小时睡。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.kind == EntryKinds.meal && entry.isHighSodium) {
      return switch (style) {
        VoiceStyle.buddy => '香是挺香，但这盐分——咱俩明早秤上见。',
        VoiceStyle.warm => '味道满足最重要，就是稍咸了点，晚上记得多喝水。',
        VoiceStyle.coach => '钠偏高，扣半分，晚上补水。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.kind == EntryKinds.meal && entry.isHalved) {
      return switch (style) {
        VoiceStyle.buddy => '分一半出去，快乐翻倍热量减半，会过日子。',
        VoiceStyle.warm => '和人分着吃，份量刚好，人也开心。',
        VoiceStyle.coach => '主动折半，这份克制值个好评。',
        VoiceStyle.plain => '',
      };
    }
    if (entry.aiComment.trim().isNotEmpty) {
      return entry.aiComment.trim();
    }
    return switch (style) {
      VoiceStyle.buddy => '这顿吃得挺体面，不油不腻，胃应该很舒坦。',
      VoiceStyle.warm => '很规整的一顿，身体会很舒服。',
      VoiceStyle.coach => '结构干净，达标。',
      VoiceStyle.plain => '',
    };
  }

  String captureReaction(String kind, {
    required int? remainingKcal,
    String? date,
    bool draft = false,
  }) {
    final prefix = date == null ? '' : '$date · ';
    final subject = switch (kind) {
      'coffee' => '咖啡',
      'run' => '运动',
      'weight' => '体重',
      _ => '记录',
    };
    final status = draft ? '$subject 草稿待确认，暂未计入。' : switch (style) {
      VoiceStyle.buddy => '记好啦。',
      VoiceStyle.warm => '已经悄悄记下啦。',
      VoiceStyle.coach => '已记录。',
      VoiceStyle.plain => '已保存至本地时间线。',
    };
    if (remainingKcal == null) return '$prefix$status不急着算剩余。';
    final direction = remainingKcal < 0 ? '超出' : '剩余';
    return '$prefix$status按已确认记录估算，$direction ${formatCommaInt(remainingKcal.abs())} kcal。';
  }

  List<({String text, bool isBold})> trendHeadlineParts({
    required double? lossJin,
  }) {
    if (lossJin == null) {
      return switch (style) {
        VoiceStyle.buddy => [(text: '再多记几次，先看实测体重。', isBold: false)],
        VoiceStyle.warm => [(text: '慢慢记着，柔线会替你留住变化。', isBold: false)],
        VoiceStyle.coach => [(text: '样本不足，继续记录晨重。', isBold: false)],
        VoiceStyle.plain => [(text: '暂无足够体重趋势数据', isBold: false)],
      };
    }
    final absText = formatWeightDeltaNum(lossJin);
    final unit = weightUnitLabel;
    if (lossJin <= -0.1) {
      final lost = '$absText $unit';
      return switch (style) {
        VoiceStyle.buddy => [
            (text: '居然稳稳轻了 ', isBold: false),
            (text: lost, isBold: true),
            (text: '，真有点东西。', isBold: false),
          ],
        VoiceStyle.warm => [
            (text: '这段时间，你稳稳轻了 ', isBold: false),
            (text: lost, isBold: true),
            (text: '。', isBold: false),
          ],
        VoiceStyle.coach => [
            (text: '趋势变化 ', isBold: false),
            (text: '-$lost', isBold: true),
            (text: '，节奏合格。', isBold: false),
          ],
        VoiceStyle.plain => [
            (text: '体重变化 ', isBold: false),
            (text: '-$lost', isBold: true),
          ],
      };
    }
    if (lossJin >= 0.1) {
      final gained = '$absText $unit';
      return switch (style) {
        VoiceStyle.buddy => [
            (text: '最近小幅浮了 ', isBold: false),
            (text: gained, isBold: true),
            (text: '，别慌，调两天节奏就回来。', isBold: false),
          ],
        VoiceStyle.warm => [
            (text: '最近浮动了 ', isBold: false),
            (text: gained, isBold: true),
            (text: '，身体有潮汐很正常。', isBold: false),
          ],
        VoiceStyle.coach => [
            (text: '反弹 ', isBold: false),
            (text: '+$gained', isBold: true),
            (text: '，这周盯紧热量缺口。', isBold: false),
          ],
        VoiceStyle.plain => [
            (text: '体重变化 ', isBold: false),
            (text: '+$gained', isBold: true),
          ],
      };
    }
    return [(text: '近期体重很稳，几乎持平。', isBold: false)];
  }

  String trendSubline() => switch (style) {
    VoiceStyle.buddy => '看两周均重的差，别跟单日的数字较劲。',
    VoiceStyle.warm => '把近 7 天和此前 7 天的均重放在一起看。',
    VoiceStyle.coach => '比较最近两个 7 日窗口的均重，不按短期波动推算达标日。',
    VoiceStyle.plain => '周均变化 = 近 7 日均重 − 前 7 日均重。',
  };

  String weeklyLetter({
    required double workoutKm7,
    required int workoutCount7,
    required int highSodiumDays7,
    int dietRecordedDays7 = 0,
    bool hasUnknownMealEnergy7 = false,
    int overBudgetDays7 = 0,
  }) {
    final kmStr = workoutKm7 > 0 ? '${workoutKm7.toStringAsFixed(1)} km' : '';
    final movePart = workoutCount7 > 0
        ? (kmStr.isNotEmpty
            ? '运动记录 $workoutCount7 次（累计 $kmStr）'
            : '运动记录 $workoutCount7 次')
        : '没有运动记录';
    final dietPart = dietRecordedDays7 == 0
        ? '没有饮食记录，不评价摄入或达标'
        : hasUnknownMealEnergy7
            ? '饮食记录 $dietRecordedDays7 天，其中含热量待补充记录，只保留已知小计'
            : overBudgetDays7 > 0
                ? '饮食记录 $dietRecordedDays7 天，其中 $overBudgetDays7 天按已记小计超出有效预算，不评价全天'
                : '饮食记录 $dietRecordedDays7 天，按已记内容估算，不评价全天';
    final saltPart = dietRecordedDays7 > 0 && highSodiumDays7 > 0
        ? '已记饮食里有 $highSodiumDays7 天高钠记录'
        : '';

    return switch (style) {
      VoiceStyle.buddy => '这周先看记录覆盖：$movePart；$dietPart。'
          '${saltPart.isNotEmpty ? '$saltPart。' : ''}没记全的部分不拿来下结论。',
      VoiceStyle.warm => '这周$movePart；$dietPart。'
          '${saltPart.isNotEmpty ? '$saltPart。' : ''}只陈述已经记下的内容。',
      VoiceStyle.coach => '本周小结：$movePart；$dietPart。'
          '${saltPart.isNotEmpty ? '$saltPart。' : ''}仅统计覆盖和已记小计。',
      VoiceStyle.plain => '近 7 日$movePart；$dietPart。'
          '${saltPart.isNotEmpty ? '$saltPart。' : ''}',
    };
  }

  String toastModeSwitched(String mode) => switch (style) {
        VoiceStyle.buddy => mode == UiModes.lite
            ? '切到轻量版了——密密麻麻的表我先替你收起来，随时能切回'
            : '切回完整版了，精密工具都在手边',
        VoiceStyle.warm => mode == UiModes.lite
            ? '已经切到轻量版，页面安静下来，数据都在不会丢'
            : '已经回到完整版，所有明细与工具都展开了',
        VoiceStyle.coach => mode == UiModes.lite
            ? '已切轻量版——屏蔽多余面板，专注记录'
            : '已切完整版——全量数据与工具就绪',
        VoiceStyle.plain => mode == UiModes.lite ? '已切换至轻量版' : '已切换至完整版',
      };

  String toastConfirm(String title) => switch (style) {
        VoiceStyle.buddy => '行，「$title」算你主动坦白了',
        VoiceStyle.warm => '好啦，已帮你记入「$title」',
        VoiceStyle.coach => '已入账：$title',
        VoiceStyle.plain => '已确认「$title」',
      };

  String toastHalve(bool isHalved) => switch (style) {
        VoiceStyle.buddy => isHalved ? '聪明，分一半出去就是双倍快乐一半热量' : '改回一整份了，诚实加分',
        VoiceStyle.warm => isHalved ? '已经按两人份算好啦，分享的食物更香' : '已经帮你恢复成整份了',
        VoiceStyle.coach => isHalved ? '已折半。克制值得表扬' : '已改回整份',
        VoiceStyle.plain => isHalved ? '已按 ÷2 折半' : '已恢复整份',
      };

  String toastDeleted(String title) => switch (style) {
        VoiceStyle.buddy => '行，「$title」先收进回收站，点错了随时撤回',
        VoiceStyle.warm => '已经把「$title」放进回收站了，点错了可以马上撤回',
        VoiceStyle.coach => '已移入回收站：$title',
        VoiceStyle.plain => '已将「$title」移入回收站',
      };

  String toastUndo() => switch (style) {
        VoiceStyle.buddy => '就知道你手滑了，拿回来了',
        VoiceStyle.warm => '已经帮你拿回来啦',
        VoiceStyle.coach => '已恢复原位',
        VoiceStyle.plain => '已撤销删除并恢复',
      };

  String toastQuickNoAi() => switch (style) {
        VoiceStyle.buddy => '还没配 AI，先按原话帮你记下了，去设置里配好就能自动算热量。',
        VoiceStyle.warm => '还没接入 AI，先把这句话原样记下啦，之后配好再整理也不迟。',
        VoiceStyle.coach => '未配置 AI，原文已原样入账。',
        VoiceStyle.plain => '未配置 AI，已原样保存。',
      };

  String toastQuickPending() => switch (style) {
        VoiceStyle.buddy => 'AI 这会儿没整理出来，原话先替你存好了，点开还能重新整理。',
        VoiceStyle.warm => 'AI 暂时没整理出来，原话已经好好存下，稍后再试也可以。',
        VoiceStyle.coach => 'AI 整理失败，原文已暂存，点开可重试。',
        VoiceStyle.plain => 'AI 未完成整理，原文已暂存，可重试。',
      };

  String toastQuickUnreachable() => switch (style) {
        VoiceStyle.buddy => '没连上 AI（超时或代理/证书拦截），原话先替你存好，排查后再点「整理」。',
        VoiceStyle.warm => '暂时连不上 AI，原话已经替你收好，检查下网络或代理后再点整理就好。',
        VoiceStyle.coach => '连不上 AI，多半是超时或代理/证书问题，排查后点整理重试。',
        VoiceStyle.plain => '连接 AI 失败，原文已暂存，请检查网络后重试。',
      };

  String toastCalibrated(String name) => switch (style) {
        VoiceStyle.buddy => '小本本记好了：下次「$name」直接按你的算',
        VoiceStyle.warm => '记住了，以后遇到「$name」会按你的份量来算',
        VoiceStyle.coach => '校准库已更新：$name',
        VoiceStyle.plain => '已将「$name」存入个人校准库',
      };
}

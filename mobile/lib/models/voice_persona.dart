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
    required int remainingKcal,
    required int intakeKcal,
    required EntryItem? workout,
    required DailyWeather? weather,
  }) {
    final absRem = formatCommaInt(remainingKcal.abs());
    final intakeStr = formatCommaInt(intakeKcal);
    final temp = weather?.tempCurrent?.round() ?? weather?.tempMax?.round();
    final isCold = temp != null && temp <= 10;
    final workoutDist =
        (workout?.distanceKm != null && workout!.distanceKm! > 0)
            ? '${workout.distanceKm!.toStringAsFixed(1)} km'
            : null;

    if (!isToday) {
      return switch (style) {
        VoiceStyle.buddy => [
            (text: '翻回 $dateShortLabel，那天一共吃了 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.warm => [
            (text: '$dateShortLabel 那天，一共吃了 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.coach => [
            (text: '$dateShortLabel 复盘：摄入 ', isAccent: false, isOver: false),
            (text: intakeStr, isAccent: true, isOver: false),
            (text: ' kcal。', isAccent: false, isOver: false),
          ],
        VoiceStyle.plain => [
            (text: '$dateShortLabel 共摄入 ', isAccent: false, isOver: false),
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
    required int remainingKcal,
    required int intakeKcal,
    required int burnKcal,
    required bool hasHighSodium,
    required double? sleepHours,
    required double? weightDeltaJin,
  }) {
    final shortSleep = sleepHours != null && sleepHours > 0 && sleepHours < 7.0;
    return switch (style) {
      VoiceStyle.buddy => hasHighSodium && shortSleep
          ? '昨夜才睡 ${sleepHours.toStringAsFixed(1)}h、中午又吃咸了——明早秤要是浮半斤，别自己吓自己，那是盐在留水，今晚早点躺比再跑两公里管用。'
          : hasHighSodium
              ? '今天吃得稍微有点咸吧？明早秤要是浮半斤，真不是一夜长肉，睡前喝杯温水就行。'
              : remainingKcal < 0
                  ? '偶尔放纵一顿天塌不下来，别破罐破摔，明天照平常胃口吃就行。'
                  : (weightDeltaJin != null && weightDeltaJin <= -0.2)
                      ? '早上还比前一次轻了 ${formatWeightDeltaNum(weightDeltaJin)} $weightUnitLabel，晚上别乱点重油夜宵，这波稳住。'
                      : '今天节奏没毛病，按自己舒服的胃口好好吃下一顿。',
      VoiceStyle.warm => hasHighSodium && shortSleep
          ? '昨夜睡得稍短（${sleepHours.toStringAsFixed(1)}h），口味也重了些。明早体重如果轻微浮动，只是身体累了和存水，早点休息就好。'
          : hasHighSodium
              ? '今天稍微偏咸，明早秤上也许会多一点水分。那不是退步，晚上多喝几口温水，后天就落回去了。'
              : remainingKcal < 0
                  ? '照顾好心情和照顾好身体一样重要，明天照平常的节奏慢慢来就行。'
                  : '按平常舒服的胃口吃饭就好，不用太紧绷。',
      VoiceStyle.coach => hasHighSodium
          ? '今天钠偏高，明早秤大概率跟你开个玩笑。别理它，今晚补够 500ml 水，看后天。'
          : shortSleep
              ? '睡了 ${sleepHours.toStringAsFixed(1)}h 偏短，皮质醇容易高。今天别硬冲强度，先把觉补上。'
              : '蛋白和缺口都在轨道上，稳住这个出勤率。',
      VoiceStyle.plain => hasHighSodium
          ? '当日存在高钠记录，次日体重可能因水分滞留出现短期波动。'
          : '已确认摄入 ${formatCommaInt(intakeKcal)} kcal，运动消耗 ${formatCommaInt(burnKcal)} kcal。',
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
      final bonus = (entry.activeKcal * exerciseBonusRatio).round();
      return switch (style) {
        VoiceStyle.buddy => bonus > 0
            ? '没放自己鸽子！这趟给你多挣了 $bonus kcal 晚饭空间。'
            : '没放自己鸽子，动起来就赚到了！',
        VoiceStyle.warm => '动完这一场，整个人应该轻快了不少。',
        VoiceStyle.coach =>
          bonus > 0 ? '有效消耗到位，+$bonus kcal 额度。' : '出勤达标，记得拉伸。',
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

  String captureReaction(String kind, {required int remainingKcal}) {
    final rem = formatCommaInt(remainingKcal < 0 ? 0 : remainingKcal);
    return switch (style) {
      VoiceStyle.buddy => switch (kind) {
          'milktea' => '全糖奶茶？！行吧，今天肯定挺耗神的，喝完开心就行——晚饭咱清淡点找补。',
          'fried' => '炸鸡腿记上了，我假装没看见油锅。香是真的香，明天顺路多走两站地扯平。',
          'late' => '又熬到 1 点？黑眼圈都快掉地上了，明天中午记得眯一会儿。',
          'run' => '真去动了？可以啊，没找借口躺平，今晚额度给你悄悄加了点戏。',
          'coffee' => '续命水 +1，15 kcal 约等于喝了个寂寞，提提神就好。',
          'sleep' => '睡饱了比什么补剂都管用，今天代谢应该很愿意给你面子。',
          'weight' => '晨重记下来了，涨跌看周线，别跟单日数字较劲。',
          _ => '记好了，今天还留着约 $rem kcal，踏实忙你的去吧。',
        },
      VoiceStyle.warm => switch (kind) {
          'milktea' => '突然想喝一杯甜的，大概今天耗神太多了。慢慢喝完它，不用愧疚。',
          'fried' => '想吃的时候就痛快吃吧，偶尔的满足感能让你走得更远。',
          'late' => '熬夜辛苦啦，今天如果犯困就抽空闭眼眯 15 分钟。',
          'run' => '真好，动起来之后心情是不是也敞亮了一些？记得做做拉伸。',
          'coffee' => '来杯咖啡醒醒神，上午也要记得穿插喝点温水。',
          'sleep' => '睡够了真舒服，身体今天一定很感谢你。',
          'weight' => '记下来啦，放轻松，咱们只看长期趋势。',
          _ => '已经悄悄记好啦，安心忙你的事吧。',
        },
      VoiceStyle.coach => switch (kind) {
          'milktea' => '全糖入账。糖分拉满了——晚饭主食减半，明天照常训练，问题不大。',
          'fried' => '炸物记上了。明天多走 3000 步抵掉一半。',
          'late' => '熬夜拉高皮质醇。今晚别扯借口，早睡。',
          'run' => '运动入账，执行力在线。跑完记得拉伸。',
          'coffee' => '无糖黑咖，准了。',
          'sleep' => '睡够 7 小时以上，恢复分拉满。',
          'weight' => '晨重入库，看 7 日均线趋势。',
          _ => '入账完毕，继续按节奏走。',
        },
      VoiceStyle.plain => '已保存至本地时间线。',
    };
  }

  List<({String text, bool isBold})> trendHeadlineParts({
    required double? lossJin,
  }) {
    if (lossJin == null) {
      return switch (style) {
        VoiceStyle.buddy => [(text: '再称两天，我就能给你画出走势啦。', isBold: false)],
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

  String trendSubline(String? etaLabel) {
    return switch (style) {
      VoiceStyle.buddy =>
        '别盯着每天早上那零点几的起伏一惊一乍了——均线稳着呢。${etaLabel != null ? '照这劲头，大概 $etaLabel 就能碰着目标。' : '按这个节奏慢慢走就对。'}',
      VoiceStyle.warm =>
        '每天早上的数字只是潮汐，这条柔线才是真正的方向。${etaLabel != null ? '不慌不忙地走，$etaLabel 左右就能抵达目标。' : '慢慢来，身体最喜欢稳妥的节奏。'}',
      VoiceStyle.coach =>
        '日波动是噪音，7 日均线才是真趋势。${etaLabel != null ? '保持执行度，预计 $etaLabel 触达目标线。' : '稳住当前热量缺口即可。'}',
      VoiceStyle.plain =>
        '7 日移动平均线平滑短期水分波动。${etaLabel != null ? '按当前斜率预计 $etaLabel 达标。' : ''}',
    };
  }

  String weeklyLetter({
    required double workoutKm7,
    required int workoutCount7,
    required int highSodiumDays7,
  }) {
    final kmStr = workoutKm7 > 0 ? '${workoutKm7.toStringAsFixed(1)} km' : '';
    final movePart = workoutCount7 > 0
        ? (kmStr.isNotEmpty ? '动了 $workoutCount7 次（累计 $kmStr）' : '动了 $workoutCount7 次')
        : '运动不多，但也在坚持记录';
    final saltPart = highSodiumDays7 > 0
        ? '就是有 $highSodiumDays7 天吃得偏咸'
        : '口味控制得挺清爽';

    return switch (style) {
      VoiceStyle.buddy =>
        '说句实在话，这周你没偷懒：$movePart，$saltPart。${highSodiumDays7 > 0 ? '下周点外卖顺手备注一句少盐，咱俩都省心。' : '继续这么稳下去，目标真不远了。'}',
      VoiceStyle.warm =>
        '这周$movePart，$saltPart。${highSodiumDays7 > 0 ? '天冷想吃热乎重口很正常，下次顺手加一份清淡青菜汤，身体会自己舒坦下来。' : '不需要刻意紧绷，这样舒服的节奏最能走远。'}',
      VoiceStyle.coach =>
        '本周小结：1. $movePart；2. $saltPart；${highSodiumDays7 > 0 ? '3. 下周高钠压到 1 天以内。' : '3. 保持当前出勤和缺口。'}整体算你过了。',
      VoiceStyle.plain =>
        '近 7 日$movePart，高钠天数 $highSodiumDays7 天。建议保持记录连续性与蛋白质摄入。',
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

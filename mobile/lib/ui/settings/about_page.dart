import 'package:flutter/material.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

const String kAppVersion = '2.1.0';
const String kAppBuildNumber = '12';

class ChangelogSection {
  final String title;
  final List<String> items;

  const ChangelogSection({
    required this.title,
    required this.items,
  });
}

class ChangelogRelease {
  final String version;
  final String date;
  final String? summary;
  final List<ChangelogSection> sections;

  const ChangelogRelease({
    required this.version,
    required this.date,
    this.summary,
    required this.sections,
  });
}

const List<ChangelogRelease> kChangelogReleases = [
  ChangelogRelease(
    version: '2.1.0',
    date: '2026-12-30',
    summary: '首页插画与毛玻璃焕新：接入 14 张 Muse 手绘场景（山岚四季昼夜雨雪 / 小栗四动作）、四角统一圆角头图卡片与真实毛玻璃数据浮层。',
    sections: [
      ChangelogSection(
        title: '视觉与插画升级',
        items: [
          '接入 14 张 Muse 高清 `3:2` WebP 首页插画（山岚·浮光 9 张：春夏秋冬、晨雾、暮色、雨湖、月夜、雪夜；轻迹·陪伴 5 张：陪伴、早餐、骑车、喝茶、睡觉），保留原有矢量绘制作为回退与兜底。',
          '首页头图改为四角统一圆角内嵌卡片（完整版与轻量版一致，山岚 24 / 轻迹 28），解决 iOS 刘海屏顶部直角切边与底部大圆角不协调的问题，并同步修复 `320px` 超大字号窄屏气泡溢出。',
          '首页头图上的三栏预算条、轻迹数字气泡及顶部胶囊新增 `BackdropFilter` 真实毛玻璃模糊，并下调底色不透明度提升通透度。',
          '统一 `DeltaSceneBackdrop.usesDarkSceneAsset` 判断：浅色模式下命中雪天/夜空/睡觉场景时自动切换高对比浅色文字，确保清晰可读。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '2.0.2',
    date: '2026-12-28',
    summary: '真机体验与修复版：半屏「记一笔」与键盘流畅度修复、状态记录条升级、7 天 AI 复盘上下文补齐、个人目标直达入口与去 AI 味文案精简、修复删除撤销 toast 不自动消失。',
    sections: [
      ChangelogSection(
        title: '记录与交互体验',
        items: [
          '「记一笔」改为半屏圆角底弹层：去掉顶部装饰横幅（消除键盘弹起第一帧跳帧）、移除「常记一键复记」与重复的「文字输入」按钮，输入框与提交按钮并排停靠底部大拇指区。',
          '修复 Android 弹键盘时因横幅增删移位导致 `EditableText` 卸载、输入框无法弹出或闪退的问题；已聚焦时点击输入框显式唤起输入法。',
          '状态记录升级为 `DeltaBodyStateStrip`：补齐语义图标、深浅双主题配色、44×44 热区、首页直达管理入口，以及饮食高钠一键同步与波动提示；状态标签管理页迁移至双主题 `DeltaPalette`。',
          '修复删除/撤销 toast 永远钉在屏幕不消失的问题（Flutter 3.32+ `SnackBar.persist` 默认 `true`），全项目 5 处撤销提示统一收口至 `showUndoToast`。',
        ],
      ),
      ChangelogSection(
        title: 'AI 复盘、目标设置与稳定性',
        items: [
          '补齐 AI 7 天聊天/复盘上下文（14 天账本、周运动与饮食统计摘要、精确热量/营养素/距离/心率/体重/睡眠明细），严格遵循 6 项隐私开关；修复 `buildNextMealPrompt` 未知营养素缺口误按 0 计算。',
          '修复 SQLite `PRAGMA journal_mode = WAL;` 在 `onOpen` 事务内执行导致的冷启动报错。',
          '在轻量趋势/预算弹层、完整版趋势营养卡、首页营养摄入卡与轻量我的页补齐个人目标直达入口；修复 `DeltaMacroCard` 未读取预算推导目标的问题，`PersonalGoalSubPage` 迁移至双主题。',
          '全面精简界面冗余说明并清理 AI 味提示文案（保留引导页 slogan）。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '2.0.1',
    date: '2026-12-28',
    summary: 'Delta 2.0.1 正式版：山岚·浮光与轻迹·陪伴双主题、四季动态场景与小栗动作、数据可信重构、常用餐与个人食物记忆、离线复盘、恢复安全预览与 CSV 导出。',
    sections: [
      ChangelogSection(
        title: '双主题视觉与场景',
        items: [
          '新增「山岚 · 浮光」与「轻迹 · 陪伴」双主题（均支持浅色 / 深色 / 跟随系统），统一停靠底栏与居中凸起「+」按钮，820px 宽屏自动切换顶栏导航。',
          '「外观与主题」切换入口统一收口至设置页，移除各页面顶栏重复的调色盘图标。',
          '山岚四季昼夜场景与湖面倒影（静态背景与微动效双层隔离重绘，深色模式与自然昼夜解耦），以及小栗四种日常动作与花草避让精修。',
          '全局字号与小屏适配：320px 小屏 + 1.4x/1.5x 大字号防溢出，日期/天气等入口触控热区 ≥44×44，山岚带文字主按钮对比度全面达到 WCAG AA（≥4.5:1）。',
        ],
      ),
      ChangelogSection(
        title: '数据可信、常用餐与离线复盘',
        items: [
          '统一每日能量与预算口径（空白天不计入分母、运动加成只算一次），支持每日饮食完整度与自愿收尾；移除体重 100 分界，样本不足隐藏达标日预测。',
          '新增常用餐模板、简化「记一笔」首屏、个人食物记忆与连续三次同值校准确认；模板与历史记录快照严格隔离，支持精确折半与恢复。',
          '离线日/周/月复盘与生活背景标签；AI 外发按类别最小授权且历史对话不绕过隐私开关，AI 修改历史记录须预览确认并以事务执行。',
        ],
      ),
      ChangelogSection(
        title: '恢复安全与数据可迁移',
        items: [
          '导入备份前先预览日期范围、记录/回收站/对话/图片/常用餐/个人校准数量、预计跳过重复、ID 冲突、缺失图片及 AI 配置警告；损坏备份直接拒绝，覆盖恢复需二次确认。',
          '新增 UTF-8 BOM CSV 可读副本导出（RFC-4180 转义中文/逗号/引号/换行，支持日期范围与回收站开关，未知营养留空绝不填 0，并明确提示不可用于完整恢复）。',
          '新增本机存储占用统计（数据库含 WAL/SHM + 图片字节与张数），数据备份页全面迁移至双主题 `DeltaPalette`。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.3.1',
    date: '2026-12-24',
    summary: '修复轻量版快捷记录误报断网：接入真实 AI 整理，增加超时与取消，并修正模糊的离线文案。',
    sections: [
      ChangelogSection(
        title: '轻量版快捷记录修复',
        items: [
          '快捷输入接入真实 AI 拆分：配置 AI 后提交即先落库暂存并异步解析为待确认草稿；未配置 AI 时按原话如实记下，不再编造固定热量。',
          '支持取消与 20 秒超时：顶部「正在整理」进度条新增「取消」按钮，取消会立即中止请求并收起转圈；超时后自动收起并给出原因提示。',
          '修正误导文案：去掉 pendingAi 条目的「网断了 / 联网重试」字样，改为中性的「待整理 / 重新整理」；完整版录入与时间线同步清理。',
          '网络/证书错误细分：轻量版与「顺便聊聊」对超时、代理/VPN、系统证书校验失败给出清晰提示，并保留原话供「整理」重试。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.3.0',
    date: '2026-12-24',
    summary: '新增轻量版模式与全局 4 种人性化说话风格，并合入离线食物库、自然计量单位与性能优化。',
    sections: [
      ChangelogSection(
        title: '轻量版与说话风格',
        items: [
          '新增轻量版（今天 / 趋势 / 我）三页模式：默认仍进入完整版，可在设置页或「我」页一键无损切换，共享同一套本机 SQLite 数据。',
          '全局 4 种说话风格（合拍损友 / 慢热老友 / 实在教练 / 安静白描）：同步作用于轻量版文案与 AI 复盘/解析提示词，设置本地持久化且不被覆盖恢复冲掉。',
          '贴键盘极简输入条：轻量版底层页面锁定不随键盘变形，修复共享 showDeltaBottomSheet 缺少 Flexible 约束与底部重复留白；清理首页冗余「换语气」与「戳我听一句」入口。',
        ],
      ),
      ChangelogSection(
        title: '食物库、细节与性能',
        items: [
          '合入离线常见食物热量库、自然计量单位、餐盘选择器、在线每日一诗及详情页/AI 重算审计修复。',
          '将 PBKDF2 PIN 校验移入后台 Isolate，并按业务域拆分 _reloadAll() 降低页面刷新开销。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.2.1',
    date: '2026-12-22',
    summary: '架构加固与性能安全升级：PBKDF2 PIN 哈希、流式 ZIP 备份、providerKeys 按 ID 隔离及 ThemeExtension 色板拆解。',
    sections: [
      ChangelogSection(
        title: '安全性与稳定性',
        items: [
          'PIN 锁哈希升级为 PBKDF2-HMAC-SHA256：采用随机 16 字节盐与 60,000 轮迭代加常量时间比对，解锁时自动将旧版 SHA-256 哈希无感升级。',
          '流式 ZIP 备份编解码：基于文件流在后台 Isolate 直接读写 .zip 与照片，避免大量高清图片导入导出时内存暴涨。',
          'AI 供应商 Key 按 ID 隔离：同端点多个自定义或预设供应商互不覆盖 Key，删除单个供应商不再误删共享端点其他配置（兼容旧版 URL 索引）。',
        ],
      ),
      ChangelogSection(
        title: '架构与测试',
        items: [
          '拆分 shared_widgets.dart 为 delta_theme.dart（ThemeExtension<DeltaPalette>）、wheel_pickers.dart（通用 showDeltaBottomSheet）与 shared_widgets.dart，并消除设置页重复弹窗模板。',
          '补充 PBKDF2、providerKeys 隔离、流式 ZIP 往返、DeltaPalette 插值及 EntryDetailPage 编辑保存测试（共 32 项通过）。',
          '同步更新根目录与移动端 README 文档至 v1.2.1。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.2.0',
    date: '2026-12-22',
    summary: '暖燕麦有机视觉重构、AI 重算纠错优先修复、全局字号与体重单位切换、底部弹窗统一与设置重排。',
    sections: [
      ChangelogSection(
        title: '新功能与体验',
        items: [
          '暖燕麦有机 UI 与底部弹窗日历：全面升级配色与留白节奏；保留传统底栏与居中圆形「+」记一笔入口；月历改为原生 Modal BottomSheet，精简顶部栏并移除「查看全部历史日期」。',
          '全局字号大小与体重单位（斤/kg）：设置页新增「字体大小」（支持实时预览、滑杆与 5 档预设）和「体重单位」切换（底层与备份保持统一换算，UI 与滚轮选择器自动适配）。',
          '运动折算额度升级为 0–100% 选择器：替代原有三档分段开关，支持 5% 步进滚轮与键盘任意整数输入。',
          '首页卡片与趋势页精修：Hero 卡片重构为日期/天气右上角对齐、剩余热量与百分比圆环分置两端、活动轨迹与体重独立行（体重上升红/下降绿）；剩余热量明细、百分比含义与趋势解释统一收进轻点 Tooltip；每日一诗移至时间线底部。',
          '统一滚轮选择器弹窗样式：全部数值/小数滚轮弹窗统一为暖燕麦 BottomSheet 样式（拖拽条、左侧标题、键盘切换与底部等宽取消/确定按钮），共用单条高亮背景。',
        ],
      ),
      ChangelogSection(
        title: '修复与清理',
        items: [
          '修复 AI 重算忽略手动纠错的问题：重算时优先携带编辑后实时快照与变更清单，支持「附带原图 / 只按文字重算」切换，避免退回旧的错误识别结果。',
          '设置页分组重排与文案去工程化：精简开发术语与冗长提示，按「个人与记录 / 显示与氛围 / AI 与数据 / 关于」重新归类。',
          '移除废弃周历组件与冗余颜色常量，补充偏好、换算、小屏大字号 Hero 与 AI 重算单元测试。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.1.0',
    date: '2026-12-21',
    summary: '浅色/深色双主题、天气轻印记与每日一诗、二十四节气、个人食物热量校准库及商业级 UI 精修。',
    sections: [
      ChangelogSection(
        title: '新功能',
        items: [
          '浅色 / 深色双主题与跟随系统：设置页新增「外观主题」选择器，支持浅色、深色、跟随系统实时切换与本地持久化，并修复暗色下日历选中态、趋势提示胶囊、空日柱状图与吸顶筛选栏细节。',
          '天气轻印记（免定位权限）：接入 Open-Meteo 免费天气与城市搜索 API，按 3 小时节流静默更新今日天气，支持 Hero 与月历展示、手动微调/清除（防自动覆盖）、注入 AI 上下文及随离线备份合并。',
          '每日一诗与二十四节气（纯离线）：内置 60 句精选诗库与天文黄经二十四节气算法；节气日优先展示专属诗句与微印记（如「12° 阴 · 冬至」），非节气日按天气池确定性抽取，支持一键复制。',
          '个人食物热量校准库：SQLite 新增 calibrated_foods 表，支持饮食详情页单品/整餐一键「存为校准」及设置中心独立管理页（搜/增/改/删撤销）；AI 拆解、重算与复盘按关键词优先注入最多 30 项基准，并支持离线备份合并。',
          '轻量「下一餐建议」：收口 AI 复盘页输入框上方单行快捷胶囊（「下一餐吃什么」「今日营养缺口」），自动携带餐段、营养缺口、身体状态与天气/节气，隐藏底层 Prompt。',
        ],
      ),
      ChangelogSection(
        title: 'UI 精修与架构',
        items: [
          '取消全局共用顶栏：时间线、趋势、AI 复盘各自呈现独立单一页头，消除双顶栏与双日期选择器；底栏「记一笔」在非时间线 Tab 弱化焦点。',
          '时间线与趋势图优化：去除体重标题重复数字与餐食无图占位框，改为严格上下两层右对齐网格与 ≤2 行摘要；趋势页补齐动态预算公式、区分「7日均重差」与「拟合速率」，折线图修复等距 Y 轴刻度、内联目标线标注、图形化图例与轻底提示条。',
          'AI 复盘与设置极简化：周复盘/下一餐隐藏长段底层指令，顶栏「上下文已同步」可点击展开实时摘要；设置页去饱和为统一单色细线图标；正文字体与等宽数字字体栈分流。',
          '纯本地优先架构：移除服务端与局域网同步及饮水打卡，强化数据备份状态追踪与 14 天未备份提醒。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.0.3',
    date: '2026-12-20',
    sections: [
      ChangelogSection(
        title: '新功能与体验增强',
        items: [
          '全局搜索与时间线定位：顶栏新增搜索入口，支持按关键词检索标题、原文、食物明细、AI 点评与日期，按四大分类筛选，直达详情页或跳回时间线高亮定位。',
          '详情页完整编辑与多图滑动灯箱：饮食编辑态新增单品食物明细增删改；运动补齐时长与平均心率编辑；支持补传/删除图片；多图灯箱升级为 PageView 左右滑动浏览（带 1 / N 页码指示）。',
          '常记一键复记：录入抽屉顶部新增高频饮食/运动快捷复记胶囊（长按时间线节点与详情页顶栏亦支持「再记一次」）；快捷手记补齐拍照/选图入口。',
          '趋势页多维度与代谢档案补全：支持 14天 / 30天 / 90天 / 全部 时间跨度切换，新增周均掉秤速率与预计达标日期；个人目标页补齐性别/年龄编辑、Mifflin-St Jeor 公式 BMR/TDEE 估算与三大营养素自定义；AI 复盘新增「周复盘」入口与识图分阶段进度提示。',
        ],
      ),
      ChangelogSection(
        title: '缺陷修复与架构重构',
        items: [
          '核心修复：修复趋势页 14 日柱状图硬编码 0.5 运动折算系数与营养素写死问题；解除 limit: 500 截断并开启 SQLite WAL 模式；修复录入抽屉控制器泄漏与多图离线补解析绑定错位；ZIP 备份编解码迁入 Isolate.run()；新增切后台 15 秒自动重锁 PIN 与跨零点自动刷新。',
          '后续优化：移除饮水打卡功能；设置页新增「每日状态标签」自定义管理（支持新增、重命名同步历史与恢复默认）。',
          '模块化拆分：将 timeline_page.dart 与 settings_subpages.dart 拆分为多个独立职责组件。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.0.2',
    date: '2026-12-18',
    sections: [
      ChangelogSection(
        title: '交互重构：读写分离与容器分层',
        items: [
          '时间线详情升级为独立只读二级页：单击进入只读详情，右上角点击「编辑」才切入取消/保存态；长按改为底部快捷菜单（编辑 / ÷2 / 移入回收站），软删带 3 秒撤销。',
          '设置页即选即存：一级设置保持纯列表导航；身高、目标体重、每日预算与折算比例确认即自动保存；复杂文本与供应商端点进入独立 Push 编辑子页；PIN 改为 BottomSheet 输入。',
          'AI 复盘小票收敛：未确认草稿保留 ÷2 与确认按钮；确认后收敛为极简只读卡片直达详情页；已删除记录从聊天流直接隐藏。',
          '体验细节修复：热量、营养素与距离恢复数字键盘优先输入；日历放开往期补记并拦截未来日期；详情补充三大营养素占比；结果统一使用底部 Toast。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.0.1',
    date: '2026-12-18',
    sections: [
      ChangelogSection(
        title: '新增与优化',
        items: [
          '同步替换 iOS 与 Android 原生桌面图标（含 Adaptive Icon 矢量前景）。',
          '时间线 Hero 卡片底部新增轻量身体状态微标签，持久化入库并关联 AI 复盘与体重趋势回看。',
          '录入抽屉「AI 智能拆解」多图槽标记 1 / 2 / 3 序号角标，与视觉模型 media_indexes 对齐。',
          '趋势页体重上方新增 7 日小结条与目标「已达标」徽标。',
          '新增运动消耗折算额度分段开关（0% / 50% / 100%）与 AI 真实单 token 测试连接。',
          '离线 .zip 导出可选是否包含 AI 密钥，增量合并遇冲突自动追加数字后缀并保留独立 Key。',
        ],
      ),
    ],
  ),
  ChangelogRelease(
    version: '1.0.0',
    date: '2026-12-18',
    summary: 'Delta · 轻迹首个正式版发布：离线优先（Local-First）个人减脂与生活日志客户端。',
    sections: [
      ChangelogSection(
        title: '核心功能',
        items: [
          '离线优先时间线：本地 SQLite 承载饮食、运动、体重与随记；无网/AI 超时支持暂存待解析队列。',
          '极简交互与日历手势：5 格底部导航集成「+ 记一笔」入口；周条、Hero 与分类支持 1:1 跟手左右滑；悬浮 6 行月历；支持 ÷2 折半、编辑、AI 重算、撤销删除与回收站。',
          '数据趋势与 AI 复盘：能量与三大营养素进度、可交互体重与 7 日均线折线、14 日摄入/消耗柱状图；按天复盘对话、Markdown 渲染、灯箱与关联卡片跳转。',
          'iOS 风格设置、滚轮选择器、自定义 AI 供应商、.zip/.json 备份与局域网推拉、Built-in 等宽数字字体栈。',
        ],
      ),
    ],
  ),
];

class AboutSubPage extends StatefulWidget {
  const AboutSubPage({super.key});

  @override
  State<AboutSubPage> createState() => _AboutSubPageState();
}

class _AboutSubPageState extends State<AboutSubPage> {
  final Set<String> _expandedVersions = {kChangelogReleases.first.version};

  void _toggleVersion(String version) {
    setState(() {
      if (_expandedVersions.contains(version)) {
        _expandedVersions.remove(version);
      } else {
        _expandedVersions.add(version);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: '关于 Delta'),
      body: ListView(
        padding: const EdgeInsets.only(top: 18, bottom: 36),
        children: [
          settingsGroupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                child: Column(
                  children: [
                    const DeltaLogoBadge(size: 52),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Delta',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: kInk,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text(
                          '轻迹',
                          style: TextStyle(fontSize: 15, color: kMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: kHairline),
                      ),
                      child: Text(
                        'v$kAppVersion (Build $kAppBuildNumber)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: kSub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '离线优先 · 个人减脂与生活时间线',
                      style: TextStyle(fontSize: 12.5, color: kMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          settingsGroupHeader('更新日志'),
          settingsGroupedContainer(
            children: [
              for (var i = 0; i < kChangelogReleases.length; i++) ...[
                _releaseTile(kChangelogReleases[i], isLatest: i == 0),
                if (i < kChangelogReleases.length - 1)
                  Divider(height: 1, indent: 20, color: kHairline),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _releaseTile(ChangelogRelease release, {required bool isLatest}) {
    final expanded = _expandedVersions.contains(release.version);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => _toggleVersion(release.version),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
            child: Row(
              children: [
                Text(
                  'v${release.version}',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (isLatest) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: kCobaltAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '最新',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: kCobaltAccent,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                Text(
                  release.date,
                  style: TextStyle(
                    fontSize: 12,
                    color: kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 19,
                    color: kMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (release.summary != null && release.summary!.isNotEmpty) ...[
                  Text(
                    release.summary!,
                    style: TextStyle(fontSize: 13, height: 1.45, color: kSub),
                  ),
                  const SizedBox(height: 10),
                ],
                for (var sIdx = 0; sIdx < release.sections.length; sIdx++) ...[
                  if (sIdx > 0) const SizedBox(height: 10),
                  Text(
                    release.sections[sIdx].title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final item in release.sections[sIdx].items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: 7, right: 8),
                            child: SizedBox(
                              width: 4,
                              height: 4,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: kMuted,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              item,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.48,
                                color: kSub,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

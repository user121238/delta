import 'package:flutter/material.dart';
import '../widgets/shared_widgets.dart';

Widget settingsIosIconTile(IconData icon, [Color? bgColor]) {
  return Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: kSettingsIconBg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Icon(icon, size: 16, color: kSettingsIconFg),
  );
}

Widget settingsGroupHeader(String title) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(32, 14, 20, 6),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: kSub,
        letterSpacing: 0.2,
      ),
    ),
  );
}

Widget settingsGroupedContainer({required List<Widget> children}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(palette.cardRadius),
          border: palette.cardBorder,
          boxShadow: palette.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    },
  );
}

Widget settingsSingleLineCell(
  String label,
  TextEditingController ctrl, {
  String? hint,
  bool boldValue = false,
  bool obscure = false,
  int maxLines = 1,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          obscureText: obscure,
          maxLines: obscure ? 1 : maxLines,
          style: TextStyle(
            fontSize: 16,
            height: maxLines > 1 ? 1.5 : 1.25,
            fontWeight: boldValue ? FontWeight.w500 : FontWeight.w400,
            color: kInk,
            fontFeatures: kTabularFigures,
          ),
          decoration: InputDecoration.collapsed(
            hintText: hint ?? '',
            hintStyle: TextStyle(fontSize: 14.5, color: kMuted),
          ),
        ),
      ],
    ),
  );
}

Widget settingsNavRow({
  required String title,
  required Widget trailing,
  required VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: kInk),
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    ),
  );
}

Widget settingsReadOnlyKvRow({
  required String label,
  required String value,
  bool boldValue = false,
  bool placeholder = false,
  VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 13, 14, 13),
      child: Row(
        children: [
          SizedBox(
            width: 108,
            child: Text(label, style: TextStyle(fontSize: 14.5, color: kSub)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: boldValue ? FontWeight.w600 : FontWeight.w500,
                color: placeholder ? kMuted : kInk,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
          ],
        ],
      ),
    ),
  );
}

String maskSecret(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '未配置';
  if (s.length <= 8) return '••••••••';
  return '${s.substring(0, 4)}••••${s.substring(s.length - 4)}';
}

PreferredSizeWidget settingsSubPageAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
}) {
  return AppBar(
    backgroundColor: kCanvas,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: Icon(Icons.chevron_left_rounded, size: 26, color: kInk),
      tooltip: '返回',
    ),
    title: Text(
      title,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: kInk,
      ),
    ),
    actions: actions,
    bottom: PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: kHairline),
    ),
  );
}

PreferredSizeWidget settingsEditSubPageAppBar(
  BuildContext context, {
  required String title,
  required bool busy,
  required VoidCallback onSave,
}) {
  return AppBar(
    backgroundColor: kCanvas,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    leadingWidth: 68,
    leading: TextButton(
      onPressed: busy ? null : () => Navigator.of(context).pop(),
      child: Text('取消', style: TextStyle(fontSize: 15, color: kSub)),
    ),
    centerTitle: true,
    title: Text(
      title,
      style: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: kInk,
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : onSave,
        child: busy
            ? SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2, color: kCobaltAccent),
              )
            : Text(
                '保存',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: kCobaltAccent,
                ),
              ),
      ),
    ],
    bottom: PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: kHairline),
    ),
  );
}

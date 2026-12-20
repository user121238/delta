import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

class SecuritySubPage extends StatefulWidget {
  final AppDb db;
  final bool initialHasPin;
  final VoidCallback onPinChanged;
  final VoidCallback? onLockNow;

  const SecuritySubPage({
    super.key,
    required this.db,
    required this.initialHasPin,
    required this.onPinChanged,
    this.onLockNow,
  });

  @override
  State<SecuritySubPage> createState() => _SecuritySubPageState();
}

class _SecuritySubPageState extends State<SecuritySubPage> {
  late bool _hasPin;
  bool _autoLockOnBg = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _hasPin = widget.initialHasPin;
    _loadAutoLock();
  }

  Future<void> _loadAutoLock() async {
    final val = await widget.db.getAutoLockOnBackground();
    if (mounted) setState(() => _autoLockOnBg = val);
  }

  Future<void> _toggleAutoLock(bool val) async {
    setState(() => _autoLockOnBg = val);
    await widget.db.saveAutoLockOnBackground(val);
    widget.onPinChanged();
    if (mounted) {
      showAppToast(context, val ? '已开启切后台自动上锁' : '已关闭切后台自动上锁');
    }
  }

  Future<void> _promptSetPin({String title = '设置本机隐私锁 PIN'}) async {
    final ctrl = TextEditingController();
    final savedPin = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: kHairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk)),
            const SizedBox(height: 4),
            const Text('输入 4~6 位数字密码', style: TextStyle(fontSize: 12, color: kSub)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(fontSize: 16, color: kInk, fontFeatures: kTabularFigures),
              decoration: InputDecoration(
                hintText: '输入 4~6 位数字密码',
                counterText: '',
                filled: true,
                fillColor: kSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  '确认保存',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (savedPin != null && savedPin.isNotEmpty) {
      setState(() => _busy = true);
      try {
        await widget.db.saveLocalPin(savedPin);
        widget.onPinChanged();
        if (mounted) {
          setState(() => _hasPin = true);
          showAppToast(context, '本机 PIN 隐私锁已更新');
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _togglePin(bool nextVal) async {
    if (!nextVal) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('关闭本机 PIN 隐私锁？',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
          content: const Text('关闭后进入应用将不再验证密码。', style: TextStyle(fontSize: 13, color: kSub)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: kInk),
              child: const Text('确认关闭'),
            ),
          ],
        ),
      );
      if (ok == true) {
        setState(() => _busy = true);
        try {
          await widget.db.saveLocalPin('');
          widget.onPinChanged();
          if (mounted) {
            setState(() => _hasPin = false);
            showAppToast(context, '已关闭本机 PIN 隐私锁');
          }
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      }
      return;
    }
    await _promptSetPin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: '隐私锁与安全'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          settingsGroupHeader('应用访问保护'),
          settingsGroupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('本机隐私锁 (PIN)', style: TextStyle(fontSize: 15, color: kInk)),
                          SizedBox(height: 2),
                          Text('进入应用时验证数字密码',
                              style: TextStyle(fontSize: 13, color: kMuted)),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: _hasPin,
                      activeTrackColor: kInk,
                      onChanged: _busy ? null : _togglePin,
                    ),
                  ],
                ),
              ),
              if (_hasPin) ...[
                const Divider(height: 1, color: kHairline),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('切后台自动上锁', style: TextStyle(fontSize: 15, color: kInk)),
                            SizedBox(height: 2),
                            Text('离开应用超过 15 秒返回需重新验证',
                                style: TextStyle(fontSize: 12.5, color: kMuted)),
                          ],
                        ),
                      ),
                      CupertinoSwitch(
                        value: _autoLockOnBg,
                        activeTrackColor: kInk,
                        onChanged: _busy ? null : _toggleAutoLock,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: kHairline),
                settingsNavRow(
                  title: '修改 PIN 密码',
                  trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
                  onTap: _busy ? null : () => _promptSetPin(title: '修改 PIN 密码'),
                ),
                if (widget.onLockNow != null) ...[
                  const Divider(height: 1, color: kHairline),
                  settingsNavRow(
                    title: '立即锁定应用',
                    trailing: const Icon(Icons.lock_outline_rounded, size: 18, color: kSub),
                    onTap: _busy
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            widget.onLockNow?.call();
                          },
                  ),
                ],
              ],
            ],
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/renewal_theme.dart';

/// 흰 아래 탭바(약 목록 · 약 등록 · 설정). 가운데 「약 등록」은 등록 화면을 연다.
/// 검은 떠 있는 바를 바꿨다. (T-261130-006)
class RenewalDock extends StatelessWidget {
  const RenewalDock({super.key, required this.index, this.onTap});

  final int index;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: RenewalColors.line)),
      ),
      child: SafeArea(
        top: false,
        // 홈 막대가 없는 기기에서도 글자가 바닥에 붙지 않게 한다.
        minimum: const EdgeInsets.only(bottom: 6),
        child: ConstrainedBox(
          // 글자가 커지면 칸이 함께 커진다. 보통 글자에서는 위 선(1)과 함께 50을
          // 유지한다. (T-261111-042)
          constraints: const BoxConstraints(minHeight: 49),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 7, 28, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _DockItem(
                    icon: Icons.article_rounded,
                    label: '약 목록',
                    selected: index == 0,
                    onTap: onTap == null ? null : () => onTap!(0),
                  ),
                ),
                Expanded(
                  child: _DockItem(
                    icon: Icons.add_circle_rounded,
                    label: '약 등록',
                    selected: false,
                    onTap: onTap == null ? null : () => onTap!(1),
                  ),
                ),
                Expanded(
                  child: _DockItem(
                    icon: Icons.settings_rounded,
                    label: '설정',
                    selected: index == 2,
                    onTap: onTap == null ? null : () => onTap!(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.label,
    required this.selected,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? RenewalColors.ink : RenewalColors.hush;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: color),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: renewalStyle(11, FontWeight.w600, color, spacing: -0.2),
          ),
        ],
      ),
    );
  }
}

"""lib/ui/theme.dart의 밝은·어두운 색표에서 글자·조작 색 대비(WCAG 2.x)를 계산합니다.

사용: python3 tool/contrast_check.py
기준에 못 미치는 조합이 있으면 종료 코드 1을 돌려줍니다.
"""

import pathlib
import re
import sys

THEME = pathlib.Path(__file__).resolve().parent.parent / 'lib' / 'ui' / 'theme.dart'

# (글자·조작 색, 바탕들, 최소 대비). 글자는 4.5:1, 조작 테두리·아이콘은 3:1.
PAIRS = [
    ('ink', ['page', 'paper', 'sunken'], 4.5),
    ('subInk', ['page', 'paper', 'sunken'], 4.5),
    ('brand', ['page', 'paper'], 4.5),
    ('onBrand', ['brand'], 4.5),
    ('onBrandSoft', ['brandSoft'], 4.5),
    ('income', ['page', 'paper'], 4.5),
    ('danger', ['page', 'paper', 'dangerSoft'], 4.5),
    ('warnInk', ['page', 'paper', 'warnSoft'], 4.5),
    ('info', ['page', 'paper', 'infoSoft'], 4.5),
    ('lineStrong', ['page', 'paper'], 3.0),
    ('warn', ['page', 'paper'], 3.0),
    ('focus', ['page', 'paper'], 3.0),
]


def palette(source: str, name: str) -> dict[str, str]:
    block = re.search(r'static const ' + name + r' = AppColors\((.*?)\);', source, re.S)
    if not block:
        sys.exit(f'theme.dart에서 {name} 색표를 찾지 못했어요')
    return {k: v for k, v in re.findall(r'(\w+): Color\(0xFF([0-9A-Fa-f]{6})\)', block.group(1))}


def luminance(hex6: str) -> float:
    def channel(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (int(hex6[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)


def ratio(a: str, b: str) -> float:
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def main() -> int:
    source = THEME.read_text(encoding='utf-8')
    failed = 0
    for mode in ('light', 'dark'):
        colors = palette(source, mode)
        print(f'== {mode}')
        for fg, backgrounds, need in PAIRS:
            cells = []
            for bg in backgrounds:
                r = ratio(colors[fg], colors[bg])
                ok = r >= need
                failed += not ok
                cells.append(f'{bg} {r:.2f}{"" if ok else " 부족"}')
            print(f'  {fg:<12} ≥{need}: ' + ' | '.join(cells))
    print('모두 기준을 넘어요' if not failed else f'기준에 못 미치는 조합 {failed}개')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())

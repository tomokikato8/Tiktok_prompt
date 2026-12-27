# -*- coding: utf-8 -*-
"""新しい投稿文に、最近の投稿で何度も出た言い回しが残っていないかを調べる。

使い方: python check_repeat.py delivery_2026-12-29/投稿文.md
終了コード: 0 = くり返しなし / 1 = くり返しあり / 2 = 調べられなかった
読むだけで、ファイルは変えない。
"""
import re
import sys
from pathlib import Path

RECENT = 10   # 比べる最近の投稿の数
MIN_LEN = 5   # これより短い言葉は、ふつうの日本語でも重なるので見ない
MIN_POSTS = 3 # 最近の投稿のうち、何本以上に出ていたら「くり返し」とするか


def body_parts(path):
    """見出し・タグ・注記を除き、句読点で区切った文の部品を返す。"""
    text = path.read_text(encoding="utf-8-sig")
    lines = [l for l in text.splitlines() if not re.match(r"\s*(#|※|出典)", l)]
    return [p for p in re.split(r"[\s。、「」『』！？!?（）()：:・…①-⑩]+", "\n".join(lines)) if p]


def grams(parts):
    found = set()
    for p in parts:
        for n in range(MIN_LEN, len(p) + 1):
            for i in range(len(p) - n + 1):
                found.add(p[i:i + n])
    return found


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file():
        print("投稿文のファイルを1つ指定してください。")
        return 2
    new = Path(sys.argv[1]).resolve()
    base = Path(__file__).resolve().parent
    past = [p for p in base.glob("delivery_*/投稿文.md") if p.resolve() != new]
    past = sorted(past, key=lambda p: p.stat().st_mtime)[-RECENT:]
    if len(past) < MIN_POSTS:
        print(f"比べる投稿が{len(past)}本しかないので、調べられませんでした。")
        return 2

    past_grams = [grams(body_parts(p)) for p in past]
    hits = {}
    for g in grams(body_parts(new)):
        count = sum(g in pg for pg in past_grams)
        if count >= MIN_POSTS:
            hits[g] = count
    # 長い言い回しに含まれる短い断片は、同じことの重複なので省く
    longest = [g for g in hits if not any(g != h and g in h for h in hits)]

    if not longest:
        print(f"くり返しなし（最近の{len(past)}本と比べた）")
        return 0
    print(f"くり返しあり（最近の{len(past)}本と比べた）")
    for g in sorted(longest, key=lambda g: -hits[g]):
        print(f"- 「{g}」 {hits[g]}本に出ている")
    return 1


if __name__ == "__main__":
    sys.exit(main())

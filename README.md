# セルフワーク定期配信

毎朝6:30に、架空の高校生3人分の「表紙画像3枚＋Image2プロンプト12本」をGmailへ送る配信の正本。

## 使い方

`daily_prompt.md` をスケジュール実行またはClaude Codeへ渡す。中で以下を参照する。

## ファイル

| ファイル | 役割 |
|---|---|
| `daily_prompt.md` | 日次手順。これを起点にする |
| `draw.ps1` | 3人分の抽選。LLMの主観で選ばせないための乱数 |
| `history.jsonl` | 配信履歴。直近3回との重複判定に使う |
| `notebook_design_system.md` | 手帳デザイン。周縁5レイヤー方式 |
| `mbti_notebook_16.md` | MBTI16タイプ・家族構成 → 手帳の書き方 |
| `face_archetypes_100.md` | 顔レシピ100 |
| `family_compositions_20.md` | 家族構成20 |
| `room_patterns_50.md` | 部屋50 |
| `club_activity_patterns_50.md` | 部活50 |
| `highschool_concerns_free_sources.md` | 高校生の悩み90（学年別） |
| `device_perspective_rules.md` | 端末の描き方 |

設計の正本は Obsidian Vault 側にある。
`06_Output/tiktok/設計_定期配信_科学的セルフワークの可視化.md`

## 追跡しないもの

`delivery_*/` `deliveries/` `output*/` `draw_*.json` と画像。
生成物は約290MBあり、日々増えるためGitでは管理しない。

## 安全上の制約

- 画像・本文へ診断名、治療表現、効果の断定、ワークの正式名称を書かない。
- 実在人物・著名人に似せない。家族の顔・氏名・学校名・住所・連絡先を出さない。
- MBTIは視覚演出だけに使う。効果や向き不向きを決める分類にしない。

# セルフワーク定期配信

毎朝6:30に、架空の高校生2人分の「表紙画像2枚＋Image2プロンプト8本」をGmailへ送る配信の正本。

人物を描くのは表紙だけ。表紙以外の全Image2プロンプトは、開いた手帳を主役にし、人体は両手と手首だけに限定する。全ページで利き手に鉛筆を持ち、もう片方の手でページを押さえ、書いている途中を見せる。

## 使い方

`daily_prompt.md` をスケジュール実行またはClaude Codeへ渡す。中で以下を参照する。

## ファイル

| ファイル | 役割 |
|---|---|
| `daily_prompt.md` | 日次手順。おおもとのプロンプト。これを起点にする |
| `design.md` | 配信全体の設計。画風・安全表現・5枚構成の正本 |
| `draw.ps1` | 2人分の抽選。LLMの主観で選ばせないための乱数 |
| `notebook_design_system.md` | 手帳デザイン。周縁5レイヤー方式 |
| `mbti_notebook_16.md` | MBTI16タイプ・家族構成 → 手帳の書き方 |
| `face_archetypes_100.md` | 顔レシピ100 |
| `family_compositions_20.md` | 家族構成20 |
| `room_patterns_50.md` | 部屋50 |
| `club_activity_patterns_50.md` | 部活50 |
| `highschool_concerns_free_sources.md` | 高校生の悩み90（学年別） |
| `device_perspective_rules.md` | 端末の描き方 |

Vault側 `06_Output/tiktok/設計_定期配信_科学的セルフワークの可視化.md` は
リポジトリを指すポインタだけを置いてある。

## 追跡しないもの

管理するのは入力側だけ。生成されたものは入れない。

- 画像（`*.png` `*.jpg`）
- 生成後のImage2プロンプトと配信本文（`delivery_*/` `deliveries/` `output*/` `*.txt`）
- 実行時の状態（`draw_*.json` `history.jsonl`）

生成物は約290MBあり日々増える。履歴 `history.jsonl` も毎日書き変わるため、
ローカル限りの状態として扱う。

## 安全上の制約

- 画像・本文へ診断名、治療表現、効果の断定、ワークの正式名称を書かない。
- 実在人物・著名人に似せない。家族の顔・氏名・学校名・住所・連絡先を出さない。
- MBTIは視覚演出だけに使う。効果や向き不向きを決める分類にしない。

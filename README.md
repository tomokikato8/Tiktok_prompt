# セルフワーク定期配信

毎朝6:30に、架空の2人分（高校生か大学生か20代1人＝TikTok用、社会人か50代1人＝Instagram用）の「表紙画像2枚＋Image2プロンプト6〜8本」をGmailへ送る配信の正本。

手動で「生成して」「完成させて」と依頼した場合は、表紙・説明・本人のジャーナルを全ページ画像化して納品する。プロンプトは制作記録として添える。依頼別の出力と完了条件は `daily_prompt.md` の冒頭・第5b節を参照する。

人物を描くのは表紙だけ。表紙以外の全Image2プロンプトは、開いた手帳を主役にし、人体は両手と手首だけに限定する。全ページで利き手に抽選済みのかわいいシャーペンを持ち、もう片方の手でページを押さえ、書いている途中を見せる。

## 使い方

Museで作るときは「MUSE.mdを読んで、今日の分を作って」と頼む。このページの人物・手帳の構図の決まりは、Museで作る回には使わない。

Museを使わないときは、`daily_prompt.md` をスケジュール実行またはClaude Codeへ渡す。中で以下を参照する。

## ファイル

| ファイル | 役割 |
|---|---|
| `MUSE.md` | MuseがTikTok用・Instagram用を作るときの手順のすべて（紹介回だけ `daily_prompt.md` も使う） |
| `check_repeat.py` | 投稿文に、最近の10本でくり返した言い回しが残っていないかを調べる |
| `journaling_intros.json` | 4日に1度の紹介回の材料（研究10・やり方10） |
| `caption_samples.md` | 本人が確認した文章の見本3本 |
| `daily_prompt.md` | 日次手順。おおもとのプロンプト。これを起点にする |
| `student_expression.md` | 年代と媒体ごとの表紙・ノート・投稿文の表現基準と公開前の確認 |
| `young_catalog.md` | 大学生・20代の題材40、日中の過ごし方、家族、場所、見た目 |
| `adult_catalog.md` | 社会人・50代の題材50、仕事、家族、部屋、見た目 |
| `design.md` | 配信全体の設計。企画の目的とワークの内容・名称 |
| `mechanical_pencil_designs_30.md` | Image2用のかわいいシャーペン30種 |
| `draw.ps1` | 2人分の抽選。LLMの主観で選ばせないための乱数 |
| `school_calendar.json` | 月ごとの学校行事と季節が限られる題材 |
| `notebook_design_system.md` | 手帳デザイン。7レイヤー方式 |
| `mbti_notebook_16.md` | MBTI16タイプ・家族構成 → 手帳の書き方 |
| `face_archetypes_100.md` | 顔レシピ100 |
| `family_compositions_20.md` | 家族構成20 |
| `room_patterns_50.md` | 部屋50 |
| `club_activity_patterns_50.md` | 部活50 |
| `highschool_concerns_free_sources.md` | 高校生の悩み90（学年別） |
| `device_perspective_rules.md` | 端末の描き方 |
| `view_patterns.json` | 表紙の向き12・なにげない動作9・手帳の見え方4 |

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

- 画像・本文へ診断名、治療表現、効果の断定を書かない。手法の正式名称はセルフワーク回の説明ページで短く紹介し、日常語の説明を添える。表紙とD群には載せない。
- 実在人物・著名人に似せない。家族の顔・氏名・学校名・住所・連絡先を出さない。
- MBTIは視覚演出と架空の人物の文章づくりの補助に使う。文章・ストーリー・感情は `student_expression.md` に従い、本人の人物設定と場面を優先する。効果や向き不向きを決める分類にしない。

## 運用の優先順位

フォロワーの満足度を最優先にする。正本の役割は AGENTS.md、文章は student_expression.md。reference/ は経緯の保存用で、生成時には読まない。
題材の意味カテゴリは topic_families.json。旧履歴の concerns からも集計できる。draw.ps1 の出力は schema_version: 5 とし（2026-12-26に `platform` と `generation` を追加）、人物は配信ごとに抽選して遠目で分かる特徴 `distinctive_marks` を2つずつ付ける（2026-10-18に年度キャスト10人固定を廃止。台帳は `_archive/2026-10-18/`）。schema 2 で文体・感情の細かなフラグを廃止した。一人称、感情強度（枚数用）、人物・画像設定は維持する。

検証：`powershell -NoProfile -ExecutionPolicy Bypass -File tests/test_draw.ps1`。一時フォルダー内の履歴だけを使い、実配信・Gmail送信は行わない。

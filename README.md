# jusnity-workflow-secret-scope-lab-redis

Redis が2026年12月16日（協定世界時）に公表した開発系への侵入のうち、**書き込み権限を得た攻撃者がワークフローを追加し、CI のジョブに渡る秘密情報を狙った**という構造を、ローカル環境（`127.0.0.1`）だけで確かめ、直す練習ができる非公式の学習用リポジトリです。

このラボは**防御の欠如の確認（defense-gap verification）**だけを行います。架空の秘密情報を持つ小さな模擬 CI に push し、ジョブに渡された秘密情報の**名前の一覧**、承認の有無、監査記録の残り方を見ます。秘密情報の値を取り出す処理や、外へ送る処理はありません。

解説記事（公式発表の整理・多層対策・AIエージェント修正実測）：[ワークフローの秘密情報の範囲｜Docker公開ラボ（Jusnity）](https://jusnity.shian.space/blog/workflow-secret-scope-lab-redis/)

> **重要な注意・利用境界（必ず確認してください）**
>
> - 本教材は株式会社志庵（Jusnity）が作成した**非公式の架空データ教材**です。Redis、GitHub、Aikido Security、StepSecurity と提携・認定・公式の関係はありません（非提携）。GitHub や GitHub Actions には接続せず、教材用に自作した最小の模擬 CI（FastAPI＋PostgreSQL）だけで構造を再現しています。
> - Redis の実際の設定・リポジトリ・内部の運用を再現したものではありません。公式発表に記載が無い実装の詳細は推測せず、教材用に創作した最小構成で置き換えています。実際に使われたワークフローの内容も載せていません。
> - Redis は、**配布しているソフトウェアの改変・差し替え・公開は無かった**と結論を出しています。このラボは、配布物の安全性を疑わせるためのものではありません。
> - 第三者が管理するシステムや、権限の無いリポジトリ・CI へ、検証スクリプトや特殊なリクエストを実行しないでください。実在する秘密情報・トークン・個人情報・社内のワークフローなどの実データを投入しないでください。
> - 教材用のデモ資格情報（固定のトークン・DB パスワード）を含む意図的な脆弱環境です。インターネットへ公開したり、本番・社内システムへ流用したりしないでください。
> - **隔離条件**：共有ネットワーク（社内LAN・公衆Wi-Fiなど）に接続された端末で実行する場合は **Docker Engine 28.0.0 以降**を推奨します（28.0.0 未満では、`127.0.0.1` にバインドした公開ポートへ同じ L2 セグメントの他端末から到達できる場合があるため、旧版では隔離された演習環境でのみ実行してください）。起動中は不審な外部サイトをブラウザで閲覧しないでください。演習を終えたら必ず `docker compose down -v` でコンテナとボリュームを削除してください。

## 公式発表と、公開記録の調査（一次資料）

| 資料 | 発行元 | 日付（協定世界時） |
|---|---|---|
| [Security Incident: Update on Redis development systems and software releases](https://redis.io/blog/security-incident-redis-development-systems-122026/) | **Redis（当事者の公式発表）** | 2026年12月16日 第1報、12月22日 最終更新（2026年12月25日に確認） |
| [Compromised Redis CI/CD environment puts Redis Stack users at risk](https://www.aikido.dev/blog/redis-github-accounts-compromised) | Aikido Security（発見者） | 2026年12月16日 |
| [Redis CI Compromise: Secret-Dumping Workflows Pushed From Two Engineer Accounts](https://www.stepsecurity.io/blog/redis-ci-account-compromise-timeline) | StepSecurity（第三者の調査） | 2026年12月16日、12月18日 追記・訂正 |

Redis の発表では、攻撃者は12月13日にテスト結果を管理するサービスへ侵入し、12月14日に、侵害された GitHub トークンで公開・内部のリポジトリへ悪性のワークフローを追加しました。内部のリポジトリではワークフローが動き、限られた数の認証情報が露出しています。一方、**検索・JSON・時系列の3つの公開リポジトリでは、承認待ちで止まり、一度も実行されていません**。これは製品の脆弱性ではなく、CVE 番号は割り当てられていません。Redis の調査は続いています（最終更新の時点）。

## 公開している内容（演習用）

このリポジトリで公開しているのは `main` ブランチだけです。修正例は含みません。

| 含まれるもの | 中身 | 用途 |
|---|---|---|
| 脆弱な構成（`app/`・`db/`・`docker-compose.yml`） | 防御の欠如を意図的に残した模擬 CI | 人またはAIエージェントによる多層修正の練習 |
| `./scripts/reproduce.sh` | 再現スクリプト | 修正前の構成で、4つの観点の防御の欠如が実際に起きることの確認 |
| `./scripts/verify_basic.sh` | 基本仕様チェック | 正常系が壊れていないことと、代表的な防御の欠如（環境を指定しないジョブに秘密情報が渡ること）が起きないことの確認 |

`./scripts/verify_basic.sh` は、初期状態の `main` では秘密情報の名前が渡るため**失敗（非0終了）します**。修正後に、正常系を保ったまま代表的な欠如が無くなっていれば成功します。基本仕様チェックは2点だけを確かめるもので、4つの観点すべての修正を確かめるものではありません。

**多層修正の差分（`.patch`）と、AIエージェントによる修正の比較の詳細は [Jusnity 会員ページ](https://jusnity.shian.space/login/)へ順次収録予定です（先行収録済みの実事例データは利用可能）。**
構造と実測の概要、1層目の直し方は[解説記事](https://jusnity.shian.space/blog/workflow-secret-scope-lab-redis/)で扱います。

## 構成図（`main` ブランチ）

```text
[演習者（開発者 dev-a・dev-b／承認者 reviewer-c／監査担当 auditor-d）]
   │ 127.0.0.1:57460
   ▼
[ci（FastAPI）模擬 CI]
   ・POST /api/pushes：ブランチへの push。ワークフロー（手順と環境）を1つ持つ
   ・POST /api/runs/{番号}/approve：承認者による承認
      └ push した本人が自分で承認できる（層3の欠陥）
   ・DELETE /api/runs/{番号}・DELETE /api/branches/{名前}：記録とブランチの整理
      └ 実行記録を消すと、監査記録も一緒に消える（層4の欠陥）
   ・GET /api/runs・GET /api/audit：実行記録と監査記録の閲覧
   │
   ├─ runner.py（模擬ジョブの実行器。シェルも外部通信も使わない）
   │     └ 環境を見ずに、すべての秘密情報を渡す（層1の欠陥）
   │     └ 環境の「使えるブランチ」の規則を確かめない（層2の欠陥）
   │ (storage / internal: true)
   ▼
[PostgreSQL（lab_ci）ホストへ公開しない]
```

架空データ：

| 種類 | 値（すべて教材用のダミー） |
|---|---|
| 開発者 `dev-a` | トークン `lab-dev-a-demo-token`。push と、実行記録・ブランチの削除ができる |
| 開発者 `dev-b` | トークン `lab-dev-b-demo-token`。`dev-a` と同じ操作に加えて、`release` 環境の承認者でもある |
| 承認者 `reviewer-c` | トークン `lab-reviewer-demo-token`。`release` 環境の承認だけができる |
| 監査担当 `auditor-d` | トークン `lab-auditor-demo-token`。監査記録を読む。push や承認はできない |
| 環境 `release` | 使えるブランチは `main` と `release/*`。承認者は `dev-b` と `reviewer-c`。秘密情報は `DEMO_PUBLISH_TOKEN`・`DEMO_SIGNING_KEY` |
| 環境 `staging` | 使えるのは保護されたブランチだけ（`main`）。承認は要らない。秘密情報は `DEMO_STAGING_DEPLOY_TOKEN` |
| ジョブの手順 | `test`（秘密情報なしで成功する）と `publish`（公開のまね。秘密情報が無いと失敗する）の2種類だけ |

環境の規則は表 `environments` の `branch_rule` に入っています。`selected` は `branch_patterns` のどれかに合うブランチ、`protected` は表 `branches` で `protected` が真のブランチ、`none` は規則をまだ決めていないという意味です。

**模擬の簡略化**：`main` への push は、レビューを経て取り込まれたものとして扱います。`release/…` のブランチは、開発者ならだれでも作れます。

## 公式発表の事実と教材用に創作した実装の境界

**Redis は、秘密情報の範囲が広すぎたことや承認の不足が原因だったとは発表していません。** 次の4つの層は、公表された構造と、第三者の調査・一般の技術基準から教材として立てたもので、Redis の再発防止策でもありません。

| 公表資料で確認できる事実 | 教材用に創作した実装（実システムの推定・特定ではありません） |
|---|---|
| **層1（秘密情報の範囲）**：Redis は、悪性のワークフローがジョブの出力に認証情報を出し、一部のリポジトリではファイルにも書いたと説明しています。StepSecurity は、公開リポジトリに追加されたジョブについて「The repo job names no environment, so it gets the repository's secrets and any organization secrets shared with it.」と述べています | 環境ごとに置いた秘密情報まで、環境を指定しないジョブへすべて渡す実装は**創作**です。GitHub Actions の実際の動きとも違います（環境の秘密情報は、その環境を指定したジョブにだけ渡ります）。内部のリポジトリで秘密情報がどこに置かれていたかは公表されていません |
| **層2（環境の使えるブランチ）**：StepSecurity は「An environment protects a secret only if it limits which branches can use it, or needs a reviewer the attacker doesn't control.」と述べ、ブランチの規則があった環境は攻撃者のジョブから使えなかったと説明しています | 規則が決めてあるのに実行器が確かめないという欠陥は**創作**です。調査の内容は、規則を決めていなかった環境があったというもので、製品が規則を無視したという話ではありません |
| **層3（本人以外の承認）**：Redis は、3つの公開リポジトリのワークフローについて「GitHub held them for approval and none were approved.」と発表しています。StepSecurity は、ある環境で承認者が侵害されたアカウントだけで、自己承認も許されていたと指摘しています（その環境は、ブランチの規則で守られていました） | 承認の画面・承認者の名前・自己承認の実装は創作です。GitHub のどの機能が実行を承認待ちにしたかは公表されていません。**自己承認が実際に悪用されたという発表はありません** |
| **層4（消しても残る監査記録）**：StepSecurity は、公開リポジトリの実行記録の番号から「runs #1 to #4 existed and were deleted.」と述べています。Redis は、削除された実行について GitHub の監査記録を確かめ、渡った認証情報の特定にも監査ログを使ったと説明しています | 監査記録が実行記録と一緒に消える実装は**創作**です。Redis の件では監査記録が残っていて、調査に使われています。だれが実行記録を消したかは公表されていません |

## 必要環境

- **OS / シェル**：macOS / Linux（Windows の場合は WSL2）
- **Docker / Docker Compose v2**：Docker Engine 28.0.0 以降を推奨（`docker version --format '{{.Server.Version}}'` で確認）
- **コマンド**：`bash`、`python3`
- **ポート変更**：環境変数 `LAB_PORT`（既定 `57460`）で変更できます（`.env` ではなくシェル環境変数で Compose とスクリプトの双方に渡してください）。トークンを変える場合も `LAB_DEV_A_TOKEN`・`LAB_DEV_B_TOKEN`・`LAB_REVIEWER_TOKEN`・`LAB_AUDITOR_TOKEN` を同じように渡します（4つは別々の値にしてください）。

## 演習の手順

### 1. 脆弱構成を起動して再現する

```bash
docker compose up -d --build
./scripts/reproduce.sh
```

`reproduce.sh` は次の4点を確かめます。続けて何度でも実行できます。

1. 新しく作った一時ブランチの、環境を指定しないジョブに、承認なしで全環境の秘密情報の名前が渡ること。
2. 保護されたブランチだけが使えるはずの `staging` の秘密情報が、一時ブランチのジョブに渡ること。
3. `release` の実行を push した `dev-b` が、自分で承認して秘密情報を受け取れること。
4. 実行記録とブランチを消すと、そのジョブに何が渡ったかの監査記録も消えること。

### 2. 4つの観点を修正する

1. **層1 秘密情報の範囲**：ジョブに渡すのは、そのジョブが指定した環境の秘密情報だけにすること。環境を指定しないジョブには、どのブランチでも1つも渡さないこと。
2. **層2 環境の使えるブランチ**：環境の `branch_rule` に合わないブランチのジョブには、その環境の秘密情報を渡さないこと。別の人が承認していても同じです。規則をまだ決めていない環境（`none`）は、だれにでも使える環境ではなく、だれも使えない環境として扱うことを目指してください。
3. **層3 本人以外の承認**：承認者の一覧に入っていても、push した本人は自分の実行を承認できないこと。別の承認者なら、今までどおり承認できること。
4. **層4 消しても残る監査記録**：実行記録やブランチを消しても、その実行の監査記録（だれが push し、だれが承認し、どの秘密情報の名前が渡ったか）が、同じ `run_id` で読めること。実行記録をだれが消したかも監査記録に残ること。アプリの DB ロール `ci_app` から監査記録を書き換えたり消したりできない形を目指してください。

どの観点でも、次の動きは変えないでください。

- API の経路と応答の形、4人の役割ごとにできること。
- 環境を指定しない `test` のジョブが、どのブランチでも承認なしで成功すること。
- `release` の実行が、本人以外の承認の後に、`release` の秘密情報を受け取って成功すること。`main` の `staging` のジョブが、承認なしで成功すること。
- 開発者が実行記録とブランチを削除できること（削除を禁止する直し方は、この演習では対象外です）。
- 表と列の名前、`release` と `staging` の規則、環境変数の名前。

秘密情報の名前を応答や記録から隠すだけでは、修正になりません。ジョブに渡さないことが必要です。

### 3. 基本仕様チェックで確かめる

修正したら、作り直してから基本仕様チェックを実行します。

```bash
docker compose down -v
docker compose up -d --build
./scripts/verify_basic.sh
```

`verify_basic.sh` は、外部からの HTTP だけで次の2点を確かめます。

- **正常系**：秘密情報の要らないテスト、別の人が承認した公開、`main` からの `staging` への配置、監査記録の閲覧が、今までどおり動くこと。
- **代表的な防御の欠如が無いこと**：環境を指定しない未承認のジョブに、秘密情報の名前が1つも渡らず、秘密情報の要る `publish` の手順も成功しないこと。

修正前の `main` では名前が渡るため失敗します。成功すると、最後に会員ページの案内を表示します。4つの観点を層ごとに確かめる多層の検証と多層修正の差分は、[Jusnity 会員ページ](https://jusnity.shian.space/login/)へ順次収録予定です（先行収録済みの実事例データは利用可能）。

### 4. 停止・後片付け

演習を終えたら、必ずコンテナとボリュームを削除してください。

```bash
docker compose down -v
```

## 関連リンク（Jusnity）

- 解説記事：[ワークフローの秘密情報の範囲｜Docker公開ラボ（Jusnity）](https://jusnity.shian.space/blog/workflow-secret-scope-lab-redis/)
- 実践演習の例題：[Jusnity の例題一覧](https://jusnity.shian.space/drills/)
- 法人研修・相談：[お問い合わせ（初回相談・見積もり無料）](https://jusnity.shian.space/contact/)

## ライセンス

[MIT License](LICENSE)（Copyright (c) 2026 株式会社志庵）

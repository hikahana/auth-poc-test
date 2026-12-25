# NUTMEG 共通認証基盤（Keycloak）

「NUTMEG 共通認証基盤 仕様書（MVP）版 0.2」の実装。実行委員が Google アカウントでログインできる OIDC の IdP を、
Keycloak 26.8.2 + PostgreSQL 17 で提供する。設定は Terraform（`keycloak/keycloak` provider 5.10.0）で管理する。

realm は `nutfes` の 1 つだけ。各プロダクトの画面（管理画面・ユーザー画面）は、この realm の client として登録する。
1 人の Google アカウントは 1 つの Keycloak アカウント（1 つの `sub`）になり、どの画面から入っても同じ人として扱われる。
画面は既定で実行委員（`….nutfes@gmail.com`）だけが入れる。`staff_only = false` にした画面には、一般ユーザー（参加団体など）も
Google か、メールアドレスとパスワードで入れる（[一般ユーザー](#一般ユーザー参加団体など)）。

リポジトリ直下の Go の実装（Firebase 版 PoC）とは独立している。名簿のルール（`….nutfes@gmail.com` だけを通す）は PoC と同じ。

```
keycloak/
├── compose.yaml          Keycloak + PostgreSQL（1 台構成）
├── compose.https.yaml    本番用の追加分: Caddy で HTTPS
├── caddy/Caddyfile
├── Dockerfile            Keycloak に extensions/ と keycloak-restrict-client-auth を組み込んでビルド
├── extensions/           Keycloak の拡張（Java）
│   ├── email/            AUTH-2: アドレスの判定（初回ログイン・登録・パスワードの画面）
│   └── logout/           AUTH-4: 無効化したらセッションを破棄（イベントリスナー）
├── themes/nutfes/login/  ログインのテーマ（エラー画面・ログイン画面・登録画面に、NUTMEG の名前とプロダクトへ戻るリンクを出す）
├── terraform/            realm nutfes と master（main.tf）。中身は modules/
│   ├── modules/realm/    realm・Google・認証フロー・クライアント・client scope・セッションの長さ・
│   │                     実行委員だけの画面の制限（access.tf）
│   └── modules/master/   master realm: 管理者・Terraform 用のクライアント・ブルートフォース対策
├── examples/gm2-mock/    GM2 がつなぐ形（B案）をローカルで確かめる Rails アプリ
├── scripts/
│   ├── terraform.sh      Terraform を Docker で実行する（インストール不要）
│   ├── retire-bootstrap-admin.py  初回起動で作られた一時的な管理者を消す
│   ├── disable-users.py  入学年度・登録日でアカウントをまとめて無効化する
│   └── backup.sh         PostgreSQL のバックアップ
├── docs/production-runbook.md  本番の手順書（立ち上げから運用まで）
└── test/                 E2E（偽の Google を立てて、ログインを通しで確かめる）
```

## 要件と実装

| ID | 実装 | E2E で確かめていること |
|---|---|---|
| AUTH-1 | 実行委員だけの画面は、ブラウザのフローを「既存のセッション」か「Google へ直接リダイレクト」だけにした（`nutfes-browser`）。パスワードの画面はない。一般ユーザーも入れる画面にはパスワードの欄があるが、実行委員のアドレスはそこから入れず、パスワードの再設定もできない（`nutfes-staff-google-only`） | 実行委員だけの画面は、ログインを押すと Keycloak の画面を出さずに Google へ行く。パスワードでのトークン取得は拒否される。一般の画面で、管理者がパスワードを設定した実行委員も「Google でログイン」へ戻され、再設定のメールは届かない |
| AUTH-2 | 独自の Authenticator `nutfes-email-policy` を、初回ログインのフローの先頭と、2 回目以降のログインのフロー（post broker login）に置いた。`email_verified` が true であること。実行委員だけの画面では、アドレスが正規表現に合う人にしかアカウントを作らない。アカウントのある人が実行委員だけの画面に入れるかは、keycloak-restrict-client-auth が判定する（下の「一般ユーザー」） | 実行委員だけの画面で、`taro@gmail.com`、`….nutfes@gmail.com.example.com`、未確認のアドレスが 403 と「このメールアドレスではログインできません」で拒否され（どのアドレスなら入れるかは画面に出さない）、Keycloak にアカウントが作られない。一般の画面で入った人も、実行委員だけの画面には SSO でも新しいログインでも入れない |
| AUTH-3 | 初回ログインのフローは「アドレスの判定 → アカウントを作成」だけ。プロフィールの確認画面は挟まない。姓・名を任意にし、プロフィールの入力を求める必須アクション（`VERIFY_PROFILE`）を切った | 初回ログインで何も聞かれずにアカウントができ、Google と紐付く |
| AUTH-4 | 独自のイベントリスナー `nutfes-disabled-user-logout`。管理画面でユーザーを無効化した、その更新の中で、管理画面の「サインアウト」と同じ処理をする（それまでのトークンの失効、各セッションの終了と、プロダクトへの Back-Channel Logout、オフラインセッションの削除） | 無効化した瞬間にセッションが 0 になる。Back-Channel Logout が届く。リフレッシュ・userinfo・introspection・新しいログインがすべて拒否される。アカウントは作り直されない |
| AUTH-5 | クライアントの client scope を `basic`（sub）・`email`（email, email_verified）・`profile`（name）だけにした。`roles` を外し、`full_scope_allowed = false` | ID トークンの `iss`・`aud`・`sub`（Keycloak のユーザー ID）・`email`・`email_verified`・`name`。ID トークンにもアクセストークンにも `realm_access`・`resource_access`・`groups`・`roles` がない |
| AUTH-6 | `terraform/clients.tf`。Authorization Code + PKCE（S256）だけを有効にし、redirect URI は完全一致で登録する。ワイルドカードは Terraform が拒否する | public クライアントが secret なしで通る。PKCE なし・`code_verifier` なし・secret なし・redirect URI の不一致が拒否される。ワイルドカードの URI は `plan` で拒否される |
| AUTH-7 | 各クライアントに post logout redirect URI を登録する | `end_session_endpoint` で登録済みの URI に戻り、セッションが消える。登録していない URI は拒否される |
| AUTH-8 | SSO セッションを操作がなければ 1 日・最長 1 日、アクセストークンを 5 分にした（Terraform の変数 `sso_session_idle_timeout`・`sso_session_max_lifespan`・`access_token_lifespan`） | realm の設定値。アクセストークンが 5 分、refresh token が 1 日で発行され、更新できる |
| 1 人 1 アカウント | realm は 1 つ。画面ごとの client はすべてこの realm に置く | ある client でログインした同じブラウザは、別の client に Google を通らずに入れる。どちらも同じ `sub` と同じ Keycloak セッション（`sid`）で、そのアドレスのアカウントは 1 つ。無効化するとどの client も更新できなくなる |

**画面（テーマ `nutfes`）**: 実行委員だけの画面ではログインが Google へ直接行くので、Keycloak の画面が見えるのは、
拒否されたとき・無効化されているときのエラー画面だけ。この画面に「NUTMEG 共通認証基盤」の名前と、NUTMEG が運営する
共通のログインであることを出す。クライアントに `home_url` を登録すると、「<クライアント名> に戻る」ボタンが出る（Keycloak の base URL）。
どのアドレスなら入れるかは、ここでも出さない（AUTH-2）。一般ユーザーも入れる画面では、ログイン画面（`login.ftl`）・登録画面
（`register.ftl`）・Google をつなぐ前の確認画面（`login-idp-link-confirm.ftl`）も同じテーマにした。

`profile` の scope は、`name` のほかに OIDC 標準の `preferred_username`・`given_name`・`family_name` も載せる。
役職・所属・role ではないので、そのままにしている。

## 仕様書の「未確認」「前提」について分かったこと

- **AUTH-2 の実装方法**: 独自の Authenticator が必要だった。標準の認証フローには、Google から受け取ったメールアドレスを
  正規表現で判定する部品がない。Identity Provider 側の「必須クレームの検証」は 1 つのクレームしか見られず、
  `email` と `email_verified` を同時には判定できない。Keycloak 26.8.2 の Google プロバイダは汎用の OIDC プロバイダの処理を
  そのまま使い、`email_verified` を受け取ったデータに入れているので、Authenticator からはそれを読んでいる
- **AUTH-2 の正規表現**: 既定は PoC（`internal/whitelist.Eligible`）と同じで、`@gmail.com` の前が `.nutfes` で終わる
  アドレスをすべて通す（`^[^@\s]+\.nutfes@gmail\.com$`、大文字・小文字は区別しない）。入学年度の 2 桁を必須にするなら、
  Terraform の `email_pattern` を `^\d{2}\.[^@\s]+\.nutfes@gmail\.com$` にする。2 回目以降のログインでも判定するので、
  厳しくすると既存のアカウントにも効く
- **AUTH-4**: Keycloak は、ユーザーを無効化しても新しいログインとトークンの更新を拒否するだけで、セッションは期限まで残る
  （26.8.2 のソースで確認）。そのため拡張で破棄している
- **Terraform provider**: Keycloak プロジェクトが管理している（旧 `mrparkers/keycloak`。登録名は `keycloak/keycloak`）。
  realm・Google・認証フロー・execution の設定・クライアント・client scope・ユーザープロファイル・イベントの設定まで扱えた。
  E2E では、`apply` の直後の `plan` に差分が出ないことも確かめている
- **AUTH-3（初回ログインで自動作成）**: この前提のまま実装した
- **バックアップ（DB を戻せば鍵も戻る）**: 署名鍵は DB（`component_config`）にあり、`pg_dump` に含まれることまでは確かめた。
  別の環境にリストアして同じ鍵になるかは、まだ試していない
- **プロダクトがどう無効化を知るか**: Keycloak からは Back-Channel Logout で通知できる。プロダクトが受け口の URL を
  `backchannel_logout_url` に登録すれば、無効化した瞬間に届く（E2E で確認）。登録しないプロダクトは、トークンの更新の失敗で知る
- **Google でログインするとアカウントができるタイミング**: Keycloak は、Google から戻った直後の初回ログインのフロー
  （「Create User If Unique」）でアカウントを作る。keycloak-restrict-client-auth が判定するのはログインの最後（必須アクション）で、
  アカウントができたあと。それだけだと、拒否された人のアカウントが残る。そのため、初回ログインのフローの先頭の
  `nutfes-email-policy` が、どの画面から来たかを見て、作る前に拒否している。登録フォームも、作る前に同じ判定をする

## 未決事項の扱い（決まったら変えるところ）

| 未決事項 | 今の扱い | 決まったら |
|---|---|---|
| ドメイン（issuer） | `.env` の `KC_HOSTNAME`。issuer は `<KC_HOSTNAME>/realms/nutfes` | 最初のプロダクトを接続する前に確定させる。後から変えると全プロダクトの設定が壊れる |
| Terraform の state | ローカル（`terraform/terraform.tfstate`、git 管理外） | `versions.tf` に backend を書き、`terraform init -migrate-state` |
| 管理者のアカウント | Terraform の `admins`（master realm のパスワードと TOTP のユーザー）。Google でのログインにするかは未決 | 決まったら master realm に Identity Provider を足す |
| 最初に接続するプロダクト | `terraform.tfvars.example` に例だけ | `terraform.tfvars` の `clients` に追加する |
| 一般ユーザー（参加団体など） | 画面ごとに `staff_only` で決める（既定は実行委員だけ）。実行委員かどうかはアドレスで決め、Google でログインするたびにグループ「実行委員」に入れる | HR の名簿が来たら、グループ「実行委員」を名簿で決める（アドレスでの自動参加をやめる）。GM2 のユーザー画面を `staff_only = false` にするのは GM2 側の対応と一緒に |
| 冗長化 | しない。1 台（Keycloak 1 つ + PostgreSQL 1 つ）。止まったら復旧するまでログインできない（ログイン済みの人はプロダクトのセッションが続く間は使える） | [#8](https://github.com/hikahana/auth-poc-test/issues/8)。下の「冗長化するとき」 |

## ローカルで動かす

Docker（Compose v2.24 以降）と Python 3 があればよい。Terraform も Docker で動かす。

```bash
cd keycloak
cp .env.example .env    # POSTGRES_PASSWORD などを openssl rand -base64 32 で埋める
docker compose up -d --build --wait
```

http://localhost:8080/admin/ に `.env` の `KC_BOOTSTRAP_ADMIN_USERNAME` / `KC_BOOTSTRAP_ADMIN_PASSWORD` でログインできる。

Google の OAuth クライアントを用意し（次節）、Terraform を適用する。

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # public_url, google_client_id, clients を書く
export TF_VAR_keycloak_admin_client_secret=...   # .env の KC_BOOTSTRAP_ADMIN_CLIENT_SECRET
export TF_VAR_google_client_secret=...
export TF_VAR_client_secrets='{"group-manager":"...","finansu":"..."}'   # confidential のクライアントごとに 32 文字以上
scripts/terraform.sh init
scripts/terraform.sh plan
scripts/terraform.sh apply
```

出力の `issuer` をプロダクトに渡し、`google_redirect_uri` を Google に登録する。

## Google Cloud の設定

1. Google Cloud コンソール > API とサービス > 認証情報 で、OAuth クライアント ID（ウェブ アプリケーション）を作る
2. 「承認済みのリダイレクト URI」に Terraform の出力 `google_redirect_uri`（`<issuer>/broker/google/endpoint`）を登録する
3. クライアント ID を `terraform.tfvars` の `google_client_id` に、シークレットを `TF_VAR_google_client_secret` に入れる
4. OAuth 同意画面は「外部」。個人の Gmail で使うため、公開ステータスを「本番」にしないと、テストユーザー以外はログインできない

`hd`（ドメイン）での絞り込みは、個人の gmail.com アカウントには使えない。アドレスの判定は AUTH-2 の拡張が行う。

## 本番（HTTPS）

本番を立てる手順は、順番どおりに [docs/production-runbook.md](docs/production-runbook.md) にまとめてある。この節は各部分の説明。

オンプレのサーバで、Caddy を前に置いて HTTPS で公開する。サーバに既存のリバースプロキシがあれば、それを使って
`caddy/Caddyfile` と同じこと（`X-Forwarded-*` を付ける、公開するパスを絞る）をすればよい。

```bash
# .env: KC_HOSTNAME=https://<ドメイン>  AUTH_DOMAIN=<ドメイン>  ADMIN_ALLOWED_CIDRS="<管理者のネットワーク>"
docker compose -f compose.yaml -f compose.https.yaml up -d --build --wait
```

- 公開するのは `/realms/nutfes/*` と `/resources/*` だけ（使う realm を名前で許可し、それ以外の realm や、`master;x`・`nutfes/../master` のような書き方は 404）。管理画面と管理 API（`/admin/*`）、管理者がログインする master realm
  （`/realms/master/*`）は `ADMIN_ALLOWED_CIDRS` からだけ開ける（それ以外には 404）。master realm を公開すると、
  管理者のパスワードを外から試せてしまうため。同じサーバ上から開く場合、Docker を経由するので送信元は Docker のゲートウェイのアドレス（多くは `172.16.0.0/12` の中）になる
- 証明書は、既定では Let's Encrypt から取る（ドメインの 80/443 がインターネットから届く必要がある）。届かない場合は、
  `Caddyfile` の先頭のコメントのとおり証明書を置く
- Keycloak のポートはサーバ内（`127.0.0.1:8080`）にだけ開く。Terraform はサーバ上からこれを使う（`keycloak_url` の既定値）
- Keycloak を上げるときは、`Dockerfile` の `KEYCLOAK_VERSION` と `extensions/pom.xml` の `keycloak.version` を揃えて変え、
  E2E を通してから入れる。拡張は Keycloak の内部 API を使っているため

### 管理者

初回起動で作られる管理者（master realm のユーザー `admin` とクライアント `terraform`）は一時的なもので、管理画面に警告が出る。
恒久的なものは Terraform（`terraform/modules/master`）で作る。運用を始める前に、1 回だけ次の手順を行う。

1. `terraform.tfvars` の `admins` に管理者を書き、次の 2 つを `TF_VAR_*` で渡して、一時的なクライアントで `apply` する
   - `TF_VAR_terraform_client_secret`: Terraform 用の恒久的なクライアント `nutmeg-terraform` のシークレット（32 文字以上）
   - `TF_VAR_admin_initial_passwords`: 管理者ごとの初回パスワード（12 文字以上）

   ```bash
   export TF_VAR_terraform_client_secret=$(openssl rand -hex 32)
   export TF_VAR_admin_initial_passwords='{"yamada":"..."}'
   scripts/terraform.sh apply
   ```
2. Terraform を恒久的なクライアントに切り替え、`plan` に差分がないことを確かめる

   ```bash
   export TF_VAR_keycloak_admin_client_id=nutmeg-terraform
   export TF_VAR_keycloak_admin_client_secret=$TF_VAR_terraform_client_secret
   scripts/terraform.sh plan
   ```
3. 一時的な管理者とクライアントを消す。引数なしで消すものを表示し、`--yes` で消す

   ```bash
   python3 -I scripts/retire-bootstrap-admin.py
   python3 -I scripts/retire-bootstrap-admin.py --yes
   ```

   恒久的な管理者がいないとき、または一時的なクライアントで実行したときは、何も消さずに止まる。

管理者は、初回ログインでパスワードを変え、認証アプリ（TOTP）を登録する。管理者の追加と削除は `admins` を変える PR で行う。
`TF_VAR_admin_initial_passwords` が要るのは、管理者を追加する `apply` だけ（そのとき追加する人の分だけ）。ふだんの `apply` では渡さない。
渡しても、すでにいる管理者のパスワードは変わらない。パスワードは state に入らない。
パスワードを忘れた人や TOTP の端末をなくした人は、ほかの管理者が管理画面（Users → Credentials）で一時パスワードを設定するか、
OTP を削除する。
master realm の設定も Terraform で決める。

| 設定 | 値 |
|---|---|
| ブルートフォース対策 | 5 回間違えるとロックする。ロックは 1 分から始まり、最長 15 分。ほかの管理者が解除できる |
| ログインが続く時間 | 操作がなければ 30 分、最長 10 時間（`admin_session_idle_timeout`・`admin_session_max_lifespan`） |
| パスワードの条件 | 12 文字以上、ユーザー名・メールアドレスと違う、直近 3 回と違う |
| 記録 | 管理画面へのログインと、管理者・Terraform の変更（90 日） |

`nutmeg-terraform` のシークレットは、state に残らない（書き込み専用）。シークレットを変えるときは、新しい値を
`TF_VAR_terraform_client_secret` に入れて、古い値で `apply` する。そのあと `TF_VAR_keycloak_admin_client_secret` を新しい値に変える。

### 冗長化するとき

今は 1 台で、守っているのはバックアップ（DB を戻せば元に戻る）だけ。冗長化するなら、次の順で足す。

1. **PostgreSQL**: 管理された DB か、ストリーミングレプリケーションで 2 台にする。`KC_DB_URL` を向け先にするだけで、Keycloak の側は変わらない
2. **Keycloak**: 同じ DB を見る Keycloak を 2 台以上にし、前にロードバランサを置く。Keycloak 26 は、同じ DB を見るもの同士が
   自動でクラスタになる（セッションは Infinispan で共有。台どうしが 7800 番で通信できる必要がある）。`KC_HOSTNAME` は全台同じにする
3. **サーバ**: 上の 2 つを別のマシンに分けて、はじめてマシンの故障に耐えられる

1 台のサーバの中で Keycloak を 2 つ並べても、Keycloak の再起動中に止まらないだけで、マシンの故障には効かない。
どこまでやるかは、サーバを何台用意できるか（インフラの担当との相談）で決まる。このリポジトリで用意するのは
compose・Caddyfile の設定と、その形での E2E まで。

### バックアップ

```bash
scripts/backup.sh    # backups/keycloak-<日時>.dump。新しい 14 個を残す（KEEP で変更）
```

cron で毎日実行し、`backups/` を別のマシンに置く（例はスクリプトの先頭）。リストアの手順もスクリプトの先頭にある。
ダンプには署名鍵も入るので、`backups/` の扱いは秘密鍵と同じにする。Keycloak の起動直後（DB のマイグレーション中）は
失敗することがあり、そのときは終了コードが 0 以外になり、ファイルは残らない。

## 運用

### 設定の変更

realm・Google・認証フロー・クライアント・client scope は Terraform のコードの PR だけで変える。管理画面から変えると、
コードとずれる（`plan` に差分が出る）。ユーザー（アカウント）は Terraform で管理せず、管理画面で扱う。

client secret はコードにもファイルにも書かず、`TF_VAR_*` で渡す。プロダクトの client secret は書き込み専用の属性で渡すので
state に残らない（変えると `apply` で更新される）。Google の client secret は provider の都合で state に入る。

### プロダクトを追加する

`terraform.tfvars` の `clients` に、画面ごとに 1 つ足す（管理画面とユーザー画面は別の client にする）。
サーバを持つプロダクトは `confidential`（`TF_VAR_client_secrets` にも追加）、ブラウザだけで動くものは `public`（`web_origins` も書く）。
redirect URI は本番・ステージングなど、使うものをすべて完全な形で書く。一般ユーザーも入れる画面は `staff_only = false` にする
（メールを送るので `smtp` が要る）。

### アカウントを無効化する

管理画面 > `nutfes` realm > ユーザー > 対象のユーザー > 「有効」を切る。その場で全セッションが消え、
Back-Channel Logout を登録したプロダクトに通知が行く。

**削除はしない。** 削除すると、次に Google でログインしたときにアカウントが作り直される（PoC と同じ理由）。
`….nutfes@gmail.com` は誰でも作れるので、初回ログインで作られたアカウントに心当たりのない人がいたら無効化する
（管理画面のユーザー一覧に、作成日時と一緒に出る）。

**まとめて無効化する**（入学年度・登録日）: `scripts/disable-users.py`。引数だけだと対象を表示するだけで、`--yes` で無効化する。
1 人ずつ管理 API で無効化するので、管理画面で切ったときと同じく、全プロダクトのセッションがその場で消える。
対象はグループ「実行委員」の人だけで、一般ユーザーは、アドレスが `22.` で始まっていても対象にならない。

```bash
export TF_VAR_keycloak_admin_client_secret=...      # nutmeg-terraform のシークレット
python3 -I scripts/disable-users.py --year 22                            # アドレスが 22. で始まる人を表示
python3 -I scripts/disable-users.py --year 22 --yes                      # 無効化する
python3 -I scripts/disable-users.py --registered-before 2026-04-01 --yes # この日より前（JST）に登録された人
```

`--year` と `--registered-before` を両方付けると、両方に当てはまる人だけになる。入学年度の 2 桁がないアドレスは `--year` に当てはまらない。

## 一般ユーザー（参加団体など）

画面（client）ごとに、`terraform.tfvars` の `clients` で `staff_only` を決める。

| | 実行委員だけの画面（`staff_only = true`、既定） | 一般ユーザーも入れる画面（`staff_only = false`） |
|---|---|---|
| ログイン | Keycloak の画面を出さずに Google へ | ログイン画面: 「Google でログイン」か、メールアドレスとパスワード。プロダクトが `kc_idp_hint=google` を付ければ Google へ直接 |
| 入れる人 | グループ「実行委員」の人だけ | だれでも（Google が確認したアドレスか、登録したアドレス） |
| アカウントができる人 | 実行委員のアドレスの人だけ（ほかの人は作る前に拒否） | だれでも。登録もできる |

- **実行委員**: `….nutfes@gmail.com`（`email_pattern`）の Google アカウント。Google でログインするたびにグループ「実行委員」に入る。
  実行委員だけの画面は、そのグループが持つ `restricted-access` ロールで守る（[keycloak-restrict-client-auth](https://github.com/sventorben/keycloak-restrict-client-auth)、
  `terraform/modules/realm/access.tf`）。判定はログインの最後と、トークンを発行するたび（リフレッシュも）に行うので、
  グループから外すと次のリフレッシュで拒否される。ただし今はアドレスで入るので、次に Google でログインするとまた入る。締め出すには無効化する。
  実行委員はパスワードでは入れない（一般の画面のパスワードの欄からも、パスワードの再設定からも）
- **登録**: メールアドレスだけを入れる → 確認のメールが届く → リンクを開くとパスワードを決める画面になり、そのままログインする
  （Keycloak 26.8.2 は、メールアドレスの確認を有効にすると、パスワードを確認のあとに決める）。実行委員だけの画面からは登録できず、
  実行委員のアドレスでも登録できない（`nutfes-registration-policy`）。ユーザー名はメールアドレス
  - 確認しなかった登録は、未確認のアカウントとして残る。本人があとから登録しようとすると「既に存在する」と出るので、
    「パスワードをお忘れですか？」か Google で入る
- **登録した人が Google でログインしたとき**: 同じアドレスのアカウントがあると、確認の画面を出し、そのアドレスにメールを送る。
  リンクを開いてはじめて Google がつながる。自動ではつながない（他人のアドレスで先に登録しておく乗っ取りを防ぐため）
- **パスワード**: 12 文字以上で、メールアドレスと違うこと（`password_policy`）。10 回間違えると一時的にロックする（1 分から最長 15 分）。
  忘れたら「パスワードをお忘れですか？」からメールで再設定する
- **メール**: 登録・Google のつなぎ込み・パスワードの再設定でメールを送るので、`staff_only = false` の画面があるときは
  `smtp` が要る（ないと `plan` で止まる）。本番は GM2 と同じく Gmail のアプリパスワード（[手順書](docs/production-runbook.md)）
- **プロダクト側**: 一般ユーザーも、トークンに入るのは `sub`・`email`・`email_verified`・`name` だけ。実行委員かどうかや役割はトークンにないので、
  プロダクトが自分で決める（GM2 なら既存のユーザーと、確認済みのメールアドレスで紐付ける）

## プロダクト側でやること（仕様書 §6）

- issuer は全画面で同じ（`<KC_HOSTNAME>/realms/nutfes`）。client は画面ごとに別
- Discovery（`<issuer>/.well-known/openid-configuration`）からエンドポイントを取る
- Authorization Code + PKCE（S256）でログインする。`scope` は `openid`（`email`・`profile` を付けてもよい）
- ID トークンの署名・`iss`・`aud`・`exp` を検証する
- ローカルのユーザーとは `iss` と `sub` の組で紐付ける。メールアドレスはキーにしない。管理画面とユーザー画面で同じ人は同じ行になる
- **セッションは Keycloak に従わせる（AUTH-8）**: トークンはサーバ側に持ち、プロダクトのセッションには独自の期限を付けない。
  アクセストークンが切れたら refresh token で更新し、`invalid_grant` で拒否されたらセッションを終える。Keycloak に届かないだけなら終えない
- ログインのあとは、ログインを求めたページに戻す。戻り先はアプリの中のパスに限る
- 形の例は [examples/gm2-mock](examples/gm2-mock/README.md)
- 役職・権限は HR から受け取る。このトークンには入っていない
- ログアウトは `end_session_endpoint` に `id_token_hint` と、登録した `post_logout_redirect_uri` を付けて飛ばす
- 無効化をすぐ知りたいプロダクトは、Back-Channel Logout の受け口を作り、`backchannel_logout_url` に登録する
  （`logout_token` という JWT が POST される。署名を検証し、`sub` のユーザーのセッションを消す）。
  無効化した人をプロダクトで削除しない（例: Group Manager の `User` を消すと `user_detail`・`groups`・`memos` も消える）

トークンの有効期限は AUTH-8 のとおり（アクセストークン 5 分、SSO セッションは操作がなければ 1 日、最長 1 日）。

## テスト

```bash
# 拡張のユニットテスト（イメージのビルドでも毎回実行される）
docker build --target extensions .

# E2E: 独立したスタック（:18080、新しい DB）を立て、Terraform を適用して、上の表の項目を確かめる
test/e2e.sh          # 終わってもスタックを残す（http://localhost:18080 で中を見られる）
test/e2e.sh --down   # 終わったら消す
```

E2E では、Google の代わりに同じ Keycloak の中に `mock-google` という realm を作り、Terraform の `mock_upstream` で
`nutfes` の `google` の Identity Provider をそこに向ける（`keycloak_url` が localhost でないと Terraform が拒否する）。

E2E の Google 側の人として、許可されるアドレス・`.nutfes` でないアドレス・紛らわしいアドレス・未確認のアドレスを用意している。
クライアントは、実行委員だけの画面 2 つと、一般ユーザーも入れる画面 1 つ（`e2e-general`）。Keycloak が送るメールは
Mailpit（`test/compose.e2e.yaml`）が受け、E2E はそこから確認のリンクを開く（登録・Google のつなぎ込み・パスワードの再設定）。

GM2 がつなぐ形（1 人 1 ユーザー、B案のセッション、戻り先）は [examples/gm2-mock](examples/gm2-mock/README.md) で確かめる。
`examples/gm2-mock/test.sh` が偽の Google で自動で確かめる。同じ振る舞い（1 人 1 アカウント、実行委員以外の拒否、無効化、ログアウト）は
`dev-up.sh` の環境で本物の Google でも確かめ、すべて合格した（2026-12-09。手順と結果は gm2-mock の README）。

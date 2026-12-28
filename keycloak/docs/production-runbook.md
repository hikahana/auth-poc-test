# 本番の手順書（NUTMEG 共通認証基盤）

本番のサーバに NUTMEG 共通認証基盤を立て、最初のプロダクトをつなぎ、運用するまでの手順。
上から順に 1 回ずつ行う。設定の意味や理由は [README](../README.md) にある。ここでは「何を・どの順で」だけを書く。

コマンドはすべて、サーバ上の `keycloak/` で実行する。

## 0. 先に決めること

後から変えると困るものから順に並べた。決まるまで 1. に進まない。

| 決めること | 決めたら書くところ | 後から変えると |
|---|---|---|
| ドメイン（例: `auth.nutmeg.example`）。issuer は `https://<ドメイン>/realms/nutfes` になる | `.env` の `KC_HOSTNAME`・`AUTH_DOMAIN`、`terraform.tfvars` の `public_url` | 全プロダクトの設定と、紐付け（`iss` と `sub`）が壊れる。**最初のプロダクトをつなぐ前に確定させる** |
| サーバ（オンプレの 1 台） | — | DB をバックアップから移せば移れる |
| 管理者が管理画面を開くネットワーク（CIDR） | `.env` の `ADMIN_ALLOWED_CIDRS` | `.env` を変えて Caddy を再起動するだけ |
| 管理者（2 人以上を推奨） | `terraform.tfvars` の `admins` | `admins` を変える PR で足し引きできる |
| Terraform の state の置き場所 | `terraform/versions.tf` の backend | `terraform init -migrate-state` で移せる |
| シークレットの保管場所（パスワードマネージャなど） | — | — |

管理者が 1 人だけだと、その人が TOTP の端末をなくしたときに戻せなくなる。2 人以上にする。

## 1. サーバの準備

- Docker と Compose v2.24 以降、Python 3、git、openssl を入れる
- DNS で、ドメインをサーバのアドレスに向ける
- 外から届くポートは 80 と 443 だけにする。8080（Keycloak）と 5432（PostgreSQL）は外に開けない
  （compose は Keycloak を `127.0.0.1:8080` にだけ出す。PostgreSQL はホストに出さない）
- 証明書を Let's Encrypt から取るなら、80/443 がインターネットから届く必要がある。届かないなら、
  証明書を用意して `caddy/Caddyfile` の先頭のコメントのとおり置く
- サーバにすでにリバースプロキシがあるなら、Caddy の代わりにそれを使い、`caddy/Caddyfile` と同じこと
  （`X-Forwarded-*` を付ける、公開するパスを絞る）を設定する

```bash
git clone https://github.com/hikahana/auth-poc-test.git
cd auth-poc-test/keycloak
```

## 2. `.env` を作る

```bash
cp .env.example .env
chmod 600 .env
```

| 変数 | 値 |
|---|---|
| `POSTGRES_PASSWORD` | `openssl rand -base64 32` |
| `KC_BOOTSTRAP_ADMIN_PASSWORD` | `openssl rand -base64 32`（6. で消す一時的な管理者） |
| `KC_BOOTSTRAP_ADMIN_CLIENT_SECRET` | `openssl rand -hex 32`（6. で消す一時的なクライアント） |
| `KC_HOSTNAME` | `https://<ドメイン>`（末尾の `/` なし） |
| `AUTH_DOMAIN` | `<ドメイン>` |
| `ADMIN_ALLOWED_CIDRS` | 管理者のネットワーク。空白区切りで複数書ける。サーバ上から開くなら Docker のゲートウェイ（多くは `172.16.0.0/12` の中）も足す |

`.env` はリポジトリに入れない（git 管理外）。値はシークレットの保管場所にも控える。

## 3. 起動する

```bash
docker compose -f compose.yaml -f compose.https.yaml up -d --build --wait
```

イメージのビルドで拡張のユニットテストが走る。`--wait` が成功で返れば、Keycloak と Caddy が起動している。

外から（管理者のネットワークではないところから）次を確かめる。

```bash
curl -so /dev/null -w '%{http_code}\n' https://<ドメイン>/admin/            # 404
curl -so /dev/null -w '%{http_code}\n' https://<ドメイン>/realms/master/    # 404
```

証明書のエラーが出るなら、DNS と 80/443 の到達性を見直す（`docker compose logs caddy`）。

## 4. Google の OAuth クライアントを作る

1. Google Cloud コンソール > API とサービス > 認証情報 で、OAuth クライアント ID（ウェブ アプリケーション）を作る
2. 「承認済みのリダイレクト URI」に `https://<ドメイン>/realms/nutfes/broker/google/endpoint` を登録する
   （5. の出力 `google_redirect_uri` と同じ。違っていたら出力のほうに合わせる）
3. OAuth 同意画面は「外部」にし、**公開ステータスを「本番」にする**。「テスト」のままだと、テストユーザー以外はログインできない
4. クライアント ID とシークレットを控える

Google Cloud のプロジェクトのオーナーは、個人ではなく NUTMEG で引き継げるアカウントにする。

## 5. Terraform を適用する（初回）

`terraform.tfvars` を作る（git 管理外）。

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
chmod 600 terraform/terraform.tfvars
```

- `public_url` = `https://<ドメイン>`（`KC_HOSTNAME` と同じ）
- `keycloak_url` は既定の `http://localhost:8080` のまま（サーバ上から直接つなぐ）
- `google_client_id` = 4. のクライアント ID
- `clients` = 最初につなぐプロダクト（8. で詳しく書く。まだなら `{}` でよい）
- `admins` = 0. で決めた管理者

シークレットは `TF_VAR_*` で渡す。シェルの履歴に残らないよう、`read -rs` で入れる。

```bash
read -rs TF_VAR_keycloak_admin_client_secret   # .env の KC_BOOTSTRAP_ADMIN_CLIENT_SECRET
read -rs TF_VAR_google_client_secret
export TF_VAR_keycloak_admin_client_secret TF_VAR_google_client_secret
export TF_VAR_client_secrets='{}'              # 8. で confidential のクライアントごとに足す
export TF_VAR_terraform_client_secret=$(openssl rand -hex 32)   # 恒久的な Terraform 用クライアント。保管場所に控える
export TF_VAR_admin_initial_passwords='{"<管理者のキー>":"<12 文字以上>"}'   # 本人に別経路で伝える

scripts/terraform.sh init
scripts/terraform.sh plan
scripts/terraform.sh apply
```

state はまだローカル（`terraform/terraform.tfstate`）。Google の client secret が入るので、`chmod 600` にし、
共有ドライブに置かない。置き場所が決まったら `versions.tf` に backend を書いて `scripts/terraform.sh init -migrate-state` する。

## 6. 一時的な管理者を消す

初回起動で作られた管理者（`admin`）とクライアント（`terraform`）は一時的なもの。恒久的なものに切り替えて消す。

```bash
export TF_VAR_keycloak_admin_client_id=nutmeg-terraform
export TF_VAR_keycloak_admin_client_secret=$TF_VAR_terraform_client_secret
unset TF_VAR_admin_initial_passwords
scripts/terraform.sh plan                           # 「No changes.」になること

python3 -I scripts/retire-bootstrap-admin.py        # 消すものを表示するだけ
python3 -I scripts/retire-bootstrap-admin.py --yes
```

このあと、`.env` の `KC_BOOTSTRAP_ADMIN_PASSWORD` と `KC_BOOTSTRAP_ADMIN_CLIENT_SECRET` はもう使われない
（初回起動のときにしか読まれない）。

以後、Terraform は `nutmeg-terraform` で動かす。毎回、次を `export` してから動かす。

```bash
TF_VAR_keycloak_admin_client_id=nutmeg-terraform
TF_VAR_keycloak_admin_client_secret=<nutmeg-terraform のシークレット>
TF_VAR_terraform_client_secret=<同じ値>
TF_VAR_google_client_secret=<Google のシークレット>
TF_VAR_client_secrets='{...}'
```

## 7. 管理者の初回ログインと動作確認

管理者のネットワークから `https://<ドメイン>/admin/` を開く。

- 各管理者が、初回パスワードでログインし、パスワードを変え、認証アプリ（TOTP）を登録する
- 管理画面の右上が日本語、警告（一時的な管理者）が出ていないこと

`nutfes` realm へのログインを、実行委員のアカウントで確かめる。プロダクトがまだなければ、realm の
アカウント画面 `https://<ドメイン>/realms/nutfes/account/` で確かめられる。

- 「Google でログイン」のあと、`….nutfes@gmail.com` なら入れる
- それ以外の Gmail では「このメールアドレスではログインできません」になる
- 管理画面 > `nutfes` > ユーザー に、入ったアカウントが 1 つできている

## 8. プロダクトをつなぐ

`terraform.tfvars` の `clients` に、画面ごとに 1 つ足す（例は `terraform.tfvars.example`。GM2 なら `gm2-admin` と `gm2-user`）。

- サーバを持つプロダクトは `confidential`。`TF_VAR_client_secrets` に `openssl rand -hex 32` を足す
- redirect URI・post logout redirect URI は、本番・ステージングなど使うものをすべて完全な形で書く
- 無効化をすぐ知りたいプロダクトは `backchannel_logout_url` を書く
- エラー画面から戻れるように `home_url` を書く

```bash
scripts/terraform.sh plan
scripts/terraform.sh apply
scripts/terraform.sh output
```

プロダクトの担当者に渡すもの（シークレットは別経路で）:

- `issuer`（`https://<ドメイン>/realms/nutfes`）と `discovery_url`
- client ID と client secret
- [README の「プロダクト側でやること」](../README.md#プロダクト側でやること仕様書-6)

`clients` の変更は PR で行い、マージしてからサーバで `apply` する。

## 9. バックアップ

```bash
crontab -e
# 0 3 * * *  /path/to/keycloak/scripts/backup.sh && rsync -a /path/to/keycloak/backups/ <バックアップ先>:nutmeg-auth/
# Keycloak の起動直後（DB のマイグレーション中）は失敗することがある。失敗するとファイルは残らず、終了コードが 0 以外になる
```

- `backups/` には署名鍵も入る。バックアップ先も秘密鍵と同じ扱いにする（権限を絞る、共有ドライブに置かない）
- `.env` と `terraform.tfvars`、state も、シークレットの保管場所かバックアップ先に置く。DB だけでは元に戻せない
- **運用を始める前に 1 回、リストアを試す**。別のマシンに同じ構成を立て、ダンプを戻し（手順は `scripts/backup.sh` の先頭）、
  `https://<ドメイン>/realms/nutfes/protocol/openid-connect/certs` の `kid` が元と同じになることを確かめる。
  鍵が戻ることはまだ確かめていない（README）

## 10. 運用

### 設定を変える

realm・Google・認証フロー・クライアントは、Terraform のコードか `terraform.tfvars` を変える PR で変える。
管理画面からは変えない（`plan` に差分が出る）。`apply` の前に必ず `plan` を見る。

### 管理者を足す・外す

`admins` を変える PR をマージし、足す人の分だけ `TF_VAR_admin_initial_passwords` に入れて `apply` する。
パスワードを忘れた人や TOTP の端末をなくした人は、ほかの管理者が管理画面（Users → Credentials）で
一時パスワードを設定するか、OTP を削除する。

### アカウントを無効化する

管理画面 > `nutfes` > ユーザー > 対象 > 「有効」を切る。**削除はしない**（次のログインで作り直される）。
卒業生などをまとめて止めるときは `scripts/disable-users.py`を使う（引数なしでは対象を表示するだけ、`--yes` で無効化）。

```bash
python3 -I scripts/disable-users.py --year 22          # メールが 22. で始まるアカウント
python3 -I scripts/disable-users.py --year 22 --yes
```

心当たりのないアカウント（`….nutfes@gmail.com` は誰でも作れる）がユーザー一覧にあれば無効化する。

### シークレットを変える

- プロダクトの client secret: `TF_VAR_client_secrets` の値を変えて `apply`。プロダクト側も同時に変える
- `nutmeg-terraform`: 新しい値を `TF_VAR_terraform_client_secret` に入れ、古い値（`TF_VAR_keycloak_admin_client_secret`）のまま `apply`。
  そのあと `TF_VAR_keycloak_admin_client_secret` を新しい値にする
- Google: Google Cloud でシークレットを追加し、`TF_VAR_google_client_secret` を変えて `apply`。確かめてから古いほうを消す

### Keycloak を上げる

1. 開発環境で、`Dockerfile` の `KEYCLOAK_VERSION` と `extensions/pom.xml` の `keycloak.version` を揃えて変え、
   `test/e2e.sh --down` を通す（拡張は Keycloak の内部 API を使っている）。PR にして CI を通す
2. 本番で `scripts/backup.sh` を実行する
3. `git pull` して `docker compose -f compose.yaml -f compose.https.yaml up -d --build --wait`
4. `scripts/terraform.sh plan` に差分がないこと、7. のログインができることを確かめる

戻すときは、前のバージョンに戻してビルドし、2. のダンプをリストアする（DB のマイグレーションは戻らないため）。

### Keycloak を 2 台にする（冗長化）

Keycloak の再起動やクラッシュでログインが止まらないようにする。マシンや DB の故障には効かない（README の「冗長化するとき」）。
メモリは Keycloak 1 台ぶん増える（手元では、何もしていないときに 1 台 600 MB ほど）。

1. 2 台目（`keycloak-2`）を足して起動する。Caddy が両方に振り分けるようになる

   ```bash
   docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml up -d --wait
   ```

   これ以降の `docker compose` には、この 3 つの `-f` を付ける（付けないと 2 台目が見えない）
2. 2 台が 1 つのクラスタになったことを確かめる。最後の行が `(2)` で終わる

   ```bash
   docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml logs keycloak keycloak-2 | grep ISPN000094 | tail -1
   ```

3. 7. のログインができることを確かめる

運用で変わること:

- 再起動と設定（`.env`）の反映は 1 台ずつ行う。1 台目が `healthy` に戻ってから 2 台目に進めば止まらない

  ```bash
  docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml up -d --no-deps --force-recreate keycloak
  docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml ps   # keycloak が healthy になるまで待つ
  docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml up -d --no-deps --force-recreate keycloak-2
  ```

- Keycloak の版を上げるときは、版の違う台を混ぜない。「Keycloak を上げる」の 3. を 3 つの `-f` で行う
  （2 台が一度に作り直され、その間は止まる）
- Terraform は今までどおり 1 台目（`http://localhost:8080`）につなぐ。1 台目を止めている間は 2 台目（`http://localhost:8081`）につなぐ
- リストアでは 2 台とも止める（`scripts/backup.sh` の先頭）

## チェックリスト

- [ ] ドメインが決まり、DNS がサーバを向いている
- [ ] 外から 80/443 だけが届く。8080・5432 は届かない
- [ ] `.env`・`terraform.tfvars` が `chmod 600` で、シークレットが保管場所に控えてある
- [ ] Google の同意画面が「本番」、リダイレクト URI が `google_redirect_uri` と一致
- [ ] 外から `/admin/` と `/realms/master/` が 404
- [ ] 一時的な管理者とクライアントを消した。`nutmeg-terraform` で `plan` が「No changes.」
- [ ] 管理者が 2 人以上いて、全員が TOTP を登録した
- [ ] 実行委員のアカウントで入れ、それ以外の Gmail が拒否される
- [ ] state の置き場所を決めた（決まるまではサーバのローカルで、権限を絞っている）
- [ ] バックアップが cron で動き、別のマシンにコピーされている
- [ ] （Keycloak を 2 台にしたなら）2 台が 1 つのクラスタになっていて、1 台ずつ作り直してもログインが止まらない
- [ ] リストアを 1 回試し、署名鍵（`kid`）が戻った
- [ ] プロダクトに issuer・client ID・secret と「プロダクト側でやること」を渡した

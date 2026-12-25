# GM2 を NUTMEG 共通認証（Keycloak）につなぐ — 引き継ぎ

Group Manager（`NUTFes/group-manager-2`、`gm3/develop`）のログインを、今の `devise_token_auth` から NUTMEG 共通認証（Keycloak）に
切り替える PR を作るための引き継ぎ。GM リポのセッションで、最初にこのファイルを読んでから始める。

## 前提（認証基盤の側。すでにできている）

認証基盤は [hikahana/auth-poc-test](https://github.com/hikahana/auth-poc-test) の `keycloak/` にある。

- Keycloak 26.8.2、realm `nutfes`。設定はすべて Terraform で管理している（`keycloak/terraform`）
- ログインは Google だけで、`….nutfes@gmail.com`（実行委員）だけが入れる。それ以外のアドレスは Keycloak が拒否し、
  GM には届かない。初回ログインで、Keycloak のアカウントが自動で作られる
- 無効化したアカウントのセッションはすぐ消え、Back-Channel Logout で GM に通知が届く
- トークンに入るのは `sub`・`email`・`email_verified`・`name` だけで、ロールは入らない。GM の権限は GM 側で持つ
- アクセストークンは 5 分、SSO セッションは 1 日
- **本番の認証基盤はまだない**（ドメインと置き場所は未決）。開発とテストはローカルの Keycloak で行う（次節）

## GM 側の作り方の手本: `keycloak/examples/gm2-mock`

GM2 と同じ Rails 6.1 と Ruby 3.0 で、つなぎ方（B案）を作って確かめたモックがある。**本物の GM2 にそのまま移せる形にしてある**。
移し方は、モックの README の「本物の GM2 に移すときにやること」にまとめてある。要点は次のとおり。

- **持っていくもの**
  - `openid_connect` gem（`faraday` と `json` は版を固定する）
  - `OidcClient`
  - `AuthController`
  - `ApplicationController#require_login!` から下
  - `AppSession`・`LogoutToken` と、その migration
  - `users` の `oidc_issuer`・`oidc_subject` と一意のインデックス
  - `config.x.oidc`
  - `auth/:screen/...` のルート
  - `test/`
- **持っていかないもの**: `debug_controller.rb`、`check.py` などの確認の道具。devise と devise_token_auth は外す
- **仕組み（B案）**
  - ブラウザが持つのは、暗号化した Cookie に入れたセッション ID だけ。トークンはサーバ側の `app_sessions` に置く
  - ページを開くたびに、期限の近いアクセストークンを refresh token で更新する
    - Keycloak が拒否したら（`invalid_grant`）: GM のセッションを終える
    - Keycloak に届かないとき: セッションは終えずに 503 を返す
- **ユーザーのキー**: `(iss, sub)` の組を使う。メールアドレスは表示用で、キーにしない
- **画面と client**: 管理画面は `gm2-admin`、ユーザー画面は `gm2-user`。どちらも confidential で、どちらも Back-Channel Logout を登録する
- **URL**
  - `APP_URL/auth/<画面>/callback`
  - `APP_URL/auth/<画面>/logged_out`
  - `APP_URL/auth/<画面>/backchannel_logout`
- **環境変数**: `KC_PUBLIC_URL`・`KC_INTERNAL_URL`・`KC_REALM=nutfes`・`APP_URL`・`GM2_ADMIN_CLIENT_SECRET`・`GM2_USER_CLIENT_SECRET`

同時ログイン、ログアウトの失敗、refresh の競合、ログアウト通知の使い回しは、モックでつぶしてある。
`test/integration/review_fixes_test.rb` と `test/integration/` のほかのテストも一緒に持っていく。

## ローカルで Keycloak を立てる

```bash
git clone https://github.com/hikahana/auth-poc-test && cd auth-poc-test/keycloak
GM2MOCK_GOOGLE=mock examples/gm2-mock/dev-up.sh   # Keycloak :8180 + 偽の Google（realm mock-google）
```

- 偽の Google のユーザー（パスワード `mock-google-password`）
  - 入れる人: `22.taro.nutfes@gmail.com`、`23.hanako.nutfes@gmail.com`
  - 拒否される人: `taro@gmail.com`
- 本物の GM2 の client は、`dev-up.sh` の `TF_VAR_clients` と同じ形で、GM2 の URL に合わせて登録する。
  シークレットは `TF_VAR_client_secrets` で渡す
- 本物の Google で試すときは、モックの README の「本物の Google で確かめる」に手順がある

## 最初にユーザーと決めること（モックでは決められなかったもの）

1. **フロントエンドと API の関係**: 今の GM2 は、フロントエンド（Next.js・Nuxt）と API が別のオリジンで、
   `devise_token_auth` のヘッダで認証している。B案の Cookie セッションにするには、次のどちらかが必要になる
   - フロントエンドと API を同じオリジンに置く
   - CORS で Cookie を許す（`credentials: include`、`SameSite`）

   SPA から呼ぶ API の例は、モックの `/api/v1/:screen/me`（ログインが切れたら 401 と `login_url` を返す）にある
2. **既存のユーザーとの紐付け**: 今の `users` の行と Keycloak のアカウント（`iss`・`sub`）をどう結ぶか。
   初回ログインでメールアドレスで照合して `oidc_*` を埋める案などがある。MVP では後回しにしてよいか確認する
3. **PR の分け方**: たとえば 1 本目でバックエンド（ログインまわりとセッション）、2 本目でフロントエンドの切り替え、のように分けるか。
   devise をいつ外すか（並行期間を置くか）も決める

## 守ること

- ブランチは最新の `origin/gm3/develop` から切る（GM リポの `gm-start-branch` スキル）
- 認証基盤の側（auth-poc-test）を変える必要が出たら、GM の PR には混ぜず、auth-poc-test 側に別の PR を作る
- 戻り先には、アプリの中のパスだけを使う（オープンリダイレクトの対策。モックの実装をそのまま使う）
- client secret はコードに書かない

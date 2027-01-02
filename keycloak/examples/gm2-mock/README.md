# gm2-mock（Keycloak・B案）

Group Manager（GM2）が共通認証基盤（Keycloak）につなぐときの、ログインまわりだけを再現した Rails アプリ。
仕様書（MVP）版 0.3 の §6（プロダクト側の要件）と AUTH-8（セッションの長さ）を、本物の Keycloak を相手に確かめるためのもの。

- Ruby 3.0.7 / Rails 6.1.3.1 は今の GM2 と同じ。devise・devise_token_auth は外した（パスワードも、GM2 独自のトークンも持たない）
- OIDC は `openid_connect` gem（標準的な OIDC ライブラリ）を使う（`app/services/oidc_client.rb`）。本物の GM2 でもそのまま使える形にしてある
- DB は SQLite（コンテナの中だけ。起動し直すと消える）

## 動かし方は 2 通り

| | 使う Google | 環境 | 用途 |
|---|---|---|---|
| `test.sh` | 偽の Google（Keycloak の中の realm `mock-google`） | 専用（Keycloak :18180、GM2 :13100）。終わったら消す | 下の「確かめていること」を自動で確かめる |
| `dev-up.sh` | 本物の Google | ローカル（Keycloak :8180、GM2 :3100）。残る | ブラウザで自分のアカウントで試す |

2 つは別の環境なので、`dev-up.sh` の環境を立てたまま `test.sh` を走らせてよい。

### 自動で確かめる（test.sh）

Docker と Python 3 があればよい。

```bash
cd keycloak
examples/gm2-mock/test.sh          # 立てて、確かめて、消す（Keycloak を一度止める確認も含む）
examples/gm2-mock/test.sh --keep   # 終わっても消さない
```

### ブラウザで試す（dev-up.sh）

**最初に一度だけ（Google Cloud コンソール）**

1. 「API とサービス」>「認証情報」で、OAuth クライアント ID（ウェブ アプリケーション）を作る。リポジトリ直下の `.env` に
   `GOOGLE_OAUTH_CLIENT_ID` がすでにあれば、新しく作らずにそのクライアントを開く
2. 「承認済みのリダイレクト URI」に `http://localhost:8180/realms/nutfes/broker/google/endpoint` を追加する
3. クライアント ID とクライアントシークレット（`GOCSPX-…`）を、リポジトリ直下の `.env` に `GOOGLE_OAUTH_CLIENT_ID=` と
   `GOOGLE_OAUTH_CLIENT_SECRET=` で書く（git の管理外）
4. OAuth 同意画面が「テスト中」なら、ログインに使うアカウントをテストユーザーに追加する

**起動と停止**

```bash
cd keycloak
examples/gm2-mock/dev-up.sh          # Keycloak・Terraform・GM2 モックをまとめて起動
examples/gm2-mock/dev-down.sh        # 止める（--purge で DB と生成した秘密も消す）
```

クライアント ID とシークレットは `.env` から読む。同じ名前の環境変数があればそちらを使う（シークレットは `GOOGLE_CLIENT_SECRET` も可）。
シークレットは Terraform の state にも入るが、state も git の管理外。

| URL | 中身 |
|---|---|
| http://localhost:3100 | GM2 モック |
| http://localhost:8180/admin/ | Keycloak の管理画面（`admin` / `.dev.env` の `KC_BOOTSTRAP_ADMIN_PASSWORD`） |

ホストの 8080 番を空けておかなくてよいように、このローカル環境の Keycloak は 8180 番で公開している。

## 画面と client

| 画面 | パス | realm | client |
|---|---|---|---|
| 管理画面 | `/admin`、`/admin/groups/:id` | `nutfes` | `gm2-admin`（Back-Channel Logout あり） |
| ユーザー画面 | `/user`、`/user/applications/:id` | `nutfes` | `gm2-user`（Back-Channel Logout なし） |

MVP では、どちらの画面も実行委員（`….nutfes@gmail.com`）だけが入れる。それ以外のアドレスは Keycloak が拒否し、アカウントも作られない。

ユーザー画面の client には、**わざと** Back-Channel Logout を登録していない。通知が届かなくても、
アクセストークンの更新で 5 分以内に締め出されること（AUTH-8）を確かめるため。本物の GM2 では両方に登録する。

## 仕組み

**ユーザーの持ち方**: `users` のキーは `(oidc_issuer, oidc_subject)` の組。どちらの画面も同じ realm からログインするので、
同じ人は管理画面でもユーザー画面でも同じ行になる。メールアドレスは表示用で、キーにしない。

**画面ごとのセッション**: GM2 のセッション（`app_sessions`）は画面ごとに 1 つ持つ（client が別で、トークンも別のため）。
どちらも同じユーザーの行を指し、同じ Keycloak セッション（`sid`）に属する。片方にログインしていれば、もう片方は Keycloak の
SSO で Google を通らずに入れる。

**セッション（B案）**: ブラウザが持つのは暗号化した Cookie の中のセッション ID だけ。トークンは `app_sessions` に置く。

1. ログインが必要なページを開くと、そのパスをサーバ側（`state` と一緒）に覚えてから Keycloak へ送る
2. Keycloak と Google でログインが済むと `/auth/:screen/callback` に戻る。`state`・PKCE・ID トークン（署名・iss・aud・exp・nonce）を
   確かめて、`(iss, sub)` でユーザーを探すか作り、`app_sessions` を作って、覚えておいたページへ戻す
3. 以降のリクエストでは、アクセストークンの期限（5 分）が近ければ refresh token で更新する
   - 成功: そのまま続ける。GM2 のセッションには独自の期限がない
   - Keycloak が拒否（`invalid_grant`。無効化・ログアウト・SSO セッションの期限切れ）: GM2 のセッションを終え、ログインからやり直す
   - Keycloak に届かない: セッションは終えずに 503 を返す（ログインが終わったわけではないため）
4. Back-Channel Logout が届いたら、その `sid` の GM2 のセッションをすぐ終える

戻り先には、アプリの中のパス（`/` で始まり `//` で始まらない）だけを使う。それ以外は画面のトップに戻す（オープンリダイレクトの対策）。

`/api/v1/:screen/me` は SPA から呼ぶ場合の例で、ログインが切れていると 401 と `login_url` を JSON で返す。

画面の「アクセストークンを期限切れにする」は確認用。5 分待たずに、次の表示で更新を起こせる。

## 確かめていること（check.py、test.sh から走る）

**1 人 1 ユーザー**
- 管理画面でログインしたあとユーザー画面を開くと、Google を通らずに入れ、GM2 では同じユーザー（同じ `users.id`）、
  同じ Keycloak セッションになる。管理画面のセッションもそのまま残る
- 逆の順番（ユーザー画面 → 管理画面）でも同じ
- Keycloak のアカウントは、そのアドレスで 1 つだけ

**MVP の範囲**
- `.nutfes` 以外のアドレスは、管理画面でもユーザー画面でも Keycloak が拒否する。GM2 のセッションも Keycloak のアカウントもできない

**ログインと戻り先**
- 深いページ（`/admin/groups/12`、`/user/applications/34`）から入ると、ログインのあとそのページに戻る
- 外部の URL や `//evil.example` を戻り先にしても、アプリの外へは出ない
- セッションのない API の呼び出しは 401 の JSON になる

**ログアウトの通知（Back-Channel Logout）**（`test/integration/`、Rails のテスト。test.sh から走る）
- Keycloak の通知（ログアウトトークン）は、署名（RS256 のみ）・`iss`・`aud`・発行時刻（2 分以内）・`jti` を確かめてから受け付ける
- 同じ通知をもう一度送られても受け付けない（`jti` を DB に記録する。盗まれた通知の使い回し対策）
- 古い通知、`jti` のない通知、別の鍵や HS256 で署名した通知、別の client あての通知、ID トークンは受け付けない
- ID トークンも、nonce・`iss`・`aud`・期限・鍵・アルゴリズムが違えば受け付けない
- 通知を処理する途中で失敗したら、`jti` は使用済みにならない（再送された通知で、残ったセッションを終えられる）

**競合と失敗のとき**（`test/integration/review_fixes_test.rb`）
- 新しい人が 2 つの画面から同時に初回ログインしても、GM2 のユーザーは 1 人になり、エラーにならない
- Keycloak につながらないときのログアウトは 503 になり、GM2 のセッションは残る（やり直せば、Keycloak のセッションまで消える）
- `code` のないコールバックや、ID トークンのないトークンの応答は、500 ではなくログインの失敗になる
- 同じセッションへの同時のリクエストがトークンの期限に気づいても、更新は 1 回だけ。ロックを待つ間にセッションが終わっていたら拒否する

**セッション（AUTH-8）**
- アクセストークンが切れると次のリクエストで更新され、セッションは続く
- Keycloak で無効化すると、管理画面は Back-Channel Logout ですぐ終わり、ユーザー画面（通知なし）は次の更新で終わる。
  無効化の間は再ログインもできない
- 管理画面でログアウトすると Keycloak を経由して GM2 に戻り、Keycloak のセッションも消える。同じログインのユーザー画面も
  次の更新で終わり、開き直すと Google からやり直しになる
- Keycloak が止まっている間の更新は 503 になり、セッションは消えない。Keycloak が戻ると同じセッションで続く

## 本物の Google で確かめる（dev-up.sh の環境）

偽の Google では、Keycloak の Google 用の処理（`google` プロバイダ）と、Google が実際に渡す `email`・`email_verified` を
確かめられない。そこで `dev-up.sh` の環境（本物の Google）でも同じ振る舞いを確かめる。

Google でのパスワード・2 段階認証の入力だけは人が行う（自動ではログインできず、パスワードも預けない）。それ以外の
ブラウザ操作は `real-google/drive.js`（Playwright で Chromium を画面に開く）、確認は `real_google_check.py`
（Keycloak の管理 API と GM2 の DB・ログを見る。トークンは表示せず、アドレスは伏せる）が行う。

```bash
cd keycloak/examples/gm2-mock
(cd real-google && npm install && npx playwright install chromium)   # 初回だけ

node real-google/drive.js staff      # 人: .nutfes のアカウントで Google にログイン
python3 real_google_check.py staff
node real-google/drive.js outsider   # 人: .nutfes 以外のアカウントで Google にログイン
python3 real_google_check.py outsider
node real-google/drive.js disabled  # 以下は人の操作なし（ログイン → 無効化 → 締め出しを 1 つのブラウザで）
python3 real_google_check.py disabled
python3 real_google_check.py enable
node real-google/drive.js logout
python3 real_google_check.py logout
```

ログインした状態は `real-google/.profiles/` に残るので、2 回目からは Google の入力なしで進むことが多い。
最初から確かめ直すときは `dev-down.sh --purge` のあと `dev-up.sh` で立て直し、`.profiles/` と `.real-google-check.json` を消す。

### 結果（2026-12-09、本物の Google、すべて合格）

**実行委員のアカウント**（`/admin/groups/12` → `/user/applications/34`）
- ログインのあと `/admin/groups/12` に戻った
- Keycloak のアカウントは 1 つ。`.nutfes` のアドレスで、Google から `email_verified=true` を受け取っている
- アカウントは `google` プロバイダ（偽の Google ではない）に、Google のユーザー ID（数字）で紐付いている
- Keycloak のセッションは 1 つで、`gm2-admin` と `gm2-user` の両方を含む
- 管理画面のログインは Google を通り、ユーザー画面のログインは Google を通らなかった（Keycloak の SSO セッションを使った。ログインの記録で確認）
- GM2 のユーザーは 1 人（キーは nutfes の issuer と Keycloak の ID）。両方の画面のセッションがその 1 人を指し、同じ `sid` に属する

**実行委員以外のアカウント**
- 管理画面でもユーザー画面でも、Google でのログインのあと Keycloak が拒否した（理由 `not_nutfes_email`。画面には「このメールアドレスではログインできません」とだけ出し、どのアドレスなら入れるかは示さない）
- Keycloak にも GM2 にも、そのアカウントは作られなかった

**無効化**
- 無効化すると Keycloak のセッションが消え、管理画面の GM2 のセッションはすぐ終わった（Back-Channel Logout）
- ユーザー画面（通知なし）は、アクセストークンの更新で Keycloak に拒否されて終わった
- 無効化の間は、Google でのログインが通っても Keycloak が「アカウントが無効」と拒否し、GM2 のセッションはできなかった

**ログアウト**
- 管理画面のログアウトは Keycloak を経由して GM2 に戻り、そのログインの Keycloak のセッションも消えた
- ユーザー画面を開き直すと、Google を通ってログインし直しになった（Google 自体のログインは残っているので、入力なしで通る）

## 本物の GM2 に移すときにやること

このモックのログインまわりは、本物の GM2 にそのまま移せる形にしてある。次をやれば動く。

**1. コードを持っていく**

| モックのファイル | 中身 |
|---|---|
| `Gemfile` の `openid_connect`・`faraday`・`json` | OIDC ライブラリ（`faraday` と `json` は版を固定している。理由は Gemfile のコメント） |
| `config/initializers/openid_connect.rb` | Keycloak への通信のタイムアウト（止まっているときに 503 を返すため） |
| `app/services/oidc_client.rb` | 画面ごとの OIDC client（ログイン URL、コードの交換、更新、トークンの検証、ログアウトの URL） |
| `app/controllers/auth_controller.rb`、`ApplicationController` の `require_login!` から下 | ログイン・コールバック・ログアウト・Back-Channel Logout、各ページでのセッションの確認と更新 |
| `app/models/app_session.rb`、`app/models/logout_token.rb` と、その migration | GM2 のセッション（トークンを置く）、使い終わったログアウトトークン |
| `users` の migration の `oidc_issuer`・`oidc_subject` と一意のインデックス、`User.from_id_token!` | ユーザーのキー。今の GM2 の `users` には、この 2 列を足す |
| `config/routes.rb` の `auth/:screen/...` | 画面ごとのログインまわりの URL |
| `config/application.rb` の `config.x.oidc` | 画面と client の対応 |
| `test/` | トークンの検証と、競合・失敗のときのテスト |

持っていかないもの: `debug_controller.rb` と、その URL・ボタン（確認用）、`check.py` などの確認の道具。devise・devise_token_auth は外す。

**2. 環境変数を設定する**

| 名前 | 値 |
|---|---|
| `KC_PUBLIC_URL` | 認証基盤の URL（例 `https://auth.example.org`） |
| `KC_INTERNAL_URL` | 本番は `KC_PUBLIC_URL` と同じ（モックで分けているのは Docker の都合） |
| `KC_REALM` | `nutfes` |
| `APP_URL` | GM2 の URL |
| `GM2_ADMIN_CLIENT_SECRET`、`GM2_USER_CLIENT_SECRET` | Terraform で作った client のシークレット |

**3. 認証基盤に client を登録する**（`keycloak/terraform` の `clients`）

- `gm2-admin`・`gm2-user` を confidential で作る。`redirect_uris` は `APP_URL/auth/<画面>/callback`、`post_logout_redirect_uris` は
  `APP_URL/auth/<画面>/logged_out`
- **本番では両方に** `backchannel_logout_url`（`APP_URL/auth/<画面>/backchannel_logout`）を登録する（モックの `gm2-user` に
  ないのは、通知がなくても 5 分以内に締め出されることを確かめるため）

**4. 決めること**（このモックでは決められないもの）

- 今の GM2 はフロントエンド（Next.js・Nuxt）と API が別のオリジンで、`devise_token_auth` のヘッダで認証している。
  このモックのように Cookie のセッションにするなら、フロントエンドと API を同じオリジンに置くか、CORS で Cookie を許す（`credentials`）
- 既存のユーザーとの紐付け（今の `users` の行と Keycloak のアカウントをどう結ぶか。MVP では後回し）

**知っておくこと**

- 同じセッションで同時に 2 つのリクエストが更新しても、Keycloak は refresh token を使い捨てにしていない（既定）ので問題ない。
  使い捨て（Revoke Refresh Token）にするなら、更新を 1 つに絞る処理が要る
- ログインし直したときに、入力中のフォームの内容は消える（SSO セッションは 1 日）
- 参加団体を入れる段階では、管理画面に入れるのは実行委員だけ、という判定が要る（Keycloak のロールと GM2 側の確認）
- アカウントの無効化でセッションを消す処理は、Keycloak の管理画面か管理 API で 1 人ずつ更新したときに動く（一括のインポートでは動かない）

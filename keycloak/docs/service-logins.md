# サービス別ログインまとめ

NUTFes の Web サービスの今の認証方式と、共通認証基盤（Keycloak）へ移行するときにやることのまとめ。
2026年7〜10月にコミットがあったリポジトリを、2026年12月28日にコードだけ読んで調べた。本番では試していない。

このリポジトリは公開なので、個人情報とサービスの URL は載せない。

## 一覧

ログインがあるのは 10 サービス。表は 1 行が 1 クライアント（Keycloak に登録する単位）で、トラパは 2 行、GM2 は 3 行に分かれる。

「移行コスト」は、共通認証基盤へ移行するときの作業の大きさ。

- **小**: 認証処理を差し替えるだけ
- **中**: 既存ユーザーとの紐付けも必要
- **大**: 先に別の作業が必要

| クライアント | 認証方式 | セッションの有効期限 | 移行コスト | 移行でやること |
|---|---|---|---|---|
| トラパ manager（台数の増減） | Google ログイン | ページを開いている間 | 小 | ログインボタンと ID トークンの検証を差し替える |
| トラパ admin-web（管理コンソール） | Google ログイン | 14 日 | 小 | manager と同じ |
| Bingo（管理・会場） | Cloudflare Access | Access の設定による | 小 | Access の IdP に Keycloak を追加する |
| GM2 rental（貸出記録） | Cloudflare Access または共有パスコード | Access の設定による。パスコードは 30 日 | 小 | Keycloak に直接つなぐ |
| TrackingLink（管理画面） | 共有パスワード | 8 時間 | 小 | パスワード認証を差し替える |
| クイズ（管理画面） | 共有トークン | トークンを変えるまで | 小 | トークンの検証を差し替える |
| AR花火（管理画面） | Basic 認証 | ブラウザを閉じるまで | 小 | フロントエンドと API の両方で Keycloak のトークンを検証する |
| GM2 admin_view（管理画面） | メールアドレス＋パスワード | 2 週間 | 中 | [PR #2271](https://github.com/NUTFes/group-manager-2/pull/2271)・[#2272](https://github.com/NUTFes/group-manager-2/pull/2272) で作業中（ドラフト） |
| FinanSu | メールアドレス＋パスワード | — | 中 | 既存ユーザーと紐付けて、ログイン画面を差し替える |
| goods-go | メールアドレス＋パスワード（Supabase Auth） | 自動でリフレッシュ | 中 | Supabase Auth に Keycloak を追加する |
| ホームページの CMS | メールアドレス＋パスワード（Payload） | 2 時間 | 中 | Payload の custom strategy を実装する |
| SeeFT | 学籍番号＋パスワード（マニュアルのページは Google ログイン） | —（マニュアルのページは 30 日） | 大 | Google ログインをアプリ全体に広げてから、Keycloak に差し替える |
| GM2 user（参加団体） | メールアドレス＋パスワード | 3 日 | 大 | 一般ユーザー対応（[PR #9](https://github.com/hikahana/auth-poc-test/pull/9)）を待つ |

「—」は載せていない項目。

## 移行で共通してやること

1. **本番の認証基盤を用意する**: まだないので、どのサービスも本番の切り替えはそのあと（[手順書](production-runbook.md)）。
2. **クライアントを登録する**: `terraform.tfvars` の `clients` に、クライアントごとに 1 つ追加する（手順書の「8. プロダクトをつなぐ」）。
3. **登録メールアドレスを確認する**: 今の認証基盤でログインできるのは `….nutfes@gmail.com` だけ。それ以外で登録しているユーザーの数を、
   先に本番 DB で数える。
4. **既存ユーザーと紐付ける**: 移行コストが中と大のサービスで必要。初回ログインのときだけメールアドレスで既存ユーザーを検索し、
   サービスのユーザーテーブルに Keycloak の `iss` と `sub` を保存する（[テーブル構成](tables.md)）。権限とデータは残り、
   パスワードは移行しない。
5. **管理者を決める**: 共有パスワードや共有トークンのサービスだけ必要。認証基盤は実行委員なら全員ログインできるので、
   誰を管理者にするかはサービス側で判定する。
6. **セッションを Keycloak に合わせる**: 認証基盤で無効化したユーザーが、約 5 分でサービスからもログアウトされる。
   今のセッションをそのまま使うと変更は小さいが、無効化したユーザーのセッションが残る。

登録できるメールアドレスは、GM2 が制限なし、goods-go が `….nutfes@gmail.com` と共用アドレス 1 つ。
共用アドレスは、今の認証基盤ではログインできない。

## サービスごとの詳細

### トラパ（駐車場）

- **リポジトリ**: [tracking-parking-manager](https://github.com/NUTFes/tracking-parking-manager)（台数の増減）、
  [tracking-parking-admin-web](https://github.com/NUTFes/tracking-parking-admin-web)（管理コンソール）、
  [tracking-parking-api](https://github.com/NUTFes/tracking-parking-api)
- **認証方式**: Google ログイン。`….nutfes@gmail.com` の形のメールアドレスだけ許可
- **権限**: manager はログインできるユーザー全員。admin-web は `admin_users` テーブルに登録されたユーザーだけ
- **セッション**: manager はページをリロードすると再ログイン。admin-web は 14 日で、使うたびに延長
- **認証処理のコード**: `tracking-parking-api/app/google_auth.py` の `verify_google_id_token`
- **移行**: 2 つのフロントエンドのログインボタンと `verify_google_id_token` を、Keycloak 用に差し替える。`admin_users` は
  メールアドレスで照合しているので、そのまま使える。Keycloak のアクセストークンは 5 分で切れるため、manager には
  トークンのリフレッシュ処理を追加する
- **対象外**: 現場の端末は `X-API-Key` で認証していて、ユーザーのログインではない

### Bingo

- **リポジトリ**: [nutfes-Bingo](https://github.com/NUTFes/nutfes-Bingo)
- **認証方式**: Cloudflare Access。管理用と会場用のページの前に置き、サーバー側でも Access の JWT を検証している。
  参加者のページはログイン不要
- **権限**: 管理用と会場用で、Access で許可するユーザーを分けている
- **セッション**: Access の設定による（コードには書かれていない）
- **認証処理のコード**: `worker/access.ts` の `requireAdmin` と `requireScreen`
- **移行**: Access の IdP に Keycloak を追加する。コードが見ているのは Access の JWT だけなので、変更は不要の見込み。
  Access の無料枠は [50 ユーザー](https://www.cloudflare.com/plans/zero-trust-services/)まで

### GM2 rental（貸出記録）

- **リポジトリ**: [group-manager-2](https://github.com/NUTFes/group-manager-2) の `rental`
- **認証方式**: Cloudflare Access。Access を通らないときは、共有パスコード（`RENTAL_PASSCODE`）
- **記録者**: Access ならメールアドレス、パスコードなら本人が入力した担当者名
- **セッション**: パスコードは 30 日
- **認証処理のコード**: `rental/src/lib/access.ts` と `rental/src/proxy.ts`
- **経緯**: 2026年9月に Access の無料枠を使い切って本番にログインできなくなり、パスコードを追加した
  （[PR #2240](https://github.com/NUTFes/group-manager-2/pull/2240)）
- **移行**: Access をやめて、Keycloak に直接つなぐ。ユーザー数の上限がなくなり、記録者もメールアドレスで残せる

### TrackingLink

- **リポジトリ**: [TrackingLink](https://github.com/NUTFes/TrackingLink)
- **認証方式**: 管理画面だけ。共有パスワード（`ADMIN_PASSWORD`）で認証し、独自のセッショントークンを発行する
- **権限**: 区別なし
- **セッション**: 8 時間
- **認証処理のコード**: `packages/api/src/auth/local.ts` の `verifyLocalSession`
- **移行**: 検証処理（`Verifier`）を差し替えられる設計で、手順が `packages/api/src/auth/types.ts` に書いてある。
  ログイン画面の差し替えと、管理者の判定も必要

### クイズ

- **リポジトリ**: [quizApp](https://github.com/NUTFes/quizApp)
- **認証方式**: 管理画面だけ。共有トークン（`ADMIN_TOKEN`）を入力する。参加者はログイン不要
- **権限**: 区別なし
- **セッション**: トークンを変えるまで。イベントの直前に発行し、終わったら無効にする運用
- **認証処理のコード**: `backend/internal/platform/auth.go` の `RequireToken` と、SSE 用の `backend/internal/sse/auth.go`
- **移行**: 上の 2 か所を Keycloak のトークン検証に差し替え、管理者の判定を追加する。スプレッドシートから問題をインポートする
  `IMPORT_TOKEN` は、ユーザーのログインではないのでそのまま

### AR花火

- **リポジトリ**: [ar-hanabi-mobile](https://github.com/NUTFes/ar-hanabi-mobile)
- **認証方式**: 管理画面だけ。Basic 認証（共有の ID とパスワード）。来場者はログイン不要
- **権限**: 区別なし
- **セッション**: ブラウザを閉じるまで
- **認証処理のコード**: `admin/middleware.ts`
- **移行**: フロントエンドと API の両方で Keycloak のトークンを検証し、管理者の判定を追加する。Basic 認証が必要かどうかは
  [issue #48](https://github.com/NUTFes/ar-hanabi-mobile/issues/48) で見直し中

### GM2 admin_view（管理画面）

- **リポジトリ**: [group-manager-2](https://github.com/NUTFes/group-manager-2) の `admin_view` と `api`
- **認証方式**: メールアドレスとパスワード（devise_token_auth）
- **権限**: `users.role_id`（1 manager、2 staff、3 user）
- **セッション**: 2 週間
- **認証処理のコード**: `api` の各コントローラーの `authenticate_api_user!` と `require_admin!`
- **移行**: [issue #2270](https://github.com/NUTFes/group-manager-2/issues/2270) で作業中。API の
  [PR #2271](https://github.com/NUTFes/group-manager-2/pull/2271) とフロントエンドの
  [PR #2272](https://github.com/NUTFes/group-manager-2/pull/2272) がドラフトで、フィーチャーフラグ
  `ADMIN_OIDC_LOGIN_ENABLED` で切り替える。後続は、無効化を即時反映する
  [#2273](https://github.com/NUTFes/group-manager-2/issues/2273) と、パスワードログインを廃止する
  [#2274](https://github.com/NUTFes/group-manager-2/issues/2274)

### FinanSu

- **リポジトリ**: [FinanSu](https://github.com/NUTFes/FinanSu)（非公開）
- **認証方式**: メールアドレスとパスワード。パスワードは `mail_auth` テーブルに bcrypt のハッシュで保存し、
  ログインすると `session` テーブルにアクセストークンを保存する
- **権限**: `users.role_id`（1 一般ユーザー、2 開発者、3 財務局長、4 財務局員）
- **セッション**: 1 ユーザーに 1 つ。再ログインすると前のセッションは無効になる
- **認証処理のコード**: `api/internals/usecase/mail_auth_usecase.go`
- **移行**: ログイン画面を Keycloak に差し替える。コールバックでメールアドレスから既存ユーザーを検索して紐付け、今と同じ `session` を
  発行すれば、その後の処理はそのまま使える見込み。同じ組み込み方を、以前の Firebase 版の
  [FinanSu モック](https://github.com/hikahana/auth-poc-test/blob/bf690e2d47dcdd41c61ecc9b71d7e6e84812ee45/examples/finansu-mock/README.md)で確かめてある

### goods-go

- **リポジトリ**: [goods-go](https://github.com/NUTFes/goods-go)
- **認証方式**: メールアドレスとパスワード（Supabase Auth）。登録できるのは `….nutfes@gmail.com` と、共用アドレス 1 つだけ
- **権限**: `public.users` の `role`（0 管理者、1 指揮者、2 ユーザー）。新規ユーザーは 2
- **セッション**: 使っている間は自動でリフレッシュされる
- **認証処理のコード**: `src/lib/supabase/proxy.ts`（ログインの判定）と `src/lib/auth/guards.ts`（権限の判定）
- **移行**: Supabase Auth のプロバイダに Keycloak を追加する。同じメールアドレスの既存ユーザーには
  [Supabase が自動で紐付ける](https://github.com/supabase/auth/blob/master/internal/models/linking.go)ので、権限は残る見込み
- **注意**: そのまま追加するとエラーになる。認証基盤は PKCE（認可コードを横取りされても使えなくする仕組み）を必須にしているが、
  [Supabase 標準の Keycloak プロバイダ](https://github.com/supabase/auth/blob/master/internal/api/provider/keycloak.go)は
  PKCE に対応していない。このクライアントだけ PKCE を任意にするか、PKCE に対応した Supabase の custom provider を使う。
  custom provider を使えるかは、本番の Supabase のバージョンによる

### ホームページの CMS

- **リポジトリ**: [45th-homepage](https://github.com/NUTFes/45th-homepage)
- **認証方式**: メールアドレスとパスワード（Payload 標準）。サイト本体はログイン不要
- **権限**: 区別なし
- **セッション**: 2 時間（Payload のデフォルト）
- **認証処理のコード**: `src/collections/Users.ts` と `src/payload.config.ts`
- **移行**: Payload の [custom strategy](https://payloadcms.com/docs/authentication/custom-strategies) を使い、
  コールバックのエンドポイントとログインボタンを実装する。来年用の
  [46th_HomePage](https://github.com/NUTFes/46th_HomePage) はまだ中身がないので、Payload を使うなら最初から Keycloak につなぐのが早い

### SeeFT

- **リポジトリ**: [SeeFT](https://github.com/NUTFes/SeeFT)（非公開）
- **認証方式**: 学籍番号とパスワード。マニュアルのページは Google ログインで、`users` テーブルに登録されたユーザーだけが閲覧できる
- **権限**: `users.role_id`（1 user、2 admin、3 SeeFT Director、4 SeeFT Staff）
- **セッション**: マニュアルのページは 30 日
- **認証処理のコード**: アプリのログインは `api/lib/usecase/mail_auth_usecase.go`、マニュアルのページは
  `api/lib/usecase/manual_usecase.go`
- **移行**: 先に、マニュアルのページで使っている Google ログインをアプリ全体に広げる。そのあと、IdP を Google から Keycloak に
  差し替える。既存ユーザーとの紐付けは、マニュアルのページと同じく `users.mail` のメールアドレスでできる

### GM2 user（参加団体）

- **リポジトリ**: [group-manager-2](https://github.com/NUTFes/group-manager-2) の `user` と `api`
- **認証方式**: メールアドレスとパスワード。参加団体のユーザーが自分で登録し、メールアドレスの制限はない
- **権限**: `users.role_id` は 3（user）
- **セッション**: 3 日
- **認証処理のコード**: フロントエンドは `user/src/pages/api/auth/[...nextauth].ts`、API は `authenticate_api_user!`
- **移行**: 今の認証基盤は実行委員しかログインできないので、参加団体に対応する
  [PR #9](https://github.com/hikahana/auth-poc-test/pull/9) を待つ。それまでは
  [issue #2270](https://github.com/NUTFes/group-manager-2/issues/2270) の方針どおり、今のログインを残す

## これから作るサービス

[NUTFes-Forms](https://github.com/NUTFes/NUTFes-Forms)（Google フォームの代わりに、実行委員がアンケートを作るシステム）は、
まだ仕様書だけ。フォームを作るユーザーは Google ログインの予定で、実装は 2027年1月11日の週
（[仕様書](https://github.com/NUTFes/NUTFes-Forms/blob/main/docs/spec.md)の FR-001 と 9.2）。
その前に共通認証基盤を使うと決めれば、あとから移行しなくて済む。

## ログインがないリポジトリ

非公開リポジトリは除いている。

- **Web フロントエンド**: tracking-parking-web、chosei-chan-ver2、chosei-chan、NUTMEG-new-blog、kyosan-website
- **それ以外**: tracking-parking、tracking-parking-center、tracking-parking-load-test、tracking-parking-e2e、
  tracking-parking-cam-align、ar-hanabi-unity、ghost-camera、SurveyRaffle、k8s-manifests、20261006-git-study、46th_HomePage

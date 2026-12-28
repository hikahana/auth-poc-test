# テーブル構成

共通認証基盤（Keycloak 26.8.4）の PostgreSQL と、サービス側の DB のテーブル構成。
Keycloak の DB は、E2E 環境（`test/e2e.sh`）を 2026年12月28日に動かして確かめた。

図の見方:

- カラムは主なものだけ
- 線に付いている名前は、参照しているカラム
- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの

## Keycloak の DB

テーブルは Keycloak が自動で作る（101 個）。ここにはログインに関わる 6 個だけを載せた。
realm は `nutfes` の 1 つだけなので、`realm_id` は省いた。

```mermaid
%%{init: {"er": {"nodeSpacing": 50, "rankSpacing": 90, "entityPadding": 8}}}%%
erDiagram
    user_entity ||--o{ federated_identity : "user_id"
    user_entity ||..o{ offline_user_session : "user_id"
    user_entity |o..o{ event_entity : "user_id"
    client |o..o{ event_entity : "client_id"
    client ||..o{ offline_client_session : "client_id"
    offline_user_session ||..o{ offline_client_session : "user_session_id"

    user_entity["user_entity（ユーザー）"] {
        varchar id PK "ID トークンの sub"
        varchar username UK
        varchar email "一意"
        boolean email_verified
        boolean enabled "false で無効化"
        bigint created_timestamp
    }
    client["client（クライアント）"] {
        varchar id PK
        varchar client_id UK "gm2-admin など"
        varchar name
        boolean public_client
        boolean enabled
    }
    federated_identity["federated_identity（外部 IdP 連携）"] {
        varchar identity_provider PK "google"
        varchar user_id PK, FK
        varchar federated_user_id "Google の sub"
    }
    offline_user_session["offline_user_session（ユーザーセッション）"] {
        varchar user_session_id PK "ID トークンの sid"
        varchar offline_flag PK "通常は 0"
        varchar user_id FK
        int created_on
        int last_session_refresh
    }
    event_entity["event_entity（イベント）"] {
        varchar id PK
        varchar type "LOGIN など"
        varchar user_id FK
        varchar client_id FK "client.client_id"
        varchar ip_address
        bigint event_time
    }
    offline_client_session["offline_client_session（クライアントセッション）"] {
        varchar user_session_id PK, FK
        varchar offline_flag PK, FK
        varchar client_id PK, FK "client.id"
    }
```

| テーブル | 1 行の単位 | 補足 |
|---|---|---|
| ユーザーテーブル（`user_entity`） | ユーザー | サービスがいくつあっても 1 ユーザー 1 行。パスワードは持たない |
| 外部 IdP 連携テーブル（`federated_identity`） | ユーザーと Google アカウントの組 | 外部 IdP は Google だけなので、1 ユーザー 1 行 |
| クライアントテーブル（`client`） | クライアント | Terraform の `clients` から作る（`gm2-admin` と `gm2-user` は別の行）。`account` など Keycloak 標準のクライアントも入っている |
| ユーザーセッションテーブル（`offline_user_session`） | ログイン中のセッション | 名前は offline だが、通常のログインもここに入る |
| クライアントセッションテーブル（`offline_client_session`） | セッションとクライアントの組 | 1 つのセッションで 2 クライアントにログインすると 2 行 |
| イベントテーブル（`event_entity`） | イベント | ログイン・ログアウトなどの履歴。90 日で消える |

**どのクライアントにログインしたか**は、ユーザーテーブルには入っていない。ログイン中なら `offline_client_session.client_id`、
過去のログインなら `event_entity.client_id` を見る。同じ `client_id` でも、前者には `client.id`（UUID）、
後者には `client.client_id`（`gm2-admin` など）が入っている。

## サービス側の DB

権限とサービスのデータは Keycloak に置かず、サービス側の DB で持つ。サービスのユーザーテーブルに `oidc_issuer` と `oidc_subject` を足して、
Keycloak のユーザーテーブルと紐付ける。

図は GM2 の例。[PR #2271](https://github.com/NUTFes/group-manager-2/pull/2271)（ドラフト）で追加するカラムとテーブルに「追加」と書いた。
同じ紐付け方を [gm2-mock](../examples/gm2-mock/README.md) で確かめてある。

```mermaid
%%{init: {"er": {"nodeSpacing": 50, "rankSpacing": 90, "entityPadding": 8}}}%%
erDiagram
    user_entity |o..o| users : "oidc_subject"
    users ||--o{ app_sessions : "user_id"

    user_entity["user_entity（Keycloak の DB）"] {
        varchar id PK
        varchar email
    }
    users["users（GM2 の DB）"] {
        bigint id PK
        varchar oidc_issuer UK "追加"
        varchar oidc_subject UK "追加。user_entity.id"
        varchar email UK
        int role_id "権限"
    }
    app_sessions["app_sessions（GM2 の DB。追加）"] {
        varchar id PK
        bigint user_id FK
        text refresh_token
        datetime access_token_expires_at
        datetime ended_at
    }
```

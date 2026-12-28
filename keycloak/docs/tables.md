# テーブル構成

共通認証基盤（Keycloak 26.8.4）の PostgreSQL と、サービス側の DB のテーブル構成。
Keycloak の DB は、E2E 環境（`test/e2e.sh`）を 2026年12月29日に動かして確かめた。

## よくある疑問

### どのテーブルを見ればいいか

Keycloak のテーブルは 101 個あるが、ログインまわりで見るのは[ログインに関わるテーブル](#ログインに関わるテーブル)の 6 個だけ。

### なぜ 101 個もあるのか

Keycloak は最初の起動時に、全機能分のテーブルをまとめて作る。作るテーブルを選ぶ設定はない。

- 使っていない機能の分が 31 個ある（ユーザーフェデレーション、認可サービス、組織）
- 設定も DB に入れる。リダイレクト URI やログインの手順など、設定のテーブルが 47 個ある
- 1 つのものを細かく分けて持つ。たとえばクライアント 1 つの設定は、`client`、`redirect_uris`、`web_origins`、`client_attributes`、`client_scope_client` の 5 テーブルに分かれる

### 使っていないテーブルを消してよいか

消さない。空のテーブルも Keycloak が使っているので、消すとユーザーの削除やバージョンアップが失敗する。

- E2E のあとに空だった 59 個のうち、36 個には E2E の中で SQL が発行されていた。ユーザーを 1 件削除するだけでも、そのうち 22 個に発行される
- バージョンアップのマイグレーションは、使っていない機能のテーブルも変更する。26.8.0 では組織のテーブル（`org_domain`）にカラムを足している
- 空の 59 個は合わせて約 1.5 MB なので、残しておいても困らない

## 図の見方

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## Keycloak の DB

101 テーブルを用途ごとに 14 のグループに分けた。グループ名のリンク先に、全カラムを載せた ERD がある。
E2E 環境で行が入っていたのは 42 個。

| グループ | テーブル数 | 内容 |
|---|---|---|
| [ユーザー](tables/users-clients-sessions.md#ユーザー) | 8 | ユーザーと、その属性・ロール・グループ・Google アカウントとの連携 |
| [クライアント](tables/users-clients-sessions.md#クライアント) | 8 | `gm2-admin` などのクライアントと、リダイレクト URI などの設定 |
| [セッション](tables/users-clients-sessions.md#セッション) | 6 | ログイン中のセッション、ログイン途中のセッション、失効したトークン |
| [イベント](tables/users-clients-sessions.md#イベント) | 2 | ログインなどの履歴と、管理操作の履歴 |
| [外部 IdP](tables/login-settings.md#外部-idp) | 4 | Google との接続の設定 |
| [ロールとグループ](tables/login-settings.md#ロールとグループ) | 6 | Keycloak のロールとグループ（サービスの権限は入れない） |
| [クライアントスコープと同意](tables/login-settings.md#クライアントスコープと同意) | 11 | トークンに入れるクレームの設定と、ユーザーの同意 |
| [認証フロー](tables/login-settings.md#認証フロー) | 6 | ログインの手順と必須アクションの設定 |
| [realm](tables/realm-server.md#realm) | 9 | トークンの有効期限やテーマなど、realm の設定 |
| [コンポーネント](tables/realm-server.md#コンポーネント) | 3 | 署名鍵などのプラグインの設定 |
| [サーバー管理](tables/realm-server.md#サーバー管理) | 7 | DB マイグレーションの履歴とクラスタの管理 |
| [ユーザーフェデレーション](tables/unused-features.md#ユーザーフェデレーション) | 15 | LDAP など外部のユーザーストレージとの連携。使っていない |
| [認可サービス](tables/unused-features.md#認可サービス) | 12 | リソースごとの認可を Keycloak で判定する機能。使っていない |
| [組織](tables/unused-features.md#組織) | 4 | 組織ごとにユーザーと IdP をまとめる機能。使っていない |

### 全体図

101 テーブルの参照関係。テーブル名と線だけを載せた。
`realm` への参照は 44 テーブルにあって線が多くなるので、`realm_` で始まるテーブルの分だけ引いた。

```mermaid
%%{init: {"themeVariables": {"fontSize": "22px"}, "er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    user_entity ||--o{ federated_identity : ""
    user_entity |o--o{ credential : ""
    user_entity ||--o{ user_attribute : ""
    user_entity ||--o{ user_role_mapping : ""
    user_entity ||--o{ user_group_membership : ""
    user_entity ||--o{ user_required_action : ""
    user_entity ||..o{ login_failure : ""
    user_entity ||..o{ offline_user_session : ""
    user_entity |o..o{ auth_session : ""
    user_entity |o..o{ event_entity : ""
    user_entity |o..o{ admin_event_entity : ""
    user_entity ||--o{ user_consent : ""
    user_entity ||--o{ user_ver_credential : ""
    user_entity ||--o{ issued_ver_credential : ""
    user_entity ||..o{ resource_server_perm_ticket : ""
    client |o..o{ user_entity : ""
    client ||--o{ client_attributes : ""
    client ||--o{ redirect_uris : ""
    client ||--o{ web_origins : ""
    client ||--o{ scope_mapping : ""
    client ||..o{ client_auth_flow_bindings : ""
    client ||--o{ client_node_registrations : ""
    client ||..o{ offline_client_session : ""
    client |o..o{ auth_session : ""
    client |o..o{ event_entity : ""
    client |o..o{ admin_event_entity : ""
    client |o..o{ keycloak_role : ""
    client ||..o{ client_scope_client : ""
    client |o--o{ protocol_mapper : ""
    client |o..o{ user_consent : ""
    client |o..o{ issued_ver_credential : ""
    client |o..o{ realm : ""
    client |o..o{ fed_user_consent : ""
    client |o..o{ fed_issued_ver_credential : ""
    client ||..o| resource_server : ""
    offline_user_session ||..o{ offline_client_session : ""
    offline_user_session |o..o{ event_entity : ""
    root_auth_session ||--o{ auth_session : ""
    identity_provider ||..o{ federated_identity : ""
    identity_provider ||--o{ identity_provider_config : ""
    identity_provider ||..o{ identity_provider_mapper : ""
    identity_provider ||..o{ broker_link : ""
    identity_provider |o--o{ org_domain : ""
    identity_provider ||--o{ org_identity_provider : ""
    identity_provider_mapper ||--o{ idp_mapper_config : ""
    keycloak_role ||..o{ user_role_mapping : ""
    keycloak_role ||..o{ scope_mapping : ""
    keycloak_role ||--o{ role_attribute : ""
    keycloak_role ||--o{ composite_role : ""
    keycloak_role ||--o{ composite_role : ""
    keycloak_role ||..o{ group_role_mapping : ""
    keycloak_role ||..o{ client_scope_role_mapping : ""
    keycloak_role |o..o{ realm : ""
    keycloak_role ||..o{ fed_user_role_mapping : ""
    keycloak_group ||..o{ user_group_membership : ""
    keycloak_group |o..o{ keycloak_group : ""
    keycloak_group ||--o{ group_attribute : ""
    keycloak_group ||--o{ group_role_mapping : ""
    keycloak_group ||..o| realm_default_groups : ""
    keycloak_group ||..o{ fed_user_group_membership : ""
    keycloak_group ||..o| org : ""
    client_scope ||--o{ client_scope_attributes : ""
    client_scope ||..o{ client_scope_client : ""
    client_scope ||--o{ client_scope_role_mapping : ""
    client_scope ||..o{ default_client_scope : ""
    client_scope |o--o{ protocol_mapper : ""
    client_scope ||..o{ user_consent_client_scope : ""
    client_scope ||..o{ user_ver_credential : ""
    client_scope ||..o{ fed_user_consent_cl_scope : ""
    client_scope ||..o{ fed_user_ver_credential : ""
    protocol_mapper ||--o{ protocol_mapper_config : ""
    user_consent ||--o{ user_consent_client_scope : ""
    user_ver_credential ||--o{ issued_ver_credential : ""
    authentication_flow |o..o{ client_auth_flow_bindings : ""
    authentication_flow |o..o{ identity_provider : ""
    authentication_flow |o..o{ identity_provider : ""
    authentication_flow |o--o{ authentication_execution : ""
    authentication_flow |o..o{ authentication_execution : ""
    authentication_flow |o..o{ realm : ""
    authenticator_config |o..o{ authentication_execution : ""
    authenticator_config ||..o{ authenticator_config_entry : ""
    required_action_provider ||..o{ required_action_config : ""
    realm ||--o{ realm_attribute : ""
    realm ||--o{ realm_default_groups : ""
    realm ||--o{ realm_enabled_event_types : ""
    realm ||--o{ realm_events_listeners : ""
    realm ||..o{ realm_localizations : ""
    realm ||--o{ realm_required_credential : ""
    realm ||--o{ realm_smtp_config : ""
    realm ||--o{ realm_supported_locales : ""
    component |o..o{ user_entity : ""
    component |o..o{ component : ""
    component ||--o{ component_config : ""
    component ||..o{ workflow_state : ""
    component |o..o{ workflow_state : ""
    component |o..o{ federated_user : ""
    component |o..o{ broker_link : ""
    component |o..o{ fed_user_attribute : ""
    component |o..o{ fed_user_credential : ""
    component |o..o{ fed_user_role_mapping : ""
    component |o..o{ fed_user_group_membership : ""
    component |o..o{ fed_user_required_action : ""
    component |o..o{ fed_user_consent : ""
    component |o..o{ fed_user_ver_credential : ""
    component ||..o{ fed_issued_ver_credential : ""
    federated_user ||..o{ broker_link : ""
    federated_user ||..o{ fed_user_attribute : ""
    federated_user ||..o{ fed_user_credential : ""
    federated_user ||..o{ fed_user_role_mapping : ""
    federated_user ||..o{ fed_user_group_membership : ""
    federated_user ||..o{ fed_user_required_action : ""
    federated_user ||..o{ fed_user_consent : ""
    federated_user ||..o{ fed_user_ver_credential : ""
    federated_user ||..o{ fed_issued_ver_credential : ""
    fed_user_consent ||..o{ fed_user_consent_cl_scope : ""
    fed_user_ver_credential ||--o{ fed_issued_ver_credential : ""
    user_federation_provider ||--o{ user_federation_config : ""
    user_federation_provider ||--o{ user_federation_mapper : ""
    user_federation_mapper ||--o{ user_federation_mapper_config : ""
    resource_server ||--o{ resource_server_resource : ""
    resource_server ||--o{ resource_server_scope : ""
    resource_server ||--o{ resource_server_policy : ""
    resource_server ||--o{ resource_server_perm_ticket : ""
    resource_server_resource ||--o{ resource_server_perm_ticket : ""
    resource_server_resource ||--o{ resource_attribute : ""
    resource_server_resource ||--o{ resource_uris : ""
    resource_server_resource ||--o{ resource_scope : ""
    resource_server_resource ||--o{ resource_policy : ""
    resource_server_scope |o--o{ resource_server_perm_ticket : ""
    resource_server_scope ||--o{ resource_scope : ""
    resource_server_scope ||--o{ scope_policy : ""
    resource_server_policy |o--o{ resource_server_perm_ticket : ""
    resource_server_policy ||--o{ resource_policy : ""
    resource_server_policy ||--o{ scope_policy : ""
    resource_server_policy ||--o{ associated_policy : ""
    resource_server_policy ||--o{ associated_policy : ""
    resource_server_policy ||--o{ policy_config : ""
    org |o--o{ keycloak_group : ""
    org ||--o{ org_domain : ""
    org ||--o{ org_identity_provider : ""
    org ||--o{ org_invitation : ""
    client_initial_access
    single_use_object
    revoked_token
    server_config
    migration_model
    databasechangelog
    databasechangeloglock
    jgroups_ping
    cluster_event
    outbox_entry
```

### ログインに関わるテーブル

101 個のうち、ログインに関わる 6 個の関係。カラムは主なものだけにした。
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

# テーブル構成

共通認証基盤（Keycloak 26.8.4）の PostgreSQL と、サービス側の DB のテーブル構成。
Keycloak の DB は、E2E 環境（`test/e2e.sh`）を 2026年12月29日に動かして確かめた。

図の見方:

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## Keycloak の DB

テーブルは 101 個あり、Keycloak が自動で作る。E2E 環境で行が入っていたのは 42 個で、残りは使っていない機能のテーブルなど。
用途ごとに 14 のグループに分け、[グループごとの ERD](#グループごとの-erd) に全カラムを載せた。

| グループ | テーブル数 | 内容 |
|---|---|---|
| [ユーザー](#ユーザー) | 8 | ユーザーと、その属性・ロール・グループ・Google アカウントとの連携 |
| [クライアント](#クライアント) | 8 | `gm2-admin` などのクライアントと、リダイレクト URI などの設定 |
| [セッション](#セッション) | 6 | ログイン中のセッション、ログイン途中のセッション、失効したトークン |
| [イベント](#イベント) | 2 | ログインなどの履歴と、管理操作の履歴 |
| [外部 IdP](#外部-idp) | 4 | Google との接続の設定 |
| [ロールとグループ](#ロールとグループ) | 6 | Keycloak のロールとグループ（サービスの権限は入れない） |
| [クライアントスコープと同意](#クライアントスコープと同意) | 11 | トークンに入れるクレームの設定と、ユーザーの同意 |
| [認証フロー](#認証フロー) | 6 | ログインの手順と必須アクションの設定 |
| [realm](#realm) | 9 | トークンの有効期限やテーマなど、realm の設定 |
| [コンポーネント](#コンポーネント) | 3 | 署名鍵などのプラグインの設定 |
| [サーバー管理](#サーバー管理) | 7 | DB マイグレーションの履歴とクラスタの管理 |
| [ユーザーフェデレーション](#ユーザーフェデレーション) | 15 | LDAP など外部のユーザーストレージとの連携。使っていない |
| [認可サービス](#認可サービス) | 12 | リソースごとの認可を Keycloak で判定する機能。使っていない |
| [組織](#組織) | 4 | 組織ごとにユーザーと IdP をまとめる機能。使っていない |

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

## グループごとの ERD

Keycloak の DB の 101 テーブルと、その全カラム。

### ユーザー

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    user_entity ||--o{ federated_identity : "user_id"
    user_entity |o--o{ credential : "user_id"
    user_entity ||--o{ user_attribute : "user_id"
    user_entity ||--o{ user_role_mapping : "user_id"
    user_entity ||--o{ user_group_membership : "user_id"
    user_entity ||--o{ user_required_action : "user_id"
    user_entity ||..o{ login_failure : "user_id"

    user_entity["user_entity（ユーザー）"] {
        varchar id PK "ID トークンの sub"
        varchar email
        varchar email_constraint UK
        boolean email_verified
        boolean enabled
        varchar federation_link FK "component.id"
        varchar first_name
        varchar last_name
        varchar realm_id FK, UK "realm.id"
        varchar username UK
        bigint created_timestamp
        varchar service_account_client_link FK "client.id"
        int not_before
        bigint last_modified_timestamp
    }
    federated_identity["federated_identity（外部 IdP 連携）"] {
        varchar identity_provider PK, FK "identity_provider.provider_alias"
        varchar realm_id FK "realm.id"
        varchar federated_user_id "Google の sub"
        varchar federated_username
        text token
        varchar user_id PK, FK
    }
    credential["credential（クレデンシャル）"] {
        varchar id PK
        bytea salt
        varchar type
        varchar user_id FK
        bigint created_date
        varchar user_label
        text secret_data
        text credential_data
        int priority
        int version
    }
    user_attribute["user_attribute（ユーザー属性）"] {
        varchar name
        varchar value
        varchar user_id FK
        varchar id PK
        bytea long_value_hash
        bytea long_value_hash_lower_case
        text long_value
    }
    user_role_mapping["user_role_mapping（ユーザーとロール）"] {
        varchar role_id PK, FK "keycloak_role.id"
        varchar user_id PK, FK
    }
    user_group_membership["user_group_membership（ユーザーとグループ）"] {
        varchar group_id PK, FK "keycloak_group.id"
        varchar user_id PK, FK
        varchar membership_type
    }
    user_required_action["user_required_action（未完了の必須アクション）"] {
        varchar user_id PK, FK
        varchar required_action PK
    }
    login_failure["login_failure（ログイン失敗回数）"] {
        varchar realm_id PK, FK "realm.id"
        varchar user_id PK, FK
        bigint failed_login_not_before
        int num_failures
        int num_temporary_lockouts
        bigint last_failure
        varchar last_ip_failure
        int num_secondary_auth_failures
    }
```

### クライアント

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    client ||--o{ client_attributes : "client_id"
    client ||--o{ redirect_uris : "client_id"
    client ||--o{ web_origins : "client_id"
    client ||--o{ scope_mapping : "client_id"
    client ||..o{ client_auth_flow_bindings : "client_id"
    client ||--o{ client_node_registrations : "client_id"

    client["client（クライアント）"] {
        varchar id PK
        boolean enabled
        boolean full_scope_allowed
        varchar client_id UK "gm2-admin など"
        int not_before
        boolean public_client
        varchar secret
        varchar base_url
        boolean bearer_only
        varchar management_url
        boolean surrogate_auth_required
        varchar realm_id FK, UK "realm.id"
        varchar protocol
        int node_rereg_timeout
        boolean frontchannel_logout
        boolean consent_required
        varchar name
        boolean service_accounts_enabled
        varchar client_authenticator_type
        varchar root_url
        varchar description
        varchar registration_token
        boolean standard_flow_enabled
        boolean implicit_flow_enabled
        boolean direct_access_grants_enabled
        boolean always_display_in_console
        bigint created_timestamp
        bigint last_modified_timestamp
    }
    client_attributes["client_attributes（クライアントの追加設定）"] {
        varchar client_id PK, FK
        varchar name PK
        text value
    }
    redirect_uris["redirect_uris（リダイレクト URI）"] {
        varchar client_id PK, FK
        varchar value PK
    }
    web_origins["web_origins（CORS の許可オリジン）"] {
        varchar client_id PK, FK
        varchar value PK
    }
    scope_mapping["scope_mapping（クライアントとロール）"] {
        varchar client_id PK, FK
        varchar role_id PK, FK "keycloak_role.id"
    }
    client_auth_flow_bindings["client_auth_flow_bindings（認証フローの上書き）"] {
        varchar client_id PK, FK
        varchar flow_id FK "authentication_flow.id"
        varchar binding_name PK
    }
    client_node_registrations["client_node_registrations（クラスタノードの登録）"] {
        varchar client_id PK, FK
        int value
        varchar name PK
    }
    client_initial_access["client_initial_access（初期アクセストークン）"] {
        varchar id PK
        varchar realm_id FK "realm.id"
        int timestamp
        int expiration
        int count
        int remaining_count
    }
```

### セッション

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    offline_user_session ||..o{ offline_client_session : "user_session_id, offline_flag"
    root_auth_session ||--o{ auth_session : "root_auth_session_id"

    offline_user_session["offline_user_session（ユーザーセッション）"] {
        varchar user_session_id PK "ID トークンの sid"
        varchar user_id FK "user_entity.id"
        varchar realm_id FK "realm.id"
        int created_on
        varchar offline_flag PK "通常のログインは 0"
        text data
        int last_session_refresh
        varchar broker_session_id
        int version
        boolean remember_me
        smallint session_bucket
        bigint last_session_refresh_coarse
    }
    offline_client_session["offline_client_session（クライアントセッション）"] {
        varchar user_session_id PK, FK
        varchar client_id PK, FK "client.id"
        varchar offline_flag PK, FK
        int timestamp
        text data
        varchar client_storage_provider PK
        varchar external_client_id PK
        int version
        varchar realm_id FK "realm.id"
    }
    root_auth_session["root_auth_session（ログイン途中のセッション）"] {
        varchar id PK
        varchar realm_id FK "realm.id"
        bigint timestamp
        int version
        smallint session_bucket
        bigint created_on
        bigint timestamp_coarse
    }
    auth_session["auth_session（ログイン途中のタブ）"] {
        varchar root_auth_session_id PK, FK
        varchar tab_id PK
        varchar client_uuid FK "client.id"
        varchar auth_user_id FK "user_entity.id"
        bigint timestamp
        int version
        text redirect_uri
        varchar action
        varchar protocol
        text client_scopes
        text execution_status
        text client_notes
        text auth_notes
        text required_actions
        text user_session_notes
    }
    single_use_object["single_use_object（1 回限りのコードなど）"] {
        varchar id PK
        text notes
        bigint expire
    }
    revoked_token["revoked_token（失効したトークン）"] {
        varchar id PK
        bigint expire
    }
```

### イベント

```mermaid
%%{init: {"layout": "elk.rectpacking", "er": {"entityPadding": 8}}}%%
erDiagram
    event_entity["event_entity（イベント）"] {
        varchar id PK
        varchar client_id FK "client.client_id"
        varchar details_json
        varchar error
        varchar ip_address
        varchar realm_id FK "realm.id"
        varchar session_id FK "offline_user_session.user_session_id"
        bigint event_time
        varchar type "LOGIN など"
        varchar user_id FK "user_entity.id"
        text details_json_long_value
    }
    admin_event_entity["admin_event_entity（管理イベント）"] {
        varchar id PK
        bigint admin_event_time
        varchar realm_id FK "realm.id"
        varchar operation_type
        varchar auth_realm_id FK "realm.id"
        varchar auth_client_id FK "client.id"
        varchar auth_user_id FK "user_entity.id"
        varchar ip_address
        varchar resource_path
        text representation
        varchar error
        varchar resource_type
        text details_json
    }
```

### 外部 IdP

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    identity_provider ||--o{ identity_provider_config : "identity_provider_id"
    identity_provider ||..o{ identity_provider_mapper : "idp_alias"
    identity_provider_mapper ||--o{ idp_mapper_config : "idp_mapper_id"

    identity_provider["identity_provider（外部 IdP）"] {
        varchar internal_id PK
        boolean enabled
        varchar provider_alias UK
        varchar provider_id
        boolean store_token
        boolean authenticate_by_default
        varchar realm_id FK, UK "realm.id"
        boolean add_token_role
        boolean trust_email
        varchar first_broker_login_flow_id FK "authentication_flow.id"
        varchar post_broker_login_flow_id FK "authentication_flow.id"
        varchar provider_display_name
        boolean link_only
        boolean hide_on_login
    }
    identity_provider_config["identity_provider_config（IdP の設定値）"] {
        varchar identity_provider_id PK, FK
        text value
        varchar name PK
    }
    identity_provider_mapper["identity_provider_mapper（IdP マッパー）"] {
        varchar id PK
        varchar name
        varchar idp_alias FK "identity_provider.provider_alias"
        varchar idp_mapper_name
        varchar realm_id FK "realm.id"
    }
    idp_mapper_config["idp_mapper_config（マッパーの設定値）"] {
        varchar idp_mapper_id PK, FK
        text value
        varchar name PK
    }
```

### ロールとグループ

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    keycloak_role ||--o{ role_attribute : "role_id"
    keycloak_role ||--o{ composite_role : "composite"
    keycloak_role ||--o{ composite_role : "child_role"
    keycloak_role ||..o{ group_role_mapping : "role_id"
    keycloak_group |o..o{ keycloak_group : "parent_group"
    keycloak_group ||--o{ group_attribute : "group_id"
    keycloak_group ||--o{ group_role_mapping : "group_id"

    keycloak_role["keycloak_role（ロール）"] {
        varchar id PK
        varchar client_realm_constraint UK
        boolean client_role
        varchar description
        varchar name UK
        varchar realm_id FK "realm.id"
        varchar client FK "client.id"
        varchar realm FK "realm.id"
    }
    role_attribute["role_attribute（ロール属性）"] {
        varchar id PK
        varchar role_id FK
        varchar name
        varchar value
    }
    composite_role["composite_role（複合ロール）"] {
        varchar composite PK, FK
        varchar child_role PK, FK
    }
    keycloak_group["keycloak_group（グループ）"] {
        varchar id PK
        varchar name UK
        varchar parent_group FK, UK "最上位は空白"
        varchar realm_id FK, UK "realm.id"
        int type
        varchar description
        varchar org_id FK "org.id"
        bigint created_timestamp
        bigint last_modified_timestamp
    }
    group_attribute["group_attribute（グループ属性）"] {
        varchar id PK
        varchar name
        varchar value
        varchar group_id FK
    }
    group_role_mapping["group_role_mapping（グループとロール）"] {
        varchar role_id PK, FK
        varchar group_id PK, FK
    }
```

### クライアントスコープと同意

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    client_scope ||--o{ client_scope_attributes : "scope_id"
    client_scope ||..o{ client_scope_client : "scope_id"
    client_scope ||--o{ client_scope_role_mapping : "scope_id"
    client_scope ||..o{ default_client_scope : "scope_id"
    client_scope |o--o{ protocol_mapper : "client_scope_id"
    client_scope ||..o{ user_consent_client_scope : "scope_id"
    client_scope ||..o{ user_ver_credential : "client_scope_id"
    protocol_mapper ||--o{ protocol_mapper_config : "protocol_mapper_id"
    user_consent ||--o{ user_consent_client_scope : "user_consent_id"
    user_ver_credential ||--o{ issued_ver_credential : "ver_credential_id"

    client_scope["client_scope（クライアントスコープ）"] {
        varchar id PK
        varchar name UK
        varchar realm_id FK, UK "realm.id"
        varchar description
        varchar protocol
    }
    client_scope_attributes["client_scope_attributes（スコープの追加設定）"] {
        varchar scope_id PK, FK
        varchar value
        varchar name PK
    }
    client_scope_client["client_scope_client（クライアントとスコープ）"] {
        varchar client_id PK, FK "client.id"
        varchar scope_id PK, FK
        boolean default_scope
    }
    client_scope_role_mapping["client_scope_role_mapping（スコープとロール）"] {
        varchar scope_id PK, FK
        varchar role_id PK, FK "keycloak_role.id"
    }
    default_client_scope["default_client_scope（realm の既定スコープ）"] {
        varchar realm_id PK, FK "realm.id"
        varchar scope_id PK, FK
        boolean default_scope
    }
    protocol_mapper["protocol_mapper（プロトコルマッパー）"] {
        varchar id PK
        varchar name
        varchar protocol
        varchar protocol_mapper_name
        varchar client_id FK "client.id"
        varchar client_scope_id FK
    }
    protocol_mapper_config["protocol_mapper_config（マッパーの設定値）"] {
        varchar protocol_mapper_id PK, FK
        text value
        varchar name PK
    }
    user_consent["user_consent（クライアントへの同意）"] {
        varchar id PK
        varchar client_id FK, UK "client.id"
        varchar user_id FK, UK "user_entity.id"
        bigint created_date
        bigint last_updated_date
        varchar client_storage_provider UK
        varchar external_client_id UK
    }
    user_consent_client_scope["user_consent_client_scope（同意したスコープ）"] {
        varchar user_consent_id PK, FK
        varchar scope_id PK, FK
        varchar parameter PK
    }
    user_ver_credential["user_ver_credential（Verifiable Credential）"] {
        varchar id PK
        varchar client_scope_id FK, UK
        varchar user_id FK, UK "user_entity.id"
        varchar revision
        bigint created_date
        bigint updated_date
        text user_attributes
        int version
    }
    issued_ver_credential["issued_ver_credential（発行済み Verifiable Credential）"] {
        varchar id PK
        varchar user_id FK "user_entity.id"
        varchar ver_credential_id FK
        bigint issued_at
        bigint expires_at
        varchar client_id FK "client.id"
        varchar revision
    }
```

### 認証フロー

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    authentication_flow |o--o{ authentication_execution : "flow_id"
    authentication_flow |o..o{ authentication_execution : "auth_flow_id"
    authenticator_config |o..o{ authentication_execution : "auth_config"
    authenticator_config ||..o{ authenticator_config_entry : "authenticator_id"
    required_action_provider ||..o{ required_action_config : "required_action_id"

    authentication_flow["authentication_flow（認証フロー）"] {
        varchar id PK
        varchar alias
        varchar description
        varchar realm_id FK "realm.id"
        varchar provider_id
        boolean top_level
        boolean built_in
    }
    authentication_execution["authentication_execution（フローのステップ）"] {
        varchar id PK
        varchar alias
        varchar authenticator
        varchar realm_id FK "realm.id"
        varchar flow_id FK
        int requirement
        int priority
        boolean authenticator_flow
        varchar auth_flow_id FK
        varchar auth_config FK
    }
    authenticator_config["authenticator_config（ステップの設定）"] {
        varchar id PK
        varchar alias
        varchar realm_id FK "realm.id"
    }
    authenticator_config_entry["authenticator_config_entry（ステップの設定値）"] {
        varchar authenticator_id PK, FK
        text value
        varchar name PK
    }
    required_action_provider["required_action_provider（必須アクションの定義）"] {
        varchar id PK
        varchar alias
        varchar name
        varchar realm_id FK "realm.id"
        boolean enabled
        boolean default_action
        varchar provider_id
        int priority
    }
    required_action_config["required_action_config（必須アクションの設定値）"] {
        varchar required_action_id PK, FK
        text value
        varchar name PK
    }
```

### realm

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    realm ||--o{ realm_attribute : "realm_id"
    realm ||--o{ realm_default_groups : "realm_id"
    realm ||--o{ realm_enabled_event_types : "realm_id"
    realm ||--o{ realm_events_listeners : "realm_id"
    realm ||..o{ realm_localizations : "realm_id"
    realm ||--o{ realm_required_credential : "realm_id"
    realm ||--o{ realm_smtp_config : "realm_id"
    realm ||--o{ realm_supported_locales : "realm_id"

    realm["realm（realm の基本設定）"] {
        varchar id PK
        int access_code_lifespan
        int user_action_lifespan
        int access_token_lifespan
        varchar account_theme
        varchar admin_theme
        varchar email_theme
        boolean enabled
        boolean events_enabled
        bigint events_expiration
        varchar login_theme
        varchar name UK
        int not_before
        varchar password_policy
        boolean registration_allowed
        boolean remember_me
        boolean reset_password_allowed
        boolean social
        varchar ssl_required
        int sso_idle_timeout
        int sso_max_lifespan
        boolean update_profile_on_soc_login
        boolean verify_email
        varchar master_admin_client FK "client.id"
        int login_lifespan
        boolean internationalization_enabled
        varchar default_locale
        boolean reg_email_as_username
        boolean admin_events_enabled
        boolean admin_events_details_enabled
        boolean edit_username_allowed
        int otp_policy_counter
        int otp_policy_window
        int otp_policy_period
        int otp_policy_digits
        varchar otp_policy_alg
        varchar otp_policy_type
        varchar browser_flow FK "authentication_flow.id"
        varchar registration_flow FK "authentication_flow.id"
        varchar direct_grant_flow FK "authentication_flow.id"
        varchar reset_credentials_flow FK "authentication_flow.id"
        varchar client_auth_flow FK "authentication_flow.id"
        int offline_session_idle_timeout
        boolean revoke_refresh_token
        int access_token_life_implicit
        boolean login_with_email_allowed
        boolean duplicate_emails_allowed
        varchar docker_auth_flow FK "authentication_flow.id"
        int refresh_token_max_reuse
        boolean allow_user_managed_access
        int sso_max_lifespan_remember_me
        int sso_idle_timeout_remember_me
        varchar default_role FK "keycloak_role.id"
        varchar display_name
    }
    realm_attribute["realm_attribute（realm の追加設定）"] {
        varchar name PK
        varchar realm_id PK, FK
        text value
    }
    realm_default_groups["realm_default_groups（既定のグループ）"] {
        varchar realm_id PK, FK
        varchar group_id PK, FK, UK "keycloak_group.id"
    }
    realm_enabled_event_types["realm_enabled_event_types（記録するイベントの種類）"] {
        varchar realm_id PK, FK
        varchar value PK
    }
    realm_events_listeners["realm_events_listeners（イベントリスナー）"] {
        varchar realm_id PK, FK
        varchar value PK
    }
    realm_localizations["realm_localizations（文言の上書き）"] {
        varchar realm_id PK, FK
        varchar locale PK
        text texts
    }
    realm_required_credential["realm_required_credential（必須クレデンシャル）"] {
        varchar type PK
        varchar form_label
        boolean input
        boolean secret
        varchar realm_id PK, FK
    }
    realm_smtp_config["realm_smtp_config（SMTP 設定）"] {
        varchar realm_id PK, FK
        varchar value
        varchar name PK
    }
    realm_supported_locales["realm_supported_locales（対応ロケール）"] {
        varchar realm_id PK, FK
        varchar value PK
    }
```

### コンポーネント

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    component |o..o{ component : "parent_id"
    component ||--o{ component_config : "component_id"
    component ||..o{ workflow_state : "workflow_id"
    component |o..o{ workflow_state : "scheduled_step_id"

    component["component（コンポーネント）"] {
        varchar id PK
        varchar name
        varchar parent_id FK "realm.id か component.id"
        varchar provider_id
        varchar provider_type
        varchar realm_id FK "realm.id"
        varchar sub_type
    }
    component_config["component_config（コンポーネントの設定値）"] {
        varchar id PK
        varchar component_id FK
        varchar name
        text value
    }
    workflow_state["workflow_state（ワークフローの実行状態）"] {
        varchar execution_id PK
        varchar resource_id UK "user_entity.id か client.id"
        varchar workflow_id FK, UK
        varchar resource_type
        varchar scheduled_step_id FK
        bigint scheduled_step_timestamp
    }
```

### サーバー管理

```mermaid
%%{init: {"layout": "elk.rectpacking", "er": {"entityPadding": 8}}}%%
erDiagram
    server_config["server_config（サーバー設定）"] {
        varchar server_config_key PK
        text value
        int version
    }
    migration_model["migration_model（Keycloak のバージョン）"] {
        varchar id PK
        varchar version UK
        bigint update_time UK
    }
    databasechangelog["databasechangelog（Liquibase の適用履歴）"] {
        varchar id
        varchar author
        varchar filename
        timestamp dateexecuted
        int orderexecuted
        varchar exectype
        varchar md5sum
        varchar description
        varchar comments
        varchar tag
        varchar liquibase
        varchar contexts
        varchar labels
        varchar deployment_id
    }
    databasechangeloglock["databasechangeloglock（Liquibase のロック）"] {
        int id PK
        boolean locked
        timestamp lockgranted
        varchar lockedby
    }
    jgroups_ping["jgroups_ping（クラスタのノード）"] {
        varchar address PK
        varchar name
        varchar cluster_name
        varchar ip
        boolean coord
        bigint last_update
        varchar coordinated_by
    }
    cluster_event["cluster_event（クラスタ間のイベント）"] {
        varchar id PK
        varchar target_cluster PK
        varchar sender_cluster
        oid event_data
        bigint created_at
    }
    outbox_entry["outbox_entry（送信待ちメッセージ）"] {
        varchar id PK
        varchar entry_kind UK
        varchar realm_id FK "realm.id"
        varchar owner_id UK
        varchar container_id
        varchar correlation_id UK
        varchar entry_type
        text payload
        text metadata
        varchar status
        int attempts
        timestamp next_attempt_at
        varchar last_error
        timestamp created_at
        timestamp delivered_at
    }
```

### ユーザーフェデレーション

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    federated_user ||..o{ broker_link : "user_id"
    federated_user ||..o{ fed_user_attribute : "user_id"
    federated_user ||..o{ fed_user_credential : "user_id"
    federated_user ||..o{ fed_user_role_mapping : "user_id"
    federated_user ||..o{ fed_user_group_membership : "user_id"
    federated_user ||..o{ fed_user_required_action : "user_id"
    federated_user ||..o{ fed_user_consent : "user_id"
    federated_user ||..o{ fed_user_ver_credential : "user_id"
    federated_user ||..o{ fed_issued_ver_credential : "user_id"
    fed_user_consent ||..o{ fed_user_consent_cl_scope : "user_consent_id"
    fed_user_ver_credential ||--o{ fed_issued_ver_credential : "ver_credential_id"
    user_federation_provider ||--o{ user_federation_config : "user_federation_provider_id"
    user_federation_provider ||--o{ user_federation_mapper : "federation_provider_id"
    user_federation_mapper ||--o{ user_federation_mapper_config : "user_federation_mapper_id"

    federated_user["federated_user（外部ストレージのユーザー）"] {
        varchar id PK
        varchar storage_provider_id FK "component.id"
        varchar realm_id FK "realm.id"
    }
    broker_link["broker_link（外部 IdP 連携）"] {
        varchar identity_provider PK, FK "identity_provider.provider_alias"
        varchar storage_provider_id FK "component.id"
        varchar realm_id FK "realm.id"
        varchar broker_user_id
        varchar broker_username
        text token
        varchar user_id PK, FK
    }
    fed_user_attribute["fed_user_attribute（ユーザー属性）"] {
        varchar id PK
        varchar name
        varchar user_id FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
        varchar value
        bytea long_value_hash
        bytea long_value_hash_lower_case
        text long_value
    }
    fed_user_credential["fed_user_credential（クレデンシャル）"] {
        varchar id PK
        bytea salt
        varchar type
        bigint created_date
        varchar user_id FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
        varchar user_label
        text secret_data
        text credential_data
        int priority
    }
    fed_user_role_mapping["fed_user_role_mapping（ユーザーとロール）"] {
        varchar role_id PK, FK "keycloak_role.id"
        varchar user_id PK, FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
    }
    fed_user_group_membership["fed_user_group_membership（ユーザーとグループ）"] {
        varchar group_id PK, FK "keycloak_group.id"
        varchar user_id PK, FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
    }
    fed_user_required_action["fed_user_required_action（未完了の必須アクション）"] {
        varchar required_action PK
        varchar user_id PK, FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
    }
    fed_user_consent["fed_user_consent（クライアントへの同意）"] {
        varchar id PK
        varchar client_id FK "client.id"
        varchar user_id FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
        bigint created_date
        bigint last_updated_date
        varchar client_storage_provider
        varchar external_client_id
    }
    fed_user_consent_cl_scope["fed_user_consent_cl_scope（同意したスコープ）"] {
        varchar user_consent_id PK, FK
        varchar scope_id PK, FK "client_scope.id"
        varchar parameter PK
    }
    fed_user_ver_credential["fed_user_ver_credential（Verifiable Credential）"] {
        varchar id PK
        varchar user_id FK, UK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
        varchar client_scope_id FK, UK "client_scope.id"
        varchar revision
        text user_attributes
        bigint created_date
        bigint updated_date
        int version
    }
    fed_issued_ver_credential["fed_issued_ver_credential（発行済み Verifiable Credential）"] {
        varchar id PK
        varchar user_id FK
        varchar realm_id FK "realm.id"
        varchar storage_provider_id FK "component.id"
        varchar ver_credential_id FK
        bigint issued_at
        bigint expires_at
        varchar client_id FK "client.id"
        varchar revision
    }
    user_federation_provider["user_federation_provider（旧方式の接続先）"] {
        varchar id PK
        int changed_sync_period
        varchar display_name
        int full_sync_period
        int last_sync
        int priority
        varchar provider_name
        varchar realm_id FK "realm.id"
    }
    user_federation_config["user_federation_config（旧方式の設定値）"] {
        varchar user_federation_provider_id PK, FK
        varchar value
        varchar name PK
    }
    user_federation_mapper["user_federation_mapper（旧方式のマッパー）"] {
        varchar id PK
        varchar name
        varchar federation_provider_id FK
        varchar federation_mapper_type
        varchar realm_id FK "realm.id"
    }
    user_federation_mapper_config["user_federation_mapper_config（旧方式のマッパーの設定値）"] {
        varchar user_federation_mapper_id PK, FK
        varchar value
        varchar name PK
    }
```

### 認可サービス

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    resource_server ||--o{ resource_server_resource : "resource_server_id"
    resource_server ||--o{ resource_server_scope : "resource_server_id"
    resource_server ||--o{ resource_server_policy : "resource_server_id"
    resource_server ||--o{ resource_server_perm_ticket : "resource_server_id"
    resource_server_resource ||--o{ resource_server_perm_ticket : "resource_id"
    resource_server_resource ||--o{ resource_attribute : "resource_id"
    resource_server_resource ||--o{ resource_uris : "resource_id"
    resource_server_resource ||--o{ resource_scope : "resource_id"
    resource_server_resource ||--o{ resource_policy : "resource_id"
    resource_server_scope |o--o{ resource_server_perm_ticket : "scope_id"
    resource_server_scope ||--o{ resource_scope : "scope_id"
    resource_server_scope ||--o{ scope_policy : "scope_id"
    resource_server_policy |o--o{ resource_server_perm_ticket : "policy_id"
    resource_server_policy ||--o{ resource_policy : "policy_id"
    resource_server_policy ||--o{ scope_policy : "policy_id"
    resource_server_policy ||--o{ associated_policy : "associated_policy_id"
    resource_server_policy ||--o{ associated_policy : "policy_id"
    resource_server_policy ||--o{ policy_config : "policy_id"

    resource_server["resource_server（リソースサーバー）"] {
        varchar id PK, FK "client.id"
        boolean allow_rs_remote_mgmt
        smallint policy_enforce_mode
        smallint decision_strategy
    }
    resource_server_resource["resource_server_resource（リソース）"] {
        varchar id PK
        varchar name UK
        varchar type
        varchar icon_uri
        varchar owner UK "user_entity.id か client.id"
        varchar resource_server_id FK, UK
        boolean owner_managed_access
        varchar display_name
    }
    resource_server_scope["resource_server_scope（認可スコープ）"] {
        varchar id PK
        varchar name UK
        varchar icon_uri
        varchar resource_server_id FK, UK
        varchar display_name
    }
    resource_server_policy["resource_server_policy（ポリシー）"] {
        varchar id PK
        varchar name UK
        varchar description
        varchar type
        smallint decision_strategy
        smallint logic
        varchar resource_server_id FK, UK
        varchar owner "user_entity.id か client.id"
    }
    resource_server_perm_ticket["resource_server_perm_ticket（パーミッションチケット）"] {
        varchar id PK
        varchar owner UK "user_entity.id か client.id"
        varchar requester FK, UK "user_entity.id"
        bigint created_timestamp
        bigint granted_timestamp
        varchar resource_id FK, UK
        varchar scope_id FK, UK
        varchar resource_server_id FK, UK
        varchar policy_id FK
    }
    resource_attribute["resource_attribute（リソース属性）"] {
        varchar id PK
        varchar name
        varchar value
        varchar resource_id FK
    }
    resource_uris["resource_uris（リソースの URI）"] {
        varchar resource_id PK, FK
        varchar value PK
    }
    resource_scope["resource_scope（リソースとスコープ）"] {
        varchar resource_id PK, FK
        varchar scope_id PK, FK
    }
    resource_policy["resource_policy（リソースとポリシー）"] {
        varchar resource_id PK, FK
        varchar policy_id PK, FK
    }
    scope_policy["scope_policy（スコープとポリシー）"] {
        varchar scope_id PK, FK
        varchar policy_id PK, FK
    }
    associated_policy["associated_policy（ポリシー同士の関連）"] {
        varchar policy_id PK, FK
        varchar associated_policy_id PK, FK
    }
    policy_config["policy_config（ポリシーの設定値）"] {
        varchar policy_id PK, FK
        varchar name PK
        text value
    }
```

### 組織

```mermaid
%%{init: {"er": {"entityPadding": 8}, "elk": {"lineHops": false}}}%%
erDiagram
    direction LR
    org ||--o{ org_domain : "org_id"
    org ||--o{ org_identity_provider : "organization_id"
    org ||--o{ org_invitation : "organization_id"

    org["org（組織）"] {
        varchar id PK
        boolean enabled
        varchar realm_id FK, UK "realm.id"
        varchar group_id FK, UK "keycloak_group.id"
        varchar name UK
        varchar description
        varchar alias UK
        varchar redirect_url
    }
    org_domain["org_domain（組織のドメイン）"] {
        varchar id PK
        varchar name PK, UK
        boolean verified
        varchar org_id FK
        varchar realm_id FK, UK "realm.id"
        varchar idp_id FK "identity_provider.internal_id"
        boolean auto_redirect
    }
    org_identity_provider["org_identity_provider（組織と IdP）"] {
        varchar organization_id PK, FK
        varchar identity_provider_id PK, FK "identity_provider.internal_id"
        boolean auto_membership
        varchar membership_type
    }
    org_invitation["org_invitation（組織への招待）"] {
        varchar id PK
        varchar organization_id FK, UK
        varchar email UK
        varchar first_name
        varchar last_name
        int created_at
        int expires_at
        varchar invite_link
    }
```

# ERD: ユーザー、クライアント、セッション、イベント

[テーブル構成](../tables.md)で分けた 14 グループのうち 4 つの ERD。全カラムを載せた。

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## ユーザー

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

## クライアント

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

## セッション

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

## イベント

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

# ERD: realm、コンポーネント、サーバー管理

[テーブル構成](../tables.md)で分けた 14 グループのうち 3 つの ERD。全カラムを載せた。

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## realm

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

## コンポーネント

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

## サーバー管理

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

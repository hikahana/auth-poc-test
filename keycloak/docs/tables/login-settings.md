# ERD: 外部 IdP、ロールとグループ、クライアントスコープと同意、認証フロー

[テーブル構成](../tables.md)で分けた 14 グループのうち 4 つの ERD。全カラムを載せた。

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## 外部 IdP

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

## ロールとグループ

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

## クライアントスコープと同意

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

## 認証フロー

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

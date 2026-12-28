# ERD: ユーザーフェデレーション、認可サービス、組織

[テーブル構成](../tables.md)で分けた 14 グループのうち 3 つの ERD。全カラムを載せた。
どれも今は使っていない機能のテーブル。

- 実線は外部キー制約があるもの、破線は制約がなく値だけで参照しているもの
- 線に付いている名前は、参照しているカラム
- 図に載っていないテーブルへの参照は、`FK` の右に参照先を書いた

## ユーザーフェデレーション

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

## 認可サービス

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

## 組織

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

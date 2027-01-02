# auth-poc-test

NUTFes の各サービスが共通で使うログイン（NUTMEG 共通認証基盤）の PoC。Keycloak で作っている。

| 見たいもの | 場所 |
|---|---|
| 構成、設定、動かし方、プロダクト側でやること | [keycloak/README.md](keycloak/README.md) |
| 本番の立ち上げから運用までの手順 | [keycloak/docs/production-runbook.md](keycloak/docs/production-runbook.md) |
| GM2 をつなぐ例（手元で試せる） | [keycloak/examples/gm2-mock](keycloak/examples/gm2-mock/README.md) |

最初に作った Firebase 版（Go）は削除した。コードは[削除する前のコミット](https://github.com/hikahana/auth-poc-test/tree/86d1d615f318d3cf67ed34df1f22886f16d4139f)で見られる。

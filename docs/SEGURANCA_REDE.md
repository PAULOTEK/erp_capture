# Segurança de rede, portas e segredos

Princípio: **negar por padrão**. Nada é liberado no firewall nem no cluster sem estar nesta
matriz. Nenhuma porta de banco de dados atravessa o firewall perimetral.

## 1. Matriz de portas — firewall perimetral (WAN -> DMZ)

| Origem | Destino | Porta | Protocolo | Uso | Ação |
| --- | --- | --- | --- | --- | --- |
| Internet | VIP do Ingress | 443 | TCP/TLS | Acesso ao ERP (web) | PERMITIR |
| Internet | VIP do Ingress | 80 | TCP | Somente redirect 301 -> 443 | PERMITIR |
| Internet | qualquer | 3306 | TCP | MariaDB | **BLOQUEAR** |
| Internet | qualquer | 22 | TCP | SSH | **BLOQUEAR** (só via bastion na LAN) |
| Internet | qualquer | 6443 | TCP | API do Kubernetes | **BLOQUEAR** |
| Internet | qualquer | 10250 | TCP | kubelet | **BLOQUEAR** |
| Internet | qualquer | 9090/3000 | TCP | Prometheus/Grafana | **BLOQUEAR** |
| Internet | qualquer | 8080 | TCP | UI do Airflow | **BLOQUEAR** |

## 2. Matriz de portas — firewall interno (LAN -> cluster)

| Origem | Destino | Porta | Uso | Ação |
| --- | --- | --- | --- | --- |
| Sub-rede das lojas / estações | VIP do Ingress | 443 | ERP | PERMITIR |
| Estações do BI (lista fixa de IPs) | Service `mariadb-ro` | 3306 | Leitura das views `erp_bi_*` | PERMITIR (só IPs listados) |
| Bastion (2FA) | Nós do cluster | 22 | Administração | PERMITIR |
| Rede de administração | API do cluster | 6443 | `kubectl` | PERMITIR |
| Rede de administração (`10.20.30.0/28`) | VIP do Ingress (`airflow.interno.local`) | 443 | UI do Airflow | PERMITIR (só esse bloco) |
| Qualquer outra origem | 3306 | 3306 | — | **BLOQUEAR** |

O acesso do BI usa a conta `bi_reader`, que só tem `SELECT` nas views `erp_bi_*` — nunca nas
tabelas OLTP.

## 3. Portas internas do cluster

| Componente | Porta | Exposição |
| --- | --- | --- |
| `erp` (app) | 8080 | ClusterIP; só o Ingress alcança |
| `erp` (métricas) | 9100 | ClusterIP; só o Prometheus alcança |
| `mariadb` | 3306 | ClusterIP headless; só `erp` e o pipeline alcançam |
| `mariadb` (exporter) | 9104 | ClusterIP; só o Prometheus alcança |
| pipeline (pods de tarefa) | — | Não abre porta de escuta |
| `airflow-webserver` | 8080 | ClusterIP; só o Ingress restrito alcança |
| `airflow-metadb` (PostgreSQL) | 5432 | ClusterIP; só scheduler/webserver alcançam |

## 4. NetworkPolicies (`k8s/base/40-networkpolicies.yaml`)

1. `00-default-deny` no namespace `erp`: bloqueia todo ingress e egress não declarado.
2. `01-permitir-dns`: egress UDP/TCP 53 para o `kube-dns`.
3. `10-ingress-para-erp-app`: entrada em `erp:8080` apenas de pods do namespace `ingress-nginx`.
4. `11-mariadb-somente-erp-e-pipeline`: entrada em `mariadb:3306` apenas dos pods com
   `app.kubernetes.io/name=erp-app` e `app.kubernetes.io/part-of=erp-pipeline`.
5. `12-egress-erp-app-para-mariadb`: o ERP só faz egress para `mariadb:3306`, DNS e os
   IPs/portas declarados de integrações (ex.: SEFAZ 443 para emissão de NF-e).
6. `13-egress-pipeline-para-mariadb`: o pipeline só faz egress para `mariadb:3306` e DNS —
   sem saída para internet.
7. `14-bi-leitura-mariadb` e `15-metricas-observabilidade`: BI por IP e Prometheus.
8. `16-ingress-para-airflow-webserver` / `17-airflow-metadb`: UI só do `ingress-nginx`;
   `5432` só do scheduler/webserver.
9. `18-egress-airflow`: o Airflow só sai para DNS, a metadb e a API do Kubernetes
   (`10.20.10.10/32:6443` é **placeholder** — troque pelo IP do control plane). Ele não
   alcança o MariaDB: quem acessa o banco são os pods de tarefa que ele cria.

O Airflow usa `ServiceAccount airflow` com Role restrita a `pods`, `pods/log` e `pods/exec`
no namespace `erp` — sem permissão cluster-wide e sem acesso a Secrets do ERP.

O CNI precisa suportar NetworkPolicy (Calico ou Cilium). Com Flannel puro as policies são
ignoradas silenciosamente — validar com `kubectl exec` tentando conexão negada.

## 5. TLS

- Ingress com TLS 1.2/1.3, cifras AEAD, HSTS, redirect de HTTP.
- Certificado da PKI interna (ou `cert-manager` com CA corporativa) no Secret `erp-tls`.
- MariaDB com `require_secure_transport=ON`: aplicação, pipeline e BI conectam com
  `ssl_mode=VERIFY_CA` usando a CA em `mariadb-ca`.

## 6. Segredos

- Nada de senha em imagem, ConfigMap ou repositório. `.env.example` só tem placeholders.
- Kubernetes Secrets criados fora do Git (`kubectl create secret` ou SealedSecrets/Vault);
  os manifests referenciam por nome apenas.
- Contas de banco separadas por função, cada uma com o mínimo:

| Conta | Privilégios |
| --- | --- |
| `erp_app` | `SELECT, INSERT, UPDATE, DELETE` em `erp.*` |
| `erp_capture` | `SELECT` em `erp.*`; `SELECT, INSERT` em `erp_bronze.*`; `REPLICATION CLIENT/SLAVE` (modo binlog) |
| `erp_transform` | `SELECT` em `erp_bronze.*`; DML completo em `erp_silver.*` e `erp_gold.*` |
| `bi_reader` | `SELECT` só nas views `erp_bi_*` / `erp_marketplace_*` |
| `backup` | `SELECT, RELOAD, PROCESS, LOCK TABLES, REPLICATION CLIENT` |

Rotação de senhas a cada 90 dias; `mysql_native_password` desabilitado para contas humanas.

## 7. Hardening de pod e host

- PodSecurity `restricted` no namespace `erp` (`pod-security.kubernetes.io/enforce=restricted`).
- `runAsNonRoot`, `readOnlyRootFilesystem`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault`.
- `automountServiceAccountToken: false` (nenhum componente fala com a API do cluster).
- `resources.requests/limits` obrigatórios; ResourceQuota e LimitRange no namespace.
- Nos hosts: `auditd` ligado, SSH só por chave, `fail2ban`, kernel atualizado, apenas
  as portas do plano de controle abertas.

## 8. Verificação

```bash
# nenhuma porta de banco exposta para fora
nmap -Pn -p 22,80,443,3306,6443,10250 <ip-publico-do-vip>   # esperado: só 80/443 open

# NetworkPolicy realmente bloqueando
kubectl -n erp run t --rm -it --image=busybox --restart=Never -- \
  sh -c 'nc -zv mariadb.erp.svc 3306; nc -zv 1.1.1.1 443'   # 1o ok, 2o timeout

# TLS obrigatório no banco
mysql -h mariadb.erp.svc -u bi_reader --ssl-mode=DISABLED    # deve falhar
```

Executar a verificação após cada mudança de rede e registrar a saída no ticket da mudança.

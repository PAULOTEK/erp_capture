from erp_capture.config import TABELAS_ORIGEM, Config


def test_dsn_sem_tls_nao_envia_ssl(monkeypatch):
    monkeypatch.delenv("DB_SSL_CA", raising=False)
    dsn = Config(host="db", porta=3307, usuario="u", senha="p", ssl_ca=None).dsn()
    assert dsn["host"] == "db"
    assert dsn["port"] == 3307
    assert dsn["autocommit"] is False
    assert "ssl" not in dsn
    assert "database" not in dsn


def test_dsn_com_tls_e_schema():
    dsn = Config(ssl_ca="/etc/mariadb-tls/ca.crt").dsn("erp_bronze")
    assert dsn["ssl"] == {"ca": "/etc/mariadb-tls/ca.crt"}
    assert dsn["database"] == "erp_bronze"


def test_config_lida_do_ambiente(monkeypatch):
    monkeypatch.setenv("DB_HOST", "mariadb.erp.svc.cluster.local")
    monkeypatch.setenv("DB_PORT", "3306")
    monkeypatch.setenv("BATCH_SIZE", "1000")
    monkeypatch.setenv("CAPTURE_MODE", "binlog")
    cfg = Config()
    assert cfg.host == "mariadb.erp.svc.cluster.local"
    assert cfg.tamanho_lote == 1000
    assert cfg.modo_captura == "binlog"


def test_tabelas_de_origem_sem_duplicidade_e_com_chave_composta():
    nomes = [tabela.nome for tabela in TABELAS_ORIGEM]
    assert len(nomes) == len(set(nomes))
    saldo = next(tabela for tabela in TABELAS_ORIGEM if tabela.nome == "estoque_saldo")
    assert saldo.chave == ("loja_id", "produto_id")
    assert all(tabela.coluna_watermark == "atualizado_em" for tabela in TABELAS_ORIGEM)

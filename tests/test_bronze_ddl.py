from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]


def test_chave_unica_do_bronze_separa_delete_da_versao_anterior():
    # DELETE físico repete o payload da última versão: sem `_op` na chave, o INSERT IGNORE
    # descartaria o evento e o registro nunca sairia das camadas silver/gold.
    conteudo = (RAIZ / "sql" / "20_bronze.sql").read_text(encoding="utf-8")
    assert "UNIQUE KEY uk_bronze_versao (_tabela, _pk, _row_hash, _op)" in conteudo


def test_binlog_row_metadata_full_configurado():
    for caminho in (
        RAIZ / "docker" / "mariadb" / "erp.cnf",
        RAIZ / "k8s" / "base" / "05-config.yaml",
    ):
        conteudo = caminho.read_text(encoding="utf-8")
        assert "binlog_row_metadata" in conteudo, caminho.name
        assert "FULL" in conteudo, caminho.name

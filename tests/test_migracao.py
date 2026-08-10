from erp_capture.migracao import arquivos_ddl, dividir_comandos


def test_comandos_descartam_comentarios_e_vazios():
    sql = """
    -- comentário de cabeçalho
    CREATE TABLE a (id INT);
    -- outro comentário
    CREATE TABLE b (id INT);
    """
    assert dividir_comandos(sql) == ["CREATE TABLE a (id INT)", "CREATE TABLE b (id INT)"]


def test_ponto_e_virgula_dentro_de_literal_nao_divide_o_comando():
    sql = "CREATE TABLE a (q INT COMMENT 'sempre positiva; o sinal vem de `tipo`'); SELECT 1;"
    comandos = dividir_comandos(sql)
    assert len(comandos) == 2
    assert comandos[0].endswith("vem de `tipo`')")
    assert comandos[1] == "SELECT 1"


def test_comentarios_de_bloco_e_de_fim_de_linha_sao_removidos():
    sql = """
    /* bloco; com ponto e vírgula */
    SELECT 1; # comentário de fim de linha;
    SELECT 2; -- outro;
    """
    assert dividir_comandos(sql) == ["SELECT 1", "SELECT 2"]


def test_aspas_duplicadas_dentro_de_literal():
    assert dividir_comandos("SELECT 'a''b; c' AS x;") == ["SELECT 'a''b; c' AS x"]


def test_comando_final_sem_ponto_e_virgula_e_preservado():
    assert dividir_comandos("SELECT 1;\nSELECT 2") == ["SELECT 1", "SELECT 2"]


def test_ddl_em_ordem_e_sem_o_script_de_contas():
    nomes = [arquivo.name for arquivo in arquivos_ddl()]
    assert nomes == sorted(nomes)
    # 00_schemas_usuarios.sql tem placeholders de senha: é aplicado pelo DBA, não pelo pipeline.
    assert "00_schemas_usuarios.sql" not in nomes
    assert nomes[0] == "05_databases.sql"
    assert {"10_oltp.sql", "20_bronze.sql", "30_silver.sql", "40_gold.sql"} <= set(nomes)


def test_nenhum_ddl_aplicado_tem_placeholder_de_ambiente():
    for arquivo in arquivos_ddl():
        conteudo = arquivo.read_text(encoding="utf-8")
        assert "${" not in conteudo, f"{arquivo.name} depende de substituição de variável"

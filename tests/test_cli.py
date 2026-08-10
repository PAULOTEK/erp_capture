import pymysql
import pytest

from erp_capture.cli import _mensagem_de_erro, main
from erp_capture.config import Config


@pytest.fixture
def cfg(monkeypatch) -> Config:
    monkeypatch.setenv("DB_HOST", "mariadb.erp.svc")
    monkeypatch.setenv("DB_PORT", "3306")
    monkeypatch.setenv("DB_USER", "erp_capture")
    monkeypatch.setenv("DB_PASSWORD", "senha-super-secreta")
    return Config()


@pytest.mark.parametrize(
    ("codigo", "trecho"),
    [
        (1045, "acesso negado"),
        (2003, "indisponível"),
        (1049, "migrate"),
        (1146, "falha no MariaDB"),
    ],
)
def test_mensagem_de_erro_orienta_a_operacao_sem_vazar_senha(cfg, codigo, trecho):
    mensagem = _mensagem_de_erro(cfg, pymysql.err.OperationalError(codigo, "detalhe"))
    assert trecho in mensagem
    assert "mariadb.erp.svc:3306" in mensagem
    assert cfg.senha not in mensagem


def test_main_traduz_erro_de_banco_em_codigo_de_saida(cfg, monkeypatch, caplog):
    def falhar(*_: object) -> int:
        raise pymysql.err.OperationalError(1045, "Access denied for user 'erp_capture'@'x'")

    monkeypatch.setattr("erp_capture.cli._comando_status", falhar)
    assert main(["status"]) == 2
    assert "acesso negado" in caplog.text
    assert cfg.senha not in caplog.text

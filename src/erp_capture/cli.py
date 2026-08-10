"""Interface de linha de comando do pipeline (entrypoint dos CronJobs)."""

from __future__ import annotations

import argparse
import logging
import sys

import pymysql

from erp_capture.captura import executar_captura
from erp_capture.captura_binlog import executar_captura_binlog
from erp_capture.config import Config
from erp_capture.db import conectar, consultar
from erp_capture.exportacao import exportar
from erp_capture.migracao import aplicar_ddl
from erp_capture.relatorios import RELATORIOS_POR_CHAVE
from erp_capture.seed import povoar
from erp_capture.transformacao import executar_transformacao


def _configurar_log(verboso: bool) -> None:
    logging.basicConfig(
        level=logging.DEBUG if verboso else logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
        stream=sys.stdout,
    )


def _comando_captura(args: argparse.Namespace, cfg: Config) -> int:
    if cfg.modo_captura == "binlog":
        resultado = executar_captura_binlog(cfg)
    else:
        resultado = executar_captura(cfg)
    print(f"captura: lidas={resultado.lidas} escritas={resultado.escritas}")
    return 0


def _comando_transformacao(args: argparse.Namespace, cfg: Config) -> int:
    print(f"transformação: {executar_transformacao(cfg)} linhas afetadas")
    return 0


def _comando_export(args: argparse.Namespace, cfg: Config) -> int:
    caminhos = exportar(cfg, dias=args.dias, publico=args.publico, apenas=args.relatorios)
    for caminho in caminhos:
        print(caminho)
    return 0


def _comando_migrate(args: argparse.Namespace, cfg: Config) -> int:
    print(f"DDL aplicado: {aplicar_ddl(cfg)} comandos")
    return 0


def _comando_status(args: argparse.Namespace, cfg: Config) -> int:
    with conectar(cfg) as conexao:
        atrasos = consultar(
            conexao,
            """
            SELECT tabela, watermark, TIMESTAMPDIFF(MINUTE, watermark, NOW()) AS atraso_min,
                   linhas_ultimo
              FROM erp_bronze._captura_controle
             ORDER BY atraso_min DESC
            """,
        )
        execucoes = consultar(
            conexao,
            """
            SELECT job, status, iniciado_em, finalizado_em, linhas_lidas, linhas_escritas
              FROM erp_bronze._execucao_log
             ORDER BY id DESC LIMIT 10
            """,
        )
    print("== watermarks ==")
    for linha in atrasos:
        print(f"{linha['tabela']:<24} {linha['watermark']} atraso={linha['atraso_min']}min")
    print("== últimas execuções ==")
    for linha in execucoes:
        print(
            f"{linha['job']:<10} {linha['status']:<10} {linha['iniciado_em']} "
            f"lidas={linha['linhas_lidas']} escritas={linha['linhas_escritas']}"
        )
    return 0


def _comando_seed(args: argparse.Namespace, cfg: Config) -> int:
    print(f"seed: {povoar(cfg, dias=args.dias, vendas_por_dia=args.vendas_por_dia)} vendas")
    return 0


def construir_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="erp-capture", description=__doc__)
    parser.add_argument("-v", "--verboso", action="store_true")
    subcomandos = parser.add_subparsers(dest="comando", required=True)

    subcomandos.add_parser("migrate", help="aplica os DDLs de sql/").set_defaults(
        funcao=_comando_migrate
    )
    subcomandos.add_parser("capture", help="OLTP -> bronze").set_defaults(funcao=_comando_captura)
    subcomandos.add_parser("transform", help="bronze -> silver -> gold").set_defaults(
        funcao=_comando_transformacao
    )
    subcomandos.add_parser("status", help="watermarks e últimas execuções").set_defaults(
        funcao=_comando_status
    )

    export = subcomandos.add_parser("export", help="gera XLSX e CSV a partir de gold")
    export.add_argument("--dias", type=int, default=30, help="janela do relatório em dias")
    export.add_argument(
        "--publico",
        choices=["GERENCIA", "DIRETORIA"],
        default=None,
        help="filtra os relatórios pelo público-alvo",
    )
    export.add_argument(
        "--relatorios",
        nargs="+",
        choices=sorted(RELATORIOS_POR_CHAVE),
        default=None,
        help="gera apenas os relatórios informados",
    )
    export.set_defaults(funcao=_comando_export)

    seed = subcomandos.add_parser(
        "seed", help="popula o OLTP com dados sintéticos (apenas dev/homologação)"
    )
    seed.add_argument("--dias", type=int, default=30)
    seed.add_argument("--vendas-por-dia", type=int, default=12)
    seed.set_defaults(funcao=_comando_seed)

    return parser


def _mensagem_de_erro(cfg: Config, erro: pymysql.MySQLError) -> str:
    """Erro de banco vira mensagem operacional (host/porta/usuário, nunca a senha)."""
    destino = f"{cfg.host}:{cfg.porta} (usuário {cfg.usuario})"
    codigo = erro.args[0] if erro.args else None
    if codigo == 1045:
        return f"acesso negado pelo MariaDB em {destino}: confira DB_USER/DB_PASSWORD"
    if codigo == 2003:
        return (
            f"MariaDB indisponível em {destino}: confira DB_HOST/DB_PORT, "
            "o serviço e as regras de firewall/NetworkPolicy"
        )
    if codigo == 1049:
        return f"schema inexistente em {destino}: rode `erp-capture migrate` antes"
    return f"falha no MariaDB em {destino}: {erro}"


def main(argv: list[str] | None = None) -> int:
    args = construir_parser().parse_args(argv)
    _configurar_log(args.verboso)
    cfg = Config()
    try:
        return int(args.funcao(args, cfg))
    except pymysql.MySQLError as erro:
        logging.getLogger("erp_capture").error(
            "%s", _mensagem_de_erro(cfg, erro), exc_info=args.verboso
        )
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

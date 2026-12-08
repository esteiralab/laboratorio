#!/usr/bin/env python3
"""Validação estática do laboratório: não precisa de containers nem de daemon do Docker.

    python tests/validar.py

Confere:
  1. todo YAML e JSON do repositório abre sem erro;
  2. o .env.example: versões sem "latest" e senhas só com o marcador TROQUE_AQUI;
  3. nenhum compose usa tag escrita direto na imagem (tem de vir do .env);
  4. "docker compose config" passa em cada perfil e em cada lab (labs/*/perfis),
     e, no resultado, toda porta publicada está em 127.0.0.1 e nenhuma imagem usa latest.

O passo 4 precisa só do cliente "docker compose" (não conecta no daemon). Se o
cliente não existir, o passo é pulado com aviso.
Precisa de PyYAML (pip install pyyaml).
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import yaml

RAIZ = Path(__file__).resolve().parent.parent
PERFIS = ["zabbix", "prometheus", "grafana", "victoria", "opensearch", "otel", "sim-prometheus", "sim-zabbix", "sim-snmp"]
IGNORAR = {".git", ".terraform", "node_modules", "saidas"}
# Valores fictícios só para o "config" dos labs que exigem segredo na sessão.
SEGREDOS_FICTICIOS = {
    "ZABBIX_API_TOKEN": "validacao-ficticio",
    "TELEGRAM_BOT_TOKEN": "validacao-ficticio",
    "TELEGRAM_CHAT_ID": "0",
}

erros: list[str] = []


def erro(msg: str) -> None:
    erros.append(msg)
    print(f"ERRO   {msg}")


def ok(msg: str) -> None:
    print(f"ok     {msg}")


def arquivos(*sufixos: str):
    for caminho in sorted(RAIZ.rglob("*")):
        if caminho.is_file() and caminho.suffix in sufixos and not (IGNORAR & set(caminho.relative_to(RAIZ).parts)):
            yield caminho


def checar_sintaxe() -> None:
    n = 0
    for caminho in arquivos(".yaml", ".yml"):
        try:
            texto = caminho.read_text(encoding="utf-8")
            if "terraform" in caminho.relative_to(RAIZ).parts:
                # Modelo do templatefile do OpenTofu: as linhas de diretiva (%{ if ... }) não são YAML.
                texto = "\n".join(l for l in texto.splitlines() if not l.lstrip().startswith("%{"))
            list(yaml.safe_load_all(texto))
            n += 1
        except yaml.YAMLError as e:
            erro(f"YAML inválido: {caminho.relative_to(RAIZ)}: {e}")
    for caminho in arquivos(".json"):
        try:
            json.loads(caminho.read_text(encoding="utf-8"))
            n += 1
        except json.JSONDecodeError as e:
            erro(f"JSON inválido: {caminho.relative_to(RAIZ)}: {e}")
    ok(f"sintaxe: {n} arquivos YAML/JSON abrem sem erro")


def ler_env(caminho: Path) -> dict[str, str]:
    valores = {}
    for linha in caminho.read_text(encoding="utf-8").splitlines():
        linha = linha.strip()
        if not linha or linha.startswith("#") or "=" not in linha:
            continue
        chave, valor = linha.split("=", 1)
        valores[chave.strip()] = valor.strip()
    return valores


def checar_env_example() -> dict[str, str]:
    env = ler_env(RAIZ / ".env.example")
    versoes = {k: v for k, v in env.items() if k.endswith("_VERSION") or "_VERSION_" in k}
    for chave, valor in versoes.items():
        if not valor or "latest" in valor.lower():
            erro(f".env.example: {chave}={valor!r} não é uma versão fixada")
    for chave, valor in env.items():
        if re.search(r"PASSWORD|SECRET|TOKEN", chave) and valor != "TROQUE_AQUI":
            erro(f".env.example: {chave} deveria ter só o marcador TROQUE_AQUI")
    for proibida in SEGREDOS_FICTICIOS:
        if proibida in env:
            erro(f".env.example: {proibida} não deve estar no arquivo (só na sessão)")
    if env.get("LAB_BIND") != "127.0.0.1":
        erro(".env.example: LAB_BIND precisa ser 127.0.0.1")
    ok(f".env.example: {len(versoes)} versões fixadas, senhas só com marcador")
    return env


def checar_imagens_nos_compose() -> None:
    padrao = re.compile(r"^\s*image:\s*(\S+)", re.M)
    n = 0
    for caminho in arquivos(".yaml", ".yml"):
        if not caminho.name.startswith("compose"):
            continue
        for imagem in padrao.findall(caminho.read_text(encoding="utf-8")):
            n += 1
            if "${" not in imagem:
                erro(f"{caminho.relative_to(RAIZ)}: imagem {imagem} sem versão vinda do .env")
            if "latest" in imagem:
                erro(f"{caminho.relative_to(RAIZ)}: imagem {imagem} usa latest")
    ok(f"compose: {n} imagens, todas com versão vinda do .env")


def compose_config(perfis: list[str], extras: list[Path]) -> dict | None:
    cmd = ["docker", "compose", "--env-file", str(RAIZ / ".env.example"), "-f", str(RAIZ / "compose.yaml")]
    for extra in extras:
        cmd += ["-f", str(extra)]
    for perfil in perfis:
        cmd += ["--profile", perfil]
    cmd += ["config", "--format", "json"]
    env = {**os.environ, **SEGREDOS_FICTICIOS}
    resultado = subprocess.run(cmd, cwd=RAIZ, env=env, capture_output=True, text=True, encoding="utf-8", timeout=120)
    if resultado.returncode != 0:
        erro(f"compose config {perfis} {[e.name for e in extras]}: {resultado.stderr.strip()}")
        return None
    return json.loads(resultado.stdout)


def checar_config(nome: str, config: dict, esperados: int | None = None) -> None:
    servicos = config.get("services", {})
    for servico, definicao in servicos.items():
        imagem = definicao.get("image", "")
        if not imagem or imagem.endswith(":latest") or ":" not in imagem.split("/")[-1]:
            erro(f"{nome}: {servico} com imagem sem versão fixada: {imagem!r}")
        for porta in definicao.get("ports", []) or []:
            if porta.get("host_ip") != "127.0.0.1":
                erro(f"{nome}: {servico} publica a porta {porta.get('published')} fora de 127.0.0.1")
    if esperados is not None and len(servicos) == 0:
        erro(f"{nome}: nenhum serviço no perfil")
    ok(f"compose config {nome}: {len(servicos)} serviço(s) [{', '.join(sorted(servicos))}]")


def checar_compose() -> None:
    if not shutil.which("docker"):
        print("AVISO  cliente docker não encontrado: compose config não foi rodado")
        return
    for perfil in PERFIS:
        config = compose_config([perfil], [])
        if config is not None:
            checar_config(f"perfil {perfil}", config, esperados=1)
    config = compose_config(["*"], [])
    if config is not None:
        checar_config("todos os perfis", config, esperados=1)
    for arquivo_perfis in sorted((RAIZ / "labs").glob("*/perfis")):
        lab = arquivo_perfis.parent
        perfis = arquivo_perfis.read_text(encoding="utf-8").split()
        extras = [lab / "compose.override.yaml"] if (lab / "compose.override.yaml").exists() else []
        config = compose_config(perfis, extras)
        if config is not None:
            checar_config(f"lab {lab.name} ({' + '.join(perfis)})", config, esperados=1)
    # Overrides de stacks (ex.: simuladores ligados ao Prometheus)
    extra = RAIZ / "stacks" / "simuladores" / "compose.prometheus.yaml"
    config = compose_config(["prometheus", "sim-prometheus"], [extra])
    if config is not None:
        checar_config("simuladores + prometheus", config, esperados=1)


def checar_scripts() -> None:
    """bash -n em todo .sh; parser do PowerShell e BOM em todo .ps1."""
    shs = list(arquivos(".sh"))
    if shutil.which("bash"):
        for sh in shs:
            r = subprocess.run(["bash", "-n", str(sh)], capture_output=True, text=True)
            if r.returncode != 0:
                erro(f"bash -n {sh.relative_to(RAIZ)}: {r.stderr.strip()}")
        ok(f"bash -n: {len(shs)} scripts")
    else:
        print("AVISO  bash não encontrado: sintaxe dos .sh não conferida")

    ps1s = list(arquivos(".ps1"))
    for ps1 in ps1s:
        dados = ps1.read_bytes()
        if any(b > 127 for b in dados) and not dados.startswith(b"\xef\xbb\xbf"):
            erro(f"{ps1.relative_to(RAIZ)}: tem acento e não tem BOM UTF-8 (o PowerShell 5.1 lê errado)")
    ps = shutil.which("powershell") or shutil.which("pwsh")
    if ps and ps1s:
        lista = ";".join(f"'{p}'" for p in ps1s)
        script = (
            "$falhas = 0; foreach ($f in @(" + lista.replace(";", ",") + ")) { "
            "$t = $null; $e = $null; "
            "[void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$t, [ref]$e); "
            "foreach ($x in $e) { $falhas++; Write-Output (\"ERRO|\" + $f + \"|\" + $x.Extent.StartLineNumber + \"|\" + $x.Message) } }; "
            "Write-Output (\"TOTAL|\" + $falhas)"
        )
        r = subprocess.run([ps, "-NoProfile", "-NonInteractive", "-Command", script],
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120)
        for linha in r.stdout.splitlines():
            if linha.startswith("ERRO|"):
                _, f, n, msg = linha.split("|", 3)
                erro(f"parser do PowerShell: {Path(f).relative_to(RAIZ)}:{n}: {msg}")
        ok(f"parser do PowerShell: {len(ps1s)} arquivos .ps1")
    elif ps1s:
        print("AVISO  PowerShell não encontrado: .ps1 não conferidos")


def checar_vms() -> None:
    """Versões das VMs coerentes com as do Docker; IPs fora do DHCP; vagrant validate."""
    v = ler_env(RAIZ / "infra" / "local" / "versoes.env")
    for extra in sorted((RAIZ / "labs").glob("*/versoes.env")):
        v.update(ler_env(extra))
    if (RAIZ / ".env.example").exists():
        docker = ler_env(RAIZ / ".env.example")
        if f"alpine-{v.get('ZABBIX_VERSAO')}" != docker.get("ZABBIX_VERSION"):
            erro(f"versoes.env ZABBIX_VERSAO={v.get('ZABBIX_VERSAO')} diferente do .env.example ZABBIX_VERSION={docker.get('ZABBIX_VERSION')}")
    for chave in ("UBUNTU_BOX_VERSION", "ZABBIX_VERSAO", "POSTGRES_MAJOR"):
        if not v.get(chave) or "latest" in v.get(chave, ""):
            erro(f"versoes.env: {chave} sem versão fixada")
    vagrantfile = (RAIZ / "infra" / "local" / "Vagrantfile").read_text(encoding="utf-8")
    for extra in sorted((RAIZ / "labs").glob("*/vagrant.rb")):
        vagrantfile += "\n" + extra.read_text(encoding="utf-8")
    for ip in re.findall(r"192\.168\.56\.(\d+)", vagrantfile):
        if int(ip) in (1, 10) or int(ip) >= 100:
            erro(f"Vagrantfile: 192.168.56.{ip} conflita com o host, a lab-base ou o DHCP (.100 a .254)")
    ok("versoes.env coerente; IPs das VMs fora do DHCP e da lab-base")
    if shutil.which("vagrant"):
        r = subprocess.run(["vagrant", "validate"], cwd=RAIZ / "infra" / "local",
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180)
        if r.returncode != 0:
            erro(f"vagrant validate: {(r.stdout + r.stderr).strip()}")
        else:
            ok("vagrant validate (infra/local)")
    else:
        print("AVISO  vagrant não encontrado: Vagrantfile não validado")


def checar_sql() -> None:
    """Revisão leve dos .sql: um comando só, parênteses e aspas equilibrados."""
    for sql in arquivos(".sql"):
        texto = re.sub(r"--[^\n]*", "", sql.read_text(encoding="utf-8"))
        sem_literais = re.sub(r"'[^']*'", "''", texto)
        if sem_literais.count("(") != sem_literais.count(")"):
            erro(f"{sql.relative_to(RAIZ)}: parênteses desequilibrados")
        if texto.count("'") % 2:
            erro(f"{sql.relative_to(RAIZ)}: aspas simples desequilibradas")
        comandos = [c for c in sem_literais.split(";") if c.strip()]
        if len(comandos) != 1 and "-- validar: varios comandos" not in sql.read_text(encoding="utf-8"):
            erro(f"{sql.relative_to(RAIZ)}: esperado 1 comando, achei {len(comandos)}")
    ok("SQL: revisão estrutural (não há PostgreSQL local para executar)")


def checar_lab_env_example() -> None:
    """lab.env.example: aviso de estudo no topo e as chaves que os scripts leem."""
    caminho = RAIZ / "lab.env.example"
    if not caminho.exists():
        erro("lab.env.example não existe")
        return
    texto = caminho.read_text(encoding="utf-8")
    if "NÃO É PRODUÇÃO" not in "\n".join(texto.splitlines()[:3]):
        erro("lab.env.example: o aviso 'NÃO É PRODUÇÃO' precisa estar nas primeiras linhas")
    env = ler_env(caminho)
    for chave in ("LAB_SENHA", "LAB_USUARIO_AUTOMACAO", "LAB_USUARIO_BACKUP"):
        if not env.get(chave):
            erro(f"lab.env.example: falta {chave}")
    ok("lab.env.example: aviso e chaves")


def main() -> int:
    checar_sintaxe()
    checar_lab_env_example()
    # O Docker é opcional: a cópia pública de cada onda só traz os labs publicados.
    if (RAIZ / "compose.yaml").exists() and (RAIZ / ".env.example").exists():
        checar_env_example()
        checar_imagens_nos_compose()
        checar_compose()
    else:
        print("AVISO  sem compose.yaml/.env.example: checagens do Docker puladas")
    checar_scripts()
    checar_vms()
    checar_sql()
    if erros:
        print(f"\n{len(erros)} erro(s).")
        return 1
    print("\nValidação estática sem erros.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

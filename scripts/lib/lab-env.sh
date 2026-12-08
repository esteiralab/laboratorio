#!/usr/bin/env bash
# Leitura dos valores do laboratório em scripts bash do seu computador. Use com
#   source scripts/lib/lab-env.sh
#   senha="$(lab_valor LAB_SENHA)"
#
# Ordem (a primeira que existir vale): variável de ambiente, arquivo lab.env na raiz do
# repositório (ou, se não existir, o lab.env.example). O valor nunca é mostrado na tela.
# Dentro das VMs não há lab.env: o Vagrantfile entrega o valor pela variável de ambiente.

LAB_RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

lab_valor() {
  local nome="$1" valor linha arquivo
  valor="${!nome:-}"
  if [[ -n "$valor" ]]; then printf '%s' "$valor"; return 0; fi
  for arquivo in "$LAB_RAIZ/lab.env" "$LAB_RAIZ/lab.env.example"; do
    [[ -f "$arquivo" ]] || continue
    while IFS= read -r linha || [[ -n "$linha" ]]; do
      linha="${linha%$'\r'}"
      if [[ "$linha" == "$nome="* ]]; then
        valor="${linha#*=}"
        [[ -n "$valor" ]] && { printf '%s' "$valor"; return 0; }
      fi
    done < "$arquivo"
    break   # lab.env existe: o example só entra se o lab.env não existir
  done
  echo "Falta o valor $nome. Copie lab.env.example para lab.env ou exporte $nome." >&2
  return 1
}

# Para scripts que rodam DENTRO da VM e criam credencial, voltam senha ou apagam dado:
# só seguem se a VM tem o marcador /etc/esteiralab-lab (gravado pelo provisionamento
# do laboratório). Para forçar de propósito: LAB_IGNORAR_MARCADOR=sim.
exigir_marcador_lab() {
  [[ -f /etc/esteiralab-lab ]] && return 0
  if [[ "${LAB_IGNORAR_MARCADOR:-}" == "sim" ]]; then
    echo "[esteiralab] AVISO: sem o marcador /etc/esteiralab-lab; seguindo porque LAB_IGNORAR_MARCADOR=sim." >&2
    return 0
  fi
  echo "[esteiralab] PAROU: esta máquina não tem o marcador /etc/esteiralab-lab, então não é uma VM do laboratório." >&2
  echo "[esteiralab] Este script cria credencial, volta senha ou apaga dado, e foi feito só para o laboratório de estudo." >&2
  echo "[esteiralab] Se você tem certeza de que esta VM é descartável, rode de novo com LAB_IGNORAR_MARCADOR=sim." >&2
  exit 3
}

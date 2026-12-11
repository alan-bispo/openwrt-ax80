#!/usr/bin/env bash
# Verifica as imagens geradas para o TP-Link Archer AX80 v1 (US/RU/CA).
# Uso: verify.sh <dir_saida> <dir_trabalho> [fwtool]
# Falha (exit 1) se qualquer checagem obrigatória não passar.
set -uo pipefail
OUT="$1"; WORK="$2"; FWTOOL="${3:-}"
DEV="tplink_archer-ax80-v1"; BOARD="tplink,archer-ax80-v1"; CFG="config-ax80_v1"
mkdir -p "$WORK"; LOG="$WORK/verify.log"; : > "$LOG"
fail=0
ok()  { echo "[OK]    $*" | tee -a "$LOG"; }
bad() { echo "[FALHA] $*" | tee -a "$LOG"; fail=1; }
info(){ echo "        $*" | tee -a "$LOG"; }

check_fit() { # $1=arquivo FIT  $2=rótulo
  local f="$1" l="$2" def cfgs comp idx
  def=$(fdtget -t s "$f" /configurations default 2>/dev/null)
  cfgs=$(fdtget -l "$f" /configurations 2>/dev/null | tr '\n' ' ')
  info "$l: configurações FIT = [${cfgs}] padrão = '${def}'"
  [ "$def" = "$CFG" ] && ok "$l: configuração padrão do FIT é '$CFG'" || bad "$l: configuração padrão é '$def', esperado '$CFG'"
  echo " $cfgs " | grep -q " $CFG " && ok "$l: nó /configurations/$CFG existe" || bad "$l: nó $CFG ausente"
  dumpimage -l "$f" > "$WORK/$l.fit.txt" 2>&1
  idx=$(grep -oE 'Image [0-9]+ \(fdt' "$WORK/$l.fit.txt" | head -1 | grep -oE '[0-9]+')
  if [ -n "$idx" ] && dumpimage -T flat_dt -p "$idx" -o "$WORK/$l.dtb" "$f" >/dev/null 2>&1; then
    comp=$(fdtget -t s "$WORK/$l.dtb" / compatible 2>/dev/null)
    info "$l: DTB compatible = '$comp' / model = '$(fdtget -t s "$WORK/$l.dtb" / model 2>/dev/null)'"
    case " $comp " in
      *" $BOARD "*) ok "$l: DTB é do $BOARD (US/RU/CA)";;
      *) bad "$l: DTB não é do $BOARD";;
    esac
    case "$comp" in *mt7986a*) ok "$l: SoC mt7986a (não é a variante EU mt7986b)";; *) bad "$l: SoC inesperado";; esac
  else
    bad "$l: não foi possível extrair o DTB do FIT"
  fi
}

INITRAMFS=$(ls "$OUT"/*-"$DEV"-initramfs-kernel.bin 2>/dev/null | head -1)
SYSUP=$(ls "$OUT"/*-"$DEV"-squashfs-sysupgrade.bin 2>/dev/null | head -1)
[ -n "$INITRAMFS" ] && ok "initramfs encontrado: $(basename "$INITRAMFS")" || bad "initramfs-kernel.bin não gerado"
[ -n "$SYSUP" ] && ok "sysupgrade encontrado: $(basename "$SYSUP")" || bad "squashfs-sysupgrade.bin não gerado"
ls "$OUT" | grep -q 'archer-ax80-v1-eu' && bad "há imagens da variante EU na saída" || ok "nenhuma imagem da variante EU"

[ -n "$INITRAMFS" ] && check_fit "$INITRAMFS" initramfs

if [ -n "$SYSUP" ]; then
  mkdir -p "$WORK/tar"
  tar -C "$WORK/tar" -xf "$SYSUP" 2>/dev/null
  T="$WORK/tar/sysupgrade-$DEV"
  info "conteúdo do tar: $(ls "$T" 2>/dev/null | tr '\n' ' ')"
  [ -s "$T/kernel" ] && check_fit "$T/kernel" sysupgrade-kernel || bad "kernel ausente no sysupgrade"
  if [ -s "$T/root" ]; then
    file -b "$T/root" | tee -a "$LOG" | grep -qi squashfs && ok "rootfs é squashfs" || bad "rootfs não é squashfs"
    info "tamanho kernel+root: $(( $(stat -c%s "$T/kernel") + $(stat -c%s "$T/root") )) bytes (limite IMAGE_SIZE 51200k = 52428800)"
  else bad "root ausente no sysupgrade"; fi
  grep -q "BOARD=$DEV" "$T/CONTROL" 2>/dev/null && ok "CONTROL: BOARD=$DEV" || bad "CONTROL sem BOARD=$DEV"
  if [ -n "$FWTOOL" ] && [ -x "$FWTOOL" ]; then
    if "$FWTOOL" -q -i "$WORK/metadata.json" "$SYSUP"; then
      info "metadados: $(tr -d '\n' < "$WORK/metadata.json")"
      grep -q "\"$BOARD\"" "$WORK/metadata.json" && ok "metadados: supported_devices contém $BOARD" || bad "metadados sem $BOARD"
      grep -q 'archer-ax80-v1-eu' "$WORK/metadata.json" && bad "metadados citam a variante EU" || ok "metadados não citam a variante EU"
    else bad "não foi possível ler metadados com fwtool"; fi
  else info "fwtool indisponível: metadados não verificados"; fi
fi

MAN=$(ls "$OUT"/*-"$DEV".manifest 2>/dev/null | head -1)
[ -z "$MAN" ] && MAN=$(ls "$OUT"/*.manifest 2>/dev/null | head -1)
if [ -n "$MAN" ]; then
  for p in luci uhttpd dropbear kmod-mt7915e kmod-mt7986-firmware kmod-tun ca-bundle; do
    grep -qE "^$p( |$)" "$MAN" && ok "pacote presente: $p" || bad "pacote ausente: $p"
  done
else bad "manifest não encontrado"; fi

[ "$fail" = 0 ] && echo "RESULTADO: TODAS AS VERIFICAÇÕES PASSARAM" | tee -a "$LOG" || echo "RESULTADO: HÁ FALHAS" | tee -a "$LOG"
exit "$fail"

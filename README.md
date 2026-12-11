# OpenWrt para TP-Link Archer AX80 v1 (US): correção do bootloop

## 1. Diagnóstico

- Issue analisada: openwrt/openwrt#22872 (Archer AX80 v1.6 US, OpenWrt 25.12.2). Ela não tem comentários nem resposta de mantenedor.
- Sintoma: a segunda etapa do U-Boot (o "seconduboot", que fica no volume UBI `uboot`) mostra `Could not find configuration node` / `can't get kernel image!` e o roteador entra em bootloop.
- Causa: o bootloader executa `bootm 0x...#config-ax80_v1`, mas o OpenWrt oficial grava o FIT com a configuração padrão `config-1`, porque o dispositivo não define `DEVICE_DTS_CONFIG` (ver `include/image-commands.mk`: `-c $(if $(DEVICE_DTS_CONFIG),$(DEVICE_DTS_CONFIG),"config-1")`).
- **Status no código oficial (verificado em 11/12/2026):** a correção NÃO foi incorporada. Ela não está na tag `v25.12.6` (commit `64900e756efa667774214f9c6b17c113222e01f7`), no branch `openwrt-25.12` nem no `main`. Não encontrei nenhum PR com essa correção.
- O dispositivo `tplink_archer-ax80-v1` (DTS `mt7986a-tplink-archer-ax80-v1`) é o das versões **US/RU/CA** (commit 8b24289a52, PR #17753). A versão EU é outro dispositivo (`tplink_archer-ax80-v1-eu`, SoC mt7986b), e este patch não mexe nela.
- O restante da definição (UBI `-E 5`, bloco de 128k, página de 2048, `IMAGE_SIZE 51200k`, upgrade em `ubi0` via `nand_do_upgrade`, preservando o volume `uboot`) já está correto. A issue não indica nenhuma outra mudança de DTS, kernel ou bootloader.

## 2. Alteração (o patch completo)

```diff
--- a/target/linux/mediatek/image/filogic.mk
+++ b/target/linux/mediatek/image/filogic.mk
@@ define Device/tplink_archer-ax80-v1
   DEVICE_DTS := mt7986a-tplink-archer-ax80-v1
   DEVICE_DTS_DIR := ../dts
+  DEVICE_DTS_CONFIG := config-ax80_v1
```

Arquivo: `ax80-v1-fit-config.patch`. Ele aplica sem conflito na v25.12.6 e no `main`.

A alteração muda o nome da configuração FIT **tanto** do `initramfs-kernel.bin` **quanto** do kernel dentro do `squashfs-sysupgrade.bin`.

## 3. Como compilar (GitHub Actions, dá para fazer pelo celular)

1. Crie uma conta em github.com (se ainda não tiver) e depois um repositório novo, por exemplo `openwrt-ax80`. Marque "Add a README" para que ele já tenha um commit.
2. No repositório, toque em **Add file → Create new file**.
3. No nome do arquivo, digite exatamente: `.github/workflows/build-ax80.yml`
4. Cole o conteúdo inteiro do arquivo `build-ax80.yml` e toque em **Commit changes**.
5. Abra a aba **Actions**, escolha "OpenWrt Archer AX80 v1 (US) - correcao FIT config-ax80_v1" e toque em **Run workflow** (a tag padrão é `v25.12.6`).
6. Aguarde: a compilação completa leva cerca de 1h30 a 3h.
7. Quando terminar, os arquivos aparecem em **Releases** (link permanente) e em **Artifacts** na página da execução (zip, válido por 90 dias).

### O que o workflow faz e verifica

- Clona o código oficial (`github.com/openwrt/openwrt`) na tag escolhida e registra o commit exato.
- Aplica a correção e **interrompe a compilação** se a definição não for encontrada ou se a correção já existir.
- Compila só o `tplink_archer-ax80-v1`, com LuCI (+ HTTPS), SSH (dropbear), `kmod-tun`, `ca-bundle` e `curl`, mais os pacotes padrão do aparelho (Wi-Fi mt7915e/mt7986, USB3, LEDs).
- Verificação automática. **A compilação falha se qualquer item falhar:**
  - configuração padrão do FIT = `config-ax80_v1`, no initramfs e no kernel do sysupgrade;
  - DTB embutido com `compatible = "tplink,archer-ax80-v1", "mediatek,mt7986a"` (não é o EU);
  - sysupgrade em tar com `CONTROL` `BOARD=tplink_archer-ax80-v1`, rootfs squashfs e metadados (`fwtool`) com `supported_devices` correto;
  - pacotes essenciais presentes no manifest.
- Gera `SHA256SUMS`, o `.patch` e o `BUILD-REPORT.md` (versão, commit, tamanhos, hashes e o log da verificação).

O verificador foi testado aqui com imagens FIT sintéticas geradas pelo `mkits.sh` da v25.12.6. Ele aprova uma imagem com `config-ax80_v1` e reprova uma com `config-1`.

## 4. Arquivo para a página de recuperação do U-Boot TP-Link

**Não é gerado.** Não existe documentação nem método comprovado para criar um arquivo que essa página aceite a partir do OpenWrt. Renomear o sysupgrade não funciona e pode ser perigoso.

## 5. Recuperação do roteador (sem abrir, enquanto der)

### Etapa A: modo de recuperação TP-Link
1. No PC, configure o IP fixo `192.168.1.2`, máscara `255.255.255.0`, gateway `192.168.1.1`. Ligue o cabo numa porta LAN.
2. Com o roteador desligado, segure o botão Reset, ligue o roteador e continue segurando por cerca de 10 s. Depois abra `http://192.168.1.1`.
3. Envie o **firmware oficial US** extraído do `.zip` (o arquivo `.bin` de dentro, não o zip).
   - "Upgrade Failed" costuma ter três causas: arquivo de outra região (EU/RU), o zip enviado sem extrair, ou uma versão **mais antiga** que a instalada. Alguns firmwares TP-Link bloqueiam a volta para versões anteriores.
   - Use o firmware US mais recente disponível para o V1, de preferência igual ou mais novo que o 1.4.2 que estava instalado.
4. Se o firmware oficial continuar sendo recusado, você pode tentar enviar nessa mesma página o `OEM-upgrade.bin` que funcionou antes. **Não confirmei** se a página de recuperação aceita esse arquivo; ele foi feito para ser usado pela interface web normal do firmware TP-Link.

### Etapa B: voltar ao OpenWrt temporário
- Se o firmware TP-Link voltou: repita o método original (interface web da TP-Link → `OEM-upgrade.bin`).

### Etapa C: dentro do OpenWrt temporário, antes de gravar qualquer coisa
1. Faça backup de todas as partições. O `/tmp` fica na RAM, então salve uma partição por vez e copie para o PC antes da próxima:
   ```sh
   cat /proc/mtd
   dd if=/dev/mtd5 of=/tmp/tp_data.bin    # ajuste o número conforme o /proc/mtd
   ```
   No PC: `scp -O root@192.168.1.1:/tmp/tp_data.bin .` e depois apague no roteador (`rm /tmp/tp_data.bin`). Repita para `boot`, `u-boot-env`, `ubi0`, `ubi1`, `userconfig`, `tp_data` e `mali_data`. A `tp_data` é a mais importante: guarda o MAC e a calibração do Wi-Fi.
2. Confira e ajuste o ambiente do U-Boot **exatamente** como no commit oficial de suporte (antes você só tinha mudado o `tp_boot_idx`):
   ```sh
   fw_printenv
   fw_setenv bootargs "ubi.mtd=ubi0 console=ttyS0,115200n1 loglevel=8 earlycon=uart8250,mmio32,0x11002000 init=/etc/preinit"
   fw_setenv mtdids "spi-nand0=spi-nand0"
   fw_setenv mtdparts "spi-nand0:2M(boot),1M(u-boot-env),50M(ubi0),50M(ubi1),8M(userconfig),4M(tp_data),8M(mali_data)"
   fw_setenv tp_boot_idx 0
   fw_printenv bootargs mtdids mtdparts tp_boot_idx
   ```

### Etapa D: gravar o firmware corrigido
```sh
# no PC
scp -O openwrt-*-tplink_archer-ax80-v1-squashfs-sysupgrade.bin root@192.168.1.1:/tmp/fw.bin
# no roteador
sha256sum /tmp/fw.bin          # tem que ser igual ao SHA256SUMS da Release
sysupgrade -n -v /tmp/fw.bin
```
Depois que reiniciar: `http://192.168.1.1` (LuCI) ou `ssh root@192.168.1.1`. Defina uma senha logo no primeiro acesso.

### Se mesmo assim entrar em bootloop
- Repita a Etapa A.
- Se a página de recuperação nunca aceitar nada, o único caminho documentado é a **serial (UART)**, que exige abrir o roteador. Com ela, interrompa o boot com Ctrl-C, coloque um servidor TFTP em `192.168.1.2` e rode `tftpboot initramfs-kernel.bin` e depois `bootm`. Esse arquivo é o `initramfs-kernel.bin` deste projeto.

## 6. AdGuard VPN

A AdGuard não tem pacote oficial para OpenWrt, e não verifiquei se o cliente de linha de comando para Linux roda no OpenWrt (musl, aarch64). A imagem já inclui `kmod-tun`, `ca-bundle` e `curl`, que esse tipo de cliente costuma precisar. Avaliamos isso depois que o roteador estiver funcionando.

## 7. O que foi e o que não foi testado

- **Por software:** patch aplicado na v25.12.6 e no `main`; workflow validado com actionlint; script de verificação testado com FITs sintéticos (casos positivo e negativo). Na execução real, o workflow verifica as imagens geradas.
- **Não testado em hardware:** nada disso foi testado num Archer AX80 físico. A eficácia da correção se baseia no relato da issue #22872.

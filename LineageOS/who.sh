#!/usr/bin/env bash

#####################################
#----------------------------------#
# Cores
#----------------------------------#
RED=$(tput setaf 1)
GREEN=$(tput setaf 2)
YELLOW=$(tput setaf 3)
CYAN=$(tput setaf 6)
B=$(tput bold)
RESET=$(tput sgr0)

#####################################
#----------------------------------#
# Setup do Terminal
#----------------------------------#
tput civis              # esconde o cursor
trap 'tput cnorm' EXIT  # restaura ao sair

#####################################
#----------------------------------#
# Funções Auxiliares
#----------------------------------#

# Imprime mensagem de erro formatada com timestamp e encerra o script.
error_exit() {
    local message="$1"
    local exit_code="${2:-1}"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "${RED}${timestamp} - ${message}${RESET}" >&2
    exit "$exit_code"
}

# Imprime a mensagem
print_header()
{
    echo "${3:-$B}>>>${RESET} ${1}"
}

# Clona (ou reclona) um repositório git raso em um diretório de destino.
clone_repo()
{
    local repo_url=$1
    local branch=$2
    local dest=$3

    echo "${CYAN}Cloning $dest...${RESET}"

    [ -d "$dest" ] && rm -rf "$dest"

    git clone --depth 1 -b "$branch" "$repo_url" "$dest" || error_exit "Failed to clone $dest"

    print_header "${dest} clone success" "$YELLOW"
}

# Clona um repositório de HAL, sobrescrevendo o path caso já exista.
clone_hal()
{
    local url=$1
    local path=$2
    local branch=$3
    rm -rf "$path"
    git clone --depth 1 -b "$branch" "$url" "$path" || error_exit "Failed to clone HAL $path"
}

# Adiciona um pacote ao device.mk do sapphire, sem duplicar.
add_to_device_mk()
{
    local package=$1
    local device_mk="device/xiaomi/sapphire/device.mk"

    [ -f "$device_mk" ] || { echo "${YELLOW}device.mk not found, skipping $package addition${RESET}"; return; }

    if grep -q "^PRODUCT_PACKAGES += $package$" "$device_mk"; then
        echo "${YELLOW}$package already exists in device.mk${RESET}"
    else
        echo "PRODUCT_PACKAGES += $package" >> "$device_mk"
        print_header "$package added to device.mk"
    fi
}

#------------------------------------------------------------------------------------------------#
# Começa aqui 
#------------------------------------------------------------------------------------------------#
# Dei uma pequena melhorada nessa função. o intuito é diminuir as funções inúteis - 29/09/2026
#------------------------------------------------------------------------------------------------#
setup_lineage_dir() {
    LINEAGE_DIR="LOSMG"
    TARGET_DIR="$HOME/$LINEAGE_DIR"

    [ "$PWD" = "$TARGET_DIR" ] && return

    mkdir -p "$TARGET_DIR" || error_exit "Failed to create $TARGET_DIR"
    cd "$TARGET_DIR" || error_exit "Failed to cd to $TARGET_DIR"
}; setup_lineage_dir
echo -e "${YELLOW}Starting LineageOS 23.2 build script...${RESET}"

## GIT CONFIG USER
git config --global user.name "WhoFoss"
git config --global user.email "whofoss@users.noreply.github.com"
git config --global init.defaultBranch main
git config --global pull.rebase false
git config --global color.ui auto

#----------------------------------#
# Repository Initialization
#----------------------------------#
echo "${CYAN}Initializing repo...${RESET}"
repo init -u https://github.com/LineageOS/android.git -b lineage-23.2 --git-lfs --depth=1 || error_exit "Repo init failed"
print_header "Repo init success"

clone_repo "https://github.com/WF-DT-Sapphire/local_manifests_sapphire" "sapphire16" ".repo/local_manifests"

#----------------------------------#
# Repository Synchronization
#----------------------------------#
clear; echo "${CYAN}Syncing full repo...${RESET}"
repo sync -c -j15 --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune
print_header "Repo sync success"

# ========================================
# Qualcomm HALs
# Clone the required SM6225 hardware components
# ========================================
clear; echo "${CYAN}Cloning HALs for SM6225...${RESET}"
clone_hal "https://github.com/WF-DT-Sapphire/android_hardware_qcom-caf_common.git" "hardware/qcom-caf/common" "lineage-23.2"
clone_hal "https://github.com/WF-DT-Sapphire/vendor_qcom_opensource_agm.git" "hardware/qcom-caf/sm6225/audio/agm" "lineage-23.2-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/vendor_qcom_opensource_arpal-lx.git" "hardware/qcom-caf/sm6225/audio/pal" "lineage-23.2-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/vendor_qcom_opensource_data-ipa-cfg-mgr.git" "hardware/qcom-caf/sm6225/data-ipa-cfg-mgr" "lineage-23.2-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/vendor_qcom_opensource_dataipa.git" "hardware/qcom-caf/sm6225/dataipa" "lineage-23.2-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/hardware_qcom_display.git" "hardware/qcom-caf/sm6225/display" "lineage-22.0-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/hardware_qcom_media.git" "hardware/qcom-caf/sm6225/media" "lineage-23.2-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/hardware_qcom_audio.git" "hardware/qcom-caf/sm6225/audio/primary-hal" "lineage-22.0-caf-sm6225"
clone_hal "https://github.com/WF-DT-Sapphire/device_qcom_sepolicy_vndr.git" "device/qcom/sepolicy_vndr/sm6225" "lineage-23.2-caf-sm6225"
print_header "HALs cloned"

# ========================================
# Prebuilt apps 
# ========================================
clear; echo "${CYAN}Cloning prebuilt apps...${RESET}"
clone_repo "https://github.com/WF-DT-Sapphire/packages_apps_Gramophone.git" "main" "packages/apps/Gramophone"
bash packages/apps/Gramophone/download.sh
add_to_device_mk Gramophone
curl -fsSL https://gist.githubusercontent.com/WhoFoss/a7bb616ae380c2f77f04bb4a20ece150/raw/setup_vanadium.sh | bash
print_header "Prebuilt apps ready"

# Localiza a ROM mais recente, gera o SHA256 e envia para o GoFile.
upload()
{
    local top="${LOSMG:-}"
    if [ -z "$top" ]; then
        top="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" && pwd)" || return 1
        while [ "$top" != "/" ] && [ ! -f "$top/build/envsetup.sh" ]; do
            top="$(dirname "$top")"
        done
    fi
    [ -f "$top/build/envsetup.sh" ] || { echo "ERRO: raiz da árvore não encontrada" >&2; return 1; }

    local RED='\033[0;31m' YELLOW='\033[1;33m' CYAN='\033[0;36m' RESET='\033[0m'
    local build_dir="$top/out/target/product/sapphire"
    local gofile_script="${TARGET_DIR:-$top}/gofile"
    local rom_path boot_path rom_name rom_size rom_sha256
    local boot_sha256 rom_output boot_output rom_url boot_url

    # Instala o gofile se ainda não existir
    if [ ! -x "$gofile_script" ]; then
        echo -e "${YELLOW}Installing gofile upload tool...${RESET}"
        wget -q https://raw.githubusercontent.com/kenway214/GoFile-Upload-Script/master/upload.sh \
            -O "$gofile_script" && chmod +x "$gofile_script" || { echo -e "${RED}Failed to install gofile${RESET}"; return 1; }
        grep -q 'alias gofile' ~/.bashrc || echo "alias gofile=\"$gofile_script\"" >> ~/.bashrc
    fi

    [ -d "$build_dir" ] || { echo -e "${RED}Build dir não existe: $build_dir${RESET}"; return 1; }

    ### Localiza os arquivos
    rom_path=$(ls -t "$build_dir"/lineage-23.2-*sapphire*.zip 2>/dev/null | head -n1)
    boot_path="$build_dir/init_boot.img"

    [ -z "$rom_path" ] && { echo -e "${YELLOW}ROM não encontrada em $build_dir${RESET}"; return 1; }
    [ -f "$boot_path" ] || { echo -e "${YELLOW}init_boot.img não encontrado: $boot_path${RESET}"; return 1; }

    ### Metadados da ROM
    rom_name=${rom_path##*/}
    rom_size=$(du -h "$rom_path" | cut -f1)
    rom_sha256=$(sha256sum "$rom_path" | cut -d' ' -f1)
    echo "$rom_sha256  $rom_name" > "${rom_path}.sha256"

    ### Metadados do init_boot
    boot_sha256=$(sha256sum "$boot_path" | cut -d' ' -f1)
    echo "$boot_sha256  init_boot.img" > "${boot_path}.sha256"

    #### Upload ROM
    rom_output=$("$gofile_script" "$rom_path" 2>&1) \
        || { echo -e "${RED}Upload da ROM falhou:\n$rom_output${RESET}"; return 1; }
    rom_url=$(grep -oP 'https?://[^\s]+' <<< "$rom_output" | head -n1)

    #### Upload init_boot
    boot_output=$("$gofile_script" "$boot_path" 2>&1) \
        || { echo -e "${RED}Upload do init_boot falhou:\n$boot_output${RESET}"; return 1; }
    boot_url=$(grep -oP 'https?://[^\s]+' <<< "$boot_output" | head -n1)

    #### Resumo
    echo -e "${CYAN}ROM:${RESET} ${rom_name} (${rom_size})"
    [ -n "$rom_url" ] && echo -e "${CYAN}Link ROM:${RESET} $rom_url"
    echo -e "${CYAN}SHA256 ROM:${RESET} $rom_sha256"
    echo
    echo -e "${CYAN}init_boot:${RESET} init_boot.img"
    [ -n "$boot_url" ] && echo -e "${CYAN}Link Boot:${RESET} $boot_url"
    echo -e "${CYAN}SHA256 init_boot:${RESET} $boot_sha256"

    [ -n "$rom_url" ] && [ -n "$boot_url" ]
}

#----------------------------------#
# Build Environment Setup
#----------------------------------#
clear; echo "${CYAN}Setting up build environment...${RESET}"
export BUILD_USERNAME=LineageOS
export BUILD_HOSTNAME=LineageOS-23.2
export SKIP_ABI_CHECKS=true
export WITH_GMS=true

#----------------------------------#
# Build
#----------------------------------#
echo -e "${RED}Starting build...${RESET}"
source build/envsetup.sh
apply_all || error_exit apply_all || error_exit "Failed to apply LOSMG patches"
#brunch sapphire user || error_exit "Brunch failed"
#upload

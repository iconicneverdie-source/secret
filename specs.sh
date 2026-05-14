#!/bin/bash
# ======================================================
# System Spoof Tool v5.1 - Full hardware spoofing
# CPU (name/cores/freq), RAM, GPU, Hostname, OS, Disk, Kernel, Uptime
# Persistent bind mounts, safe, no backdoors
# ======================================================

set -o pipefail

# Colors
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'

# Paths
SPOOF_DIR="/opt/sysspoof"
CONFIG_FILE="$SPOOF_DIR/config.conf"
CPUINFO_FAKE="$SPOOF_DIR/cpuinfo"
MEMINFO_FAKE="$SPOOF_DIR/meminfo"
MOUNT_CPU="/etc/systemd/system/proc-cpuinfo.mount"
MOUNT_MEM="/etc/systemd/system/proc-meminfo.mount"
LSCPU_BIN="/usr/bin/lscpu"
NPROC_BIN="/usr/bin/nproc"
BACKUP_SUFFIX=".real"

# Spoof variables
spoofed_cpu_name=""; spoofed_cores=""; spoofed_cpu_mhz=""; spoofed_ram_mb=""
spoofed_gpu=""; spoofed_hostname=""; spoofed_os=""; spoofed_disk_gb=""
spoofed_kernel=""; spoofed_uptime=""; original_hostname=""

print_header() { echo -e "${CYAN}========================================${NC}\n${CYAN}      System Spoof Tool v5.1${NC}\n${CYAN}========================================${NC}"; }
print_status() { echo -e "${BLUE}[*] $1${NC}"; }
print_success() { echo -e "${GREEN}[+] $1${NC}"; }
print_error() { echo -e "${RED}[!] $1${NC}"; }
print_warning() { echo -e "${YELLOW}[*] $1${NC}"; }

check_root() { if [[ $EUID -ne 0 ]]; then print_error "Run as root (sudo)."; exit 1; fi; }
validate_numeric() { [[ "$1" =~ ^[0-9]+$ ]] && [[ "$1" -gt 0 ]] || { print_error "$2 must be a positive integer"; return 1; }; }
validate_float() { [[ "$1" =~ ^[0-9]+\.?[0-9]*$ ]] || { print_error "Frequency must be a number (e.g., 4.3)"; return 1; }; }
validate_nonempty() { [[ -n "$1" ]] || { print_error "$2 cannot be empty"; return 1; }; }

init_dirs() { mkdir -p "$SPOOF_DIR" "$HOME/.config/neofetch" "$HOME/.config/fastfetch"; }
save_config() {
    cat > "$CONFIG_FILE" <<EOF
cpu_name="$spoofed_cpu_name"
cores="$spoofed_cores"
cpu_mhz="$spoofed_cpu_mhz"
ram_mb="$spoofed_ram_mb"
gpu="$spoofed_gpu"
hostname="$spoofed_hostname"
os="$spoofed_os"
disk_gb="$spoofed_disk_gb"
kernel="$spoofed_kernel"
uptime="$spoofed_uptime"
original_hostname="$original_hostname"
EOF
    print_success "Configuration saved"
}
load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then source "$CONFIG_FILE"; print_status "Loaded existing config"
    else spoofed_cpu_name=""; spoofed_cores=""; spoofed_cpu_mhz=""; spoofed_ram_mb=""; spoofed_gpu=""; spoofed_hostname=""; spoofed_os=""; spoofed_disk_gb=""; spoofed_kernel=""; spoofed_uptime=""; original_hostname=$(hostname); save_config; fi
}

clean_mounts() {
    systemctl stop proc-cpuinfo.mount proc-meminfo.mount 2>/dev/null || true
    systemctl disable proc-cpuinfo.mount proc-meminfo.mount 2>/dev/null || true
    umount /proc/cpuinfo 2>/dev/null || true; umount /proc/meminfo 2>/dev/null || true
    rm -f "$MOUNT_CPU" "$MOUNT_MEM"; systemctl daemon-reload
}

apply_mounts() {
    clean_mounts
    cat > "$MOUNT_CPU" <<EOF
[Unit]
Description=Spoofed /proc/cpuinfo
Before=neofetch.service
[Mount]
What=$CPUINFO_FAKE
Where=/proc/cpuinfo
Type=none
Options=bind
[Install]
WantedBy=multi-user.target
EOF
    cat > "$MOUNT_MEM" <<EOF
[Unit]
Description=Spoofed /proc/meminfo
Before=neofetch.service
[Mount]
What=$MEMINFO_FAKE
Where=/proc/meminfo
Type=none
Options=bind
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable proc-cpuinfo.mount proc-meminfo.mount
    systemctl start proc-cpuinfo.mount proc-meminfo.mount
    mountpoint -q /proc/cpuinfo && print_success "/proc/cpuinfo spoofed" || print_error "CPU mount failed"
    mountpoint -q /proc/meminfo && print_success "/proc/meminfo spoofed" || print_error "RAM mount failed"
}

generate_cpuinfo() {
    local cores="$1" name="$2" mhz="$3"
    rm -f "$CPUINFO_FAKE"
    for ((i=0; i<cores; i++)); do
        cat >> "$CPUINFO_FAKE" <<EOF
processor	: $i
vendor_id	: AuthenticAMD
cpu family	: 26
model		: 68
model name	: $name
stepping	: 1
cpu MHz		: $mhz
cache size	: 1024 KB
physical id	: 0
siblings	: $cores
core id		: $i
cpu cores	: $cores
apicid		: $i
initial apicid	: $i
fpu		: yes
fpu_exception	: yes
cpuid level	: 16
wp		: yes
flags		: fpu vme de pse tsc msr pae mce cx8 apic sep mtrr
bogomips	: 8600.00

EOF
    done
}

generate_meminfo() {
    local ram_mb="$1"
    local ram_kb=$((ram_mb * 1024))
    local real_total=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    local real_free=$(grep MemFree /proc/meminfo | awk '{print $2}')
    local real_avail=$(grep MemAvailable /proc/meminfo | awk '{print $2}')
    local real_buffers=$(grep Buffers /proc/meminfo | awk '{print $2}')
    local real_cached=$(grep Cached /proc/meminfo | awk '{print $2}')
    local real_swap_total=$(grep SwapTotal /proc/meminfo | awk '{print $2}')
    local real_swap_free=$(grep SwapFree /proc/meminfo | awk '{print $2}')
    local used=$((real_total - real_free))
    local fake_free=$((ram_kb - used)); [[ $fake_free -lt 0 ]] && fake_free=0
    local fake_avail=$((ram_kb - (real_total - real_avail))); [[ $fake_avail -lt 0 ]] && fake_avail=0
    cat > "$MEMINFO_FAKE" <<EOF
MemTotal:        ${ram_kb} kB
MemFree:         ${fake_free} kB
MemAvailable:    ${fake_avail} kB
Buffers:         ${real_buffers} kB
Cached:          ${real_cached} kB
SwapTotal:       ${real_swap_total} kB
SwapFree:        ${real_swap_free} kB
EOF
}

spoof_cpu() {
    local name="$1" cores="$2" mhz="$3"
    validate_nonempty "$name" "CPU name" || return 1
    validate_numeric "$cores" "CPU cores" || return 1
    if [[ "$mhz" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        if [[ "$mhz" != *.* ]] && [[ ${#mhz} -le 2 ]]; then mhz=$(echo "$mhz * 1000" | bc | cut -d. -f1)
        elif [[ "$mhz" == *.* ]]; then mhz=$(echo "$mhz * 1000" | bc | cut -d. -f1); fi
    else print_error "Invalid frequency"; return 1; fi
    generate_cpuinfo "$cores" "$name" "$mhz"
    spoofed_cpu_name="$name"; spoofed_cores="$cores"; spoofed_cpu_mhz="$mhz"
    save_config; apply_mounts
    backup_binary "$LSCPU_BIN"
    cat > "$LSCPU_BIN" <<EOF
#!/bin/bash
echo "Architecture:            x86_64"
echo "CPU(s):                  $cores"
echo "Model name:              $name"
echo "CPU MHz:                 $mhz"
EOF
    chmod +x "$LSCPU_BIN"
    backup_binary "$NPROC_BIN"
    echo "#!/bin/bash\necho $cores" > "$NPROC_BIN"; chmod +x "$NPROC_BIN"
    print_success "CPU spoofed: $name, $cores cores @ ${mhz}MHz"
}

spoof_ram() { validate_numeric "$1" "RAM (MB)" || return 1; spoofed_ram_mb="$1"; generate_meminfo "$1"; save_config; apply_mounts; print_success "RAM spoofed: ${1} MB total"; }
spoof_gpu() { validate_nonempty "$1" "GPU name" || return 1; spoofed_gpu="$1"; save_config; print_success "GPU set to $1"; }
spoof_hostname() { validate_nonempty "$1" "Hostname" || return 1; [[ -z "$original_hostname" ]] && original_hostname=$(hostname) && save_config; hostnamectl set-hostname "$1" 2>/dev/null || (echo "$1" > /etc/hostname && hostname "$1"); spoofed_hostname="$1"; save_config; print_success "Hostname changed to $1"; }
spoof_os() { validate_nonempty "$1" "OS name" || return 1; spoofed_os="$1"; save_config; print_success "OS display set to $1"; }
spoof_disk() { validate_numeric "$1" "Disk size (GB)" || return 1; spoofed_disk_gb="$1"; save_config; print_success "Disk total set to ${1} GB"; }
spoof_kernel() { validate_nonempty "$1" "Kernel version" || return 1; spoofed_kernel="$1"; save_config; print_success "Kernel set to $1"; }
spoof_uptime() { validate_nonempty "$1" "Uptime" || return 1; spoofed_uptime="$1"; save_config; print_success "Uptime set to $1"; }

backup_binary() { local bin="$1"; if [[ -f "$bin" ]] && [[ ! -f "${bin}${BACKUP_SUFFIX}" ]]; then cp "$bin" "${bin}${BACKUP_SUFFIX}"; fi; }
restore_binary() { local bin="$1"; if [[ -f "${bin}${BACKUP_SUFFIX}" ]]; then rm -f "$bin"; cp "${bin}${BACKUP_SUFFIX}" "$bin"; print_success "Restored $bin"; fi; }

apply_neofetch() {
    cat > "$HOME/.config/neofetch/config.conf" <<'EOF'
print_info() { info title; info distro; info host; info kernel; info uptime; info packages; info shell; info cpu; info gpu; info memory; info disk; }
distro="Ubuntu 24.04 LTS x86_64"
host="legend"
kernel="6.8.0-31-generic"
uptime="2 hours"
packages="1200 (dpkg)"
shell="bash 5.2.21"
cpu="AMD Ryzen 9 9950X3D (32) @ 5.7GHz"
gpu="NVIDIA RTX 5090"
memory="32768MiB / 32768MiB"
disk="/: 128G / 128G (100%)"
EOF
    sed -i "s/distro=.*/distro=\"${spoofed_os:-Ubuntu 24.04 LTS x86_64}\"/" "$HOME/.config/neofetch/config.conf"
    sed -i "s/host=.*/host=\"${spoofed_hostname:-legend}\"/" "$HOME/.config/neofetch/config.conf"
    sed -i "s/kernel=.*/kernel=\"${spoofed_kernel:-6.8.0-31-generic}\"/" "$HOME/.config/neofetch/config.conf"
    sed -i "s/uptime=.*/uptime=\"${spoofed_uptime:-2 hours}\"/" "$HOME/.config/neofetch/config.conf"
    if [[ -n "$spoofed_cpu_name" && -n "$spoofed_cores" && -n "$spoofed_cpu_mhz" ]]; then
        sed -i "s|cpu=.*|cpu=\"$spoofed_cpu_name ($spoofed_cores) @ ${spoofed_cpu_mhz}MHz\"|" "$HOME/.config/neofetch/config.conf"
    fi
    if [[ -n "$spoofed_gpu" ]]; then sed -i "s/gpu=.*/gpu=\"$spoofed_gpu\"/" "$HOME/.config/neofetch/config.conf"; fi
    if [[ -n "$spoofed_ram_mb" ]]; then sed -i "s/memory=.*/memory=\"${spoofed_ram_mb}MiB \/ ${spoofed_ram_mb}MiB\"/" "$HOME/.config/neofetch/config.conf"; fi
    if [[ -n "$spoofed_disk_gb" ]]; then
        local real_used=$(df -BG / | awk 'NR==2 {print $3}' | sed 's/G//')
        local real_used_percent=$(df / | awk 'NR==2 {print $5}' | sed 's/%//')
        sed -i "s|disk=.*|disk=\"/: ${real_used}G / ${spoofed_disk_gb}G (${real_used_percent}%)\"|" "$HOME/.config/neofetch/config.conf"
    fi
    print_success "Neofetch config updated"
}

apply_fastfetch() { command -v fastfetch &>/dev/null || return; mkdir -p "$HOME/.config/fastfetch"; cat > "$HOME/.config/fastfetch/config.jsonc" <<EOF; print_success "Fastfetch config ready"; }
{
  "modules": ["title","distro","host","kernel","uptime","packages","shell","cpu","gpu","memory","disk"],
  "display": { "color": "cyan" }
}
EOF
}

reset_spoof() {
    print_status "Resetting all spoofing..."
    clean_mounts; restore_binary "$LSCPU_BIN"; restore_binary "$NPROC_BIN"
    if [[ -n "$original_hostname" ]]; then hostnamectl set-hostname "$original_hostname" 2>/dev/null || (echo "$original_hostname" > /etc/hostname && hostname "$original_hostname"); fi
    rm -f "$HOME/.config/neofetch/config.conf" "$HOME/.config/fastfetch/config.jsonc"
    rm -rf "$SPOOF_DIR"
    spoofed_cpu_name=""; spoofed_cores=""; spoofed_cpu_mhz=""; spoofed_ram_mb=""; spoofed_gpu=""; spoofed_hostname=""; spoofed_os=""; spoofed_disk_gb=""; spoofed_kernel=""; spoofed_uptime=""
    print_success "All spoofing removed. Reboot recommended."
}

show_status() {
    print_header
    echo -e "${CYAN}Current Spoof Status${NC}\n======================"
    echo -e "CPU Name      : ${GREEN}${spoofed_cpu_name:-<not set>}${NC}"
    echo -e "CPU Cores     : ${GREEN}${spoofed_cores:-<not set>}${NC}"
    echo -e "CPU Frequency : ${GREEN}${spoofed_cpu_mhz:-<not set>} MHz${NC}"
    echo -e "RAM (MB)      : ${GREEN}${spoofed_ram_mb:-<not set>}${NC}"
    echo -e "GPU           : ${GREEN}${spoofed_gpu:-<not set>}${NC}"
    echo -e "Hostname      : ${GREEN}${spoofed_hostname:-<not set>}${NC}"
    echo -e "OS            : ${GREEN}${spoofed_os:-<not set>}${NC}"
    echo -e "Disk (GB)     : ${GREEN}${spoofed_disk_gb:-<not set>}${NC}"
    echo -e "Kernel        : ${GREEN}${spoofed_kernel:-<not set>}${NC}"
    echo -e "Uptime        : ${GREEN}${spoofed_uptime:-<not set>}${NC}\n======================"
    mountpoint -q /proc/cpuinfo && echo -e "Status: ${GREEN}ACTIVE${NC}" || echo -e "Status: ${YELLOW}INACTIVE${NC}"
}

preset_cpu() {
    echo "Select CPU preset:"; echo "1) AMD Ryzen 9 9950X3D (4.3 GHz)"; echo "2) AMD Ryzen 9 7950X (4.5 GHz)"; echo "3) Intel Core i9-14900K (6.0 GHz)"
    echo "4) Intel Xeon Platinum 8480+ (2.0 GHz)"; echo "5) Apple M3 Ultra (4.1 GHz)"; echo "6) Custom"
    read -p "Choice: " p
    case $p in 1) spoof_cpu "AMD Ryzen 9 9950X3D" 16 4.3;; 2) spoof_cpu "AMD Ryzen 9 7950X" 16 4.5;; 3) spoof_cpu "Intel Core i9-14900K" 24 6.0;; 4) spoof_cpu "Intel Xeon Platinum 8480+" 56 2.0;; 5) spoof_cpu "Apple M3 Ultra" 24 4.1;; 6) read -p "CPU name: " n; read -p "Cores: " c; read -p "Frequency (GHz or MHz): " f; spoof_cpu "$n" "$c" "$f";; esac
}
preset_gpu() {
    echo "Select GPU preset:"; echo "1) NVIDIA RTX 5090"; echo "2) NVIDIA RTX 4090"; echo "3) AMD Radeon RX 7900 XTX"; echo "4) Intel Arc A770"; echo "5) Custom"
    read -p "Choice: " p
    case $p in 1) spoof_gpu "NVIDIA RTX 5090";; 2) spoof_gpu "NVIDIA RTX 4090";; 3) spoof_gpu "AMD Radeon RX 7900 XTX";; 4) spoof_gpu "Intel Arc A770";; 5) read -p "GPU name: " g; spoof_gpu "$g";; esac
}

menu() {
    while true; do
        print_header
        echo -e "${CYAN}Select an option:${NC}"
        echo " 1) Change CPU (name/cores/freq) – manual"
        echo " 2) Change CPU using preset list"
        echo " 3) Change CPU Cores only"
        echo " 4) Change CPU Frequency only"
        echo " 5) Change RAM Display only"
        echo " 6) Change GPU – manual"
        echo " 7) Change GPU using preset list"
        echo " 8) Change Hostname only"
        echo " 9) Change OS Display only"
        echo "10) Change Disk Total Size (neofetch only)"
        echo "11) Change Kernel Version (neofetch only)"
        echo "12) Change Uptime (neofetch only)"
        echo "13) Change Everything (all options)"
        echo "14) Reset All Changes"
        echo "15) Show Status"
        echo "16) Exit"
        read -p "Choice [1-16]: " ch
        case $ch in
            1) read -p "CPU name: " n; read -p "Cores: " c; read -p "Frequency (GHz or MHz): " f; spoof_cpu "$n" "$c" "$f"; apply_neofetch; apply_fastfetch;;
            2) preset_cpu; apply_neofetch; apply_fastfetch;;
            3) read -p "Cores: " c; spoof_cpu "${spoofed_cpu_name:-AMD Ryzen 9 9950X3D}" "$c" "${spoofed_cpu_mhz:-4300}"; apply_neofetch; apply_fastfetch;;
            4) read -p "Frequency (GHz or MHz): " f; spoof_cpu "${spoofed_cpu_name:-AMD Ryzen 9 9950X3D}" "${spoofed_cores:-16}" "$f"; apply_neofetch; apply_fastfetch;;
            5) read -p "Total RAM (MB): " r; spoof_ram "$r"; apply_neofetch; apply_fastfetch;;
            6) read -p "GPU name: " g; spoof_gpu "$g"; apply_neofetch; apply_fastfetch;;
            7) preset_gpu; apply_neofetch; apply_fastfetch;;
            8) read -p "Hostname: " h; spoof_hostname "$h"; apply_neofetch; apply_fastfetch;;
            9) read -p "OS name: " o; spoof_os "$o"; apply_neofetch; apply_fastfetch;;
            10) read -p "Disk total size (GB): " d; spoof_disk "$d"; apply_neofetch; apply_fastfetch;;
            11) read -p "Kernel version (e.g., 6.12.0-amd64): " k; spoof_kernel "$k"; apply_neofetch; apply_fastfetch;;
            12) read -p "Uptime (e.g., '2 days, 4 hours'): " u; spoof_uptime "$u"; apply_neofetch; apply_fastfetch;;
            13)
                echo "--- Set all spoof values ---"
                read -p "CPU name: " n; read -p "CPU cores: " c; read -p "CPU frequency (GHz or MHz): " f
                read -p "RAM total (MB): " r; read -p "GPU name: " g; read -p "Hostname: " h
                read -p "OS name: " o; read -p "Disk total (GB): " d; read -p "Kernel version: " k; read -p "Uptime string: " u
                spoof_cpu "$n" "$c" "$f"; spoof_ram "$r"; spoof_gpu "$g"; spoof_hostname "$h"; spoof_os "$o"; spoof_disk "$d"; spoof_kernel "$k"; spoof_uptime "$u"
                apply_neofetch; apply_fastfetch;;
            14) reset_spoof;;
            15) show_status;;
            16) print_success "Exiting. Goodbye!"; exit 0;;
            *) print_error "Invalid option";;
        esac
        echo; read -p "Press Enter to continue..."
    done
}

main() {
    check_root
    init_dirs
    load_config
    if [[ -n "$spoofed_cpu_name" && -n "$spoofed_cores" && -n "$spoofed_cpu_mhz" ]]; then generate_cpuinfo "$spoofed_cores" "$spoofed_cpu_name" "$spoofed_cpu_mhz"; fi
    if [[ -n "$spoofed_ram_mb" ]]; then generate_meminfo "$spoofed_ram_mb"; fi
    if [[ -f "$CPUINFO_FAKE" || -f "$MEMINFO_FAKE" ]]; then apply_mounts; apply_neofetch; apply_fastfetch; else apply_neofetch; apply_fastfetch; fi
    menu
}

main
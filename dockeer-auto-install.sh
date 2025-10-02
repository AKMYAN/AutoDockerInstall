#!/usr/bin/env bash
# install-docker.sh - Install latest Docker Engine + Buildx + Compose on Ubuntu 24.04
# Safe, idempotent, and suitable for curl|bash usage.
set -euo pipefail
IFS=$'\n\t'

# -------- Config (you可按需调整) --------
APT_KEYRING_DIR="/etc/apt/keyrings"
DOCKER_GPG="${APT_KEYRING_DIR}/docker.gpg"
DOCKER_LIST="/etc/apt/sources.list.d/docker.list"
PKGS=("docker-ce" "docker-ce-cli" "containerd.io" "docker-buildx-plugin" "docker-compose-plugin")
CHANNEL="stable"     # stable / test / nightly（官方支持的频道；一般用stable）
NONINTERACTIVE="${NONINTERACTIVE:-1}"  # 设为1时 apt 自动 -y
# --------------------------------------

log() { printf "\033[1;32m[+] %s\033[0m\n" "$*"; }
warn() { printf "\033[1;33m[!] %s\033[0m\n" "$*"; }
err() { printf "\033[1;31m[✗] %s\033[0m\n" "$*" >&2; exit 1; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || err "缺少命令: $1"; }

is_ubuntu() {
  [[ -f /etc/os-release ]] || return 1
  . /etc/os-release
  [[ "${ID:-}" == "ubuntu" ]]
}

get_codename() {
  if command -v lsb_release >/dev/null 2>&1; then
    lsb_release -cs
  else
    . /etc/os-release
    echo "${VERSION_CODENAME:-}"
  fi
}

ensure_root_or_sudo() {
  if [[ $EUID -ne 0 ]]; then
    need_cmd sudo
  fi
}

apt_install() {
  if [[ "${NONINTERACTIVE}" == "1" ]]; then
    sudo apt-get install -y "$@"
  else
    sudo apt-get install "$@"
  fi
}

apt_update() {
  if [[ "${NONINTERACTIVE}" == "1" ]]; then
    sudo apt-get update -y
  else
    sudo apt-get update
  fi
}

main() {
  ensure_root_or_sudo
  need_cmd curl
  need_cmd gpg
  need_cmd awk
  need_cmd tee

  is_ubuntu || err "仅支持 Ubuntu。请在 Ubuntu 上运行。"
  local codename
  codename="$(get_codename)"
  [[ -n "${codename}" ]] || err "无法识别 Ubuntu 发行代号。"

  if [[ "${codename}" != "noble" ]]; then
    warn "检测到当前代号为 '${codename}'，不是 Ubuntu 24.04 (noble)。将继续尝试安装……"
  fi

  log "卸载可能存在的旧版 Docker 组件（忽略不存在的包）"
  sudo apt-get remove -y docker docker-engine docker.io containerd runc || true

  log "更新 apt 索引并安装依赖"
  apt_update
  apt_install ca-certificates curl gnupg lsb-release

  log "准备 keyring 目录: ${APT_KEYRING_DIR}"
  sudo install -m 0755 -d "${APT_KEYRING_DIR}"

  # 导入 Docker 官方 GPG key（幂等）
  if [[ ! -s "${DOCKER_GPG}" ]]; then
    log "写入 Docker 官方 GPG key 到 ${DOCKER_GPG}"
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
      | sudo gpg --dearmor -o "${DOCKER_GPG}"
    sudo chmod a+r "${DOCKER_GPG}"
  else
    log "检测到已存在的 ${DOCKER_GPG}，跳过导入"
  fi

  # 基础校验：确认 key 内含 Docker 标识（非强校验，但能避免明显误导）
  if ! gpg --show-keys --keyid-format=long "${DOCKER_GPG}" 2>/dev/null | grep -qi "Docker.*Release"; then
    warn "未在 GPG key 中检测到明显的 'Docker Release' 标识，请确认来源可靠。"
  fi

  # 写入 apt 源（幂等）
  local arch
  arch="$(dpkg --print-architecture)"
  local repo_line="deb [arch=${arch} signed-by=${DOCKER_GPG}] https://download.docker.com/linux/ubuntu ${codename} ${CHANNEL}"
  if [[ -f "${DOCKER_LIST}" ]]; then
    if ! grep -Fq "${repo_line}" "${DOCKER_LIST}"; then
      log "更新 ${DOCKER_LIST}"
      echo "${repo_line}" | sudo tee "${DOCKER_LIST}" >/dev/null
    else
      log "检测到正确的 Docker apt 源，跳过写入"
    fi
  else
    log "写入 Docker apt 源到 ${DOCKER_LIST}"
    echo "${repo_line}" | sudo tee "${DOCKER_LIST}" >/dev/null
  fi

  log "更新 apt 索引（Docker 源）"
  apt_update

  log "安装 Docker Engine + Buildx + Compose 插件"
  apt_install "${PKGS[@]}"

  log "启用并启动 docker 服务"
  sudo systemctl enable --now docker

  # 将调用者加入 docker 组（优先使用 sudo 原始用户）
  local target_user="${SUDO_USER:-$USER}"
  if id -nG "${target_user}" | grep -qw docker; then
    log "用户 ${target_user} 已在 docker 组中"
  else
    log "将用户 ${target_user} 加入 docker 组（下次登录生效）"
    sudo usermod -aG docker "${target_user}"
    warn "加入用户组后需重新登录或执行 'newgrp docker' 以立即生效。"
  fi

  # 信息输出
  log "版本信息："
  docker --version || true
  if docker compose version >/dev/null 2>&1; then
    docker compose version || true
  else
    warn "未检测到 docker compose 插件，请检查安装输出。"
  fi

  log "完成！你现在可以运行："
  echo "  newgrp docker      # 让当前会话立刻生效（或重新登录）"
  echo "  docker run hello-world"
}

main "$@"

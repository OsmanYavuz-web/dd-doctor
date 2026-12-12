#!/usr/bin/env bash
# dd-doctor - Docker & Dokploy bakim/kurtarma araci
# Gelistirici: Osman Yavuz (https://github.com/OsmanYavuz-web | omnyvz.yazilim@gmail.com)
# Lisans: MIT
set -u

VERSION="0.1.0"
APP_NAME="$(basename "$0")"
VOLUMES_DIR="/var/lib/docker/volumes"
CONTAINERS_DIR="/var/lib/docker/containers"

usage() {
  cat <<EOF
$APP_NAME v$VERSION - Docker ve Dokploy icin guvenli bakim/kurtarma araci

Kullanim:
  sudo $APP_NAME <komut> [secenekler]

Komutlar:
  status                    Servis, systemd scope, dead/exited konteyner ve volume durumunu gosterir.
  heal                      Takili/basarisiz scope'lari temizler, systemd, containerd ve docker'i yeniler.
  fix-id <ID>               Belirli bir takili konteyner ID'sinin scope ve metadata kayitlarini temizler.
  prune-dead [--force-fs]   Dead ve Exited konteynerleri temizler (--force-fs ile takili metadata'yi da siler).
  -h, --help                Bu yardim metnini gosterir.
  -v, --version             Surum bilgisini gosterir.

Not: $VOLUMES_DIR dizinine hicbir komut dokunmaz.
Uyari: Bu arac "oldugu gibi" (as-is) sunulur; kullanimdan dogacak veri kaybi veya kesintilerden kullanici sorumludur.
EOF
}

require_root() {
  if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    echo "Hata: Bu araci root veya sudo ile calistirin." >&2
    exit 1
  fi
}

show_status() {
  echo "=== Servis Durumlari ==="
  printf "containerd: %s\n" "$(systemctl is-active containerd 2>/dev/null || true)"
  printf "docker:     %s\n" "$(systemctl is-active docker 2>/dev/null || true)"
  echo ""

  echo "=== Basarisiz Systemd Birimleri ==="
  systemctl --failed --no-pager || true
  echo ""

  echo "=== Aktif / Takili docker-*.scope Birimleri ==="
  systemctl list-units --type=scope --state=failed,degraded,running --no-pager 2>/dev/null \
    | grep -E 'docker-[0-9a-f]+\.scope' || echo "Yok"
  echo ""

  echo "=== Dead / Exited Konteyner Sayisi ==="
  local dead_count
  dead_count="$(docker ps -aq --filter "status=exited" --filter "status=dead" 2>/dev/null | wc -l | tr -d ' ')"
  echo "${dead_count:-0}"
  echo ""

  echo "=== Volume Dizini Kontrolu ==="
  if [ -d "$VOLUMES_DIR" ]; then
    echo "OK: $VOLUMES_DIR mevcut (dokunulmaz)"
  else
    echo "UYARI: $VOLUMES_DIR bulunamadi"
  fi
}

clean_failed_scopes() {
  local unit
  for unit in $(systemctl list-units --type=scope --state=failed,degraded --no-legend 2>/dev/null \
    | awk '{print $1}' | grep -E '^docker-[0-9a-f]+\.scope$' || true); do
    echo "Basarisiz scope temizleniyor: $unit"
    systemctl stop "$unit" >/dev/null 2>&1 || true
    rm -f "/run/systemd/transient/${unit}"* 2>/dev/null || true
  done
}

reload_docker_stack() {
  echo "Systemd, containerd ve Docker yenileniyor..."
  clean_failed_scopes
  systemctl daemon-reload
  systemctl reset-failed
  systemctl restart containerd
  systemctl restart docker
  sleep 2
  printf "containerd: %s\n" "$(systemctl is-active containerd 2>/dev/null || true)"
  printf "docker:     %s\n" "$(systemctl is-active docker 2>/dev/null || true)"
}

clean_scope_for_id() {
  local raw_id="$1"
  local prefix
  prefix="$(printf '%s' "$raw_id" | tr '[:upper:]' '[:lower:]' | tr -cd '0-9a-f')"

  if [ "${#prefix}" -lt 6 ]; then
    echo "Hata: Gecersiz veya cok kisa konteyner ID (en az 6 hex karakter): $raw_id" >&2
    return 1
  fi

  echo "Hedef ID oneki: $prefix ($VOLUMES_DIR dizinine dokunulmayacak)"

  local unit
  for unit in $(systemctl list-units --type=scope --all --no-legend 2>/dev/null \
    | awk '{print $1}' | grep -E "^docker-${prefix}[0-9a-f]*\.scope$" || true); do
    echo "Scope durduruluyor: $unit"
    systemctl stop "$unit" >/dev/null 2>&1 || true
  done

  rm -f /run/systemd/transient/docker-"${prefix}"*.scope* 2>/dev/null || true

  local cid
  for cid in $(docker ps -aq --no-trunc 2>/dev/null | grep -E "^${prefix}" || true); do
    echo "Konteyner siliniyor: $cid"
    docker rm -f "$cid" >/dev/null 2>&1 || true
  done

  if [ -d "$CONTAINERS_DIR" ]; then
    local d resolved
    for d in "$CONTAINERS_DIR"/"${prefix}"*; do
      if [ -e "$d" ]; then
        resolved="$(realpath "$d" 2>/dev/null || echo "$d")"
        if [[ "$resolved" == "$CONTAINERS_DIR"/* ]]; then
          echo "Metadata dizini kaldiriliyor: $d"
          rm -rf "$d"
        fi
      fi
    done
  fi
}

prune_dead_containers() {
  local force_fs="${1:-}"
  echo "Exited ve Dead konteynerler temizleniyor..."

  local cids
  cids="$(docker ps -aq --filter "status=exited" --filter "status=dead" 2>/dev/null || true)"
  if [ -n "$cids" ]; then
    # shellcheck disable=SC2086
    docker rm -f $cids >/dev/null 2>&1 || true
  fi
  docker container prune -f || true

  if [ "$force_fs" = "--force-fs" ]; then
    local remaining
    remaining="$(docker ps -aq --filter "status=exited" --filter "status=dead" --no-trunc 2>/dev/null || true)"
    if [ -n "$remaining" ]; then
      local cid
      for cid in $remaining; do
        clean_scope_for_id "$cid"
      done
      reload_docker_stack
    else
      echo "Takili kalan Dead/Exited konteyner bulunmadi."
    fi
  elif [ -n "$force_fs" ]; then
    echo "Hata: Bilinmeyen secenek: $force_fs" >&2
    exit 1
  fi
}

cmd="${1:-status}"
case "$cmd" in
  -h|--help|help)
    usage
    exit 0
    ;;
  -v|--version)
    echo "$APP_NAME $VERSION"
    exit 0
    ;;
  status)
    require_root
    show_status
    ;;
  heal)
    require_root
    reload_docker_stack
    echo ""
    show_status
    ;;
  fix-id)
    require_root
    if [ -z "${2:-}" ]; then
      echo "Kullanim: sudo $APP_NAME fix-id <KONTEYNER_ID>" >&2
      exit 1
    fi
    clean_scope_for_id "$2"
    reload_docker_stack
    ;;
  prune-dead)
    require_root
    prune_dead_containers "${2:-}"
    ;;
  *)
    echo "Hata: Bilinmeyen komut: $cmd" >&2
    echo ""
    usage >&2
    exit 1
    ;;
esac

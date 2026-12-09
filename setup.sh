#!/usr/bin/env bash
# Sets up a Windows 10 VM (dockur/windows, official ghcr.io image) inside this Codespace.
set -uo pipefail
cd "$(dirname "$0")"

echo "===== DIAGNOSTICS ====="
echo "--- uname ---"; uname -a
echo "--- cpus ---"; nproc
echo "--- memory (GB) ---"; free -g || true
echo "--- disk ---"; df -h / /tmp /workspaces 2>/dev/null || df -h
echo "--- /dev/kvm ---"; ls -l /dev/kvm 2>&1 || echo "MISSING /dev/kvm"
echo "--- vmx/svm flag count ---"; grep -c -E 'vmx|svm' /proc/cpuinfo || echo "no vmx/svm in /proc/cpuinfo"
echo "--- /dev/net/tun ---"; ls -l /dev/net/tun 2>&1 || echo "MISSING /dev/net/tun"
echo "--- docker ---"; docker --version; docker compose version

echo "===== DOCKER DATA-ROOT -> /tmp/docker-data ====="
sudo mkdir -p /tmp/docker-data /etc/docker
printf '{\n  "data-root": "/tmp/docker-data"\n}\n' | sudo tee /etc/docker/daemon.json
if sudo service docker restart >/dev/null 2>&1; then
  echo "docker restarted via service"
else
  echo "service restart unavailable; restarting dockerd directly"
  sudo pkill -f dockerd || true
  sleep 2
  sudo nohup dockerd > /tmp/dockerd.log 2>&1 &
  sleep 8
fi
sleep 3
echo "--- docker info root dir ---"
docker info 2>&1 | grep -i "Docker Root Dir" || echo "docker info failed"

echo "===== .env (gitignored) ====="
if [ ! -f .env ]; then
  PW="$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | cut -c1-20)"
  printf 'WINDOWS_USERNAME=AmDghedy\nWINDOWS_PASSWORD=%s\n' "$PW" > .env
  chmod 600 .env
fi
grep -qxF '.env' .gitignore 2>/dev/null || echo ".env" >> .gitignore
TOTAL_MEM=$(free -g | awk '/^Mem:/{print $2}')
RAM=$(( TOTAL_MEM / 2 )); [ "$RAM" -gt 10 ] && RAM=10; [ "$RAM" -lt 4 ] && RAM=4
CORES=$(nproc); [ "$CORES" -gt 4 ] && CORES=4
grep -q '^RAM_SIZE=' .env || printf 'RAM_SIZE=%sG\nCPU_CORES=%s\n' "$RAM" "$CORES" >> .env
echo "--- .env keys ---"; cut -d= -f1 .env
echo "--- windows password (save to vault) ---"; grep '^WINDOWS_PASSWORD=' .env | cut -d= -f2-

echo "===== COMPOSE ====="
COMPOSE_FILE=docker-compose.yml
if [ ! -e /dev/kvm ] || [ ! -e /dev/net/tun ]; then
  echo "device node missing; starting without it so the container reports its own error"
  grep -v -e '/dev/kvm' -e '/dev/net/tun' docker-compose.yml > docker-compose.nokvm.yml
  COMPOSE_FILE=docker-compose.nokvm.yml
fi
echo "--- using $COMPOSE_FILE ---"
docker compose -f "$COMPOSE_FILE" up -d 2>&1 | tail -30
sleep 60
echo "--- docker ps ---"; docker ps -a --format '{{.Names}} | {{.Image}} | {{.Status}}'
echo "--- container logs (tail 80) ---"; docker logs windows 2>&1 | tail -80
echo "===== DONE ====="

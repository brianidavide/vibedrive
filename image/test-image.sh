#!/usr/bin/env bash
# Smoke test run on every image build before publishing. Exit code != 0 → the image is NOT published.
set -uo pipefail
fail=0
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi; }

for c in git git-lfs gh ssh curl rg fd jq fzf gum \
         gcc g++ clang cmake ninja meson pkg-config python3 uv go rustup mise node npm \
         qmake6 Xvfb weston xdotool ffmpeg magick wine winetricks x86_64-w64-mingw32-gcc \
         podman docker-compose google-chrome-stable reasonance vulkaninfo glxinfo pw-cli pactl; do
  check "command: $c" command -v "$c"
done

check "locale it_IT.UTF-8"  sh -c 'locale -a | grep -qi "it_IT.utf8"'
check "locale en_US.UTF-8"  sh -c 'locale -a | grep -qi "en_US.utf8"'

tmp=$(mktemp -d)
cat > "$tmp/main.cpp" <<'EOF'
#include <QCoreApplication>
#include <QString>
int main(int argc, char **argv) { QCoreApplication app(argc, argv); return QString("ok") == "ok" ? 0 : 1; }
EOF
cat > "$tmp/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.16)
project(t CXX)
find_package(Qt6 REQUIRED COMPONENTS Core Multimedia)
add_executable(t main.cpp)
target_link_libraries(t Qt6::Core Qt6::Multimedia)
EOF
check "Qt6 CMake build"      sh -c "cmake -S '$tmp' -B '$tmp/b' -G Ninja && cmake --build '$tmp/b' && '$tmp/b/t'"
check "MinGW Windows build"  sh -c "echo 'int main(){return 0;}' | x86_64-w64-mingw32-gcc -x c - -o '$tmp/t.exe'"
check "Chrome headless"      timeout 60 google-chrome-stable --headless=new --no-sandbox --disable-gpu --dump-dom 'data:text/html,<p>ok</p>'
check "Reasonance libraries" sh -c "! ldd /usr/bin/reasonance | grep -q 'not found'"
check "Ed25519 for updates"  sh -c "command -v b2sum flock >/dev/null && openssl genpkey -algorithm ed25519 -out '$tmp/k.pem' && echo x > '$tmp/m' && openssl pkeyutl -sign -inkey '$tmp/k.pem' -rawin -in '$tmp/m' -out '$tmp/s' && openssl pkeyutl -verify -inkey '$tmp/k.pem' -rawin -in '$tmp/m' -sigfile '$tmp/s'"
check "Reasonance licence"   test -s /usr/share/licenses/reasonance-bin/LICENSE -a -s /usr/share/licenses/reasonance-bin/NOTICE
check "Ad block list"        sh -c "grep -q '^0.0.0.0 doubleclick.net' /usr/share/vibedrive/adblock.hosts && jq -e '.ExtensionSettings | has(\"ddkjiahejlhfcafbddmgiahcphecmpfh\") and has(\"pkehgijcmpdhfbdbbnkijodmdjhbjlgp\")' /etc/opt/chrome/policies/managed/vibedrive-adblock.json"
rm -rf "$tmp"

if (( fail )); then echo "SMOKE TEST FAILED"; exit 1; fi
echo "SMOKE TEST PASSED"

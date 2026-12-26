#!/usr/bin/env bash
# ==============================================================================
# zyAaronZhang 腾讯云轻量服务器一键配置脚本（Ubuntu + Nginx）
#
# 功能：
#   1. 确保 /zyAaronZhang 目录存在且权限可读
#   2. 安全把 /zyAaronZhang/ 映射到 Nginx 80 端口（开启目录索引与 no-cache 清单）
#   3. 生成专用免密部署 SSH 密钥（供 GitHub Actions CLOUD_SSH_KEY 自动推包）
#   4. 安装 /usr/local/bin/sync-zyaaronzhang 同步命令，并立即拉取最新 Release 到 /zyAaronZhang
# ==============================================================================
set -euo pipefail

UPDATE_DIR="/zyAaronZhang"
RELEASES_REPO="1500385678/zyaaronzhang-releases"
SNIPPET_FILE="/etc/nginx/snippets/zyaaronzhang-updates.conf"

if [ "$(id -u)" -ne 0 ]; then
  echo "请使用 root / sudo 运行此脚本（如：curl -fsSL ... | sudo bash）"
  exit 1
fi

echo "==> [1/4] 准备更新目录 ${UPDATE_DIR}"
mkdir -p "${UPDATE_DIR}"
chmod 755 "${UPDATE_DIR}"

echo "==> [2/4] 配置 Nginx 映射 /zyAaronZhang/ -> ${UPDATE_DIR}/"
mkdir -p /etc/nginx/snippets
cat > "${SNIPPET_FILE}" <<'NGINX_EOF'
# zyAaronZhang Desktop 自动更新目录（Windows + macOS）
location = /zyAaronZhang {
    return 301 /zyAaronZhang/;
}

location ^~ /zyAaronZhang/ {
    alias /zyAaronZhang/;
    autoindex on;
    autoindex_exact_size on;
    autoindex_localtime on;
    charset utf-8;
    sendfile on;
    tcp_nopush on;
    add_header Cache-Control "no-cache";
    add_header Access-Control-Allow-Origin "*";
}
NGINX_EOF

# 找到当前监听 80 端口的 Nginx 配置，在 listen 80 行后安全引入 snippet
python3 - <<'PY_EOF'
import glob, os, re, shutil, sys

snippet_include = "    include /etc/nginx/snippets/zyaaronzhang-updates.conf;"
candidates = []
for pattern in ("/etc/nginx/sites-enabled/*", "/etc/nginx/conf.d/*.conf", "/etc/nginx/nginx.conf"):
    for p in sorted(glob.glob(pattern)):
        if os.path.isfile(p) and not p.endswith(".bak-zyaaronzhang"):
            candidates.append(p)

listen80_re = re.compile(r"^([ \t]*listen\s+[^;]*\b80\b[^;]*;[ \t]*)$", re.MULTILINE)
targets = []
for p in candidates:
    txt = open(p, "r", encoding="utf-8", errors="ignore").read()
    if listen80_re.search(txt):
        targets.append(p)

if not targets:
    fallback = "/etc/nginx/conf.d/zyaaronzhang-updates.conf"
    with open(fallback, "w", encoding="utf-8") as f:
        f.write("server {\n    listen 80;\n    server_name _;\n" + snippet_include + "\n}\n")
    print(f"Created standalone Nginx site: {fallback}")
    sys.exit(0)

for p in targets:
    txt = open(p, "r", encoding="utf-8", errors="ignore").read()
    if "zyaaronzhang-updates.conf" in txt:
        print(f"Already included in {p}")
        continue
    shutil.copy2(p, p + ".bak-zyaaronzhang")
    new_txt, count = listen80_re.subn(r"\1\n" + snippet_include, txt, count=1)
    if count == 0:
        print(f"WARN: could not inject into {p}, skipped")
        continue
    with open(p, "w", encoding="utf-8") as f:
        f.write(new_txt)
    print(f"Injected update route into {p} (backup: {p}.bak-zyaaronzhang)")
PY_EOF

nginx -t
systemctl reload nginx || nginx -s reload
echo "Nginx 重载成功，测试本机目录访问："
curl -fsSI http://127.0.0.1/zyAaronZhang/ | head -n 5

echo "==> [3/4] 配置 GitHub Actions 专用 SSH 部署公钥（CLOUD_SSH_KEY）"
mkdir -p /root/.ssh
chmod 700 /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys

KEY_PATH="/root/.ssh/zyaaronzhang_deploy_ed25519"
if [ -n "${DEPLOY_PUBKEY:-}" ]; then
  PUB_KEY="${DEPLOY_PUBKEY}"
  grep -qxF "${PUB_KEY}" /root/.ssh/authorized_keys || echo "${PUB_KEY}" >> /root/.ssh/authorized_keys
  # 若服务器用 ubuntu / lighthouse 用户登录，也一并写入其 authorized_keys 并放通 /zyAaronZhang 目录写权限
  for u in ubuntu lighthouse; do
    if id "$u" >/dev/null 2>&1; then
      uhome="$(eval echo ~"$u")"
      mkdir -p "${uhome}/.ssh"
      chmod 700 "${uhome}/.ssh"
      touch "${uhome}/.ssh/authorized_keys"
      chmod 600 "${uhome}/.ssh/authorized_keys"
      grep -qxF "${PUB_KEY}" "${uhome}/.ssh/authorized_keys" || echo "${PUB_KEY}" >> "${uhome}/.ssh/authorized_keys"
      chown -R "$u:$u" "${uhome}/.ssh"
    fi
  done
  echo "已写入外部传入的 GitHub Actions 部署公钥（无需打印私钥）。"
  echo "SSH_INFO: $(sshd -T 2>/dev/null | grep -iE '^(permitrootlogin|pubkeyauthentication|port) ' | tr '\n' ' ' || true)"
else
  if [ ! -f "${KEY_PATH}" ]; then
    ssh-keygen -t ed25519 -N "" -C "zyaaronzhang-github-actions" -f "${KEY_PATH}" >/dev/null
  fi
  PUB_KEY="$(cat "${KEY_PATH}.pub")"
  grep -qxF "${PUB_KEY}" /root/.ssh/authorized_keys || echo "${PUB_KEY}" >> /root/.ssh/authorized_keys
fi

echo "==> [4/4] 安装同步工具 /usr/local/bin/sync-zyaaronzhang 并立即拉取最新版本"
cat > /usr/local/bin/sync-zyaaronzhang <<'SYNC_EOF'
#!/usr/bin/env bash
set -euo pipefail
UPDATE_DIR="/zyAaronZhang"
RELEASES_REPO="1500385678/zyaaronzhang-releases"

mkdir -p "${UPDATE_DIR}/.incoming"
echo "[sync] 查询最新 Release (${RELEASES_REPO})..."
python3 - <<'PY_SYNC'
import json, os, shutil, urllib.request

repo = "1500385678/zyaaronzhang-releases"
update_dir = "/zyAaronZhang"
incoming = os.path.join(update_dir, ".incoming")

req = urllib.request.Request(
    f"https://api.github.com/repos/{repo}/releases/latest",
    headers={"Accept": "application/vnd.github+json", "User-Agent": "zyAaronZhang-cloud-sync"},
)
with urllib.request.urlopen(req, timeout=20) as resp:
    rel = json.loads(resp.read().decode("utf-8"))

tag = rel["tag_name"]
assets = rel.get("assets", [])
print(f"[sync] 发现最新版本 {tag}，共 {len(assets)} 个文件")

for a in assets:
    name = a["name"]
    url = a["browser_download_url"]
    dst = os.path.join(incoming, name)
    print(f"[sync] 下载 {name} ({a['size'] / 1048576:.1f} MB)...")
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "zyAaronZhang-cloud-sync"}), timeout=600) as r:
        with open(dst, "wb") as f:
            shutil.copyfileobj(r, f, 1024 * 1024)

for old in os.listdir(update_dir):
    if old.startswith("zyAaronZhang-"):
        try:
            os.remove(os.path.join(update_dir, old))
        except OSError:
            pass

manifests = []
for name in sorted(os.listdir(incoming)):
    src = os.path.join(incoming, name)
    if name in ("latest.yml", "latest-mac.yml"):
        manifests.append((src, os.path.join(update_dir, name)))
    else:
        os.replace(src, os.path.join(update_dir, name))
for src, dst in manifests:
    os.replace(src, dst)

shutil.rmtree(incoming, ignore_errors=True)
for name in os.listdir(update_dir):
    p = os.path.join(update_dir, name)
    if os.path.isfile(p):
        os.chmod(p, 0o644)
print(f"[sync] 已完成同步 {tag} -> {update_dir}")
PY_SYNC
ls -lh "${UPDATE_DIR}"
SYNC_EOF
chmod +x /usr/local/bin/sync-zyaaronzhang
/usr/local/bin/sync-zyaaronzhang

echo ""
echo "=============================================================================="
echo " 配置完成！公网更新地址已生效："
echo "   http://150.158.17.205/zyAaronZhang/"
echo "   http://150.158.17.205/zyAaronZhang/latest-mac.yml"
echo "   http://150.158.17.205/zyAaronZhang/latest.yml"
if [ -z "${DEPLOY_PUBKEY:-}" ] && [ -f "${KEY_PATH}" ]; then
  echo ""
  echo " 如需 GitHub Actions 每次发版自动 SSH 推送到本机，请复制下面整段私钥，"
  echo " 打开 https://github.com/1500385678/zyAaronZhang/settings/secrets/actions"
  echo " 新增名为 CLOUD_SSH_KEY 的 Secret 粘贴保存即可："
  echo "------------------------------------------------------------------------------"
  cat "${KEY_PATH}"
  echo "------------------------------------------------------------------------------"
fi
echo "=============================================================================="

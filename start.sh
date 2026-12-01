#!/usr/bin/env bash
# AI CUP 2026 報到系統 — 一鍵啟動（網站 + Cloudflare 通道）
# 用法：在 server 上執行 ./start.sh

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
CLOUDFLARED="$HOME/cloudflared"
TUNNEL_LOG="$HOME/cloudflared.log"
PAGES_URL="https://1syuju.github.io/aicup_check/"
GITHUB_REPO="1syuju/aicup_check"
TOKEN_FILE="$HOME/.aicup_github_token"   # GitHub token 放這裡，不要放進 repo

cd "$APP_DIR" || exit 1
mkdir -p logs instance

echo "== 1/3 報到網站 =="
if pgrep -f "gunicorn -c gunicorn.conf.py" > /dev/null; then
    echo "網站已經在跑，略過啟動"
else
    if ! command -v gunicorn > /dev/null; then
        echo "找不到 gunicorn，請先執行：pip install -r requirements.txt"
        exit 1
    fi
    gunicorn -c gunicorn.conf.py --daemon app:app
    echo "已啟動網站"
fi

code=000
for _ in $(seq 1 15); do
    code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:5000/checkin)
    [ "$code" = "200" ] && break
    sleep 1
done
if [ "$code" != "200" ]; then
    echo "網站沒有回應（狀態 $code），錯誤訊息："
    tail -20 logs/error.log
    exit 1
fi
echo "網站正常（200）"

echo
echo "== 2/3 Cloudflare 通道 =="
if pgrep -f "cloudflared tunnel" > /dev/null; then
    echo "通道已經在跑，網址不會變"
else
    if [ ! -x "$CLOUDFLARED" ]; then
        echo "找不到 $CLOUDFLARED，請先下載："
        echo "  wget https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -O ~/cloudflared && chmod +x ~/cloudflared"
        exit 1
    fi
    nohup "$CLOUDFLARED" tunnel --url http://localhost:5000 > "$TUNNEL_LOG" 2>&1 &
    echo "已啟動通道，等待網址..."
fi

TUNNEL_URL=""
for _ in $(seq 1 30); do
    TUNNEL_URL=$(grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' "$TUNNEL_LOG" 2>/dev/null | tail -1)
    [ -n "$TUNNEL_URL" ] && break
    sleep 1
done
if [ -z "$TUNNEL_URL" ]; then
    echo "取不到通道網址，cloudflared 訊息："
    tail -20 "$TUNNEL_LOG"
    exit 1
fi

echo
echo "== 3/3 更新 QR Code 轉址頁 =="
echo "通道網址：$TUNNEL_URL"

pages_points_to() {
    curl -s -m 10 "$PAGES_URL?t=$(date +%s)" | grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' | head -1
}

if [ ! -f "$TOKEN_FILE" ]; then
    CURRENT=$(pages_points_to)
    if [ "$CURRENT" = "$TUNNEL_URL" ]; then
        echo "✅ 轉址頁已經指向這個網址"
    else
        echo "⚠️  轉址頁目前指向：${CURRENT:-（讀不到）}"
        echo "    沒有 GitHub token（$TOKEN_FILE），無法自動更新。"
        echo "    請手動把 docs/index.html 改成上面的通道網址並 push。"
    fi
else
    # 透過 GitHub API 直接修改 repo 上的 docs/index.html（不動 server 上的 git）
    RESULT=$(python3 - "$TUNNEL_URL" "$TOKEN_FILE" "$GITHUB_REPO" <<'PY'
import base64, json, re, sys, urllib.request, urllib.error
new_url, token_file, repo = sys.argv[1], sys.argv[2], sys.argv[3]
token = open(token_file).read().strip()
api = f"https://api.github.com/repos/{repo}/contents/docs/index.html"
headers = {"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json",
           "User-Agent": "aicup-start-script"}
try:
    req = urllib.request.Request(api + "?ref=master", headers=headers)
    info = json.load(urllib.request.urlopen(req, timeout=20))
    old = base64.b64decode(info["content"]).decode("utf-8")
    new = re.sub(r"https://[a-z0-9-]+\.trycloudflare\.com", new_url, old)
    if new == old:
        print("same")
        sys.exit(0)
    body = json.dumps({"message": "Update tunnel URL (auto from start.sh)",
                       "content": base64.b64encode(new.encode("utf-8")).decode(),
                       "sha": info["sha"], "branch": "master"}).encode()
    req = urllib.request.Request(api, data=body, headers=headers, method="PUT")
    urllib.request.urlopen(req, timeout=20)
    print("updated")
except urllib.error.HTTPError as e:
    print(f"error HTTP {e.code}（401=token 錯誤或過期，403/404=token 沒有這個 repo 的寫入權限）")
except Exception as e:
    print(f"error {e}")
PY
)
    case "$RESULT" in
        same)
            echo "✅ 轉址頁已經指向這個網址，不用更新" ;;
        updated)
            echo "已更新 GitHub 上的轉址頁，等待 GitHub Pages 生效（最多約 3 分鐘）..."
            ok=no
            for _ in $(seq 1 36); do
                [ "$(pages_points_to)" = "$TUNNEL_URL" ] && { ok=yes; break; }
                sleep 5
            done
            if [ "$ok" = yes ]; then
                echo "✅ 轉址頁已生效"
            else
                echo "⚠️  已更新但 Pages 還沒生效，過幾分鐘再掃 QR Code 確認"
            fi ;;
        *)
            echo "❌ 自動更新失敗：$RESULT"
            echo "    請手動把 docs/index.html 改成上面的通道網址並 push。" ;;
    esac
fi

echo
echo "報到頁：  $TUNNEL_URL/checkin"
echo "後台：    $TUNNEL_URL/admin"
echo "QR Code： $PAGES_URL"

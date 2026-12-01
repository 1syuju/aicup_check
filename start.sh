#!/usr/bin/env bash
# AI CUP 2026 報到系統 — 一鍵啟動（網站 + Cloudflare 通道）
# 用法：在 server 上執行 ./start.sh

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
CLOUDFLARED="$HOME/cloudflared"
TUNNEL_LOG="$HOME/cloudflared.log"
PAGES_URL="https://1syuju.github.io/aicup_check/"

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
echo "== 3/3 檢查轉址頁 =="
CURRENT=$(curl -s -m 10 "$PAGES_URL" | grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' | head -1)

echo
echo "通道網址：$TUNNEL_URL"
echo "報到頁：  $TUNNEL_URL/checkin"
echo "後台：    $TUNNEL_URL/admin"
echo
if [ "$CURRENT" = "$TUNNEL_URL" ]; then
    echo "✅ 轉址頁已經指向這個網址，QR Code 可以直接用"
else
    echo "⚠️  轉址頁目前指向：${CURRENT:-（讀不到）}"
    echo "    需要更新 docs/index.html 為上面的通道網址，再 push 到 GitHub"
fi

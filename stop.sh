#!/usr/bin/env bash
# AI CUP 2026 報到系統 — 關閉網站和通道
# 注意：關掉通道後，下次啟動網址會改變

pkill -f "cloudflared tunnel" && echo "已關閉通道" || echo "通道沒有在跑"
pkill -f "gunicorn -c gunicorn.conf.py" && echo "已關閉網站" || echo "網站沒有在跑"

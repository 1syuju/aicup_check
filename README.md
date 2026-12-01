# AI CUP 2026 頒獎典禮報到系統

參加者用手機掃 QR Code，輸入姓名完成報到，畫面顯示座位號碼。

```
參加者手機 ──掃 QR Code──▶ GitHub Pages 轉址頁 ──▶ Cloudflare 通道 ──▶ 實驗室 server（lupin）
             （固定網址，不用重印）  （網址會變）        ├─ gunicorn：報到網站（port 5000）
                                                        ├─ cloudflared：對外通道
                                                        └─ instance/checkin.db：報到紀錄
```

| 項目 | 位置 |
| --- | --- |
| QR Code 指向的固定網址 | https://1syuju.github.io/aicup_check/ |
| QR Code 圖檔 | `checkin_qr_fixed.png`（不在 repo 裡，向負責人索取） |
| 轉址頁 | `docs/index.html`（GitHub Pages：`master` 分支的 `/docs`） |
| 專案資料夾（server） | `~/aicup2025_1` |
| 報到網站 | 通道網址 + `/checkin`，後台為 `/admin` |

## 啟動與關閉

在 server 上執行：

```bash
cd ~/aicup2025_1
./start.sh    # 啟動網站和通道，網址變了會自動更新轉址頁
./stop.sh     # 關閉網站和通道（下次啟動網址會變）
```

`./start.sh` 依序做這些事，重複執行是安全的，已經在跑的不會重開：

1. 啟動報到網站，確認回應 200
2. 啟動 Cloudflare 通道，取得通道網址
3. 網址變了的話，透過 GitHub API 自動更新 `docs/index.html`，並等 GitHub Pages 生效（約 1–3 分鐘）

看到 ✅ 就代表 QR Code 可以用了。

## 第一次設定（只做一次）

1. **下載 cloudflared**

   ```bash
   wget https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -O ~/cloudflared
   chmod +x ~/cloudflared
   ```

2. **建立 GitHub token**：到 https://github.com/settings/personal-access-tokens/new
   - Repository access：**Only select repositories** → `aicup_check`
   - Permissions → Repository permissions → **Contents: Read and write**
   - Expiration：活動結束後幾天

3. **把 token 存在 server 上**（不要貼到任何對話或放進 repo）

   ```bash
   read -s -p "貼上 token 後按 Enter：" T; echo "$T" > ~/.aicup_github_token; unset T; echo
   chmod 600 ~/.aicup_github_token
   wc -c ~/.aicup_github_token          # 約 90–95 才正確
   ```

4. **設定 `.env`**（不在 repo 裡）：`ADMIN_PASSWORD`、`SECRET_KEY` 等

5. **安裝套件**：`pip install -r requirements.txt`

## 狀況排除

| 狀況 | 原因 | 處理 |
| --- | --- | --- |
| 掃碼後顯示 530 | cloudflared 停了 | 執行 `./start.sh` |
| 掃碼後顯示 502 | 報到網站停了 | 執行 `./start.sh` |
| `❌ 自動更新失敗：HTTP 401` | token 錯誤或過期 | 重新產生 token，再存一次 |
| `❌ 自動更新失敗：HTTP 403` | token 沒有寫入權限 | token 設定改成 `aicup_check` + Contents: Read and write |
| `⚠️ 已更新但 Pages 還沒生效` | GitHub Pages 部署較慢 | 過幾分鐘再掃 QR Code |
| 啟動失敗、顯示錯誤訊息 | 看輸出的 log | `tail -20 logs/error.log`、`tail -20 ~/cloudflared.log` |

自動更新失敗時，也可以手動改：在 GitHub 網頁編輯 `docs/index.html`，把 3 處 `https://xxxx.trycloudflare.com` 換成新網址後 Commit。

## 活動當天

- [ ] 活動前一天執行 `./start.sh`，之後**不要執行 `./stop.sh`**，通道不關網址就不會變
- [ ] 當天早上掃一次 QR Code，確認打得開報到頁
- [ ] 後台 `/admin` 確認沒有殘留的測試報到紀錄
- [ ] 備份資料庫：`cp instance/checkin.db backup/checkin_$(date +%m%d_%H%M).db`
- [ ] 報到台準備紙本名單，系統故障時改用人工勾選

## 活動結束後

1. 後台匯出報到名單（`/export`），並備份資料庫
2. `./stop.sh`
3. 刪除 token：`rm ~/.aicup_github_token`，並在 https://github.com/settings/personal-access-tokens 刪除

## 注意事項

- `.env`、`config.env`、`guest_final.xlsx`、`instance/checkin.db` 含密碼和個資，已列在 `.gitignore`，**不要 commit**
- 不要用 `python3 -m http.server`，它會把整個資料夾（含密碼和名單）公開給所有人下載

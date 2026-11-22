#!/usr/bin/env bash
# 用户同步联调测试：真实客户端同步流程 + 本地后端 + 线上库只读核对。
#
# 前置：
#   1. 本地后端已启动：(cd ../fluency-frontend && pnpm run dev --filter=app 2>&1 | tee dev.log)
#   2. 环境变量 ECHO_LOOP_DB_READ_ONLY_URI 为只读库连接串。
#
# 脚本用后端 .env.local 中的 Supabase service role 为专用测试账号签发一次性登录（不发邮件）；
# 账号不存在时先创建（触发器 on_auth_user_created_profile 会写入一行 profiles）。
# 测试只通过同步接口写入该账号的 user_sync_* 与 user_collection_subscriptions 数据；
# 只读核对只查询这些表（按测试账号过滤）和 collections 的 id/status。
#
# 用法：
#   scripts/test_user_sync_backend.sh                  # 全部联调场景
#   scripts/test_user_sync_backend.sh --name "冲突"     # 按名称过滤

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FRONTEND_DIR="${FRONTEND_DIR:-$ROOT_DIR/../fluency-frontend}"
API="${USER_SYNC_E2E_API:-http://localhost:3000}"
EMAIL="${USER_SYNC_E2E_EMAIL:-user-sync-e2e@echo-loop.top}"
: "${ECHO_LOOP_DB_READ_ONLY_URI:?需要只读库连接串 ECHO_LOOP_DB_READ_ONLY_URI}"

status="$(curl -s -o /dev/null -w '%{http_code}' --max-time 120 "$API/api/v1/me/sync/bootstrap" || true)"
if [[ "$status" != "401" ]]; then
  echo "[user_sync_backend] 本地后端不可用或未要求登录：$API 返回 $status" >&2
  exit 1
fi

# 令牌只经由标准输出传给本脚本，不写日志、不出现在命令行参数中。
session="$(python3 - "$FRONTEND_DIR/apps/app/.env.local" "$EMAIL" <<'PY'
import json
import sys
import urllib.error
import urllib.request

env_path, email = sys.argv[1], sys.argv[2]
env = {}
with open(env_path, encoding="utf-8") as handle:
    for line in handle:
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        env[key.strip()] = value.strip().strip('"').strip("'")

base = env["NEXT_PUBLIC_SUPABASE_URL"].rstrip("/") + "/auth/v1"
service = env["SUPABASE_SERVICE_ROLE_KEY"]
anon = env["NEXT_PUBLIC_SUPABASE_ANON_KEY"]


def call(path, body, key, bearer=None):
    request = urllib.request.Request(
        base + path,
        data=json.dumps(body).encode(),
        headers={
            "apikey": key,
            "Authorization": f"Bearer {bearer or key}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b"{}")


status, body = call("/admin/users", {"email": email, "email_confirm": True}, service)
if status not in (200, 201) and body.get("error_code") != "email_exists":
    sys.exit(f"创建测试账号失败 status={status} code={body.get('error_code')}")

status, link = call("/admin/generate_link", {"type": "magiclink", "email": email}, service)
if status != 200:
    sys.exit(f"签发登录失败 status={status} code={link.get('error_code')}")
token_hash = link.get("hashed_token") or link["properties"]["hashed_token"]

status, session = call("/verify", {"type": "magiclink", "token_hash": token_hash}, anon)
if status != 200 or "access_token" not in session:
    sys.exit(f"验证登录失败 status={status} code={session.get('error_code')}")
print(session["user"]["id"], session["access_token"])
PY
)"
read -r USER_ID TOKEN <<<"$session"
echo "[user_sync_backend] 测试账号 $EMAIL userId=$USER_ID api=$API"

USER_SYNC_E2E_API="$API" \
USER_SYNC_E2E_USER_ID="$USER_ID" \
USER_SYNC_E2E_TOKEN="$TOKEN" \
  flutter test --no-pub test/features/user_sync/user_sync_backend_e2e_test.dart "$@"

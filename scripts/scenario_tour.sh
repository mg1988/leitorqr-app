#!/bin/bash
# 场景巡场：逐个把「创建」页的所有内容类型自动填好合法数据并送进工作室，
# 供真机人工验收。用户在手机上依次看，每屏停留 HOLD 秒。
#
# 用法：
#   ./scripts/scenario_tour.sh            # 默认每屏 12 秒
#   HOLD=20 ./scripts/scenario_tour.sh   # 放慢
#
# 每屏都会：预填内容 → 自动点「生成」进工作室 → 存进历史。
# 数据都是按各类型的格式要求填的合法值（能过校验、进得了第二步）。

set -uo pipefail
cd "$(dirname "$0")/.."

DEVICE="${LEITORQR_DEVICE:-00008101-000A08440132001E}"
BUNDLE="com.mg.localicard"
APP=".build/DerivedData-device/Build/Products/Debug-iphoneos/LeitorQR.app"
HOLD="${HOLD:-12}"
OK=0
FAIL=0

# 场景表：名称 | LEITORQR_CREATE_TYPE | LEITORQR_PREFILL_GENERATOR（a|b|c|d，Wi-Fi 的密码占 b）
SCENES=(
  "网站|website|https://leitorqr.app"
  "纯文本|text|扫码试试 ✨ 你好，世界"
  "邮件|email|genweimi@gmail.com"
  "短信（带正文）|sms|+5511999990000|Chegando já!"
  "电话|phone|+5511999990000"
  "Wi-Fi（WPA）|wifi|Cafe Central|cafe2026"
  "Wi-Fi（开放）|wifi|Redação Leitor||"
  "Wi-Fi（隐藏）|wifi|Oculta|segredo|"
  "通讯录|contact|易牧|+55 11 99999-0000|genweimi@gmail.com"
  "位置|location|-23.5505|-46.6333"
  "Instagram|instagram|leitor.qr"
  "TikTok|tiktok|leitor.qr"
  "YouTube|youtube|LeitorQR"
  "Facebook|facebook|leitor.qr"
  "X|x|leitorqr"
  "LinkedIn|linkedin|leitor-qr"
  "Telegram|telegram|leitor.qr"
  "Threads|threads|leitor.qr"
  "小红书|xiaohongshu|leitorqr"
  "WhatsApp|whatsapp|5511999990000"
  "EAN-13 条码|ean13|5901234123457"
  "EAN-8 条码|ean8|96385074"
  "Code128 条码|code128|ABC-123456"
  "Code39 条码|code39|ABC-123"
)

i=0
for scene in "${SCENES[@]}"; do
  i=$((i+1))
  IFS='|' read -r NAME TYPE P1 P2 P3 P4 <<< "$scene"

  PREFILL="$P1"
  [[ -n "$P2" ]] && PREFILL="$P1|$P2"
  [[ -n "$P3" ]] && PREFILL="$P1|$P2|$P3"
  [[ -n "$P4" ]] && PREFILL="$P1|$P2|$P3|$P4"

  ARGS=( -e "{\"LEITORQR_START_TAB\":\"create\",\"LEITORQR_CREATE_TYPE\":\"$TYPE\",\"LEITORQR_PREFILL_GENERATOR\":\"$PREFILL\",\"LEITORQR_AUTOSAVE_HISTORY\":\"1\"}" )

  # 必须真冷启动：DEBUG 环境变量只在进程启动时读，App 还活着的话换了 env 也不会生效。
  # （上一版用 terminate 杀进程，但那个命令要 --pid，传 bundle id 一直是静默失败。）
  printf '▶ %02d/%02d %-14s → %-12s ' "$i" "${#SCENES[@]}" "$NAME" "$TYPE"
  xcrun devicectl device uninstall app --device "$DEVICE" "$BUNDLE" >/dev/null 2>&1
  if xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null 2>&1 \
     && xcrun devicectl device process launch --device "$DEVICE" "${ARGS[@]}" "$BUNDLE" 2>&1 | grep -q "Launched application"; then
    printf '✅\n'
    OK=$((OK+1))
  else
    printf '✗ 启动失败\n'
    FAIL=$((FAIL+1))
  fi
  sleep "$HOLD"
done

echo "巡场结束：成功 ${OK} / 失败 ${FAIL}（共 ${#SCENES[@]} 屏）"
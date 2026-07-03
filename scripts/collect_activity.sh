#!/usr/bin/env bash
# 周报素材采集脚本
#
# 用法:
#   bash collect_activity.sh <起始日期 YYYY-MM-DD> <结束日期 YYYY-MM-DD> <目录1> [目录2 ...]
#   ALL_AUTHORS=1 bash collect_activity.sh ...   # 不按当前 git 用户过滤，查看所有作者的提交
#
# 功能:
#   1. 递归查找每个目录下的 git 仓库（最大深度 4）；
#   2. 输出时间范围内的提交记录（默认按当前 git 用户过滤）；
#   3. 输出每个提交的变更文件统计、当前分支与未提交的本地改动；
#   4. 列出时间范围内修改过的实验 / 日志 / 结果类候选文件（含大小）。
#      注意：只输出清单，不读取任何文件内容；是否阅读、阅读哪些需先与用户确认。
#
# 输出为纯文本原始素材，供撰写周报时提炼使用。

set -o pipefail

if [ "$#" -lt 3 ]; then
    echo "用法: bash $0 <起始日期 YYYY-MM-DD> <结束日期 YYYY-MM-DD> <目录1> [目录2 ...]" >&2
    exit 1
fi

SINCE="$1"
UNTIL="$2"
shift 2

SINCE_TS="${SINCE} 00:00:00"
UNTIL_TS="${UNTIL} 23:59:59"   # git 的 --until 是排他时间点，补到当天末尾以包含结束日当天的提交

echo "======= 周报素材采集：${SINCE} ~ ${UNTIL} ======="

FOUND_REPO=0

for ROOT in "$@"; do
    if [ ! -d "$ROOT" ]; then
        echo ""
        echo "[警告] 目录不存在，已跳过: $ROOT"
        continue
    fi

    while IFS= read -r GITDIR; do
        REPO=$(dirname "$GITDIR")
        FOUND_REPO=1

        echo ""
        echo "==================================================================="
        echo "仓库: $REPO"
        echo "==================================================================="

        AUTHOR=""
        AUTHOR_ARGS=()
        if [ "${ALL_AUTHORS:-0}" != "1" ]; then
            AUTHOR=$(git -C "$REPO" config user.name 2>/dev/null || true)
            if [ -n "$AUTHOR" ]; then
                AUTHOR_ARGS=(--author="$AUTHOR")
            fi
        fi

        echo "--- 当前分支 ---"
        git -C "$REPO" branch --show-current 2>/dev/null || echo "(无法获取)"

        echo ""
        echo "--- 提交记录（${AUTHOR:+作者: ${AUTHOR}；}含所有分支） ---"
        LOG=$(git -C "$REPO" log --all --since="$SINCE_TS" --until="$UNTIL_TS" \
            ${AUTHOR_ARGS[@]+"${AUTHOR_ARGS[@]}"} \
            --date=format:'%Y-%m-%d %H:%M' \
            --pretty=format:'%h | %ad | %an | %s' 2>/dev/null)
        if [ -n "$LOG" ]; then
            echo "$LOG"
        else
            echo "(该时间范围内没有匹配的提交；如需查看所有作者，请加 ALL_AUTHORS=1 重新运行)"
        fi

        echo ""
        echo "--- 各提交的变更文件统计（前 200 行） ---"
        git -C "$REPO" log --all --since="$SINCE_TS" --until="$UNTIL_TS" \
            ${AUTHOR_ARGS[@]+"${AUTHOR_ARGS[@]}"} \
            --stat --pretty=format:'>>> %h %s' 2>/dev/null | head -200

        echo ""
        echo "--- 未提交的本地改动（前 30 条） ---"
        git -C "$REPO" status --short 2>/dev/null | head -30

        echo ""
        echo "--- 时间范围内修改过的候选文件清单（大小 + 路径，前 40 条；仅清单，未读取内容） ---"
        find "$REPO" -type f \
            \( -iname '*.log' -o -iname '*.md' -o -ipath '*log*' -o -ipath '*output*' \
               -o -ipath '*result*' -o -ipath '*experiment*' -o -ipath '*checkpoint*' \
               -o -ipath '*wandb*' -o -ipath '*runs*' \) \
            -newermt "$SINCE_TS" ! -newermt "$UNTIL_TS" 2>/dev/null \
            | grep -v '/\.git/' | head -40 \
            | while IFS= read -r F; do
                printf '%8s  %s\n' "$(du -h "$F" 2>/dev/null | cut -f1)" "$F"
              done

    done < <(find "$ROOT" -maxdepth 4 -name .git \( -type d -o -type f \) 2>/dev/null)
done

if [ "$FOUND_REPO" = "0" ]; then
    echo ""
    echo "[提示] 指定目录下未找到任何 git 仓库。请确认目录是否正确；"
    echo "       也可以直接用 find <目录> -type f -newermt '${SINCE_TS}' ! -newermt '${UNTIL_TS}' 检查期间修改过的文件。"
else
    echo ""
    echo "[说明] 候选文件部分只列出大小与路径，脚本未读取任何文件内容；"
    echo "       是否阅读、阅读哪些文件，请先与用户确认可读范围后再进行。"
fi

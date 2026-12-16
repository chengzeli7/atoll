#!/bin/bash
set -euo pipefail
umask 077
folder="$HOME/.atoll"
file="$folder/todos.json"
mkdir -p "$folder"
tmp=$(mktemp "$folder/todos.json.tmp.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<'JSON'
{"schemaVersion":1,"items":[
  {"id":"review","title":"确认首页交互稿","bucket":"needs_you","source":"设计","status":"待拍板","action":{"type":"url","target":"https://developer.apple.com/design/"}},
  {"id":"ci","title":"回归测试","bucket":"working","source":"CI","progress":0.64},
  {"id":"notes","title":"整理发布说明","bucket":"working","source":"文档","status":"编写中"},
  {"id":"api","title":"同步接口变更","bucket":"waiting","source":"服务端","status":"待联调"},
  {"id":"audio","title":"检查耳机切换","bucket":"waiting","source":"音频","status":"待验证"},
  {"id":"font","title":"复核多语言排版","bucket":"waiting","source":"设计","status":"明天"},
  {"id":"qa","title":"验收外接屏布局","bucket":"waiting","source":"测试","status":"待验证"},
  {"id":"release","title":"准备内测包","bucket":"waiting","source":"发布","status":"排队中"}
]}
JSON
if [[ "${1:-}" == "--force" ]]; then
  mv -f "$tmp" "$file"
else
  ln "$tmp" "$file" || { echo "Existing todos preserved. Use --force to replace." >&2; exit 1; }
fi

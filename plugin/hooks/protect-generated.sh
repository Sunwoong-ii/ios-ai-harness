#!/usr/bin/env bash
# Claude Code에서는 플러그인 훅으로, 다른 환경에서는 scripts/harness/guard로 쓴다.
# 인자가 없으면 PreToolUse JSON을 받는다. 도구 입력을 명령으로 실행하거나 기록하지 않는다.
set -uo pipefail

# 보호 대상이면 이유를 출력한다. 대상 파일의 내용은 읽지 않는다.
check_file() { # read|edit 경로 cwd
  local action="$1" file="$2" cwd="$3" dir generator rel
  [ -n "$file" ] || return 0
  case "$file" in
    /*) ;;
    *) [ -n "$cwd" ] || return 0; file="$cwd/$file" ;;
  esac

  case "${file##*/}" in
    *.p12|*.p8|*.mobileprovision|.env|.env.*)
      echo "서명 파일이나 환경 변수 파일을 읽거나 수정할 수 없습니다."
      return 0 ;;
  esac
  [ "$action" = edit ] || return 0

  dir="$(dirname "$file")"
  while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "." ]; do
    if [ -f "$dir/.harness/project.json" ]; then
      generator="$(jq -r '.generator // empty' "$dir/.harness/project.json" 2>/dev/null)" || return 0
      rel="${file#"$dir"/}"
      case "$generator" in
        tuist|xcodegen)
          case "/$rel" in
            */*.xcodeproj/*|*/*.xcworkspace/*|*/Derived/*)
              echo "자동 생성 파일입니다. manifest(Tuist는 Project.swift·Tuist/, XcodeGen은 project.yml)를 고치세요. scripts/harness의 build·test·verify가 필요할 때 다시 생성합니다."
              return 0 ;;
          esac ;;
      esac
      case "$rel" in
        *.pbxproj) echo "project.pbxproj는 직접 편집하지 않습니다. 필요한 설정 변경을 사용자에게 알리세요." ;;
      esac
      return 0
    fi
    dir="$(dirname "$dir")"
  done
}

# 명령을 직접 실행하지 않고 인자만 본다. 0 허용, 2 거부, 3 사용자 확인.
check_command() {
  local tool="${1##*/}" arg
  shift
  case "$tool" in
    git)
      while [ "${1:-}" = -C ] && [ "$#" -ge 2 ]; do shift 2; done
      case "${1:-}" in
        push|clean|restore|rebase) return 3 ;;
        reset|checkout|branch|commit)
          for arg in "$@"; do
            case "$1:$arg" in
              reset:--hard|checkout:--|checkout:.|branch:-D|commit:--no-verify|commit:-n) return 3 ;;
            esac
          done ;;
      esac ;;
    gh) case "${1:-} ${2:-}" in "pr create"|"pr merge") return 3 ;; esac ;;
    *) return 1 ;;
  esac
  return 0
}

if [ "$#" -gt 0 ]; then
  case "$1" in
    read|edit)
      [ "$#" -eq 2 ] || exit 1
      reason="$(check_file "$1" "$2" "$PWD")"
      if [ -n "$reason" ]; then echo "$reason" >&2; exit 2; fi ;;
    command)
      [ "$#" -gt 1 ] || exit 1
      shift
      check_command "$@"
      case "$?" in
        0) ;;
        3) echo "실행 전에 사용자 승인을 확인하세요." >&2; exit 3 ;;
        *) echo "command는 git과 gh만 검사합니다." >&2; exit 1 ;;
      esac ;;
    -h|--help) echo "사용법: guard read|edit <파일> 또는 guard command git|gh [인자...]" ;;
    *) exit 1 ;;
  esac
  exit 0
fi

command -v jq >/dev/null 2>&1 || exit 0
# apply_patch 한 건에 여러 파일과 이동 전후 경로가 함께 올 수 있다.
# Bash는 직접 지정한 파일만 검사한다. 셸 문법 전체를 해석하지 않는다.
events="$(jq -r '
  (if .cwd == null or .cwd == "" then "-" else .cwd end) as $cwd | (.tool_input // {}) as $input | .tool_name as $name |
  def emit($op): select(type == "string" and length > 0) | [$op, $cwd, .] | @tsv;
  if .tool_name == "apply_patch" then
    ($input.command // $input.patch // "") | split("\n")[] |
    capture("^\\*\\*\\* (?:Add File|Update File|Delete File|Move to):[ ]*(?<file>.+?)\\s*$").file | emit("edit")
  elif .tool_name == "Bash" then
    ($input.command // "") | splits("[;&|\\n]") |
    select(test("^\\s*(\\S*/)?(cat|less|more|head|tail|sed|awk|rg|grep|cp|mv|tee|touch|rm|chmod|plutil|source)\\s|[<>]")) |
    (if test("^\\s*(\\S*/)?(cp|mv|tee|touch|rm|chmod)\\s|\\bsed\\s+-i|>") then "edit" else "read" end) as $op |
    scan("\"[^\"]*\"|\\x27[^\\x27]*\\x27|[^\\s<>]+") | gsub("[\\x27\"]"; "") |
    select(test("(\\.p12|\\.p8|\\.mobileprovision|(^|/)\\.env(\\..*)?|\\.pbxproj)$|(^|/)(Derived|[^/]+\\.(xcworkspace|xcodeproj))/")) |
    emit($op)
  else
    ($input.file_path // $input.notebook_path // empty) | emit(if $name == "Read" then "read" else "edit" end)
  end' 2>/dev/null)" || exit 0
while IFS=$'\t' read -r action cwd file; do
  [ -n "$file" ] || continue
  if [ "$cwd" = - ]; then cwd=""; fi
  reason="$(check_file "$action" "$file" "$cwd")"
  if [ -n "$reason" ]; then
    jq -n --arg reason "$reason" \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
    exit 0
  fi
done <<< "$events"

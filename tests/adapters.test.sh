#!/usr/bin/env bash
# 외부 에이전트와 네트워크 없이 설치와 훅을 확인한다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
install="$here/../scripts/dev-install"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

project() {
  mkdir -p "$1/.harness"
  git -C "$1" init -q
  echo '{"generator":"tuist","app":{"scheme":"Demo"}}' > "$1/.harness/project.json"
}
status() {
  local result=0
  "$@" >/dev/null 2>&1 || result=$?
  echo "$result"
}
p="$work/운동 앱"
project "$p"
"$install" --agent common "$p" >/dev/null
assert_eq "공통 설치는 Claude 플러그인을 켜지 않는다" 0 "$(status test ! -e "$p/.claude/settings.local.json")"
assert_eq "공통 설치는 Codex 설정을 쓰지 않는다" 0 "$(status test ! -e "$p/.codex")"
assert_eq "리뷰 본문을 메타데이터 없이 배포한다" 0 "$(status grep -q '검토 순서' "$p/scripts/harness/ios-reviewer.md")"
assert_eq "리뷰 본문에서 Claude 도구 목록 제외" 1 "$(status grep -q '^tools:' "$p/scripts/harness/ios-reviewer.md")"
assert_eq "알 수 없는 환경은 오류" 2 "$(status "$install" --agent other "$p")"

guard="$p/scripts/harness/guard"
assert_eq "공통 생성 파일" 2 "$(status "$guard" edit "$p/A.xcodeproj/project.pbxproj")"
assert_eq "공통 소스" 0 "$(status "$guard" edit "$p/A.swift")"
assert_eq "공통 비밀 파일" 2 "$(status "$guard" read "$p/.env.prod")"
assert_eq "공통 git -C" 3 "$(status "$guard" command git -C "$p" push origin main)"
assert_eq "공통 git 읽기" 0 "$(status "$guard" command git -C "$p" status)"
assert_eq "지원하지 않는 도구를 허용으로 표시하지 않는다" 1 "$(status "$guard" command cat .env)"
assert_eq "공통 PR" 3 "$(status "$guard" command gh pr merge 1)"
assert_eq "공통 훅 건너뛰기" 3 "$(status "$guard" command git commit -m message --no-verify)"

# Claude 권한 패턴마다 대표 경로와 인자를 하나씩 만들어 공통 검사와 비교한다.
# 권한 규칙에 새 형태가 생기면 명령을 실행하지 않고 이 테스트에서 차이를 알린다.
settings="$here/../template/.claude/settings.json"
while IFS= read -r rule; do
  op=read
  case "$rule" in Edit*) op=edit ;; Read*) ;; *) exit 1 ;; esac
  file="$(printf '%s' "$rule" | sed 's|^[^(]*(\*\*/||; s|)$||; s|\*|sample|g')"
  assert_eq "$rule" 2 "$(status "$guard" "$op" "$p/$file")"
done < <(jq -r '.permissions.deny[]' "$settings")
while IFS= read -r rule; do
  command_line="$(printf '%s' "$rule" | sed 's/^Bash(//; s/)$//; s/\*--no-verify\*/--no-verify/; s/\*/sample/g')"
  read -r -a args <<< "$command_line"
  assert_eq "$rule" 3 "$(status "$guard" command "${args[@]}")"
done < <(jq -r '.permissions.ask[]' "$settings")

mkdir -p "$p/.codex"
echo 'model = "unchanged"' > "$p/.codex/config.toml"
echo '{"hooks":{"Stop":[],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"true"}]}]}}' > "$p/.codex/hooks.json"
"$install" --agent codex "$p" >/dev/null
assert_eq "다시 설치해도 동일" "✓ dev-install · 바뀐 것 없음 · $p" "$("$install" --agent codex "$p" | head -1)"
assert_eq "기존 설정 보존" 'model = "unchanged"' "$(cat "$p/.codex/config.toml")"
assert_eq "기존 훅과 순서 보존" '[[],2,"true"]' "$(jq -c '.hooks | [.Stop, (.PreToolUse|length), .PreToolUse[0].hooks[0].command]' "$p/.codex/hooks.json")"
assert_eq "Codex 전용은 Claude 설정을 만들지 않는다" 0 "$(status test ! -e "$p/.claude/settings.json")"
assert_eq "Codex 리뷰어가 공통 기준을 읽는다" 0 "$(status grep -q scripts/harness/ios-reviewer.md "$p/.codex/agents/ios-reviewer.toml")"
assert_eq "자동 승인 규칙 없음" 1 "$(status grep -q 'allow' "$p/.codex/rules/ios-harness.rules")"

# 설치된 명령을 하위 폴더에서 실행한다. 테스트 입력에 든 명령은 실행하지 않는다.
cmd="$(jq -r '.hooks.PreToolUse[1].hooks[0].command' "$p/.codex/hooks.json")"
mkdir "$p/App"
decision() {
  local result
  result="$(jq -n --arg cwd "$p/App" --arg name "$1" --arg command "$2" \
    '{cwd:$cwd,tool_name:$name,tool_input:{command:$command}}' | (cd "$p/App" && bash -c "$cmd"))"
  if [ -n "$result" ]; then jq -r '.hookSpecificOutput.permissionDecision' <<< "$result"; else echo allow; fi
}
assert_eq "읽을 수 있는 프로젝트 파일" allow "$(decision Bash 'cat Foo.xcodeproj/project.pbxproj')"
assert_eq "쉘에서 pbxproj 편집" deny "$(decision Bash 'sed -i foo Bar.xcodeproj/project.pbxproj')"
assert_eq "패치의 두 번째 파일" deny "$(decision apply_patch $'*** Begin Patch\n*** Add File: Safe.swift\n+x\n*** Delete File: Derived/Info.plist\n*** End Patch')"
assert_eq "이동 대상" deny "$(decision apply_patch $'*** Update File: A.swift\n*** Move to: X.xcworkspace/file')"
assert_eq "절대 경로" deny "$(decision apply_patch "*** Update File: $p/App.xcodeproj/project.pbxproj")"
assert_eq "소스 본문의 가짜 패치 헤더" allow "$(decision apply_patch $'*** Add File: A.swift\n+*** Delete File: Derived/Foo.swift')"
assert_eq "패치로 비밀 파일 수정" deny "$(decision apply_patch '*** Update File: .env')"
assert_eq "셸에서 비밀 파일 직접 읽기" deny "$(decision Bash 'cat "user keys/file.p8"')"
assert_eq "셸에서 생성 파일 쓰기" deny "$(decision Bash 'echo hello > Derived/Info.plist')"
assert_eq "셸에서 일반 파일 읽기" allow "$(decision Bash 'cat Sources/A.swift')"
assert_eq "일반 git 명령" allow "$(decision Bash 'git status --porcelain')"
assert_eq "두 환경 함께 설치" 0 "$(status "$install" --agent all "$p")"
assert_eq "Claude 설정도 생성됨" 0 "$(status test -e "$p/.claude/settings.json")"
assert_eq "Codex 설정 유지" 0 "$(status test -e "$p/.codex/hooks.json")"

q="$work/conflict"
project "$q"
mkdir -p "$q/.codex/agents"
echo 'mine' > "$q/.codex/agents/ios-reviewer.toml"
assert_eq "동명 에이전트가 있으면 중단" 1 "$(status "$install" --agent codex "$q")"
assert_eq "동명 에이전트 보존" mine "$(cat "$q/.codex/agents/ios-reviewer.toml")"
assert_eq "충돌 시 부분 설치 없음" 0 "$(status test ! -f "$q/AGENTS.md")"
r="$work/broken"
project "$r"
mkdir "$r/.codex"
echo 'not json' > "$r/.codex/hooks.json"
assert_eq "깨진 설정을 덮어쓰지 않는다" 0 "$(if "$install" --agent codex "$r" >/dev/null 2>&1; then echo 1; else echo 0; fi)"
assert_eq "깨진 설정 보존" "not json" "$(cat "$r/.codex/hooks.json")"
finish

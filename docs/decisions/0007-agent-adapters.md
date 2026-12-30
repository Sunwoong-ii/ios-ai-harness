# 0007. 에이전트별로 권한과 훅을 등록하고 검사 코드와 리뷰 기준을 공유한다

- 상태는 채택
- 2026-12-30

## 배경

WorkoutRest에서 Codex로 빌드와 UI 확인을 진행했다. 설치된 CLI는 그대로 쓸 수 있었지만 Claude의 권한, 훅, 리뷰어는 자동으로 연결되지 않았다. 에이전트별로 리뷰 기준과 파일 판정을 복제하면 갱신할 때 차이가 생긴다.

## 결정

설치 도구의 기본 동작을 유지한다. Codex나 다른 에이전트가 필요하면 [설치 옵션](../template.md)을 고른다. 한 프로젝트에서 여러 환경을 함께 사용할 수 있다.

| 기능 | Claude Code | Codex | 별도 연동이 없는 환경 |
|---|---|---|---|
| 파일 편집 검사 | 플러그인의 편집 훅 | 프로젝트 PreToolUse 훅 | guard read 또는 edit |
| Git과 GitHub 확인 | settings.json의 ask | 샌드박스 밖 명령에 prefix_rule로 prompt | guard command |
| 리뷰 | ios-harness:ios-reviewer | ios-reviewer | 공통 검토 문서로 직접 검토 |

- 원본은 plugin/hooks/protect-generated.sh와 plugin/agents/ios-reviewer.md다. 설치할 때 첫 파일은 scripts/harness/guard로, 두 번째 파일은 Claude 메타데이터를 뺀 scripts/harness/ios-reviewer.md로 배포한다.
- Codex는 apply_patch의 모든 변경 경로와 이동 대상까지 확인한다. 셸 입력은 실행하지 않고 명시적인 파일 경로를 확인한다. 훅이 읽지 못한 입력은 기존 원칙에 따라 통과시킨다.
- Codex의 PreToolUse에서 ask 결정을 지원하지 않으므로 Git 승인은 전용 규칙으로 처리한다. git -C처럼 인자 위치가 달라지는 경우에는 공통 검사와 사용자 지침도 필요하다. 자동 승인 규칙은 만들지 않는다.
- Codex의 사용자 정의 에이전트는 부모 권한을 상속한다. 리뷰어가 파일을 고치지 않도록 지시하되 읽기 전용 샌드박스가 강제된다고 보장하지 않는다. 위임할 수 없으면 직접 검토했음을 밝힌다.
- 로컬의 신뢰 설정과 전역 설정은 바꾸지 않는다. 훅이 비활성화됐거나 지원되지 않는 환경에서는 에이전트가 CLI 검사를 직접 수행한다. 셸 변수, 임의 스크립트, 간접 경로까지 보호하는 보안 경계는 아니다.

## 검증

설치 반복, 기존 훅 보존, 동명 파일 충돌, 생성 파일과 비밀 파일, 패치 경로, Git 명령을 tests/adapters.test.sh에서 확인한다. Codex CLI에서는 execpolicy check로 명령별 결정을 검사한다. 활성 세션에서의 자동 호출은 신뢰 승인 뒤 별도로 확인한다.

[Codex 훅](https://learn.chatgpt.com/docs/hooks) · [명령 규칙](https://learn.chatgpt.com/docs/agent-configuration/rules) · [서브에이전트](https://learn.chatgpt.com/docs/agent-configuration/subagents)

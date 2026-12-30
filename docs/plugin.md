# 플러그인

`plugin/`은 Claude Code 플러그인 `ios-harness`다. 여러 프로젝트에 공통으로 적용할 훅, 서브에이전트, 스킬을 담는다.
이 저장소 루트의 `.claude-plugin/marketplace.json` 덕분에 저장소 자체가 마켓플레이스(`ios-ai-harness`) 역할을 한다.

[다른 에이전트 설치](template.md)에서는 훅 스크립트와 리뷰 지침 본문만 공통 파일로 배포한다. Claude 전용 도구 목록은 제외한다. Codex의 등록 방식과 한계는 [ADR 0007](decisions/0007-agent-adapters.md)을 참고한다.

## 구성

```
.claude-plugin/marketplace.json     마켓플레이스 정의. 플러그인 위치는 ./plugin
plugin/
├── .claude-plugin/plugin.json      플러그인 정보(이름 ios-harness, 버전)
├── agents/
│   └── ios-reviewer.md             읽기 전용 리뷰 서브에이전트 (ios-harness:ios-reviewer)
├── hooks/
│   ├── hooks.json                  훅 등록: Edit·Write·MultiEdit·NotebookEdit 전에 protect-generated.sh 실행
│   └── protect-generated.sh        생성 파일·pbxproj 편집 차단
└── skills/
    └── ios-ui-check/SKILL.md       앱을 실행해 화면을 확인하는 절차 (ios-harness:ios-ui-check)
```

## 훅: protect-generated.sh

| 프로젝트 생성기 | 막는 파일 | 안내 |
|---|---|---|
| tuist, xcodegen | `*.xcodeproj/` 안, `*.xcworkspace/` 안, `Derived/` 안 | manifest를 고치면 스크립트가 다시 생성한다 |
| 그 외 (xcodeproj 등) | `*.pbxproj` | 직접 고치지 말고 무엇을 바꿔야 하는지 사용자에게 알린다 |

- 파일이 속한 프로젝트는 `.harness/project.json`이 있는 가장 가까운 상위 디렉터리다. 생성기는 그 파일에서 읽는다.
- 생성기 설정을 읽지 못하면 생성 파일 여부를 판단하지 않는다. 서명 파일과 환경 변수 파일은 이름만으로 검사한다.
- Xcode 27의 새 프로젝트 파일 `project.xcproj`는 막지 않는다. 사람이 읽을 수 있는 JSON이라 pbxproj처럼 쉽게 깨지지 않고, git으로 되돌릴 수 있어서다. 대신 규칙(`project-settings.md`)이 고치기 전에 반드시 사용자에게 묻게 한다.
- 왜 훅과 권한 규칙을 나눴는지는 [ADR 0004](decisions/0004-enforcement.md)에 있다.

## 서브에이전트: ios-reviewer

변경을 하네스 규칙에 비춰 검토하는 읽기 전용 리뷰어다(추론적 Validation). 플러그인 안에서는 `ios-harness:ios-reviewer`로 부른다.

- 쓸 수 있는 도구는 Read·Grep·Glob·Bash뿐이다. Bash는 git의 읽기 명령에만 쓰도록 지시한다. 플러그인 서브에이전트에서는 `permissionMode`가 무시되기 때문에 도구 목록으로 제한한다.
- 검토 범위: 기본은 커밋하지 않은 변경이다. 요청하면 브랜치 전체(`git diff <기본 브랜치>...HEAD`)를 본다.
- 검토 순서: 변경 목록 확인 후 민감한 경로를 빼고 diff 확인 → 바뀐 파일을 Read로 열기 → 의심되는 부분 확인 → 출력.
  바뀐 파일을 열면 그 파일에 맞는 `.claude/rules/harness/` 규칙이 자동으로 함께 들어온다. 자동으로 로드되지 않은 경우에는 직접 읽는다.
- 중점 항목: 동시성 격리, 의존 방향, 접근성, 테스트 약화·설정 완화 같은 편법, 과설계
- 출력
  - 발견이 없으면 검토한 파일 수와 열어 본 파일·규칙을 쓴다.
  - 발견이 있으면 `[차단|권장|참고] 경로:줄 — 문제`, 근거, 제안을 세 줄로 쓰고 마지막에 요약 줄을 붙인다.
  - 마지막에 "열어 본 파일·규칙"을 적는다. 검토 순서를 지켰는지 확인하기 위해서다.
- 언제 쓰나: PR을 만들기 전, 또는 사용자가 리뷰를 요청할 때. 프로젝트 AGENTS.md의 관리 블록에 안내가 있다.

## 스킬: ios-ui-check

화면을 바꾼 뒤 앱을 실행해 직접 확인하는 절차다. `scripts/harness/run`과 `scripts/harness/ui`를 쓴다([scripts.md](scripts.md)). 도구를 고른 이유는 [ADR 0005](decisions/0005-ui-observation.md)에 있다.

- 막으려는 실패
  - 빌드와 테스트만 통과하고 화면을 보지 않은 채 완료로 보고한다.
  - 좌표로 눌러서 기기 크기가 바뀌면 깨진다.
  - 접근성 트리 원본(수백 KB)을 통째로 읽는다.
- 절차: verify 통과 → run → `ui tree`로 화면 확인 → 식별자·라벨로 이동 → 문구·상태는 tree, 레이아웃은 `ui shot` → 본 것을 근거로 보고
- 언제 쓰나: 스킬 설명(description)에 맞는 상황이면 Claude Code가 스스로 불러온다. 화면을 바꾼 뒤 완료를 보고하기 전, 사용자가 화면 확인을 요청할 때, UI 버그를 재현할 때다.
- 프로젝트마다 다른 확인 시나리오(예: 가상 주행)는 이 스킬에 넣지 않는다. 프로젝트 스킬로 만든다([scripts.md](scripts.md)의 "프로젝트 시나리오").

## 프로젝트에서 켜기

지금은 개발 중이라 로컬 경로를 마켓플레이스로 쓴다. `scripts/dev-install`가 프로젝트의 `.claude/settings.local.json`에 다음을 넣는다.

```json
{
  "extraKnownMarketplaces": {
    "ios-ai-harness": { "source": { "source": "directory", "path": "<이 저장소의 절대 경로>" } }
  },
  "enabledPlugins": { "ios-harness@ios-ai-harness": true }
}
```

- 로컬 디렉터리 마켓플레이스의 플러그인은 복사하지 않고 그 자리에서 불러온다. 그래서 이 저장소에서 고친 내용이 다음 세션부터 바로 반영된다.
- `settings.local.json`은 커밋하지 않아서 워크트리마다 따로 켜야 한다. 자세한 내용은 [template.md](template.md)의 "플러그인 설정은 워크트리마다 따로다"에 있다.
- 원격(GitHub) 마켓플레이스로 배포하고 템플릿 설정에 넣는 일은 후보 14에서 한다.

## 검증

```bash
claude plugin validate ./plugin   # 플러그인 정보
claude plugin validate .          # 마켓플레이스
bash tests/run.sh                 # 훅 판단 회귀 테스트 포함
```

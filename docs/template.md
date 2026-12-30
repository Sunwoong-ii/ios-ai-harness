# 템플릿

`template/`의 파일이 각 프로젝트의 어디에 설치되고 어떻게 갱신되는지 정리한다.
설치 도구는 단위 9(dev-install), 갱신 도구는 후보 14(init/sync/doctor)에서 만든다.

## 에이전트 선택

~~~bash
scripts/dev-install --agent codex ~/path/to/MyApp
scripts/dev-install --agent common ~/path/to/MyApp
scripts/dev-install --agent all ~/path/to/MyApp
~~~

| 옵션 | 설치 내용 |
|---|---|
| `common` | AGENTS.md, 상황별 규칙, 검사 도구, 리뷰 기준, 빌드와 테스트 스크립트 |
| `claude` 또는 생략 | 공통 파일과 Claude Code 설정 및 로컬 플러그인 |
| `codex` | 공통 파일과 Codex 훅, 명령 승인 규칙 및 리뷰어 |
| `all` | 공통 파일과 두 환경의 설정 |

선택하지 않은 환경의 설정은 삭제하지 않는다. 갱신할 때도 같은 옵션을 사용한다. 공통 규칙 파일은 기존 `.claude/rules/`에 유지한다. 다른 에이전트는 AGENTS.md의 표를 따라 읽는다. AGENTS.md를 자동으로 인식하지 않는 도구에서는 루트 지침으로 연결한다.

### Codex 설치 확인

1. Git 프로젝트의 루트에서 설치한다. 기존 `.codex/hooks.json`에 PreToolUse 항목을 합친다. 기존 훅의 순서를 유지하고 같은 항목은 추가하지 않는다. 하네스가 관리하지 않는 동명 리뷰어나 규칙 파일이 있으면 설치 전에 중단한다.
2. 프로젝트를 신뢰할 수 있는지 직접 확인한다. Codex CLI의 `/hooks` 또는 데스크톱 앱의 Settings → Hooks에서 등록된 명령과 실제 `scripts/harness/guard` 내용을 검토한 후 승인한다. 미승인 훅은 건너뛴다. 명령 규칙과 리뷰어는 새 세션에서 확인한다.
3. 아래 명령의 결과에서 `prompt`를 확인한다. 실제 push는 하지 않는다.

~~~bash
codex execpolicy check --rules .codex/rules/ios-harness.rules -- git push origin main
~~~

명령 규칙은 샌드박스 밖에서 실행할 때 적용된다. 자동으로 막을 수 있는 범위는 [ADR 0007](decisions/0007-agent-adapters.md)에 정리했다.

## 설치 위치

template 안의 경로가 그대로 프로젝트 루트 기준 경로가 된다.

| template 경로 | 성격 | 갱신할 때 |
|---|---|---|
| `AGENTS.md` | 위쪽은 프로젝트 영역, 아래쪽은 하네스 관리 블록 | 관리 블록만 바꾼다 |
| `.codex/hooks.json` | 프로젝트 편집 훅 | PreToolUse 목록에 병합 |
| `.codex/rules/ios-harness.rules` | 명령 승인 요청 | 관리 파일만 갱신 |
| `.codex/agents/ios-reviewer.toml` | 공통 리뷰 문서를 읽는 역할 | 관리 파일만 갱신 |
| `CLAUDE.md` | AGENTS.md를 import하는 연결 파일 | 그대로 둔다 |
| `.claude/rules/harness/*.md` | 하네스가 관리하는 상황별 규칙 | 통째로 바꾼다 |
| `.claude/rules/project/` | 프로젝트 고유 규칙을 두는 자리 (`.gitkeep`만 있음) | 건드리지 않는다 |
| `.claude/settings.json` | 권한 규칙: 시크릿 읽기 deny, pbxproj 편집 deny, 파괴적·외부 공개 git 작업 ask | 프로젝트 설정과 합친다 (단위 9) |
| `scripts/harness/*` | 프로젝트 스크립트(build·test·verify·run·ui, lib.sh) | 통째로 바꾼다 |
| `.harness/.gitignore` | `.harness/`에서 설정 파일만 커밋되게 함 | 통째로 바꾼다 |

`.harness/project.json`은 template에 없다. 설치할 때 하네스 저장소의 `scripts/detect`가 프로젝트를 보고 만들고, 이후에는 `detect --write --force`로만 다시 만든다.

## AGENTS.md의 두 영역

| 영역 | 위치 | 내용 | 누가 고치나 |
|---|---|---|---|
| 프로젝트 영역 | 관리 블록 위 | 앱 소개, 구조, 프로젝트 규칙 | 각 프로젝트. 설치 뒤 채운다 |
| 하네스 관리 블록 | `<!-- harness:begin -->`부터 `<!-- harness:end -->`까지 | 빌드·테스트 명령, 꼭 지킬 규칙, 상황별 규칙 표 | 하네스 저장소. 프로젝트에서 직접 고치지 않는다 |

- 두 영역의 규칙이 다르면 프로젝트 규칙을 따른다. 이 우선순위는 관리 블록 안에 적혀 있다. 그래서 프로젝트는 관리 블록을 고치지 않고도 기본 규칙을 바꿀 수 있다.
- 표시와 안내는 HTML 주석이라 Claude의 컨텍스트에서는 빠진다. 파일을 열어 고칠 때는 보인다.
- 명령 블록에는 프로젝트별 값을 채워 넣지 않는다. 스크립트가 `.harness/project.json`을 직접 읽기 때문에 명령이 모든 프로젝트에서 같다.

## 기본 설치와 Claude Code 설정

```bash
scripts/dev-install <프로젝트 경로>
```

- 위 표대로 파일을 맞추고, `.harness/project.json`이 없으면 detect로 초안을 만든다.
- 하네스 저장소를 로컬 마켓플레이스로 등록하고 플러그인을 켠다(`.claude/settings.local.json`).
- 여러 번 실행해도 결과가 같다. 바뀐 파일과 사람이 직접 할 일을 출력한다.
- **플러그인 설정은 워크트리마다 따로다.**
  - 설치하는 것 중 플러그인 켜기(`.claude/settings.local.json`)만 커밋하지 않는다. 하네스 저장소의 절대 경로가 들어 있어서다.
  - 그래서 다른 워크트리나 새 클론은 main을 받으면 스크립트·지침·권한 규칙은 생기지만, 플러그인(생성 파일 편집 차단 훅, `ios-reviewer`, `ios-ui-check`)은 꺼져 있다. 훅이 빠진 것은 알림이 없다.
  - 새 워크트리를 만들거나 하네스가 들어간 main을 받으면, 그 경로에도 dev-install을 실행한다.
  - dev-install은 같은 저장소의 다른 워크트리 중 하네스는 있는데 플러그인이 꺼진 곳을 직접 할 일로 알린다.
  - 플러그인을 원격 마켓플레이스로 배포해 커밋되는 설정에 넣으면 이 단계가 없어진다(후보 14).
- AXe가 없으면 직접 할 일에 설치 명령을 넣는다. 화면 요소 읽기·탭·입력(`scripts/harness/ui`)에 필요하지만, 시스템에 프로그램을 까는 일이라 설치 도구가 대신하지 않는다.

## 지침 파일이 이미 있는 프로젝트

MotoTrace에 적용하며 정한 방식이다.

1. dev-install을 실행한다. 기존 AGENTS.md는 그대로 두고 끝에 관리 블록을 붙인다. CLAUDE.md가 import 형태가 아니면 손대지 않고 알린다.
2. 기존 지침(CLAUDE.md, AGENTS.md)의 내용을 셋으로 나눈다.
   - 하네스 관리 블록과 겹치는 것(커밋 승인, 파괴적 명령, 검증 보고 등)은 지운다.
   - 특정 파일 종류에만 해당하는 프로젝트 규칙(아키텍처, 테스트 관례)은 `.claude/rules/project/`에 `paths:`를 달아 옮긴다.
   - 나머지 프로젝트 정보(소개, 구조, 작업 흐름)는 AGENTS.md 프로젝트 영역에 쓴다.
3. CLAUDE.md를 `template/CLAUDE.md` 형태(`@AGENTS.md` import)로 바꾼다. 이 단계 전에는 Claude Code가 AGENTS.md를 읽지 않는다.
4. 하네스가 대신하게 된 기존 장치(별도 검증 스크립트, 커밋 훅 등)는 지우고, 그 장치를 설명하던 문서도 고친다.
5. 프로젝트 고유 스크립트가 빌드 결과를 찾는다면 하네스의 DerivedData를 보게 한다. 경로는 `scripts/harness/lib.sh`의 `harness_derived_data_path`로 얻는다. 앱을 설치·실행하는 스크립트라면 `scripts/harness/run`을 쓰게 바꾸는 편이 낫다.

# 카키카키 화면 설계

[Figma의 카키카키 · 화면 설계](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=0-1)에는 두 프레임이 있습니다. 각 SVG는 브라우저에서 열거나 Figma로 가져올 수 있습니다.

| 문서 | Figma | 로컬 원본 |
| --- | --- | --- |
| 일기 작성부터 복습까지 | [스토리보드](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=21-600) | [storyboard.svg](storyboard.svg) |
| 회원, 일기, 학습, 운영 데이터 | [ERD](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=21-994) | [erd.svg](erd.svg) |

스토리보드는 예시 데이터로 홈 → 일기 작성 → 분석 진행 → 피드백 → 추천 표현 → 복습 카드 흐름을 보여 줍니다.

ERD는 2026년 12월 17일 운영 DB의 public 테이블 34개와 외래 키 30개를 기준으로 주요 열을 표시합니다. auth.users는 외부 인증 테이블입니다. 실선은 DB가 강제하는 관계이고 점선은 앱에서 식별자로 연결하는 관계입니다. [무결성과 권한 검증](../database-integrity.md)에서 세부 조건을 확인할 수 있습니다.

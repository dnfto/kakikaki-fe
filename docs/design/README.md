# 카키카키 화면 설계

[Figma의 카키카키 · 화면 설계](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=0-1)에서 [스토리보드 요약](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-1596)과 [ERD](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=21-994)를 볼 수 있습니다. 상세 스토리보드는 8개 보드로 나뉩니다. Figma 레이어 패널에서 각 보드를 펼치면 화면별 프레임과 그 안의 문구, 버튼 등을 따로 편집할 수 있습니다.

| 화면 번호 | 상세 스토리보드 |
| --- | --- |
| 01–06 | [A · 시작과 기록](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-1804) |
| 07–12 | [B · 첨삭과 공유](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-1956) |
| 13–18 | [C · 어휘와 복습](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2108) |
| 19–24 | [D · 학습과 시험](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2262) |
| 25–30 | [E · 계정과 설정](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2412) |
| 31–36 | [F · 문의와 계정 관리](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2571) |
| 37–42 | [G · 관리자 전용](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2723) |
| 43–48 | [H · 운영과 예외](https://www.figma.com/design/NCeb6vHKNZhROQ9dXRk5pf/?node-id=25-2877) |

로컬 [storyboard.svg](storyboard.svg)는 홈부터 복습까지 6단계만 담은 요약본입니다. [erd.svg](erd.svg)는 브라우저에서 열거나 Figma로 가져올 수 있습니다.

ERD는 2026년 12월 17일 운영 DB의 public 테이블 34개와 외래 키 30개를 기준으로 주요 열을 표시합니다. auth.users는 외부 인증 테이블입니다. 실선은 DB가 강제하는 관계이고 점선은 앱에서 식별자로 연결하는 관계입니다. [무결성과 권한 검증](../database-integrity.md)에서 세부 조건을 확인할 수 있습니다.

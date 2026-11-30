# 베스트셀러 기록

교보문고 · 예스24 · 알라딘의 일간 베스트셀러를 매일 저장하고, 웹페이지에서 비교·추이를 봅니다.

- **종합**과 **분야별 (12개)**: 소설, 시·에세이, 인문, 역사, 사회·정치, 과학, 경제경영, 자기계발, 유아, 어린이, 청소년, 초등참고서 — 모두 1~50위
- **집계 기준**: 세 서점 모두 전일 판매 기준 (교보문고 온라인 일간 · 예스24 일별 · 알라딘 어제 베스트). 2026-11-29 기록의 예스24·알라딘은 주간 기준입니다.

매일 KST 10:00에 GitHub Actions가 수집하고 GitHub Pages로 배포합니다.

## 구성
| 파일 | 역할 |
|---|---|
| `collect.ps1` | 수집 → `data/daily/YYYY-MM-DD.json` 저장, `data/index.json`·`data/history.json` 갱신 |
| `categories.json` | 분야 목록과 서점별 분야 코드. 분야를 더하거나 빼려면 여기만 고치면 됩니다 |
| `match-rules.json` | 서점 간 같은 책을 맞출 때 제목에서 지우는 판 표기(특전판, 양장 등) |
| `index.html` | 웹페이지 (분야 선택 / 서점별 / 통합 순위 / 책별 순위 추이) |
| `.github/workflows/collect.yml` | 매일 자동 수집·배포 |

분야 이름은 서점마다 조금씩 다릅니다(예: 교보 「시/에세이」, 예스24·알라딘 「에세이」). 각 칸 위에 서점의 실제 분야 이름이 표시됩니다.

주소 뒤에 `#cat=children` 처럼 붙이면 해당 분야 화면으로 바로 열립니다.

## 수집 방식
- **예스24, 알라딘**: 베스트셀러 페이지 HTML을 읽어 파싱
- **교보문고**: 목록을 자바스크립트로 그리기 때문에 Chrome/Edge를 화면 없이(headless) 띄워 페이지를 연 뒤 파싱

서점이 페이지 디자인을 바꾸면 해당 서점 수집이 실패할 수 있습니다. 이때 Actions 실행이 실패로 표시되고(알림 메일), 나머지는 정상 저장됩니다.

## 직접 실행 (Windows)
```powershell
powershell -ExecutionPolicy Bypass -File .\collect.ps1            # 수집
powershell -ExecutionPolicy Bypass -File .\collect.ps1 -NoCollect # index/history만 다시 만들기
```

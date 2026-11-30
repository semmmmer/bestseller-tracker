# 베스트셀러 기록

교보문고 · 예스24 · 알라딘의 **종합 일간 베스트셀러 1~50위**를 매일 저장하고, 대시보드에서 비교·추이를 봅니다.
추가 설치 없이 Windows 기본 PowerShell + Edge만으로 동작합니다.

## 구성
| 파일 | 역할 |
|---|---|
| `collect.ps1` | 세 서점 순위를 수집해 `data/daily/YYYY-MM-DD.json`으로 저장하고 `data/data.js`를 갱신 |
| `dashboard.html` | 더블클릭으로 여는 대시보드 (서점별 / 통합 순위 / 책별 순위 추이) |
| `지금 수집하기.bat` | 수동으로 한 번 수집 |
| `install-schedule.ps1` | 매일 자동 수집 예약 등록 (기본 오전 10시) |
| `data/collect.log` | 수집 성공/실패 기록 |

## 수집 방식
- **예스24, 알라딘**: 베스트셀러 페이지 HTML을 읽어 파싱
- **교보문고**: 목록을 자바스크립트로 그리기 때문에 Edge를 화면 없이(headless) 띄워 페이지를 연 뒤 결과를 파싱

서점이 페이지 디자인을 바꾸면 해당 서점 수집이 실패할 수 있습니다. 이때 `data/collect.log`에 `FAILED`가 남고, 나머지 서점은 정상 저장됩니다.

## 자동 수집
```powershell
powershell -ExecutionPolicy Bypass -File .\install-schedule.ps1 -Time 10:00
```
PC가 꺼져 있던 날은 다음에 켜졌을 때 실행됩니다. 해제:
```powershell
Unregister-ScheduledTask -TaskName BestsellerCollector -Confirm:$false
```

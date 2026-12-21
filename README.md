# PC 점검 도우미 v4.0

현장에서 고객 PC를 점검하고 정리하는 Windows용 도구입니다. **Windows XP부터 11까지, 32비트와 64비트**에서 동작합니다.

- PC 상태 보고서 (성능, 디스크 건강, 보안, 네트워크, 프린터)
- 속도 개선: 메모리 많이 쓰는 프로그램 종료, 시작 프로그램 정리, 임시 파일 정리
- 프린터: 설치 마법사(IP + 드라이버 + 테스트 인쇄), 네트워크 프린터 찾기(모델·시리얼·매수·토너/잉크 잔량), WSD → 고정 IP 바꾸기, 테스트 페이지 인쇄(결과 확인), 인쇄 문제 자동 진단, 여러 PC에 같은 프린터 설치(설정 저장/불러오기), 설치 기록 카드·소모품 방문 이력, 스캔 폴더 설정, 인쇄 막힘 해결
- 최적화: 빠른 최적화(전원 옵션, USB·네트워크 절전, 시각 효과, SSD TRIM, DNS, 광고·추천, 배달 최적화), 큰 폴더 찾기, 시스템 파일 검사, 업데이트 찌꺼기 정리 — 바꾼 설정은 모두 되돌리기 가능
- 고객: 고객 정보 입력, 고객용 작업 확인서(인쇄 / PDF)
- 복원 지점 만들기

## 1. 인터넷으로 바로 실행 (Windows 7 ~ 11)

고객 PC에서 **PowerShell**을 열고(시작 버튼 → `powershell` 입력) 아래 한 줄을 붙여 넣은 뒤 엔터를 누릅니다.

Windows 10 / 11:

```powershell
irm https://raw.githubusercontent.com/rlatjsdyd02-dot/pc-check-helper/main/run.ps1 | iex
```

Windows 7 / 8 (모든 버전에서 되는 명령):

```powershell
[Net.ServicePointManager]::SecurityProtocol=3072;$w=New-Object Net.WebClient;$w.Encoding=[Text.Encoding]::UTF8;iex $w.DownloadString('https://raw.githubusercontent.com/rlatjsdyd02-dot/pc-check-helper/main/run.ps1')
```

- 관리자 권한 확인 창이 뜨면 **예**를 누릅니다.
- 항상 최신 버전이 실행되고, 끝나면 프로그램 파일은 지워집니다.
- 보고서와 작업 기록은 고객 PC **바탕화면의 `PC점검도우미` 폴더**에 남습니다.
- Windows 7에서 오류가 나면 보안 연결(TLS 1.2) 업데이트가 빠진 PC입니다. USB를 쓰세요.
- **Windows XP는 인터넷 실행이 안 됩니다.** USB를 쓰세요.

## 2. USB로 실행 (모든 버전, 인터넷 없어도 됨)

1. 이 저장소를 받은 PC에서 USB를 꽂고 **`USB만들기.bat`** 을 더블클릭합니다.
   (GitHub의 최신 버전을 USB에 복사합니다. 다시 실행하면 USB가 업데이트됩니다.)
2. USB의 **`드라이버`** 폴더에 자주 쓰는 프린터 제조사 드라이버를 압축 풀어 넣어 둡니다(32비트·64비트 둘 다).
3. 고객 PC에 USB를 꽂고 **`시작.bat`** 을 더블클릭합니다.
4. 보고서와 작업 기록은 **USB의 `보고서`, `기록` 폴더**에 저장됩니다.

PowerShell이 없는 PC(초기 상태의 Windows XP)에서는 자동으로 **기본 모드**(인쇄 막힘 해결, 프린터 목록, 프린터 추가 창, 임시 파일 정리)로 실행됩니다.
XP에 "Windows Management Framework 2.0"(PowerShell 2.0)을 설치하면 전체 기능을 쓸 수 있습니다.

## 주의

- 프로그램을 삭제하는 기능은 없습니다. 프로그램을 끄거나 정리만 합니다.
- 시스템 프로그램과 보안 프로그램(백신, 은행 보안 모듈)은 종료 목록에서 빠집니다.
- 보고서에는 고객 PC 이름, 사용자, IP, 고객 정보가 들어 있습니다. 회사 규정에 맞게 다루세요.
- 자세한 사용법은 [사용법.txt](사용법.txt)를 보세요.

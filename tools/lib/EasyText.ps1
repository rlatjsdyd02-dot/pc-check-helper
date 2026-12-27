# 고객용 쉬운 결과지: 올인원 점검 결과를 전문 용어 없이 바꿔서 보여 줍니다. (PowerShell 2.0 호환)
# 진단 문구를 새로 만들거나 바꾸면 아래 표도 같이 고치세요. 표에 없으면 "담당 기사가 설명해 드립니다"로 나옵니다.

# 한 줄 = 찾을 문구(정규식) | 쉬운 제목 | 뜻 | 할 일 | 누가 (기사 / 고객 / 상의).  위에서부터 처음 맞는 것을 씁니다.
$EasyRules = @(
    # ---- PC
    '재부팅하지 않았습니다', 'PC를 오래 켜 두었습니다', '며칠씩 켜 두면 조금씩 느려질 수 있습니다.', '하던 일을 저장하고 "다시 시작"을 한 번 해 주세요. 일주일에 한 번이면 좋습니다.', '고객',
    '^메모리 사용률', '한꺼번에 켜 둔 프로그램이 많습니다', 'PC가 동시에 일할 수 있는 공간이 거의 찼습니다.', '쓰지 않는 프로그램과 인터넷 창을 닫아 주세요.', '고객',
    '^CPU 사용률', 'PC가 지금 많이 바쁩니다', '어떤 프로그램이 PC를 많이 쓰고 있어 느리게 느껴질 수 있습니다.', '어떤 프로그램 때문인지 확인합니다.', '기사',
    '시작 프로그램', 'PC를 켤 때 같이 켜지는 프로그램이 많습니다', '그래서 PC가 켜지는 데 시간이 더 걸립니다.', '필요 없는 것만 자동으로 켜지지 않게 바꿉니다. 프로그램은 지우지 않습니다.', '기사',
    '임시 파일', '정리할 수 있는 임시 파일이 쌓였습니다', '프로그램이 쓰고 남긴 파일입니다. 문서나 사진이 아닙니다.', '확인받고 정리합니다.', '기사',
    '^(\S+) 드라이브 여유 공간 부족', '저장 공간이 부족합니다 ({1} 드라이브)', '공간이 부족하면 느려지거나 파일이 저장되지 않을 수 있습니다.', '필요 없는 큰 파일을 지우거나 다른 곳으로 옮겨 주세요.', '고객',
    "^디스크 '.*(고장 예측|복구 안 된|상태 이상|상태: )", '저장 장치에 고장 신호가 있습니다', '갑자기 고장 나면 자료를 잃을 수 있습니다.', '중요한 자료를 먼저 다른 곳에 복사하고, 교체를 상의해 주세요.', '상의',
    "^디스크 '.*수명", '저장 장치를 오래 사용했습니다', '쓸 수 있는 수명이 줄어든 상태입니다.', '중요한 자료를 따로 복사해 두고, 교체 시기를 상의해 주세요.', '상의',
    "^디스크 '.*온도", '저장 장치가 뜨겁습니다', '뜨거운 상태가 이어지면 수명이 줄어들 수 있습니다.', 'PC의 바람구멍이 막히지 않았는지 확인해 주세요.', '고객',
    "^디스크 '.*SSD", '저장 장치를 바꾸면 훨씬 빨라집니다', '지금은 속도가 느린 종류의 저장 장치를 쓰고 있습니다.', '빠른 저장 장치(SSD)로 바꿀지 상의해 주세요.', '상의',
    "^디스크 '", '저장 장치를 확인해야 합니다', '저장 장치에서 평소와 다른 점이 보입니다.', '중요한 자료를 복사해 두고 상의해 주세요.', '상의',
    '이상으로 늘리면', 'PC 메모리가 적은 편입니다', '프로그램을 여러 개 켜면 느려질 수 있습니다.', '메모리를 늘릴지 상의해 주세요.', '상의',
    '^배터리', '노트북 배터리가 많이 닳았습니다', '충전기를 빼면 사용 시간이 짧습니다.', '들고 다니며 쓰신다면 배터리 교체를 상의해 주세요.', '상의',
    '블루스크린', '최근에 PC가 파란 화면과 함께 멈춘 적이 있습니다', '한 번이면 일시적일 수 있지만, 자주 생기면 점검이 필요합니다.', 'Windows에 이상이 없는지 검사합니다. 또 생기면 화면을 사진으로 찍어 주세요.', '기사',
    '비정상 종료', '최근에 PC가 갑자기 꺼진 적이 있습니다', '정전이나 전원 버튼을 길게 누른 경우에도 기록됩니다.', '이유 없이 꺼진 적이 있다면 알려 주세요.', '고객',
    '전원 옵션이 절전', 'PC가 전기를 아끼는 설정입니다', '전기는 덜 쓰지만 조금 느릴 수 있습니다.', '보통 속도로 바꿀 수 있습니다.', '기사',
    '지원이 끝났|지원 종료|업데이트 필요$', '사용 중인 Windows의 지원 기간을 확인해야 합니다', '지원이 끝나면 보안 업데이트를 받지 못해 위험해질 수 있습니다.', 'Windows를 새 버전으로 바꿀지, PC를 교체할지 상의해 주세요.', '상의',
    '켜진 백신이 없습니다', '바이러스를 막는 프로그램이 꺼져 있습니다', '악성 프로그램에 감염될 위험이 큽니다.', '백신을 켜도록 도와드립니다.', '기사',
    '^백신이 \d+개', '백신이 여러 개 켜져 있습니다', '서로 부딪혀 PC가 느려질 수 있습니다.', '하나만 쓰도록 어떤 것을 남길지 정해 주세요.', '상의',
    "^백신 '", '백신이 최신 상태가 아닙니다', '새로 나온 바이러스를 막지 못할 수 있습니다.', '백신을 최신 상태로 업데이트합니다.', '기사',
    '^방화벽 꺼짐', '외부 침입을 막는 기능이 꺼져 있습니다', '다른 보안 프로그램이 대신하고 있을 수도 있습니다.', '확인한 뒤 필요하면 켭니다.', '기사',
    '마지막 Windows 업데이트', 'Windows 업데이트를 한 지 오래되었습니다', '업데이트에는 보안 문제를 막는 내용이 들어 있습니다.', '일이 끝난 뒤 Windows 업데이트를 해 주세요.', '고객',
    '재부팅이 필요합니다', '업데이트를 마치려면 다시 시작해야 합니다', '다시 시작해야 업데이트가 끝납니다.', '하던 일을 저장하고 "다시 시작"을 해 주세요.', '고객',
    '정품 인증', 'Windows 정품 확인이 필요합니다', '정품으로 등록된 상태인지 확인되지 않았습니다.', 'Windows를 구입한 내역이 있는지 확인해 주세요.', '고객',
    # ---- 네트워크
    '^IP 충돌: 이 PC', '이 PC와 다른 기기가 같은 주소를 쓴 적이 있습니다', '두 기기의 주소가 겹치면 인터넷이 가끔 끊깁니다.', '어떤 기기와 겹치는지 찾아 주소를 다르게 바꿉니다.', '기사',
    '^IP 충돌: 프린터', '프린터와 다른 기기가 같은 주소를 쓰고 있습니다', '주소가 겹치면 인쇄가 되다 안 되다 합니다.', '프린터에 겹치지 않는 주소를 새로 정합니다.', '기사',
    '꺼져\(사용 안 함\)', '인터넷 연결 장치 하나가 꺼져 있습니다', '일부러 꺼 둔 것이라면 괜찮습니다.', '필요한 장치인지 확인하고 켭니다.', '기사',
    '케이블이 연결되지 않았', '인터넷 선이 빠져 있습니다', '선이 빠졌거나 인터넷 공유기가 꺼져 있을 수 있습니다.', '선 양쪽과 공유기 전원을 확인합니다.', '기사',
    '^연결된 네트워크가 없습니다|기본 게이트웨이가 있는|네트워크에 연결되어 있지 않습니다', 'PC가 인터넷에 연결되어 있지 않습니다', '인터넷과 무선 프린터를 쓸 수 없습니다.', '인터넷 선이나 Wi-Fi를 다시 연결합니다.', '기사',
    '^IP를 받지 못했|게이트웨이\) 주소가 없|^공유기\(.*응답하지 않습니다', 'PC와 인터넷 공유기가 연결되지 않습니다', '공유기가 꺼졌거나 바뀌었을 수 있습니다.', '공유기 상태를 확인하고 다시 연결합니다.', '기사',
    '공유기까지는 되는데', '건물로 들어오는 인터넷이 끊긴 것 같습니다', 'PC와 공유기 사이는 정상이고, 그 바깥쪽 문제로 보입니다.', '공유기를 껐다 켜도 그대로면 인터넷 회사(통신사)에 문의해 주세요.', '고객',
    '사이트 이름을 찾지 못|^DNS를 수동', '인터넷 주소를 찾는 설정에 확인할 점이 있습니다', '인터넷은 연결되어 있어도 사이트가 열리지 않을 수 있습니다.', '설정을 확인하고 필요하면 고칩니다.', '기사',
    '웹 접속 확인이 안 됩니다|프록시', '인터넷이 거쳐 가는 설정에 확인할 점이 있습니다', '회사에서 정한 설정이면 괜찮고, 아니면 사이트가 열리지 않는 원인이 됩니다.', '회사에서 정한 설정인지 알려 주세요.', '상의',
    '^hosts 파일', '몇몇 인터넷 주소가 이 PC에 따로 등록되어 있습니다', '업무 프로그램이 등록한 것이면 정상입니다.', '특정 사이트만 열리지 않을 때 확인하면 됩니다.', '기사',
    '^Wi-Fi 신호가 약|PC 쪽 신호가 약', 'PC의 Wi-Fi 신호가 약합니다', '인터넷이 느리거나 인쇄가 가끔 끊길 수 있습니다.', 'PC를 공유기와 가까이 두거나 선으로 연결하면 좋아집니다.', '상의',
    # ---- 프린터
    '스풀러', '인쇄 기능이 멈춰 있습니다', '지금은 어떤 프린터로도 인쇄가 되지 않습니다.', '인쇄 기능을 다시 켭니다.', '기사',
    '^스풀 폴더', '예전에 인쇄하다 남은 파일이 있습니다', '새 인쇄를 막는 원인이 될 수 있습니다.', '확인받고 정리합니다.', '기사',
    '기본 프린터를 자동으로 바꾸는', 'Windows가 주로 쓰는 프린터를 자동으로 바꿉니다', '가끔 엉뚱한 프린터로 인쇄될 수 있습니다.', '정해 둔 프린터로만 인쇄되게 바꿀 수 있습니다.', '기사',
    '^문제 있는 프린터/USB 장치|프린터/USB 관련', 'PC가 연결된 장치를 제대로 알아보지 못합니다', '프린터나 USB 장치가 작동하지 않을 수 있습니다.', '장치에 맞는 프로그램을 다시 설치합니다.', '기사',
    '소모품: .*(Drum|드럼|Imaging|이미징)', '프린터 드럼을 바꿀 때가 되어 갑니다', '인쇄물에 줄이 생기거나 흐려질 수 있습니다.', '교체할 부품을 미리 준비해 주세요.', '상의',
    '소모품: .*(Waste|폐)', '프린터의 폐토너(폐잉크) 통이 거의 찼습니다', '가득 차면 인쇄가 멈출 수 있습니다.', '통을 비우거나 교체해야 합니다.', '상의',
    '소모품: .*(Ink Tank|잉크 ?탱크)', '프린터가 잉크 부족이라고 표시합니다{잉크}', '잉크를 부어 쓰는 프린터는 표시와 실제 양이 다를 수 있습니다.', '프린터 앞쪽 잉크통의 눈금을 보고, 아래쪽 선보다 적으면 채워 주세요.', '고객',
    '소모품: ', '프린터 소모품이 얼마 남지 않았습니다{잉크}', '곧 인쇄가 흐려지거나 멈출 수 있습니다.', '새 잉크나 토너를 미리 준비해 주세요.', '고객',
    '알린 문제: (용지 부족|용지 없음)', '프린터에 종이가 없거나 부족합니다', '종이를 넣으면 다시 인쇄됩니다.', '종이를 채워 주세요.', '고객',
    '알린 문제: 토너/잉크', '프린터의 잉크나 토너가 부족합니다', '인쇄가 흐려지거나 멈출 수 있습니다.', '새 잉크나 토너로 바꾸거나 채워 주세요.', '고객',
    '알린 문제: 덮개 열림', '프린터 덮개가 열려 있습니다', '덮개를 닫아야 인쇄됩니다.', '덮개를 끝까지 닫아 주세요.', '고객',
    '알린 문제: 용지 걸림', '프린터에 종이가 걸렸습니다', '걸린 종이를 빼야 다시 인쇄됩니다.', '걸린 종이를 빼고, 빼는 방법도 알려 드립니다.', '기사',
    '알린 문제: 출력함', '인쇄된 종이가 가득 쌓였습니다', '종이를 치우면 다시 인쇄됩니다.', '나온 종이를 꺼내 주세요.', '고객',
    '서비스\(점검\)|작동 불가|오류/중지|"경고" 상태', '프린터가 확인이 필요하다고 알립니다', '프린터 화면이나 표시등에 이유가 나와 있을 수 있습니다.', '프린터 화면을 보고 원인을 찾습니다.', '기사',
    '오프라인|일시 중지|상태: 중지됨', '프린터가 쉬고 있는 상태로 되어 있습니다', '인쇄를 눌러도 종이가 나오지 않습니다.', '프린터를 다시 쓸 수 있는 상태로 바꿉니다.', '기사',
    '인쇄 포트.*닫혀|기종이 달라 보입니다', 'PC가 다른 기기를 프린터로 잘못 알고 있을 수 있습니다', '프린터의 주소가 바뀌면 생기는 일입니다.', '프린터를 다시 찾아 연결합니다.', '기사',
    '서로 다른 네트워크|가는 네트워크가 없습니다', 'PC와 프린터가 서로 다른 인터넷에 연결되어 있습니다', '같은 공유기에 연결되어야 인쇄할 수 있습니다.', '같은 Wi-Fi에 연결합니다. 손님용 Wi-Fi로는 인쇄가 되지 않습니다.', '기사',
    '공유한 PC\(.*응답하지', '프린터가 연결된 다른 PC가 꺼져 있는 것 같습니다', '그 PC가 켜져 있어야 이 PC에서도 인쇄됩니다.', '프린터가 연결된 PC를 켜 주세요.', '고객',
    'USB로 연결된 프린터가 감지되지', '프린터 USB 선이 빠졌거나 프린터가 꺼져 있습니다', 'PC가 프린터를 찾지 못합니다.', '선과 전원을 확인하고 다시 연결합니다.', '기사',
    '이 프린터인지 확실하지', 'USB로 연결된 프린터를 한 번 더 확인해야 합니다', '연결된 프린터가 설정과 같은 것인지 확실하지 않습니다.', '시험 인쇄로 확인합니다.', '기사',
    '응답하지 않습니다', 'PC가 프린터를 찾지 못합니다', '프린터가 꺼졌거나 연결이 끊겼을 수 있습니다.', '프린터 전원을 확인하고 다시 연결합니다.', '기사',
    '^프린터 응답: .*공유기 응답도', '인터넷 공유기와의 연결이 불안정합니다', '인터넷이 느리거나 인쇄가 가끔 끊길 수 있습니다.', '공유기와 PC 위치를 먼저 확인합니다.', '기사',
    '^프린터 응답: |^프린터 연결: Wi-Fi', '프린터의 Wi-Fi 연결이 약합니다', '인쇄가 늦게 나오거나 가끔 끊길 수 있습니다.', '프린터를 공유기와 가까운 곳으로 옮기는 것이 좋습니다.', '상의',
    'Wi-Fi Direct', 'PC가 공유기 없이 프린터에 바로 연결되어 있습니다', '인터넷이 안 되거나 자주 끊길 수 있습니다.', '공유기를 거쳐 연결하도록 바꿉니다.', '기사',
    "네트워크 2곳.*Wi-Fi '(.+)' 쪽", "프린터를 쓰려면 Wi-Fi '{1}' 연결이 필요합니다", '이 Wi-Fi를 끄거나 다른 것으로 바꾸면 인쇄가 되지 않습니다.', '지금 상태 그대로 쓰시면 됩니다. 이 Wi-Fi는 끄지 마세요.', '고객',
    '네트워크 2곳', '이 PC는 인터넷에 두 가지로 연결되어 있습니다', '그중 하나는 프린터를 쓰는 데 필요합니다.', '지금 연결을 끄거나 바꾸지 말고 그대로 써 주세요.', '고객',
    'WSD', '프린터 연결이 가끔 끊길 수 있는 방식입니다', '지금 잘 인쇄된다면 급하지 않습니다.', '자주 끊기면 더 안정적인 방식으로 바꿔 드립니다.', '기사',
    '범용.*드라이버|드라이버로 바꾸면', '프린터가 기본 기능 위주로 연결되어 있습니다', '인쇄는 되지만 일부 기능을 쓰지 못할 수 있습니다.', '제조사 전용 프로그램으로 바꾸면 더 좋습니다.', '기사',
    '오래된 프린터 드라이버|드라이버 업데이트', '프린터를 움직이는 프로그램이 오래되었습니다', '지금 잘 인쇄된다면 급하지 않습니다.', '새 버전이 있는지 확인합니다.', '기사',
    '막힌 문서', '인쇄되지 못하고 멈춘 문서가 있습니다', '이 문서 때문에 다음 인쇄도 나오지 않을 수 있습니다.', '필요 없는 문서인지 여쭤본 뒤 취소합니다.', '기사',
    '대기 중인 문서', '인쇄를 기다리는 문서가 있습니다', '지금 인쇄 중이라면 정상입니다.', '잠시 뒤에도 그대로면 확인합니다.', '기사',
    '^가상 프린터입니다|\(가상 프린터\)', '종이 대신 파일로 저장되는 프린터가 선택되어 있습니다', '인쇄를 누르면 종이가 나오지 않고 저장 창이 뜹니다.', '실제 프린터를 주로 쓰는 프린터로 정합니다.', '기사',
    '^기본 프린터가', '주로 쓰는 프린터가 정해지지 않았거나 다른 프린터입니다', '인쇄가 원하지 않는 프린터로 갈 수 있습니다.', '주로 쓰실 프린터를 정해 드립니다.', '기사',
    '설치된 프린터가 없습니다', '이 PC에 연결된 프린터가 없습니다', '프린터를 연결해야 인쇄할 수 있습니다.', '사용할 프린터를 연결합니다.', '기사',
    # ---- 확인 못 한 것
    '끝내지 못했습니다|관리자 권한 없이|정보를 읽지 못', '일부 항목을 확인하지 못했습니다', '점검이 끝까지 되지 않은 부분이 있습니다.', '담당 기사가 직접 확인합니다.', '기사'
)
$EasyGood = @(
    '^인터넷 연결됨', '인터넷이 잘 연결됩니다',
    '^Wi-Fi 신호 ', 'PC의 Wi-Fi 신호가 괜찮습니다',
    '스풀러: 실행 중', 'PC의 인쇄 기능이 정상으로 켜져 있습니다',
    '^네트워크 연결: |^프린터 응답함|^USB 연결 감지|^프린터 응답: .*안정적', 'PC와 프린터가 잘 연결되어 있습니다',
    '^대기열: 비어', '막혀 있는 인쇄 문서가 없습니다',
    '^성능·디스크·보안에서 문제', 'PC 속도와 저장 공간, 보안에서 문제를 찾지 못했습니다'
)
$EasyLevel = @{ bad = '확인이 필요해요'; warn = '알아 두세요'; ok = '좋아요' }
$EasyArea = @{ 'PC' = '컴퓨터'; '네트워크' = '인터넷'; '프린터' = '프린터' }
$EasyWho = @{ '기사' = '저희가 도와드려요'; '고객' = '고객님께 부탁드려요'; '상의' = '같이 정할 일' }
$InkNames = @('Black|검정|블랙', '검정', 'Cyan|파랑|시안', '파랑', 'Magenta|빨강|마젠타', '빨강', 'Yellow|노랑|옐로', '노랑')

# 진단 항목 하나 → 쉬운 설명 (Known = 표에 있는 문구인지)
function Get-EasyText($x) {
    $t = [string]$x.Text; $who = ''
    $m = [regex]::Match($t, '^\[(.+?)\] ')
    if ($m.Success) {
        $t = $t.Substring($m.Length)
        if ($x.Area -eq '프린터' -and $m.Groups[1].Value -ne '프린터') { $who = $m.Groups[1].Value }
    }
    for ($i = 0; $i -lt $EasyRules.Count; $i += 5) {
        $m = [regex]::Match($t, $EasyRules[$i])
        if (-not $m.Success) { continue }
        $title = $EasyRules[$i + 1]; $ink = ''
        if ($title.Contains('{1}')) { $title = $title.Replace('{1}', $m.Groups[1].Value) }
        if ($title.Contains('{잉크}')) {
            $title = $title.Replace('{잉크}', '')
            for ($k = 0; $k -lt $InkNames.Count; $k += 2) { if ($t -match $InkNames[$k]) { $ink = $InkNames[$k + 1]; break } }
        }
        return (New-Obj @{ Area = $x.Area; Level = $x.Level; Title = $title; Why = $EasyRules[$i + 2]; Todo = $EasyRules[$i + 3]; Who = $EasyRules[$i + 4]; Printer = $who; Ink = $ink; Known = $true })
    }
    New-Obj @{ Area = $x.Area; Level = $x.Level; Title = '확인이 필요한 항목이 있습니다'; Why = '내용은 담당 기사가 설명해 드립니다.'; Todo = '담당 기사가 확인합니다.'; Who = '기사'; Printer = $who; Ink = ''; Known = $false }
}

# 같은 설명은 하나로 합칩니다 (잉크 색, 프린터 이름은 모아서 표시). 급한 것부터.
function Get-EasyItems($findings) {
    $rows = New-Object System.Collections.ArrayList; $byKey = @{}
    foreach ($lv in 'bad', 'warn') {
        foreach ($x in @($findings | Where-Object { $_.Level -eq $lv })) {
            $e = Get-EasyText $x
            $key = $e.Area + '|' + $e.Title
            if ($byKey.ContainsKey($key)) { $o = $byKey[$key] }
            else {
                $o = New-Obj @{ Area = $e.Area; Level = $e.Level; Title = $e.Title; Why = $e.Why; Todo = $e.Todo; Who = $e.Who; Printers = (New-Object System.Collections.ArrayList); Inks = (New-Object System.Collections.ArrayList) }
                $byKey[$key] = $o; [void]$rows.Add($o)
            }
            if ($e.Printer -and -not $o.Printers.Contains($e.Printer)) { [void]$o.Printers.Add($e.Printer) }
            if ($e.Ink -and -not $o.Inks.Contains($e.Ink)) { [void]$o.Inks.Add($e.Ink) }
        }
    }
    return @($rows)
}

function Get-EasyGoodItems($findings) {
    $out = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $EasyGood.Count; $i += 2) {
        foreach ($x in @($findings | Where-Object { $_.Level -eq 'ok' })) {
            $t = ([string]$x.Text) -replace '^\[.+?\] ', ''
            if ($t -match $EasyGood[$i]) {
                # 프린터에 문제가 있는데 "잘 연결되어 있습니다"라고 하지 않도록
                if ($EasyGood[$i + 1] -like 'PC와 프린터가*' -and @($findings | Where-Object { $_.Area -eq '프린터' -and ($_.Level -eq 'bad' -or $_.Text -match '\] 프린터 응답: ') -and $_.Level -ne 'ok' }).Count) { break }
                [void]$out.Add($EasyGood[$i + 1]); break
            }
        }
    }
    return @($out)
}

# $fixed = 재점검에서 해결이 확인된 항목, $stale = 고친 뒤 다시 점검하지 않음
function Save-EasyReport($res, $fixed, [bool]$stale) {
    $c = Get-CustomerInfo
    $items = @(Get-EasyItems $res.Findings)
    $left = @($items | ForEach-Object { $_.Area + '|' + $_.Title })
    $done = @(Get-EasyItems $fixed | Where-Object { -not ($left -contains ($_.Area + '|' + $_.Title)) })
    $good = @(Get-EasyGoodItems $res.Findings)
    $bad = @($items | Where-Object { $_.Level -eq 'bad' }).Count
    $head = if ($bad) { "확인이 필요한 것이 ${bad}가지 있습니다" } elseif ($items.Count) { '급한 문제는 없습니다' } else { '모두 좋습니다' }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<p class='head'>$head</p><div class='cards'>")
    foreach ($a in $AreaNames) {
        $lv = (Get-AreaStatus $res.Findings $a).Level
        [void]$sb.Append("<div class='card $lv'><div class='nm'>$($EasyArea[$a])</div><div class='st'>$($EasyLevel[$lv])</div></div>")
    }
    [void]$sb.Append('</div>')
    if ($stale) { [void]$sb.Append("<p class='note2'>점검한 뒤 몇 가지를 고쳤습니다. 아래는 고치기 전에 점검한 내용입니다.</p>") }
    if ($done.Count) {
        [void]$sb.Append('<h2>오늘 해결했습니다</h2><ul class="good">')
        foreach ($x in $done) { [void]$sb.Append("<li><s>$(Enc $x.Title)</s> <b>해결</b></li>") }
        [void]$sb.Append('</ul>')
    }
    foreach ($lv in 'bad', 'warn') {
        $list = @($items | Where-Object { $_.Level -eq $lv })
        if (-not $list.Count) { continue }
        [void]$sb.Append("<h2>$($EasyLevel[$lv])</h2>")
        foreach ($x in $list) {
            $ink = if ($x.Inks.Count) { " ($($x.Inks -join ', '))" } else { '' }
            $pn = if ($x.Printers.Count) { "<div class='pn'>$(Enc ($x.Printers -join ', '))</div>" } else { '' }
            [void]$sb.Append("<div class='item $lv'><div class='t'><span class='tag'>$($EasyArea[$x.Area])</span>$(Enc ($x.Title + $ink))</div>$pn<div>$(Enc $x.Why)</div><div class='todo'><b>$($EasyWho[$x.Who])</b> $(Enc $x.Todo)</div></div>")
        }
    }
    if ($good.Count) { [void]$sb.Append("<h2>$($EasyLevel['ok'])</h2><ul class='good'>" + ((@($good | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ul>') }
    $co = if ($c -and $c.Company) { "$(Enc $c.Company) · " } else { '' }
    $tech = if ($c -and $c.Tech) { " · 담당 기사 $(Enc $c.Tech)" } else { '' }
    $css = " body{max-width:760px;font-size:17px;line-height:1.6} .btn{padding:8px 16px;font-size:14px} .head{font-size:26px;font-weight:bold;margin:18px 0} h2{font-size:21px;margin-top:30px}" +
        " .cards{overflow:hidden} .card{float:left;width:29%;margin-right:2%;padding:14px 1%;text-align:center;border-top:6px solid #2a2;background:#e6f6e6} .card.bad{border-color:#d33;background:#fde2e2} .card.warn{border-color:#e0a000;background:#fff4d6}" +
        " .nm{font-size:17px} .st{font-size:20px;font-weight:bold} .item{border-left:6px solid #e0a000;background:#fafafa;padding:12px 16px;margin:12px 0;page-break-inside:avoid} .item.bad{border-color:#d33}" +
        " .t{font-size:19px;font-weight:bold} .tag{font-size:13px;font-weight:normal;background:#555;color:#fff;padding:2px 8px;margin-right:8px} .pn{color:#666;font-size:14px} .todo{margin-top:6px} .todo b{color:#1a5fb4;margin-right:4px}" +
        " .good{list-style:none;padding:0} .good li{border-left:6px solid #2a2;background:#f3faf3;padding:8px 16px;margin:6px 0} .note2{background:#eef4ff;padding:10px 14px}"
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>점검 결과 안내</title><style>$(Get-ReportCss)$css</style></head><body>" +
        "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div>$(Get-CompanyHeader)<h1>점검 결과 안내</h1><div class='meta'>$co$($res.Time.ToString('yyyy년 M월 d일 HH:mm'))$tech</div>" + $sb.ToString() +
        "<p class='meta'>궁금한 점은 담당 기사에게 편하게 물어보세요.</p></body></html>"
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir ('고객결과지_{0}_{1}.html' -f (Get-Date).ToString('yyyyMMdd_HHmmss'), (ConvertTo-SafeFileName $env:COMPUTERNAME))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    return $path
}

# 6-5: 이번 방문에서 만든 마지막 고객용 결과지 열기
function Open-EasyReport {
    $list = Get-VisitPath '문서목록'; $path = ''
    if (Test-Path -LiteralPath $list) {
        foreach ($n in @(Get-Content -LiteralPath $list -Encoding UTF8 | Where-Object { $_ -like '고객결과지_*' })) {
            $p = Join-Path $ReportDir $n
            if (Test-Path -LiteralPath $p) { $path = $p }
        }
    }
    if (-not $path) {
        Write-Host ' 이번 방문에서 만든 고객용 결과지가 없습니다. 올인원 점검을 하면 자동으로 만들어집니다.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host ' 지금 올인원 점검을 할까요? (Y/N)')) { Invoke-AllInOne }
        return
    }
    Write-Host " 고객용 결과지: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}

# ---------------------------------------------------------------- 작업 확인서(6-2)용
# 작업 기록 → 쉬운 문장. 빈 문장 = 바로 옆에 같은 작업이 따로 기록되므로 뺌.
# 서명받는 문서라서, 표에 없는 기록은 숨기지 않고 원래 문구 그대로 보여 줍니다.
$EasyWork = @(
    '조치: 인쇄 막힘 해결', '',
    '조치: 네트워크에서|조치: IP\(.*연결로 바꾸기', '프린터를 다시 찾아 연결했습니다',
    '조치: 이 네트워크 어댑터 켜기', '꺼져 있던 인터넷 연결 장치를 켰습니다',
    '조치: IP 다시 받기', '인터넷 연결을 새로 받아 왔습니다',
    '조치: 네트워크 설정 초기화', '인터넷 연결 설정을 처음 상태로 되돌렸습니다 (PC를 다시 시작해야 적용됩니다)',
    'DNS 캐시 비우기', '인터넷 주소를 찾는 임시 기록을 비웠습니다',
    '조치: 프록시 끄기', '인터넷이 다른 곳을 거쳐 가던 설정을 껐습니다',
    '조치: 스풀러 시작', '멈춰 있던 인쇄 기능을 다시 켰습니다',
    '조치: 자동 변경 끄기', '주로 쓰는 프린터가 저절로 바뀌지 않게 했습니다',
    '조치: 오프라인 사용 끄기|조치: 인쇄 다시 시작|^프린터 오프라인 사용 해제', '쉬고 있던 프린터를 다시 쓸 수 있게 했습니다',
    '조치: 이 프린터의 대기 문서 취소', '인쇄되지 못하고 멈춘 문서를 취소했습니다',
    "조치: '(.+)'을\(를\) 기본 프린터로|^기본 프린터 지정: (.+)$", '주로 쓰는 프린터로 정했습니다: {1}',
    '^올인원 점검', '컴퓨터, 인터넷, 프린터를 한꺼번에 점검했습니다',
    '^올인원 재점검: 해결 (\d+), 남은 것 (\d+)', '고친 뒤 다시 점검했습니다 (해결 {1}, 남은 것 {2})',
    '^IP 충돌 확인: .* - 충돌$', '두 기기가 같은 주소를 쓰고 있는 것을 찾았습니다',
    '^IP 충돌 확인', '프린터가 쓰는 주소가 다른 기기와 겹치지 않는지 확인했습니다',
    '^빈 IP 찾기', '프린터에 쓸 수 있는 빈 주소를 찾아봤습니다',
    '^네트워크 진단: ', '인터넷 연결을 점검했습니다',
    '^인쇄 문제 진단: (.+) - 문제|^Wi-Fi 프린터 점검: (.+) \([^()]*\) - 문제', '프린터를 점검했습니다: {1}',
    '^설치 마무리 점검: (.+) \(확인', '프린터 설치 뒤 마무리 점검을 했습니다: {1}',
    '^최적화: 전원 옵션', 'PC가 제 속도를 내도록 전원 설정을 바꿨습니다',
    '^최적화: USB 절전 끄기', 'USB 장치가 쓰는 중에 끊기지 않도록 설정했습니다',
    '^최적화: 네트워크 카드 절전 끄기', '인터넷 연결이 쉬다가 끊기지 않도록 설정했습니다',
    '^최적화: 시각 효과', '화면의 움직임 효과를 줄여 가볍게 했습니다',
    '^최적화: SSD', '저장 장치가 제 속도를 내도록 관리했습니다',
    '^최적화: 하드디스크 조각 모음', '저장 장치에 흩어진 파일을 정돈했습니다',
    '^최적화: Windows 광고', 'Windows 광고와 추천 알림을 껐습니다',
    '^최적화: 배달 최적화', 'Windows 업데이트 파일을 다른 PC와 주고받지 않게 했습니다',
    '^최적화 되돌리기', '바꿨던 PC 설정을 원래대로 되돌렸습니다',
    '^시스템 파일 검사: 손상된 시스템 파일이 없습니다', 'Windows에 손상된 파일이 없는지 검사했습니다 (이상 없음)',
    '^시스템 파일 검사: 손상된 파일 (\d+)개를 고쳤', 'Windows의 손상된 파일을 고쳤습니다 ({1}개)',
    '^시스템 파일 검사: 고칠 수 없는', 'Windows를 검사했고, 고칠 수 없는 손상된 파일이 있었습니다 (추가 점검 필요)',
    '^시스템 파일 검사', 'Windows에 손상된 파일이 없는지 검사했습니다 (결과는 읽지 못함)',
    '^Windows 업데이트 찌꺼기 정리: (.+) 확보', '업데이트하고 남은 파일을 정리했습니다 ({1})',
    '^큰 폴더·파일 찾기', '저장 공간을 많이 쓰는 폴더를 찾아봤습니다 (지운 파일 없음)',
    '^프로그램 종료: (.+) / 메모리', '실행 중이던 프로그램을 닫았습니다: {1} (삭제하지 않음)',
    '^시작 프로그램 끔 : (.+) \([^()]*\)$', 'PC를 켤 때 저절로 켜지지 않게 했습니다: {1}',
    '^시작 프로그램 켬 : (.+) \([^()]*\)$', 'PC를 켤 때 저절로 켜지게 했습니다: {1}',
    '^임시 파일 정리: (.+)$', '임시 파일을 정리했습니다: {1}',
    '^스풀러 시작 유형', '인쇄 기능이 PC를 켤 때 자동으로 켜지게 했습니다',
    '^인쇄 막힘 해결: .*대기 파일 (\d+)개 삭제', '막혀 있던 인쇄를 풀었습니다 (기다리던 인쇄 파일 {1}개 삭제)',
    '^네트워크 프린터 찾기: (\d+)대', '사용할 수 있는 프린터를 찾아봤습니다 ({1}대)',
    '^드라이버 설치: ', '프린터를 움직이는 프로그램을 설치했습니다',
    "^프린터 설치(?:\(저장된 설정 '.*'\))?: (.+?) / |^USB 프린터 설치: (.+?) / ", '프린터를 설치했습니다: {1}',
    '^테스트 페이지 인쇄: (.+) - 문제 \((.+)\)$', '시험 인쇄를 했지만 문제가 있었습니다: {1}',
    '^테스트 페이지 인쇄: (.+) - (대기열에 남음|보냄)', '시험 인쇄를 보냈지만 나왔는지 확인하지 못했습니다: {1}',
    '^테스트 페이지 인쇄: (.+)$', '시험 인쇄를 보냈습니다: {1}',
    '^프린터 포트 변경: ', '프린터를 다시 찾아 연결했습니다',
    '^프린터 교체: (.+) → (.+)$', '프린터를 새것으로 바꾸고 쓰던 설정을 맞췄습니다: {1} → {2}',
    '^프린터 포트 되돌림: (.+) → ', '프린터 연결을 원래대로 되돌렸습니다: {1}',
    '^설치 기록 카드: (.+)$', '프린터 설치 내용을 기록했습니다: {1}',
    '^프린터 설정 저장: ', '다음에 쓸 수 있게 프린터 설정을 저장했습니다',
    '^소모품·매수 이력 확인: (.+) \([^()]*\)$', '프린터의 잉크·토너 양과 인쇄 매수를 확인했습니다: {1}',
    '^프린터 웹 관리 페이지', '프린터의 설정 화면을 열어 확인했습니다',
    '^프린터 공유: (.+?) → ', '다른 PC에서도 이 프린터를 쓸 수 있게 했습니다: {1}',
    '^프린터 공유 끔: (.+)$', '다른 PC에서 이 프린터를 쓰지 못하게 했습니다: {1}',
    '^공유 프린터 연결: (.+)$', '다른 PC에 연결된 프린터를 쓸 수 있게 했습니다: {1}',
    '^프린터 삭제: (.+) \(포트 ', 'PC에서 쓰지 않는 프린터를 지웠습니다: {1}',
    '^프린터 드라이버 삭제: (.+?) \(', '쓰지 않는 프린터용 프로그램을 지웠습니다: {1}',
    '^프린터 포트 삭제', '쓰지 않는 프린터 연결 정보를 지웠습니다',
    '^스캔 폴더 설정: .*계정 (.+?)( 새로 만듦)?\)$', '스캔한 파일이 이 PC로 들어오게 설정했습니다 (사용 계정: {1}{2})',
    '^네트워크 프로필 변경', '같은 사무실 기기끼리 연결할 수 있게 설정했습니다',
    '^스캔 설정 지움', '스캔한 파일을 받던 설정을 지웠습니다',
    '^프린터 사용 안내문: (.+)$', '프린터 사용 안내문을 만들었습니다: {1}',
    '^복원 지점 생성', '문제가 생기면 되돌릴 수 있게 지금 상태를 저장했습니다',
    '^시스템 보호 켬', 'PC를 이전 상태로 되돌리는 기능을 켰습니다'
)
function Get-EasyWork([string]$t) {
    for ($i = 0; $i -lt $EasyWork.Count; $i += 2) {
        $m = [regex]::Match($t, $EasyWork[$i])
        if (-not $m.Success) { continue }
        # 여러 모양 중 실제로 맞은 묶음만 차례로 {1}, {2}에 넣음
        $g = @(for ($k = 1; $k -lt $m.Groups.Count; $k++) { if ($m.Groups[$k].Success) { $m.Groups[$k].Value } })
        $s = $EasyWork[$i + 1]
        for ($k = 1; $k -le 2; $k++) { $v = if ($g.Count -ge $k) { [string]$g[$k - 1] } else { '' }; $s = $s.Replace("{$k}", $v) }
        return $s
    }
    return $t
}
function Get-EasyWorkItems($items) {
    $out = New-Object System.Collections.ArrayList
    foreach ($t in @($items)) { $s = Get-EasyWork ([string]$t); if ($s -and -not $out.Contains($s)) { [void]$out.Add($s) } }
    return @($out)
}

# 확인서의 점검 결과: 올인원 점검이 더 최근이면 그 결과(더 자세함), 아니면 전체 점검 보고서 요약
function Get-CheckFindings {
    $ip = Get-IssuesPath; $ap = Get-AllInOneItemsPath
    $hasI = Test-Path -LiteralPath $ip; $hasA = Test-Path -LiteralPath $ap
    if ($hasA -and (-not $hasI -or (Get-Item -LiteralPath $ap).LastWriteTime -ge (Get-Item -LiteralPath $ip).LastWriteTime)) {
        $rows = @(foreach ($l in (Get-Content -LiteralPath $ap -Encoding UTF8)) { $p = ([string]$l).Split('|'); if ($p.Count -ge 3) { New-Obj @{ Level = $p[0]; Area = $p[1]; Text = ($p[2..($p.Count - 1)] -join '|') } } })
        return (New-Obj @{ Time = (Get-Item -LiteralPath $ap).LastWriteTime; Findings = $rows })
    }
    if (-not $hasI) { return $null }
    $rows = @(foreach ($i in @(Get-IssueSummary)) {
        $area = switch ($i.Cat) { '네트워크' { '네트워크' } '프린터' { '프린터' } '장치' { '프린터' } default { 'PC' } }
        New-Obj @{ Level = $i.Level; Area = $area; Text = "[$($i.Cat)] $($i.Text)" }
    })
    New-Obj @{ Time = (Get-Item -LiteralPath $ip).LastWriteTime; Findings = $rows }
}

function Get-EasyRecommendHtml {
    $c = Get-CheckFindings
    if (-not $c) { return "<p class='muted'>이번 방문에서는 PC 전체 점검을 하지 않았습니다.</p>" }
    $items = @(Get-EasyItems $c.Findings)
    if (-not $items.Count) { return "<ul class='sum'><li class='ok'>점검 결과 특별한 문제가 없습니다.</li></ul>" }
    $li = @($items | ForEach-Object {
        $ink = if ($_.Inks.Count) { " ($($_.Inks -join ', '))" } else { '' }
        $pn = if ($_.Printers.Count) { " <span class='muted'>$(Enc ($_.Printers -join ', '))</span>" } else { '' }
        "<li class='$($_.Level)'><b>$(Enc ($_.Title + $ink))</b>$pn<br>$(Enc $_.Why)<br>$($EasyWho[$_.Who]): $(Enc $_.Todo)</li>"
    })
    return "<p class='muted'>$($c.Time.ToString('M월 d일 HH:mm'))에 점검한 내용입니다. 그 뒤에 한 일은 위의 '작업 내용'에 있습니다.</p><ul class='sum'>" + ($li -join '') + '</ul>'
}

# 전후 비교·마무리 점검 표의 말 바꾸기
function Convert-CompareEasy($rows) {
    foreach ($x in @($rows)) {
        if ($x.Item -eq '메모리 사용량') { continue }
        $n = [string]$x.Item
        if ($n -eq '메모리 사용률') { $n = 'PC 메모리가 찬 정도' } elseif ($n -eq '켜진 시작 프로그램') { $n = 'PC와 함께 켜지는 프로그램' }
        elseif ($n -like '* 여유 공간') { $n = '남은 저장 공간 (' + $n.Replace(' 여유 공간', '') + ')' } elseif ($n -eq '정리 가능한 임시 파일') { $n = '정리할 수 있는 임시 파일' }
        New-Obj @{ Item = $n; Before = $x.Before; Now = $x.Now; Change = ([string]$x.Change).Replace('(개선)', '(좋아짐)'); _Level = $x._Level }
    }
}
function Convert-FinishEasy($rows) {
    foreach ($x in @($rows)) {
        $n = [string]$x.Item; $m = [string]$x.Memo
        if ($n -eq '고정 IP 연결') {
            $n = '프린터 연결이 바뀌지 않게 고정'
            if ($m -eq 'WSD 연결') { $m = '가끔 끊길 수 있는 연결 방식' } elseif ($m -match '^[\d.]+$' -or $x.Result -eq '해당 없음') { $m = '' }
        } elseif ($n -eq '프린터 상태') {
            $m = ($m -replace '네트워크 응답 없음\([^)]*\)', '프린터를 찾지 못함') -replace '대기 문서', '인쇄를 기다리는 문서' -replace '오프라인', '연결 안 됨'
        } elseif ($n -eq '기본 프린터') {
            $n = '주로 쓰는 프린터로 지정'
            $m = ($m -replace '^기본 프린터로 지정(됨|함)$', '') -replace '^기본 프린터로 쓰지 않음$', '' -replace '^지정 실패: .*$', '지정하지 못함'
        } elseif ($n -eq '테스트 인쇄') { $n = '시험 인쇄' }
        New-Obj @{ Printer = $x.Printer; Item = $n; Result = $x.Result; Memo = $m; _Level = $x._Level }
    }
}

# Dripper 1.0.0 사용 현황과 회귀 검사

2026-12-18에 두 앱의 1.0.0 사용처를 조사했다. 측정한 경로에서는 0.5.0과 비교해
성능 회귀를 판단할 만한 차이가 없었다. 기존 공개 API와 구현을 유지한다.

## 15A. 사용처

두 저장소의 Git 커밋에서 Dripper를 직접 import한 Swift 파일을 집계했다.
선택적 import와 모듈 전체 import를 포함했다. 파일 수는 실행 빈도를 나타내지 않는다.

| 프로젝트 | 기준 커밋 | 앱 파일 | 테스트 파일 |
| --- | --- | ---: | ---: |
| Togather-iOS | d7aafa86 | 26 | 53 |
| HTMLGraph | b7b04ed | 1 | 1 |

- Togather 앱 파일 20개와 테스트 파일 47개가 RuntimeClient를 선택적으로 가져온다.
  달력 테스트 한 파일에 고정 시각과 UUID.init을 조합한 같은 초기화가 세 번 나온다.
  이 경우 앱 테스트 도우미에서 공유할 수 있다. RuntimeClient.fixed는 UUID 목록을
  소비하므로 무작위 UUID가 필요한 테스트에 그대로 대입하면 안 된다.
- 앱 업데이트는 중복 요청을 무시한다. 기능 플래그, 앱 공지, 환율은 강제 갱신 시
  이전 요청을 교체한다. 네 Store는 호출자가 완료를 기다리므로 run을 유지한다.
  HTMLGraph의 GitHub 저장소 목록은 동기 메서드에서 start로 즉시 등록하고
  onFinish에서 로딩 표시를 지운다. 연결을 끊으면 cancel이 onFinish도 무효화하므로
  호출부가 직접 로딩 표시를 지워야 한다.
- IntentNavigationStore는 Station으로 거래와 메시지 이동 요청을 소비한다.
  CalendarProjectionForwarder는 대시보드와 Spotlight에 별도의 ProjectionTask를 쓴다.
  두 대상이 서로의 갱신을 누락하지 않도록 이 구성을 유지한다.
- 두 앱 모두 TestRequest로 응답 순서를 제어한다. TestStation을 직접 사용하는
  앱 테스트는 찾지 못했다. 테스트 작성 비용 절감 효과는 아직 판단할 수 없다.

## 15B. 성능

Apple Silicon 8코어, macOS 27.2, Swift 6.4.2에서 두 태그의 Release 빌드를
0.5.0부터 번갈아 5쌍 실행했다. 실행 파일마다 첫 회를 버리고 7회를 기록했다.
아래 값은 버전별 35회의 중앙값과 최솟값~최댓값이다. [원자료](phase15.csv)의
같은 행에서 Station과 RefreshTask는 별도 프로세스의 같은 순번을 뜻한다.

| 측정 | 0.5.0 | 1.0.0 |
| --- | ---: | ---: |
| 모델과 Station 생성, ns/개 | 104.8 (99.5~134.5) | 103.4 (100.5~134.8) |
| 동기 액션, ns/건 | 47.65 (46.53~60.25) | 48.03 (46.51~57.90) |
| 상태 조회, ns/건 | 11.05 (10.85~13.28) | 11.28 (10.83~13.23) |
| run 1,000건 순차 완료, ms | 9.51 (8.72~23.94) | 9.55 (8.76~14.08) |
| start 1,000건 교체 및 종료, ms | 0.76 (0.74~1.02) | 0.79 (0.74~1.26) |

Station은 프로세스 CPU 시간을 측정한다. 매회 1만 개를 생성하고 액션과 조회를
각 10만 번 수행해 합계를 검사한다. 두 버전 모두 생성 후 인스턴스당 힙 증분은
전 회차에서 4블록, 176바이트였다. state 접근 후에는 336바이트였다.
모델을 포함한 생존 블록만 측정했다. 누적 할당 횟수와 최대 메모리는 알 수 없다.

RefreshTask는 경과 시간을 측정한다. 순차 실행은 1,000건 모두 순서대로 전달돼야 한다.
교체는 같은 메인 액터 실행 구간에서 등록하고 모든 핸들의 종료를 기다린다.
마지막 작업 하나만 시작하고 전달됐는지 확인한다. 두 시나리오는 완료하는 작업 수가
다르므로 같은 행에서만 버전을 비교한다. 네트워크, 렌더링, 실제 앱 응답 시간은
측정하지 않았다. 버전 간 차이가 회차별 편차보다 작아 병목이나 속도 개선을 단정할 수 없다.

저장소 루트에서 다음 명령으로 재현할 수 있다.

```bash
set -eo pipefail
work=$(mktemp -d)
for tag in 0.5.0 1.0.0; do
    mkdir "$work/$tag"
    git archive "$tag" | tar -x -C "$work/$tag"
done
REFRESH=1 bash Benchmarks/run.sh "$work"/{0.5.0,1.0.0,0.5.0,1.0.0,0.5.0,1.0.0,0.5.0,1.0.0,0.5.0,1.0.0}
```

## 15C. 취소와 객체 해제

[회귀 테스트](../Tests/DripperTests/TaskLifetimeTests.swift)는 시간 지연 대신
TestRequest로 응답을 보류하고 다음 세 동작을 확인한다.

- 콜백이 RefreshTask를 강하게 참조하지 않으면 응답 대기 중에도 객체가 해제된다.
  뒤늦게 도착한 결과는 전달하지 않는다.
- 핸들을 취소해도 작업이 끝날 때까지 isRunning을 유지한다. onFinish에서
  재시도하면 새 결과만 전달한다.
- ProjectionTask.cancel은 대기 중인 전달을 버린다. 이미 시작한 전달과 이후에
  예약한 전달은 각각 완료된다.

Debug, Release, Thread Sanitizer에서 전체 테스트 49개가 각각 통과했다.
객체 해제 검사는 위 경로와 기존 소유자 해제 테스트에 한정한다.
Thread Sanitizer를 켜고 TaskLifetimeTests, RefreshStartTests, RefreshTaskTests의
17개 테스트를 10회 반복했다. 170건 모두 통과했다.

```bash
swift test --sanitize=thread
for i in {1..10}; do
    swift test --sanitize=thread --skip-build --filter 'TaskLifetimeTests|RefreshStartTests|RefreshTaskTests' || exit 1
done
```

## 15D. 배포 전 API를 두 앱에 적용한 결과

위 성능 수치는 출시 태그끼리 비교한 결과다. 아래 변경은 측정 이후에 추가했다.
두 앱은 15A와 같은 기준 커밋에서 별도 작업 트리를 만들고 로컬 Dripper를 연결했다.

- Togather-iOS의 달력 테스트 세 곳에서 날짜 클로저와 UUID.init 조합을
  RuntimeClient.fixedTime으로 교체했다. 줄 수는 같고 총 99자 줄었다.
  iOS 27.0에서 달력 변경과 기능 플래그·공지 테스트 10개가 통과했다.
- HTMLGraph의 GitHub 목록 로딩 상태를 onRunningChange 한 곳에서 갱신한다.
  오류 문구와 연결 해제 시 목록 정리는 앱이 담당한다. 응답 역전 테스트에서
  두 번째 요청의 대기와 완료를 respond로 합쳤다. 첫 번째 요청은 응답 순서를
  제어해야 하므로 두 단계를 유지했다. 앱 코드 2줄과 테스트 1줄이 줄었고
  SwiftPM 테스트 246개가 통과했다.
- TestStation의 Equatable 액션 불일치 메시지에서 기대값과 실제값을 확인했다.
  실패 후 같은 응답을 다시 받을 수 있다. 이 검증은 라이브러리 테스트에서 수행했다.

Dripper의 Debug, Release, Thread Sanitizer에서 각각 56개 테스트가 통과했다.
Swift 5·6 소비자 테스트 4개와 예제 테스트 8개도 통과했다. Swift의 1.0.0 대비
공개 API 검사에서 소스 호환성 위반을 발견하지 못했다. 오류 문자열 전체를
검사하는 테스트는 [마이그레이션 안내](../MIGRATION.md)를 참고한다.

두 앱의 의존성 설정은 여전히 1.0.0이다. 새 API를 포함한 버전을 배포한 뒤
각 앱의 버전과 잠금 파일을 함께 변경하고 로컬 패키지 없이 다시 검증한다.

# Station 비용 비교

기준은 Dripper 6E(`d472cb9`)다. 같은 Mac에서 두 버전을 릴리스로 빌드했다.
Swift 6.4.2와 macOS arm64를 사용했다. 아래 명령은 이 디렉터리의 상위에서 실행한다.

```sh
bash Benchmarks/run.sh /path/to/6E . . /path/to/6E
```

실행 파일마다 첫 회를 제외한 7회씩, 버전별 14회의 중앙값을 구했다.
[회차별 결과](phase6g.csv)에서 시간은 프로세스 CPU 시간이다. 생성은 모델과
Station을 각각 1만 개 만들고 배열에 넣는 시간이다. 액션은 같은 Station에
정수 1을 10만 번 보내고 관찰 가능한 카운터를 올린다. 조회는 양쪽 모두
`observableState().count`를 10만 번 읽는다.

| 항목 | 6E | 6G |
| --- | ---: | ---: |
| 모델과 Station 생성 | 184.15 ns | 109.95 ns |
| 동기 액션 | 62.13 ns | 50.815 ns |
| 직접 조회 | 12.37 ns | 11.535 ns |
| 생성 후 사용 중인 힙 블록 | 5 | 4 |
| 생성 후 사용 중인 힙 | 320 B | 176 B |
| 모든 Station의 state에 접근한 후 | 320 B | 336 B |

`malloc_zone_statistics`로 수집한 프로세스 전체의 힙 증분을 인스턴스 수로 나눴다.
모델과 Observation 비용도 포함한다. 누적 할당량과 최대 메모리는 측정하지 않았다.
actor를 만든 뒤에는 모델과 리듀서 참조를 Station과 StateStorage가 함께 보관한다.
이 경로의 힙 사용량은 16바이트 증가했다. 실제 비동기 작업의 시간과 메모리는 별도다.

6G는 Station에서 리듀서를 직접 실행한다. 동기 액션은 기존 Effect.none으로 끝난다.
기존 리듀서 클로저와 공개 StateStorage actor를 유지한다. 별도의 동기 전용 API를
추가하지 않았다. 공개 state는 읽기 전용 계산 프로퍼티로 변경했고 같은 인스턴스를 반환한다.

[1.0.0 사용 현황과 Station·RefreshTask 측정 결과](Phase15.md)

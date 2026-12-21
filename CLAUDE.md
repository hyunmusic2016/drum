# 작업 규칙 (합주실·드럼연습실 예약)

- 화면에 사용법이나 기능 설명 문구를 넣지 않는다. (안내 문단, "오늘은 예약이 없어요" 같은 빈 상태 문구, 날짜·초기화 칩 등 모두 제외)
  오류·권한 문제처럼 꼭 알려야 하는 것만 짧은 알림(toast)으로 보여 준다.
  예외: 이름을 입력하는 동안에만 입력칸 아래에 키보드 단축키 안내를 띄운다(컴퓨터에서만).
  예외: 예약표 오른쪽 안내 칸(이용안내·유의사항·예약방법·QR) — 문구는 관리자 [안내 문구] 탭에서 수정(site_content 표), 기본 문구는 content.js.
  예외: 관리자 [안내 문구] 탭의 문구 규칙 한 줄(빈 줄·**굵게**·!빨강·{주소}).
- 수정을 마치면 항상 main 에 바로 반영(푸시)한다. (사용자 요청, PR 없이)
- Claude 일반 대화로 작업할 때(저장소에 직접 못 올림): `유지보수.md` 방식대로 파일별 "찾을 코드 → 바꿀 코드"와 버전·CHANGELOG 줄을 알려 주고, 사용자가 GitHub 웹에서 반영한다.
- 수정할 때마다 버전을 올린다. `index.html`·`admin.html`의 푸터 `vX.Y.Z`와 모든 `?v=` 쿼리(`manifest.webmanifest` 안의 아이콘 주소 포함)를 함께 바꾸고 `CHANGELOG.md`에 기록한다.
  - 기능 추가·화면 변경: 가운데 자리, 오류·문구 수정: 끝자리, 구조 변경: 앞자리
- 정적 사이트(GitHub Pages) + Supabase. 표·함수·저장소 이름은 반드시 T("이름")·BUCKET 으로 (config.js TABLE_PREFIX, B1 프로젝트와 같이 쓸 때 "drum_"). 설정은 `config.js`, DB는 `supabase/schema.sql`(처음 설정), 이후 변경은 `supabase/*.sql` 파일로 추가.
- 페이지: `index.html`+`app.js`(예약표, 관리자 UI 없음. 로그인한 관리자는 칸 바로 입력), `admin.html`+`admin.js`(비로그인 시 로그인 화면, 로그인 시 탭 [정기 수업][안내 문구][비밀번호 변경]·로그아웃. 별도 로그인 페이지 없음), 공통 스타일 `style.css`. 앱 설치(PWA, 화면에 설치 버튼 없음): `manifest.webmanifest`, 아이콘 `icon-192.png`·`icon-512.png`·`apple-touch-icon.png`(로고를 꽉 찬 정사각형으로).
- 출석부 연동: `supabase/attendance_sync.sql`(출석부가 정기 수업·연기·보강을 source "출석부:장근호" 칸으로만 넣고 뺌, 손으로 넣은 칸은 안 건드림). 보내는 쪽은 hyunmusic2016/data `supabase/019_drum_sync.sql`.

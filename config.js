// Supabase 대시보드 > Project Settings > API 에서 복사해 붙여넣으세요.
// anon key 는 공개되어도 되는 키입니다. (쓰기 권한은 DB 정책이 막아 줍니다)
// service_role key 는 절대 여기에 넣지 마세요.
window.APP_CONFIG = {
  SUPABASE_URL: "https://fjmfsvzvdypwfztiaazj.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_9YptdubBSNMKrHR-ppmSCQ_RfDtuqTw",
  // 다른 사이트와 Supabase 프로젝트를 같이 쓸 때 표 이름 앞글자 (계정 B drum-room 프로젝트: "drum_")
  TABLE_PREFIX: "drum_",
  // 관리자 로그인 아이디 → Supabase 계정 이메일 (아이디 대신 이메일을 그대로 넣어도 로그인됨)
  LOGIN_IDS: { "이강현": "hyunmusic2016@naver.com" }
};

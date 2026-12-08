# DS audio for macOS (10.15+)

Synology Audio Station용 macOS 10.15(Catalina) 네이티브 Swift/AppKit 클라이언트입니다.

## 주요 기능
- **연결 및 인증**: 직접 주소(HTTP/HTTPS), QuickConnect ID, 자체 서명 SSL 인증서 신뢰, 2단계 인증(OTP), Keychain 비밀번호 저장
- **라이브러리 탐색**: 홈(내 핀), 무작위 100곡, 모든 곡, 앨범, 최근 추가된 앨범, 아티스트, 작곡가, 장르, 폴더, 재생목록, 라디오, 통합 검색
- **오디오 재생**: `AVPlayer` 스트리밍/트랜스코딩(원본 / MP3 320·192·128kbps), 자체 서명 HTTPS 로컬 스트림 프록시(`LocalStreamProxy`), macOS 미디어 키 및 `MPNowPlayingInfoCenter` 연동
- **가사**: Synology NAS 가사 / Audio Station 가사 검색 / LRCLIB 온라인 가사 폴백 및 LRC 타임스탬프 실시간 싱크 하이라이트·자동 스크롤

## 빌드 방법
```bash
./DSAudioMac/build.sh
open "DS audio.app"
```

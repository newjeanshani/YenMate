# TestFlight로 지인에게 나눠 주기

YenMate 시제품을 iPhone 지인들에게 TestFlight로 보내 후기를 받는 순서입니다. 2026년 12월 8일 기준 Apple 안내를 바탕으로 썼습니다. Apple 화면의 메뉴 이름은 바뀔 수 있습니다.

Apple 계정 가입, 결제, 약관 동의, 로그인, 업로드는 계정 주인이 직접 해야 합니다. 프로젝트 설정과 빌드 만들기는 Claude에게 맡길 수 있습니다.

가입 전에 먼저 나눠 보려면 `SHARE.md`를 봅니다. Android 지인에게는 설치 파일을, iPhone 지인에게는 같은 앱의 웹 주소를 보냅니다.

## 한눈에 보기

| 순서 | 할 일 | 누가 |
|---|---|---|
| 1 | Apple Developer Program 가입(유료) | 직접 |
| 2 | Xcode에 Apple 계정 추가 | 직접 |
| 3 | 서명 팀 고르기 | 직접(또는 팀 ID를 알려 주면 Claude가 프로젝트에 넣음) |
| 4 | App Store Connect에 앱 만들기 | 직접 |
| 5 | 업로드용 빌드(.ipa) 만들기 | Claude |
| 6 | 빌드 올리기 | 직접 |
| 7 | 암호화 수출 규정 질문에 답하기 | 직접 |
| 8 | 테스트 정보 넣고 외부 테스트 심사 받기 | 직접 |
| 9 | 공개 링크를 지인에게 보내기 | 직접 |

## 1. Apple Developer Program 가입

- [developer.apple.com/programs/enroll](https://developer.apple.com/programs/enroll/)에서 웹으로 가입하거나, Apple Developer 앱에서 가입합니다. 연회비는 99달러이고, 가입할 때 현지 통화 가격이 나옵니다.
- 준비물은 이중 인증을 켠 Apple 계정입니다. 이름 칸에는 법적 이름(본명)을 씁니다. 별명이나 회사 이름을 쓰면 승인이 늦어집니다.
- 개인으로 가입하면 TestFlight와 App Store에 판매자 이름으로 본명이 보입니다. 회사 이름으로 내려면 조직으로 가입해야 하고, D-U-N-S 번호가 필요합니다.
- 결제하고 24시간 안에 가입 확인 메일이 오지 않으면 Apple에 문의합니다. 확인 메일을 받은 뒤 다음 단계로 갑니다.
- 가입 전에도 무료 Apple 계정으로 본인 iPhone에 설치해 볼 수는 있습니다. 다만 iPhone을 개발용 Mac에 연결해 Xcode로 설치하는 방식이라 지인에게 보낼 수는 없습니다. 기기는 3대까지이고, 7일이 지나면 다시 설치해야 합니다.

## 2~3. Xcode에 계정 넣고 서명 팀 고르기

1. Xcode → Settings → Accounts → 왼쪽 아래 + → Apple Account로 로그인합니다.
2. 터미널에서 프로젝트를 엽니다.

   ```bash
   open ios/Runner.xcworkspace
   ```

3. 왼쪽 Runner → TARGETS의 Runner → Signing & Capabilities에서 "Automatically manage signing"을 켜고 Team을 고릅니다.
4. 번들 ID는 `app.yenmate`입니다. "사용할 수 없다"는 오류가 나면 다른 사람이 이미 쓰는 ID입니다. 그때는 새 ID를 정해 알려 주세요. 프로젝트를 고칩니다.

팀 ID(영문·숫자 10자리, Apple Developer 사이트의 Membership details에 있음)만 알려 주셔도 3번은 Claude가 프로젝트 파일에 넣을 수 있습니다. 팀 ID는 비밀번호가 아니라 이름표입니다.

## 4. App Store Connect에 앱 만들기

[App Store Connect](https://appstoreconnect.apple.com) → 앱 → + → 신규 앱에서 다음처럼 넣습니다.

| 칸 | 값 |
|---|---|
| 플랫폼 | iOS |
| 이름 | YenMate (이미 쓰이고 있으면 "YenMate - 일본 생활 가계부"처럼 덧붙임) |
| 기본 언어 | 한국어 |
| 번들 ID | app.yenmate |
| SKU | 아무 고유한 이름(예: yenmate-ios) |

App Store의 이름이 달라도 휴대폰 홈 화면에는 "YenMate"로 보입니다.

## 5. 업로드용 빌드 만들기

3번이 끝나면 Claude에게 "빌드 만들어 줘"라고 하면 됩니다. 직접 할 때는 아래 명령입니다.

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
```

```bash
flutter build ipa
```

- 결과 파일은 `build/ios/ipa/` 안의 `.ipa`입니다.
- 지금 버전은 `pubspec.yaml`의 `version: 1.0.0+1`(버전 1.0.0, 빌드 1)입니다.
- 같은 빌드 번호는 두 번 올릴 수 없습니다. 고쳐서 다시 올릴 때는 `+2`, `+3`처럼 뒤 숫자를 올리거나 `flutter build ipa --build-number=2`로 만듭니다.
- 점검 때 서명 없이 만든 아카이브(`--no-codesign`)는 올릴 수 없습니다. 3번에서 팀을 고른 뒤 위 명령으로 다시 만듭니다.

## 6. 빌드 올리기

셋 중 하나를 씁니다. 처음에는 Transporter가 가장 쉽습니다.

- **Transporter 앱**(Mac App Store, Apple 제작): 로그인 → `.ipa`를 끌어다 놓기 → 전달.
- **Xcode**: `build/ios/archive/Runner.xcarchive`를 열면 Organizer가 뜹니다 → Distribute App → App Store Connect.
- **명령줄**: App Store Connect API 키로 `xcrun altool --upload-app`. 키는 비밀 정보라 직접 관리합니다.

올린 뒤 App Store Connect에서 처리가 끝나기까지 30분쯤 걸릴 수 있습니다.

## 7. 암호화 수출 규정 질문

빌드를 올리면 App Store Connect가 앱의 암호화 사용을 묻습니다. 이 답은 법적 판단이라 계정 주인이 정해야 합니다. 아래는 답할 때 필요한 사실과 Apple 안내의 요지입니다(법률 조언 아님).

앱이 쓰는 암호화:

- **인터넷:** 환율을 받을 때 운영체제의 HTTPS만 씁니다.
- **백업 파일:** 사용자가 직접 만드는 백업 파일을 XChaCha20-Poly1305로 잠그고, 비밀번호에서 키를 만들 때 Argon2id를 씁니다. 둘 다 IETF에서 공개한 표준 방식입니다. 오픈소스 Dart 라이브러리 `cryptography` 2.9.0이 앱 안에서 계산하고, Apple의 암호화 API는 쓰지 않습니다. 직접 만든(독자) 알고리즘은 없습니다.

Apple 안내 요지:

- 운영체제에 든 암호화(예: HTTPS)는 수출 서류 제출이 면제되고, 독자 암호화는 면제되지 않습니다.
- 앱 안에 `ITSAppUsesNonExemptEncryption` 키가 없으면 빌드를 올릴 때마다 같은 질문을 합니다. 앱이 링크한 외부 라이브러리까지 포함해 암호화를 쓰지 않거나 면제 대상만 쓰면 NO, 면제 대상이 아닌 암호화를 쓰면 YES입니다.
- 면제 대상 암호화를 쓰더라도 연말 자가 분류 보고서를 내야 할 수 있습니다.
- 프랑스에 배포하는 암호화 앱은 프랑스 정부 규정을 따로 받습니다.

지금 앱에는 이 키를 넣지 않았습니다. 첫 업로드 때 질문에 답해 보고, 답이 정해지면 Claude에게 알려 주세요. 키를 넣으면 다음부터는 묻지 않습니다. 판단이 어려우면 Apple 수출 규정 담당이나 전문가에게 확인합니다.

## 8. 테스트 정보와 외부 테스트 심사

지인은 App Store Connect 팀원이 아니므로 **외부 테스트**로 초대합니다(최대 10,000명). 내부 테스트는 팀원(최대 100명)만 됩니다.

1. TestFlight 탭 → 테스트 정보에 아래 문구를 넣습니다. 베타 앱 설명과 베타 앱 심사 정보(연락처)는 외부 테스트에 꼭 필요합니다.
2. 외부 테스트 그룹(예: "지인")을 만들고 빌드를 넣은 뒤 심사에 제출합니다.
3. 한 버전의 첫 빌드는 Apple의 베타 앱 심사를 거칩니다. 같은 버전의 다음 빌드는 심사 없이 바로 될 수도 있습니다.
4. 개인정보 처리방침 주소 칸이 있습니다. TestFlight에서 필수인지는 Apple 안내에서 확인하지 못했지만, App Store에 낼 때는 꼭 필요하니 미리 준비해 두면 좋습니다. 초안은 Claude 문서로 써 두었습니다. 문서 위 **Share**에 공개 링크가 보이면 그 주소를 쓰고, 없으면 Export로 HTML·PDF를 받아 누구나 열 수 있는 곳에 올립니다. 운영자 이름, 문의 이메일, 시행일을 먼저 채웁니다.

### 베타 앱 설명(테스터에게 보임)

```text
YenMate는 일본에서 공부하며 일하는 사람을 위한 가계부·재무 계획 앱입니다.
엔화 지갑 잔액, 학비 내는 날의 부족 금액, 주 28시간 근무 한도, 연말정산 예상을 한곳에서 봅니다.
기록은 휴대폰 안에만 저장되고, 인터넷은 환율을 받을 때만 씁니다.
아직 시제품이라 화면과 문구에 대한 솔직한 의견을 듣고 싶습니다.
```

### 테스트할 내용(빌드마다 넣음)

```text
아래 다섯 가지를 해 보고, 막힌 곳이나 헷갈린 말을 알려 주세요.
1. 오늘 편의점에서 쓴 500엔을 적어 보세요. (10초 안에 되는지)
2. 이번 달에 얼마 썼는지, 지난달보다 많은지 찾아보세요.
3. 이번 주에 몇 시간 더 일해도 되는지 찾아보세요.
4. 연말정산으로 돌려받을 돈이 얼마쯤인지 찾아보세요.
5. 앱 언어를 일본어로 바꿨다가 다시 한국어로 돌려 보세요.
의견은 앱을 쓰다가 화면을 캡처하면 TestFlight가 보낼지 물어봅니다. 거기에 바로 적어 주세요.
```

### 심사 메모(Apple 심사 담당이 읽음, 영어)

```text
No account or sign-in is required. All data is stored only on the device.
The app opens in Korean. On the first screen, tap "English" at the top right to switch the language.
Then choose a mode ("I'm studying and living in Japan" or "I'm traveling in Japan") and tap "Get started".
On the next screen, enter any starting balance, or tap "Look around without a wallet" to skip.
The only network request is to the public exchange-rate API (api.frankfurter.dev) for JPY/KRW rates; the app works offline with the last saved rate.
Backups are optional files the user creates and protects with a password they choose.
Tax, social insurance and work-hour figures are estimates and are labeled as such in the app.
```

심사 메모의 버튼 이름은 앱의 영어 문구(`lib/i18n/en.dart`)와 맞춰 두었습니다. 앱은 기기 언어와 상관없이 한국어로 열리므로, English로 바꾸는 방법을 메모 앞쪽에 적었습니다. 화면 문구를 바꾸면 이 메모도 함께 고칩니다.

## 9. 지인에게 보내기

1. 심사가 끝나면 외부 그룹의 테스터 탭에서 **공개 링크 만들기**를 누릅니다. 누구나 열 수 있게 하거나, 기기·iOS 버전으로 거를 수 있고, 인원 상한(1~10,000)도 정할 수 있습니다.
2. 지인은 App Store에서 TestFlight 앱을 받고, 링크를 열어 YenMate를 설치합니다. iOS 15 이상이면 됩니다.
3. 의견은 TestFlight의 스크린숏 피드백으로 받으면 App Store Connect에 모입니다.
4. 빌드는 올린 날부터 90일 동안 테스트할 수 있습니다. 그 뒤에도 쓰게 하려면 새 빌드를 올립니다.

## 출시 전 점검 결과(2026년 12월 8일)

| 항목 | 상태 |
|---|---|
| 번들 ID | `app.yenmate` |
| 버전 | 1.0.0, 빌드 1 |
| 지원 기기 | iPhone·iPad, iOS 15 이상 |
| 화면 이름 | YenMate |
| 앱 아이콘 1024px | 투명 영역 없음(App Store 요구 사항) |
| iPad 화면 방향 | 네 방향 모두(iPad 멀티태스킹 요구 사항) |
| 개인정보 매니페스트 | `ios/Runner/PrivacyInfo.xcprivacy` 포함 |
| 권한 요청 문구 | 카메라·사진·위치 등 권한을 쓰지 않아 필요 없음 |
| 시작 화면 | iOS 시스템 배경색만(밝은 모드 흰색, 어두운 모드 검정). 어두운 모드에서 흰 화면이 번쩍이지 않음(시뮬레이터에서 확인) |
| 출시용 빌드(서명 없이) | `flutter build ipa --release --no-codesign` 통과(아카이브 165.6MB). Flutter 출시 검사 경고 없음(시작 화면 자리표시 이미지 경고는 시작 화면을 바꾼 뒤 사라짐) |
| 서명 팀 | 아직 없음(3번) |
| 수출 규정 키 | 아직 없음(7번) |

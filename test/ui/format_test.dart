// 문장 속 금액·환율 표기: "4만 5천 원"처럼 읽기 쉬운 단위, 환율 숫자 끝 0 없애기, 언어별 단위.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/fx.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/i18n/i18n.dart';
import 'package:yenmate/ui/format.dart';

void main() {
  tearDown(() => setLang(Lang.ko));

  group('formatMoneyWords', () {
    test('한국어: 만·천 단위로 끊고 단위 앞에 띄운다', () {
      expect(formatMoneyWords(45000, Currency.krw), '4만 5천 원');
      expect(formatMoneyWords(855000, Currency.krw), '85만 5천 원');
      expect(formatMoneyWords(900000, Currency.krw), '90만 원');
      expect(formatMoneyWords(30000, Currency.jpy), '3만 엔');
      expect(formatMoneyWords(100000, Currency.jpy), '10만 엔');
      expect(formatMoneyWords(94000, Currency.jpy), '9만 4천 엔');
      expect(formatMoneyWords(18000, Currency.krw), '1만 8천 원');
      expect(formatMoneyWords(10000, Currency.jpy), '1만 엔');
    });

    test('한국어: 천 단위로 떨어지지 않으면 나머지는 숫자로', () {
      expect(formatMoneyWords(12345, Currency.jpy), '1만 2,345엔');
      expect(formatMoneyWords(1000500, Currency.jpy), '100만 500엔');
    });

    test('한국어: 억 단위', () {
      expect(formatMoneyWords(100000000, Currency.krw), '1억 원');
      expect(formatMoneyWords(120000000, Currency.krw), '1억 2,000만 원');
      expect(formatMoneyWords(123456789, Currency.krw), '1억 2,345만 6,789원');
    });

    test('만 아래는 그냥 숫자, 0은 0', () {
      expect(formatMoneyWords(9999, Currency.jpy), '9,999엔');
      expect(formatMoneyWords(5000, Currency.jpy), '5,000엔');
      expect(formatMoneyWords(0, Currency.krw), '0원');
    });

    test('부호: 빼기는 늘 붙이고, 더하기는 signed일 때만', () {
      expect(formatMoneyWords(-45000, Currency.krw), '−4만 5천 원');
      expect(formatMoneyWords(45000, Currency.krw, signed: true), '+4만 5천 원');
      expect(formatMoneyWords(-3000, Currency.jpy), '−3,000엔');
    });

    test('일본어: 万·億, 숫자와 단위를 붙인다', () {
      setLang(Lang.ja);
      expect(formatMoneyWords(30000, Currency.jpy), '3万円');
      expect(formatMoneyWords(45000, Currency.krw), '4万5000ウォン');
      expect(formatMoneyWords(120000000, Currency.krw), '1億2000万ウォン');
      expect(formatMoneyWords(5000, Currency.jpy), '5,000円');
    });

    test('영어: 기호와 쉼표 숫자', () {
      setLang(Lang.en);
      expect(formatMoneyWords(45000, Currency.krw), '₩45,000');
      expect(formatMoneyWords(-30000, Currency.jpy), '−¥30,000');
    });
  });

  group('환율 숫자', () {
    test('fmtPer100: 소수 둘째 자리까지, 끝 0은 뺀다', () {
      expect(fmtPer100(Rational.of(900)), '900');
      expect(fmtPer100(Rational.of(1711, 2)), '855.5');
      expect(fmtPer100(Rational.parseDecimal('832.50')), '832.5');
      expect(fmtPer100(Rational.parseDecimal('912.345')), '912.35');
      expect(fmtPer100(Rational.of(8550, 9)), '950');
    });

    test('fmtRate: 언어별 단위', () {
      expect(fmtRate(Rational.of(855)), '855원');
      setLang(Lang.ja);
      expect(fmtRate(Rational.of(855)), '855ウォン');
      setLang(Lang.en);
      expect(fmtRate(Rational.parseDecimal('855.5')), '₩855.5');
    });

    test('fmtPercentNumber: 부호 없이', () {
      expect(fmtPercentNumber(Rational.of(-5)), '5');
      expect(fmtPercentNumber(Rational.parseDecimal('7.5')), '7.5');
      expect(fmtPercentNumber(Rational.of(50, 9)), '5.56');
    });
  });

  group('견줄 통화(환율 화면에서 고른 통화)', () {
    test('자릿수: 원화는 둘째, 대만 달러는 셋째, 그 밖은 넷째 자리까지. 통화 코드는 띄어 쓴다', () {
      expect(per100Text(Rational.of(926), Currency.krw), '926.00');
      expect(per100Text(Rational.parseDecimal('4.712'), Currency.cny), '4.7120');
      expect(fmtRate(Rational.of(926), quote: Currency.krw), '926원');
      expect(fmtRate(Rational.parseDecimal('0.6523'), quote: Currency.usd), '0.6523 USD');
      expect(fmtRate(Rational.parseDecimal('0.65'), quote: Currency.usd), '0.65 USD');
      expect(fmtRate(Rational.parseDecimal('20.51749'), quote: Currency.twd), '20.517 TWD');
      expect(fmtRate(Rational.parseDecimal('153.30'), quote: Currency.jpy), '153.3엔', reason: '1 USD = 153.3엔');
    });

    test('일본어·영어: 원·엔은 그 언어 표기, 통화 코드는 그대로', () {
      setLang(Lang.ja);
      expect(fmtRate(Rational.parseDecimal('153.3'), quote: Currency.jpy), '153.3円');
      expect(fmtRate(Rational.parseDecimal('0.6523'), quote: Currency.usd), '0.6523 USD');
      setLang(Lang.en);
      expect(fmtRate(Rational.parseDecimal('153.3'), quote: Currency.jpy), '¥153.3');
      expect(fmtRate(Rational.parseDecimal('0.6523'), quote: Currency.usd), '0.6523 USD');
    });

    test('금액: 통화 코드는 띄어 쓰고 엔·원은 붙여 쓴다', () {
      expect(formatMoney(19569, Currency.usd), '195.69 USD');
      expect(formatMoneyWords(65230, Currency.usd), '652.30 USD');
      expect(formatMoney(500, Currency.krw), '500원');
      setLang(Lang.en);
      expect(formatMoney(19569, Currency.usd), '195.69 USD');
      expect(formatMoney(500, Currency.krw), '₩500');
    });

    test('엔화를 고른 통화로 사는 데 드는 돈: 원화 계산과 같은 식, 최소단위 올림', () {
      expect(quoteToBuyJpy(30000, Rational.of(926), Currency.krw), krwToBuyJpy(30000, Rational.of(926)));
      expect(quoteToBuyJpy(30000, Rational.parseDecimal('0.6523'), Currency.usd), 19569, reason: '195.69 USD');
      expect(quoteToBuyJpy(100, Rational.parseDecimal('0.6523'), Currency.usd), 66, reason: '0.6523달러 → 0.66달러 올림');
      expect(quoteToBuyJpy(0, Rational.parseDecimal('0.6523'), Currency.usd), 0);
    });

    test('통화 이름은 받침 없이 끝나 문장에서 "로"를 바로 붙인다(원화로·미국 달러로)', () {
      for (final c in fxQuoteCurrencies) {
        expect(josa(currencyName(c), '으로', '로'), '로', reason: currencyName(c));
      }
      expect(fxQuoteCurrencies.first, Currency.krw, reason: '기본은 원화');
    });
  });
}

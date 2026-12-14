/// 계산에 쓴 공식 자료 목록. 모든 항목은 2026-12-06에 직접 열어 숫자를 대조했어요.
///
/// 규칙을 켤 때는 출처와 확인일을 함께 남긴다(명세 개발 지시). 확인일이 지나면
/// 화면에 "자료 확인일"로 보여주고, 새 연도 자료가 나오면 다시 대조해야 한다.
class OfficialSource {
  const OfficialSource(this.id, this.publisher, this.title, this.url, {this.checkedOn = '2026-12-06'});

  final String id;
  final String publisher;
  final String title;
  final String url;
  final String checkedOn;
}

const List<OfficialSource> officialSources = [
  OfficialSource(
    'IM-1',
    '出入国在留管理庁',
    '「留学」の在留資格に係る資格外活動許可について',
    'https://www.moj.go.jp/isa/applications/procedures/nyuukokukanri07_00003.html',
  ),
  OfficialSource('IM-2', '出入国在留管理庁', '出入国審査・在留審査Q&A Q65', 'https://www.moj.go.jp/isa/immigration/faq/kanri_qa.html'),
  OfficialSource(
    'IM-3',
    '出入国在留管理庁',
    '資格外活動の許可（入管法第19条）',
    'https://www.moj.go.jp/isa/applications/procedures/shikakugai_00001.html',
  ),
  OfficialSource(
    'LB-1',
    '厚生労働省',
    '労働条件・職場環境に関するルール',
    'https://www.mhlw.go.jp/stf/seisakunitsuite/bunya/koyou_roudou/roudouseisaku/chushoukigyou/joken_kankyou_rule.html',
  ),
  OfficialSource('LB-2', 'e-Gov法令検索', '労働基準法施行規則 第20条（深夜の割増）', 'https://laws.e-gov.go.jp/law/322M40000100023'),
  OfficialSource(
    'PY-3',
    '厚生労働省',
    '令和8年度 地域別最低賃金 全国一覧',
    'https://www.mhlw.go.jp/stf/seisakunitsuite/bunya/koyou_roudou/roudoukijun/minimumichiran/',
  ),
  OfficialSource(
    'TX-1',
    '国税庁',
    '令和８年度税制改正（所得税の基礎控除の引上げ等関係）Ｑ＆Ａ',
    'https://www.nta.go.jp/users/gensen/2026kiso/pdf/0026005-024.pdf',
  ),
  OfficialSource(
    'TX-2',
    '国税庁',
    '源泉所得税の改正のあらまし（令和8年4月）',
    'https://www.nta.go.jp/publication/pamph/gensen/2026kaisei.pdf',
  ),
  OfficialSource(
    'TX-3',
    '国税庁',
    '令和8年分 年末調整等のための給与所得控除後の給与等の金額の表',
    'https://www.nta.go.jp/publication/pamph/gensen/nencho2026/pdf/114.pdf',
  ),
  OfficialSource(
    'TX-4',
    '国税庁',
    '令和8年分 算出所得税額の速算表・基礎控除額の表',
    'https://www.nta.go.jp/publication/pamph/gensen/nencho2026/pdf/115.pdf',
  ),
  OfficialSource('TX-5', '国税庁', 'No.1175 勤労学生控除', 'https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1175.htm'),
  OfficialSource(
    'TX-6',
    '国税庁',
    '令和8年分 源泉徴収税額表（月額表）',
    'https://www.nta.go.jp/publication/pamph/gensen/zeigakuhyo2026/data/all.pdf',
  ),
  OfficialSource(
    'TX-7',
    '国税庁',
    '令和9年分 源泉徴収税額表（月額表）',
    'https://www.nta.go.jp/publication/pamph/gensen/zeigakuhyo2027/data/all.pdf',
  ),
  OfficialSource(
    'TX-8',
    '国税庁',
    'No.2884 非居住者等に対する源泉徴収の税率',
    'https://www.nta.go.jp/taxes/shiraberu/taxanswer/gensen/2884.htm',
  ),
  OfficialSource(
    'TX-9',
    '国税庁',
    'No.2875 居住者と非居住者の区分',
    'https://www.nta.go.jp/taxes/shiraberu/taxanswer/gensen/2875.htm',
  ),
  OfficialSource(
    'TX-10',
    '財務省',
    '日韓租税条約 第20条',
    'https://www.mof.go.jp/tax_policy/summary/international/tax_convention/Korea1998_jp_en.pdf',
  ),
  OfficialSource('RT-1', '世田谷区', '令和８年度版 東京23区の住民税', 'https://www.city.setagaya.lg.jp/documents/214/r8.pdf'),
  OfficialSource('RT-2', '世田谷区', '令和9年度から変わる住民税', 'https://www.city.setagaya.lg.jp/02051/36965.html'),
  OfficialSource(
    'RT-3',
    '大田区',
    '特別区民税・都民税（住民税）・森林環境税の計算のしくみ',
    'https://www.city.ota.tokyo.jp/seikatsu/zeikin/kazei/keisannosikumi.html',
  ),
  OfficialSource(
    'RT-4',
    '練馬区',
    '調整控除',
    'https://www.city.nerima.tokyo.jp/kurashi/zei/jyuminzei/zeigakukojo/choseikojo.html',
  ),
  OfficialSource('SI-1', '世田谷区', '国民健康保険 保険料の計算方法（令和8年度）', 'https://www.city.setagaya.lg.jp/02060/297.html'),
  OfficialSource('SI-2', '世田谷区', '国民健康保険料の軽減（令和8年度）', 'https://www.city.setagaya.lg.jp/02060/300.html'),
  OfficialSource('SI-3', '日本年金機構', '国民年金保険料（令和8年度）', 'https://www.nenkin.go.jp/service/kokunen/hokenryo/hokenryo.html'),
  OfficialSource('SI-4', '日本年金機構', '学生納付特例制度', 'https://www.nenkin.go.jp/service/kokunen/menjo/20150514.html'),
  OfficialSource(
    'LC-1',
    '総務省統計局',
    '2025年基準 消費者物価指数 全国 2026年10月分',
    'https://www.stat.go.jp/data/cpi/sokuhou/tsuki/pdf/zenkoku.pdf',
  ),
  OfficialSource(
    'LC-2',
    '日本学生支援機構',
    '令和5年度 私費外国人留学生生活実態調査',
    'https://www.studyinjapan.go.jp/ja/_mt/2026/09/re_Seikatsu2023zittai.pdf',
  ),
  OfficialSource(
    'TF-1',
    '観光庁',
    '免税制度（旅行者向け）リファンド方式',
    'https://www.mlit.go.jp/kankocho/tax-free/page01_000001_00021.html',
  ),
  OfficialSource('TF-2', '観光庁', '免税購入対象者一覧', 'https://www.mlit.go.jp/kankocho/tax-free/content/001981481.pdf'),
  OfficialSource(
    'TF-3',
    '国税庁',
    'No.6303 消費税及び地方消費税の税率',
    'https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6303.htm',
  ),
];

OfficialSource sourceById(String id) => officialSources.firstWhere((s) => s.id == id);

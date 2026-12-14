import '../domain/clock.dart';
import '../domain/local_date.dart';
import '../domain/tax/jp_tax.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'ledger_repository.dart';

/// 급여명세서 한 장. 가계부 분개와 따로 두고 세금 계산에만 쓴다(원장 분개 0).
class Payslip {
  const Payslip({
    required this.id,
    required this.payDate,
    required this.kind,
    required this.column,
    required this.gross,
    required this.socialInsurance,
    required this.withheld,
    this.jobId,
    this.memo = '',
  });

  final String id;
  final String? jobId;
  final LocalDate payDate;
  final PayKind kind;
  final WithholdingColumn column;

  /// 지급 총액(교통비 등 비과세 수당은 빼고 입력).
  final int gross;

  /// 건강보험·후생연금·고용보험 공제 합계.
  final int socialInsurance;

  /// 실제로 뗀 소득세.
  final int withheld;
  final String memo;
}

/// 한 해 명세서 합계.
class PayslipYear {
  const PayslipYear(this.year, this.slips);

  final int year;
  final List<Payslip> slips;

  int get gross => slips.fold(0, (s, p) => s + p.gross);
  int get socialInsurance => slips.fold(0, (s, p) => s + p.socialInsurance);
  int get withheld => slips.fold(0, (s, p) => s + p.withheld);

  /// 乙(둘째 직장) 명세서가 있으면 회사 연말정산으로 끝나지 않는다.
  bool get hasOtsu => slips.any((p) => p.column == WithholdingColumn.otsu);

  /// 일급·상여는 표를 넣지 않아 원천징수 확인을 못 한다.
  bool get hasUnsupportedKind => slips.any((p) => p.kind != PayKind.monthly);
}

class TaxRepository {
  TaxRepository(this.db, {required this.clock});

  final AppDatabase db;
  final Clock clock;

  Future<PostResult> addPayslip({
    required LocalDate payDate,
    required PayKind kind,
    required WithholdingColumn column,
    required int gross,
    int socialInsurance = 0,
    int withheld = 0,
    String? jobId,
    String memo = '',
    required String key,
  }) async {
    final errors = <String>[
      if (gross <= 0) tr('지급 총액을 입력해 주세요'),
      if (socialInsurance < 0 || withheld < 0) tr('공제액은 0 이상이어야 해요'),
      if (gross > 0 && socialInsurance > gross) tr('사회보험료가 지급 총액보다 커요'),
      if (gross > 0 && withheld > gross) tr('소득세가 지급 총액보다 커요'),
    ];
    if (errors.isNotEmpty) return PostInvalid(errors);
    return db.transaction(() async {
      final existing = await db.queryOne('SELECT id FROM payslip WHERE creation_key = ?', [key]);
      if (existing != null) return Posted(existing.read<String>('id'), duplicate: true);
      final id = newId();
      await db.exec(
        'INSERT INTO payslip (id, job_id, pay_date, pay_kind, tax_column, gross_minor, '
        'social_insurance_minor, withheld_minor, memo, creation_key, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          id,
          jobId,
          payDate.toIso(),
          kind.name,
          column.name,
          gross,
          socialInsurance,
          withheld,
          memo.trim(),
          key,
          clock.nowMs(),
        ],
      );
      return Posted(id);
    });
  }

  /// 지운 명세서는 계산에서 빠지지만 행은 남긴다.
  Future<void> deletePayslip(String id) =>
      db.exec('UPDATE payslip SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL', [clock.nowMs(), id]);

  Future<PayslipYear> year(int year) async {
    final rows = await db.query(
      'SELECT id, job_id, pay_date, pay_kind, tax_column, gross_minor, social_insurance_minor, '
      'withheld_minor, memo FROM payslip WHERE deleted_at IS NULL AND pay_date >= ? AND pay_date < ? '
      'ORDER BY pay_date, created_at',
      ['$year-01-01', '${year + 1}-01-01'],
    );
    return PayslipYear(year, [
      for (final r in rows)
        Payslip(
          id: r.read<String>('id'),
          jobId: r.readNullable<String>('job_id'),
          payDate: LocalDate.parse(r.read<String>('pay_date')),
          kind: PayKind.values.byName(r.read<String>('pay_kind')),
          column: WithholdingColumn.values.byName(r.read<String>('tax_column')),
          gross: r.read<int>('gross_minor'),
          socialInsurance: r.read<int>('social_insurance_minor'),
          withheld: r.read<int>('withheld_minor'),
          memo: r.read<String>('memo'),
        ),
    ]);
  }
}
